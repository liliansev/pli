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

    /// Notée à faire sans être archivée : vue, laissée dans Inbox, et la suivante arrive. « Annuler » y ramène.
    @Test func aTaskCanStayInTheInbox() async throws {
        let (box, server) = try await three()
        let all = box.toSort.count
        box.startSorting()
        box.addTodo(box.draftTodo(try #require(box.selected.first)), title: "Relire", due: nil, archives: false)
        #expect(box.openKey == key(1) && box.openTodos.count == 1)
        #expect(box.sorting?.steps.isEmpty == true && box.sorting?.passed == [key(0)] && box.toSort.count == all - 1)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos.isEmpty && box.sorting?.passed.isEmpty == true && box.toSort.count == all)
    }

    /// Laissées exprès, elles ne se comptent plus à trier aujourd'hui. Un nouveau message, ou le lendemain, et la question se repose.
    @Test func keptOnPurpose() async throws {
        let (box, server) = try await three()
        let all = box.toSort.count
        box.startSorting()
        box.passSorting()
        #expect(box.toSort.count == all - 1)
        // Revenir dessus, c'est l'avoir de nouveau à traiter.
        box.backSorting()
        #expect(box.openKey == key(0) && box.toSort.count == all)
        box.passSorting()
        // Laissée non lue : à revoir, donc encore à trier.
        box.leaveUnread()
        #expect(box.openKey == key(2) && box.toSort.count == all - 1)
        box.stopSorting()
        box.startSorting()
        #expect(box.sorting?.queue.contains(key(0)) == false && box.openKey == key(1))
        box.stopSorting()
        // Demandée par son nom, elle s'ouvre quand même.
        box.startSorting(only: [key(0)])
        #expect(box.openKey == key(0))
        box.passSorting()
        box.stopSorting()
        await server.put("m9", "t0", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Et ça ?")
        await box.refresh()
        try await quiet(box)
        #expect(box.toSort.count == all)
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

    /// La place dit de quel côté l'écran suivant arrive.
    @Test func placeFollowsTheQueue() async throws {
        let (box, _) = try await three()
        box.startSorting()
        let total = try #require(box.sorting).queue.count
        #expect(box.sorting?.place == 0)
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.place == 1)
        box.runNoticeAction()
        #expect(box.sorting?.place == 0)
        for _ in 0..<total { box.step(1) }
        #expect(box.sorting?.at == nil && box.sorting?.place == total)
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

    /* --- Deux minutes --- */

    @Test func twoMinutesEachTime() async throws {
        let (box, _) = try await three()
        var now = Date()
        box.clock = { now }
        box.startSorting()
        #expect(box.sorting?.sprint == nil)
        box.sprint()
        let first = try #require(box.sorting?.sprint)
        #expect(first.key == key(0) && first.ends.timeIntervalSince(now) == 120 && !first.isOver)
        // Réglée à temps : on sait en combien, et la suivante n'a pas de compteur sans qu'on le demande.
        now += 72
        box.dismiss(box.selected, .archive)
        let step = try #require(box.sorting?.steps.last)
        #expect(step.sprinted == 72 && step.seconds == 72 && step.isQuick && box.sorting?.sprint == nil)
        // Un second appui l'arrête.
        box.sprint()
        box.sprint()
        #expect(box.sorting?.sprint == nil && box.openKey == key(1))
        // Le temps passé ne ferme rien. Deux minutes de plus comptent depuis le départ.
        box.sprint()
        now += 121
        box.lapseSprint()
        #expect(box.sorting?.sprint?.isOver == true && box.openKey == key(1))
        box.sprint()
        #expect(box.sorting?.sprint?.isOver == false && box.sorting?.sprint?.ends == now + 120)
        now += 30
        box.dismiss(box.selected, .archive)
        let long = try #require(box.sorting?.steps.last)
        #expect(long.sprinted == 151 && !long.isQuick)
        // Trop tard : pas de verdict.
        box.sprint()
        now += 130
        box.lapseSprint()
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.steps.last?.sprinted == nil)
        // Quitter le tri arrête tout.
        box.sprint()
        box.stopSorting()
        box.sprint()
        box.lapseSprint()
        #expect(box.sorting == nil)
    }

    @Test func aRunKeepsItsPace() async throws {
        let (box, _) = try await three()
        // Une discussion qui n'est plus dans Inbox ne s'invite pas.
        box.startSorting(only: [key(2), "p:partie@exemple.example", key(0)], paced: true)
        #expect(box.sorting?.queue == [key(2), key(0)] && box.sorting?.sprint?.key == key(2))
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.sprint?.key == key(0))
        // Arrêté une fois, il ne revient pas tout seul.
        box.undoLast()
        #expect(box.sorting?.sprint?.key == key(2))
        box.sprint()
        box.passSorting()
        #expect(box.openKey == key(0) && box.sorting?.sprint == nil)
        box.passSorting()
        #expect(box.sorting?.at == nil && box.sortingLeft > 0)
        box.continueSorting()
        #expect(box.sorting?.isPaced == false && box.sorting?.sprint == nil)
        box.startSorting(only: ["p:partie@exemple.example"])
        #expect(box.sorting == nil)
    }

    @Test func absenceIsNotWork() async throws {
        let (box, _) = try await three()
        var now = Date()
        box.clock = { now }
        box.startSorting()
        box.sprint()
        // Parti déjeuner, puis « Encore 2 min » : l'heure d'absence n'est pas du temps passé.
        now += 3600
        box.lapseSprint()
        box.sprint()
        now += 20
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.steps.last?.sprinted == 200 && box.sorting?.spent == 200)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        // L'écran de fin resté ouvert non plus.
        now += 3600
        box.undoLast()
        #expect(box.sorting?.at != nil && box.sorting?.spent == 200)
    }

    /* --- Les records --- */

    @Test func whatArrivesTakesNothingBack() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        try await quiet(box)
        let done = try #require(box.journal.sitting(id))
        #expect(done.isClear && done.count == box.sorting?.steps.count)
        await server.put("n1", "n", from: "nouveau@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Coucou")
        await box.sync()
        try await quiet(box)
        #expect(box.sortingLeft == 1 && !box.isSortingClear && box.journal.sitting(id) == done)
        // Reprendre, puis s'arrêter là : cette fois, Inbox n'est plus vide.
        box.continueSorting()
        box.passSorting()
        #expect(box.journal.sitting(id)?.count == done.count)
    }

    /// Rouvert sans réseau : ce que ce Mac avait gardé ne dit pas qu'Inbox est vide.
    @Test func savedIsNotRead() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pli-tri-\(UUID())/boite.db")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let transport = Flaky()
        let first = try await open(transport, library: Library(url: url))
        try await quiet(first)
        first.stop()
        let api = GmailAPI(transport: transport, pace: Pace(unlimited: true))
        let box = Mailbox(me: try await api.me(), api: api, library: Library(url: url), preferences: first.preferences)
        await box.restore()
        #expect(!box.shown.isEmpty)
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.passSorting() }
        while !box.shown.isEmpty, let row = box.shown.first { box.dismiss([row], .archive) }
        #expect(box.shown.isEmpty && !box.isReadThrough && !box.isSortingClear && box.journal.sitting(id)?.isClear != true)
        box.stop()
    }

    @Test func undoingLaterStillCorrects() async throws {
        let (box, _) = try await three()
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        let count = try #require(box.journal.sitting(id)?.count)
        box.stopSorting()
        box.setView("SENT")
        box.undoLast()
        #expect(box.journal.sitting(id)?.count == count - 1 && box.journal.sitting(id)?.isClear == false && box.sorting == nil)
    }

    @Test func anotherUndoChangesNothing() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        let done = try #require(box.journal.sitting(id))
        box.stopSorting()
        // Quelqu'un déjà réglé réécrit, puis on annule tout autre chose.
        await server.put("r1", "r", from: String(key(0).dropFirst(2)), to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Encore moi")
        await server.put("n1", "n", from: "nouveau@exemple.example", to: box.me.email, days: -0.03, ["INBOX", "UNREAD"], "Coucou")
        await box.sync()
        try await quiet(box)
        let other = try #require(box.shown.first { $0.key == "p:nouveau@exemple.example" })
        box.dismiss([other], .archive)
        box.undoLast()
        #expect(box.shown.contains { $0.key == key(0) } && box.journal.sitting(id) == done)
    }

    @Test func forgottenStaysForgotten() async throws {
        let (box, _) = try await three()
        box.startSorting()
        box.dismiss(box.selected, .archive)
        #expect(!box.journal.isEmpty)
        box.clearJournal()
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        box.stopSorting()
        #expect(box.journal.isEmpty)
        // Le tri suivant compte de nouveau.
        box.undoLast()
        #expect(box.journal.isEmpty)
        box.startSorting()
        box.dismiss(box.selected, .archive)
        #expect(!box.journal.isEmpty)
    }

    @Test func onlyInboxCanBeTakenAlone() async throws {
        let (box, _) = try await three()
        let row = try #require(box.shown.first { $0.key == key(0) })
        #expect(box.isSortable(row))
        box.dismiss([row], .archive)
        #expect(!box.isSortable(row))
    }

    @Test func readsTheTime() {
        #expect([0.2, 42, 60, 72, 119.6, 151].map(Sorting.brief) == ["1 s", "42 s", "1 min", "1 min 12", "2 min", "2 min 31"])
        #expect([120, 118.98, 119.02, 61, 9.4, 0, -3].map(Sorting.countdown) == ["2:00", "1:59", "1:59", "1:01", "0:10", "0:00", "0:00"])
    }

    /* --- Records --- */

    @Test func notesWhatIsDone() async throws {
        let (box, _) = try await three()
        var now = Date()
        box.clock = { now }
        box.startSorting()
        let total = box.sortingRest.count
        for _ in 0..<total { now += 20; box.dismiss(box.selected, .archive) }
        try await quiet(box)
        #expect(box.shown.isEmpty && box.isSortingClear)
        let one = try #require(box.journal.fastest)
        #expect(one.count == total && one.seconds == Double(total) * 20 && one.isClear && one.quick == total)
        #expect(box.journal.week(now).treated == total && box.journal.feat(one.id) == nil)
        // Annuler corrige le journal au lieu d'y ajouter une ligne.
        box.undoLast()
        #expect(box.journal.fastest == nil && box.journal.week(now).treated == total - 1)
        box.dismiss(box.selected, .archive)
        try await quiet(box)
        #expect(box.journal.fastest?.count == total)
        box.clearJournal()
        #expect(box.journal.isEmpty)
    }

    @Test func aRunIsNotAnEmptyInbox() async throws {
        let (box, _) = try await three()
        box.startSorting(only: [key(0), key(1)], paced: true)
        box.dismiss(box.selected, .archive)
        box.dismiss(box.selected, .archive)
        try await quiet(box)
        #expect(!box.isSortingClear && box.journal.week(Date()).treated == 2 && box.journal.fastest == nil)
        box.preferences.keepsRecords = false
        box.continueSorting()
        box.dismiss(box.selected, .archive)
        #expect(box.journal.week(Date()).treated == 2)
    }

    @Test func countsRepliesOnceGone() async throws {
        let (box, _) = try await three()
        box.preferences.undoSeconds = 0
        box.open(key(0))
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("Oui, mardi.", key(0))
        await box.sendReply(key(0))
        for _ in 0..<200 where !box.outbox.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(box.journal.week(Date()).replies == 1)
    }
}
