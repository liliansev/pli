import Foundation
import Testing
@testable import PliKit

private func has(_ server: DemoServer, _ id: String, _ label: String) async -> Bool { await server.kept()[id]?.contains(label) == true }
private func key(_ i: Int) -> String { "p:p\(i)@exemple.example" }

@MainActor @Suite struct SortingTests {
    /// Trois messages frais devant tout ce que la démo contient déjà.
    private func three() async throws -> (Mailbox, DemoServer) {
        let (box, server) = try await mailbox { server, me in
            for i in 0..<3 { await server.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        }
        try await quiet(box)
        #expect(box.shown.prefix(3).map(\.key) == [key(0), key(1), key(2)])
        return (box, server)
    }

    @Test func goesDownOneByOne() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = try #require(box.sorting).queue.count
        #expect(box.openKey == key(0) && box.sortingRest.count == total && total == box.shown.count)
        box.dismiss(box.selected, .archive)
        #expect(box.openKey == key(1) && box.sortingRest.count == total - 1)
        box.remind(box.selected, at: Date().addingTimeInterval(86_400))
        #expect(box.openKey == key(2) && box.sortingRest.count == total - 2)
        box.addTodo(box.draftTodo(try #require(box.selected.first)), title: "Relire", due: nil)
        try await quiet(box)
        #expect(box.sortingRest.count == total - 3)
        let sorting = try #require(box.sorting)
        #expect(sorting.steps.map(\.move) == [.archive, .later, .todo] && sorting.at == box.openKey)
        #expect(await !has(server, "m0", "INBOX"))
        #expect(await !has(server, "m2", "INBOX"))
    }

    @Test func undoComesBack() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        box.dismiss(box.selected, .archive)
        box.dismiss(box.selected, .trash)
        #expect(box.openKey == key(2))
        // Le bouton du message, puis ⌘Z : chacun ramène la sienne.
        box.runNoticeAction()
        #expect(box.openKey == key(1) && box.sortingRest.count == total - 1)
        box.undoLast()
        #expect(box.openKey == key(0) && box.sortingRest.count == total && box.sorting?.steps.isEmpty == true)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        #expect(await has(server, "m1", "INBOX"))
        // Sans tri, rien ne bouge.
        box.dismiss(box.selected, .archive)
        box.stopSorting()
        let open = box.openKey
        box.undoLast()
        #expect(box.sorting == nil && box.openKey == open)
    }

    @Test func passingLeavesItInInbox() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        box.step(1)
        #expect(box.openKey == key(1) && box.sortingRest.count == total - 1)
        box.step(-1)
        #expect(box.openKey == key(0) && box.sortingRest.count == total)
        box.step(-1)
        #expect(box.openKey == key(0))
        box.leaveUnread()
        try await quiet(box)
        #expect(box.openKey == key(1) && box.sorting?.passed == [key(0)])
        #expect(await has(server, "m0", "UNREAD"))
        #expect(await has(server, "m0", "INBOX"))
    }

    @Test func reachesTheEndAndGoesOn() async throws {
        let (box, _) = try await three()
        let start = Date()
        box.clock = { start }
        box.startSorting()
        box.clock = { start.addingTimeInterval(60) }
        box.step(1)
        // Une longue pause ne compte pas comme du travail.
        box.clock = { start.addingTimeInterval(7200) }
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        try await quiet(box)
        let sorting = try #require(box.sorting)
        #expect(sorting.spent == 180 && box.openKey == nil && box.sortingRest.isEmpty && box.sortingLeft == 0)
        #expect(box.shown.map(\.key) == [key(0)])
        // Ce qu'on avait laissé se reprend.
        box.continueSorting(again: true)
        #expect(box.openKey == key(0) && box.sortingRest == [key(0)])
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.at == nil && box.shown.isEmpty)
        // La toute dernière s'annule aussi, depuis l'écran de fin.
        box.undoLast()
        #expect(box.openKey == key(0) && box.sorting?.at == key(0))
    }

    @Test func whatArrivesDoesNotJoin() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        await server.put("n1", "n", from: "nouveau@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Coucou")
        await box.sync()
        try await quiet(box)
        #expect(box.shown.contains { $0.key == "p:nouveau@exemple.example" } && box.sortingRest.count == total)
        while box.sorting?.at != nil { box.step(1) }
        #expect(box.sortingLeft == 1)
        box.continueSorting()
        #expect(box.openKey == "p:nouveau@exemple.example")
    }

    @Test func aReplyArchivesAndStaysUndoable() async throws {
        let (box, server) = try await three()
        box.preferences.undoSeconds = 5
        box.startSorting()
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("C’est relu.", key(0))
        await box.sendReply(key(0))
        #expect(box.openKey == key(1) && box.outbox.count == 1 && box.sorting?.count(.reply) == 1)
        #expect(!box.shown.contains { $0.key == key(0) })
        box.undoLast()
        #expect(box.openKey == key(0) && box.outbox.isEmpty && box.replyText(key(0)) == "C’est relu.")
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        // Déjà partie : la discussion revient, et on le dit.
        box.preferences.undoSeconds = 0
        await box.sendReply(key(0))
        for _ in 0..<200 where !box.outbox.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        box.undoLast()
        #expect(box.openKey == key(0) && box.notice?.text.contains("déjà partie") == true)
    }

    @Test func leavingEndsIt() async throws {
        let (box, _) = try await three()
        box.startSorting()
        box.open(key(2))
        #expect(box.sorting == nil && box.openKey == key(2))
        box.startSorting()
        box.setView("SENT")
        #expect(box.sorting == nil)
        // Depuis un autre dossier, le tri revient de lui-même dans Inbox.
        box.startSorting()
        #expect(box.view == "INBOX" && box.sorting?.at == box.openKey && box.openKey != nil)
    }

    @Test func saysHowLong() {
        #expect(Sorting.duration(12) == "moins d’une minute")
        #expect(Sorting.duration(65) == "1 minute")
        #expect(Sorting.duration(360) == "6 minutes")
        #expect(Sorting.duration(3600) == "1 heure")
        #expect(Sorting.duration(7500) == "2 heures 5")
    }
}
