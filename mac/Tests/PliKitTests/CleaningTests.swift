import Foundation
import Testing
@testable import PliKit

private let me = "camille@atelier-roche.example"
private let list = ["List-Unsubscribe": "<https://lettre.example/stop>, <mailto:stop@lettre.example>", "Precedence": "bulk"]

@MainActor @Suite struct CleaningTests {
    /* --- Repartir à neuf --- */

    /// Rien que ses propres messages : ceux de la démo sont tous à l'abri dans Archives.
    private func old(_ transport: Flaky = Flaky(), library: Library = Library(url: nil), _ fill: (DemoServer) async -> Void) async throws -> Mailbox {
        let ids = await transport.demo.kept().filter { $0.value.contains("INBOX") }.map(\.key)
        try await GmailAPI(transport: transport, pace: Pace(unlimited: true)).modify(messages: ids, add: [], remove: ["INBOX"])
        await fill(transport.demo)
        return try await open(transport, library: library)
    }
    private func left(_ transport: Flaky) async -> Set<String> { Set(await transport.demo.kept().filter { $0.value.contains("INBOX") }.keys) }

    @Test func keepsWhatStillMatters() async throws {
        let transport = Flaky()
        let box = try await old(transport) { s in
            await s.put("info", "a", from: "ana@amis.example", to: me, days: 40, ["INBOX"], "Voilà les photos.")
            await s.put("ask", "b", from: "bob@amis.example", to: me, days: 41, ["INBOX"], "Peux-tu m'envoyer le devis ?")
            // La question n'est pas dans les premiers mots.
            await s.put("deep", "c", from: "cleo@amis.example", to: me, days: 42, ["INBOX", "UNREAD"], "Bonjour. \(String(repeating: "Voici le point. ", count: 40))\nTu viens samedi ?")
            await s.put("star", "d", from: "dan@amis.example", to: me, days: 43, ["INBOX", "STARRED"], "À garder.")
            await s.put("ad", "e", from: "promo@boutique.example", to: me, days: 44, ["INBOX", "CATEGORY_PROMOTIONS"], "Tu en veux encore ?", headers: list)
            await s.put("said", "f", from: "eve@amis.example", to: me, days: 45, ["INBOX"], "Tu viens samedi ?")
            await s.put("mine", "f", from: me, to: "eve@amis.example", days: 44, ["SENT"], "Oui !")
            await s.put("live", "g", from: "fay@amis.example", to: me, days: 60, ["INBOX"], "Voilà.")
            await s.put("mine2", "g", from: me, to: "fay@amis.example", days: 2, ["SENT"], "Merci")
            await s.put("past", "h", from: "gus@amis.example", to: me, days: 200, ["INBOX"], "Tu viens samedi ?")
            await s.put("wait", "i", from: "hal@amis.example", to: me, days: 46, ["INBOX"], "Voilà.")
            await s.put("new", "j", from: "ida@amis.example", to: me, days: 3, ["INBOX"], "Coucou")
        }
        try await quiet(box)
        let row = try #require(box.shown.first { $0.key == "p:hal@amis.example" })
        try box.plan(row, at: Date().addingTimeInterval(86_400), archives: false)
        let plan = try await box.measure(.month)
        #expect(Set(plan.messages) == ["info", "ad", "said", "past"] && plan.topics == 4)
        #expect((plan.questions, plan.starred, plan.planned, plan.unread) == (2, 1, 1, 0))
        // Compter ne touche à rien.
        #expect(await left(transport).count == 10)
        let week = try await box.measure(.week), season = try await box.measure(.season)
        #expect(week.topics == 4 && season.topics == 1 && season.messages == ["past"])
    }

    /// Les cas où la première recherche ne suffit pas à voir qu'il y a quelqu'un, ou que ça compte.
    @Test func doesNotMissTheLessObvious() async throws {
        let transport = Flaky(), aside = ["INBOX", "CATEGORY_UPDATES"]
        let box = try await old(transport) { s in
            // L'étoile est sur ma réponse, ou sur un message déjà archivé du même sujet.
            await s.put("s1", "a", from: "ana@amis.example", to: me, days: 50, ["INBOX"], "Voilà.")
            await s.put("s2", "a", from: me, to: "ana@amis.example", days: 49, ["SENT", "STARRED"], "Noté.")
            await s.put("s3", "b", from: "bob@amis.example", to: me, days: 60, ["STARRED"], "Le code.")
            await s.put("s4", "b", from: "bob@amis.example", to: me, days: 50, ["INBOX"], "Voilà.")
            // Gmail les prend pour des envois automatiques.
            await s.put("q1", "c", from: "personne.fictive@laposte.net", to: me, days: 45, aside, "Tu peux me confirmer ?")
            await s.put("q2", "d", from: "aide@outil.example", to: me, days: 70, aside, "Bonjour.")
            await s.put("q3", "d", from: me, to: "aide@outil.example", days: 60, ["SENT"], "Ça ne marche pas.")
            await s.put("q4", "d", from: "aide@outil.example", to: me, days: 50, aside, "Pouvez-vous m'envoyer une capture ?")
            await s.put("q5", "e", from: "elsa@club.example", to: me, days: 45, aside, "Tu viens samedi ?")
            await s.put("auto", "f", from: "service@outil.example", to: me, days: 45, aside, "Pouvez-vous confirmer votre adresse ?")
            // La question, puis quatre messages qui n'en posent pas.
            await s.put("r0", "g", from: "gus@amis.example", to: me, days: 45, ["INBOX"], "Peux-tu relire le contrat ?")
            for i in 1...4 { await s.put("r\(i)", "g", from: "gus@amis.example", to: me, days: 45 - Double(i) / 10, ["INBOX"], "Voici la page \(i).") }
        }
        try await quiet(box)
        box.preferences.shelves["elsa@club.example"] = Shelf.people.rawValue
        let plan = try await box.measure(.month)
        #expect(plan.messages == ["auto"], "\(plan.messages)")
        #expect((plan.starred, plan.questions, plan.unread) == (2, 4, 0))
    }

    @Test func leavesAtOnceAndComesBack() async throws {
        let transport = Flaky()
        let box = try await old(transport) { s in
            for i in 0..<6 { await s.put("m\(i)", "t\(i)", from: "p\(i)@amis.example", to: me, days: 40, ["INBOX", "UNREAD"], "Voilà.") }
            await s.put("new", "n", from: "ida@amis.example", to: me, days: 3, ["INBOX"], "Coucou")
        }
        try await quiet(box)
        let earlier = transport.writes.count
        box.start(try await box.measure(.month))
        #expect(box.shown.map(\.key) == ["p:ida@amis.example"] && box.freshRecord?.topics == 6)
        try await quiet(box)
        #expect(await left(transport) == ["new"])
        // Un seul geste chez Gmail : archivé, donc plus à lire.
        #expect(transport.writes.dropFirst(earlier) == ["messages/batchModify"])
        #expect(await transport.demo.kept()["m0"]?.contains("UNREAD") == false)
        box.undoLast()
        try await quiet(box)
        #expect(await transport.demo.kept()["m0"]?.contains("UNREAD") == true)
        #expect(await left(transport).count == 7)
        #expect(box.freshRecord == nil && box.shown.count == 7)
    }

    @Test func canBePutBackLater() async throws {
        let transport = Flaky()
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let library = Library(url: folder.appending(path: "a.db"))
        let box = try await old(transport, library: library) { s in
            for i in 0..<3 { await s.put("m\(i)", "t\(i)", from: "p\(i)@amis.example", to: me, days: 40, ["INBOX"], "Voilà.") }
            for i in 3..<5 { await s.put("m\(i)", "t\(i)", from: "p\(i)@amis.example", to: me, days: 15, ["INBOX"], "Voilà.") }
        }
        try await quiet(box)
        box.start(try await box.measure(.month))
        // Une seconde fois, plus sévère : tout reste rattrapable.
        box.start(try await box.measure(.week))
        try await quiet(box)
        await box.saved()
        #expect(await left(transport).isEmpty)
        try await GmailAPI(transport: transport, pace: Pace(unlimited: true)).move(.trash, ["m1"], messages: true)
        let next = try await open(transport, library: library)
        await next.recallFresh()
        #expect(next.freshRecord?.topics == 5)
        await next.restoreFresh()
        try await quiet(next)
        // Ce qu'on a jeté depuis reste jeté.
        #expect(await left(transport) == ["m0", "m2", "m3", "m4"])
        #expect(next.freshRecord == nil)
        // Un mois plus tard, on n'en parle plus.
        next.start(try await next.measure(.month))
        await next.saved()
        next.freshRecord = nil
        next.clock = { Date().addingTimeInterval(30 * 86_400) }
        await next.recallFresh()
        #expect(next.freshRecord == nil)
    }

    /// Un ménage d'avant laissait les e-mails non lus : tout remettre puis se raviser ne les marque pas comme lus.
    @Test func changingOnesMindKeepsWhatWasUnread() async throws {
        let transport = Flaky()
        let box = try await old(transport) { s in
            for i in 0..<2 { await s.put("m\(i)", "t\(i)", from: "p\(i)@amis.example", to: me, days: 40, ["INBOX", "UNREAD"], "Voilà.") }
        }
        try await quiet(box)
        box.start(try await box.measure(.month))
        try await quiet(box)
        // Le premier vient de l'ancienne version : archivé, mais resté non lu.
        try await GmailAPI(transport: transport, pace: Pace(unlimited: true)).modify(messages: ["m0"], add: ["UNREAD"], remove: [])
        box.freshRecord?.unseen = ["m1"]
        await box.restoreFresh()
        try await quiet(box)
        #expect(await left(transport) == ["m0", "m1"])
        box.undoLast()
        try await quiet(box)
        #expect(await left(transport).isEmpty)
        #expect(await transport.demo.kept()["m0"]?.contains("UNREAD") == true)
        #expect(await transport.demo.kept()["m1"]?.contains("UNREAD") == false)
    }

    @Test func saysWhenGmailIsAway() async throws {
        let transport = Flaky()
        let box = try await old(transport) { s in await s.put("m", "t", from: "p@amis.example", to: me, days: 40, ["INBOX"], "Voilà.") }
        try await quiet(box)
        let plan = try await box.measure(.month)
        transport.isCut = true
        await #expect(throws: (any Error).self) { try await box.measure(.month) }
        // La coupure arrive juste après : le ménage part au retour du réseau.
        box.start(plan)
        await box.settle()
        #expect(box.shown.isEmpty)
        #expect(await left(transport) == ["m"])
        transport.isCut = false
        await box.sync()
        try await quiet(box)
        #expect(await left(transport).isEmpty)
    }

    /* --- Newsletters et notifications --- */

    private func messy() async throws -> (Mailbox, Flaky) {
        let transport = Flaky()
        let box = try await old(transport) { s in
            for i in 0..<3 { await s.put("n\(i)", "n\(i)", from: "lettre@lettre.example", to: me, days: Double(i) + 1, ["INBOX", "UNREAD"], "Numéro \(i)", headers: list) }
            await s.put("p1", "p1", from: "bonjour@boutique.example", to: me, days: 2, ["INBOX", "CATEGORY_PROMOTIONS"], "Moins 20 %", headers: list)
            await s.put("p2", "p2", from: "bonjour@boutique.example", to: me, days: 3, ["INBOX", "CATEGORY_UPDATES"], "Ta commande est partie", headers: ["Precedence": "bulk"])
            await s.put("p3", "p3", from: "bonjour@boutique.example", to: me, days: 4, ["INBOX", "CATEGORY_PROMOTIONS", "STARRED"], "Bon à garder", headers: list)
            await s.put("h", "h", from: "hana@amis.example", to: me, days: 1, ["INBOX"], "Coucou")
        }
        try await quiet(box)
        box.lookClutter(true)
        return (box, transport)
    }

    @Test func oneLinePerSender() async throws {
        let (box, transport) = try await messy()
        #expect(box.clutter.groups.map(\.shelf) == [.newsletters, .promotions, .news])
        #expect(box.clutter.groups.map { $0.rows.map(\.threads.count) } == [[3], [1], [1]] && box.clutter.topics == 5)
        // Une partie seulement : la commande et le favori du même expéditeur restent.
        box.clear(box.clutter.groups[0].rows + box.clutter.groups[1].rows)
        #expect(box.clutter.groups.map(\.shelf) == [.news])
        try await quiet(box)
        #expect(await left(transport) == ["p2", "p3", "h"])
        box.undoLast()
        try await quiet(box)
        #expect(await left(transport).count == 7)
        #expect(box.clutter.topics == 5)
        // Ce qu'on a noté à faire n'est pas du bruit.
        let row = try #require(box.shown.first { $0.key == "c:bonjour@boutique.example" })
        let one = try #require(row.threads.first { $0.id == "p2" })
        try box.plan(row, at: Date().addingTimeInterval(86_400), message: one.messages.last, archives: false)
        #expect(box.clutter.groups.map(\.shelf) == [.newsletters, .promotions])
    }

    @Test func acceptsOnlyOneUnsubscribeRecipient() {
        let link = "mailto:stop%2Ba%40liste.example"
        #expect(Mailbox.unsubscribing(link)?.to.first?.email == "stop+a@liste.example")
        for bad in ["https://liste.example", link + "%2Cb@autre.example", link + "?subject=stop%0D%0ABcc%3Aother", "mailto://autre.example/stop@liste.example", "mailto:stop%00@liste.example"] {
            #expect(Mailbox.unsubscribing(bad) == nil)
        }
    }

    @Test func findsTheWayOut() async throws {
        let (box, transport) = try await messy()
        let found = try await box.unsubscribing(from: box.clutter.groups[0].rows[0])
        #expect(found?.url == "https://lettre.example/stop" && found?.mailto == "mailto:stop@lettre.example")
        #expect(try await box.unsubscribing(from: box.clutter.groups[2].rows[0]) == nil)
        #expect(!transport.writes.contains { $0.contains("send") })
    }

    @Test func costsNothingWhenHidden() async throws {
        let (box, _) = try await messy()
        box.lookClutter(false)
        let before = box.clutter
        box.clear(before.rows)
        #expect(box.clutter == before)
        box.lookClutter(true)
        #expect(box.clutter.groups.isEmpty)
    }
}
