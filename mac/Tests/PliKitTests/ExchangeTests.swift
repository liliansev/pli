import Foundation
import Testing
@testable import PliKit

private let tom = "tom@exemple.example", T = "p:tom@exemple.example"
@MainActor private func ready(_ box: Mailbox) async throws {
    box.setView(Folder.contacts.rawValue)
    // Tous mes envois sont lus, et la liste le montre.
    try await wait("carnet lu") { box.directoryStatus == .ready && box.scan.isOver && !box.scan.isReading && box.directoryTask == nil }
}
@MainActor private func contact(_ box: Mailbox, _ key: String) throws -> Contact { try #require(box.directory.first { $0.id == key }) }

/// Le filtre « Non lus » du carnet.
@Suite(.serialized) @MainActor struct UnreadContactTests {
    private func names(_ box: Mailbox) -> Set<String> { Set(box.listedContacts.map(\.id)) }
    private func ask(_ box: Mailbox) async throws {
        box.askUnread(true)
        try await wait("vérifié") { !box.unreadScan.isReading }
    }

    /// Un vieil e-mail archivé sans être lu, que ce Mac n'a jamais vu, compte aussi. Une newsletter, non.
    @Test func findsWhatThisMacNeverRead() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "recu", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX", "UNREAD"])
            await server.put("a2", "lu", from: "Zoé <\(zoe)>", to: me, days: 2, ["INBOX"])
            await server.put("b1", "envoye", from: me, to: tom, days: 3, ["SENT"])
            await server.put("b2", "ancien", from: "Tom <\(tom)>", to: me, days: 500, ["UNREAD"])
            await server.put("c1", "calme", from: "Ana <ana@exemple.example>", to: me, days: 1, ["INBOX"])
            await server.put("n1", "lettre", from: "Lettre <no-reply@lettre.example>", to: me, days: 1, ["INBOX", "UNREAD"], headers: ["List-Unsubscribe": "<https://lettre.example/x>"])
        }
        try await ready(box)
        let all = names(box)
        #expect(all.isSuperset(of: [Z, T, "p:ana@exemple.example"]) && box.directory.first { $0.id == T }?.unread == 0)
        box.showMoreContacts()
        try await ask(box)
        let mine = names(box).intersection([Z, T, "p:ana@exemple.example", "p:no-reply@lettre.example"])
        #expect(mine == [Z, T] && !box.unreadScan.hasFailed)
        #expect(try contact(box, Z).unread == 1 && contact(box, T).unread == 1 && box.unreadContacts == box.listedContacts.count)
        // Le filtre se combine avec l'ordre et la recherche, et ne survit pas à un changement de dossier.
        box.contactOrder = .name
        box.contactText = "zo"
        #expect(names(box) == [Z])
        box.askUnread(false)
        box.contactText = ""
        #expect(names(box) == all)
        box.askUnread(true)
        box.setView("INBOX")
        box.setView(Folder.contacts.rawValue)
        #expect(!box.asksUnread && names(box) == all)
    }

    /// Lue, la personne reste sous les yeux tant qu'on ne la quitte pas.
    @Test func keepsTheOpenPersonInPlace() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "a", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX", "UNREAD"])
            await server.put("b1", "b", from: "Tom <\(tom)>", to: me, days: 2, ["INBOX", "UNREAD"])
        }
        try await ready(box)
        try await ask(box)
        box.open(Z)
        try await wait("lu") { box.directory.first { $0.id == Z }?.unread == 0 }
        #expect(names(box).isSuperset(of: [Z, T]))
        box.step(1)
        #expect(!names(box).contains(Z) && box.openKey != nil)
        // Marquée non lue à la main, elle revient, même hors de l'écran.
        await box.markUnread(try contact(box, Z))
        try await wait("revenue") { names(box).contains(Z) }
        #expect(box.notice?.text == "Marqué comme non lu")
        box.undoLast()
        try await wait("annulé") { !names(box).contains(Z) }
    }

    /// Lu sur le téléphone pendant que Pli ne regardait pas : la copie de ce Mac se corrige.
    @Test func forgetsWhatWasReadElsewhere() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "a", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX", "UNREAD"])
            await server.put("b1", "b", from: "Tom <\(tom)>", to: me, days: 2, ["INBOX", "UNREAD"])
        }
        try await ready(box)
        #expect(try contact(box, Z).unread == 1)
        await server.quietly("a1", ["INBOX"])
        try await ask(box)
        try await wait("corrigé") { !names(box).contains(Z) }
        #expect(names(box).contains(T))
    }

    /// Une seule personne avec des centaines de non lus ne cache pas les autres.
    @Test func oneNoisyPersonHidesNobody() async throws {
        let (box, _) = try await mailbox { server, me in
            for i in 0..<160 { await server.put("m\(i)", "s\(i)", from: "Zoé <\(zoe)>", to: me, days: 200 + Double(i), ["UNREAD"]) }
            for i in 0..<60 { await server.put("e\(i)", "e\(i)", from: me, to: "p\(i)@exemple.example", days: Double(i), ["SENT"]) }
            await server.put("z0", "z0", from: me, to: zoe, days: 1, ["SENT"])
            await server.put("p7", "p7", from: "P <p7@exemple.example>", to: me, days: 900, ["UNREAD"])
        }
        try await ready(box)
        try await wait("tous") { box.scan.isOver }
        try await ask(box)
        #expect(names(box).isSuperset(of: [Z, "p:p7@exemple.example"]) && !names(box).contains("p:p8@exemple.example"))
        #expect(try contact(box, Z).unread >= 100)
    }

    /// Ouvrir depuis le filtre mène au non lu, même sous des mois d'échanges déjà lus.
    @Test func opensOnTheBuriedMail() async throws {
        let (box, server) = try await mailbox { server, me in
            for i in 0..<12 { await server.put("m\(i)", "s\(i)", from: "Zoé <\(zoe)>", to: me, days: Double(i + 1), i == 10 ? ["UNREAD"] : ["INBOX"]) }
        }
        try await ready(box)
        box.open(Z)
        #expect(box.aim == nil)
        box.close()
        try await ask(box)
        box.open(Z)
        try await wait("trouvé") { box.aim == "m10" && box.timeline.contains { $0.id == "m10" } }
        try await wait("lu") { box.directory.first { $0.id == Z }?.unread == 0 }
        await box.settle()
        #expect(await server.kept()["m10"]?.contains("UNREAD") == false)
    }

    @Test func worksWithoutNetworkThenCompletes() async throws {
        let transport = Flaky(), me = "camille@atelier-roche.example"
        await transport.demo.put("a1", "a", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX", "UNREAD"])
        await transport.demo.put("b1", "b", from: me, to: tom, days: 3, ["SENT"])
        await transport.demo.put("b2", "c", from: "Tom <\(tom)>", to: me, days: 700, ["UNREAD"])
        let box = try await open(transport)
        try await ready(box)
        transport.isCut = true
        box.askUnread(true)
        try await wait("échec dit") { !box.unreadScan.isReading && (box.unreadScan.hasFailed || box.isOffline) }
        #expect(names(box).contains(Z) && !names(box).contains(T))
        // Au retour du réseau, la vérification reprend toute seule.
        transport.isCut = false
        await box.sync()
        try await wait("complété") { names(box).contains(T) && !box.unreadScan.hasFailed }
    }
}

/// Un geste sur tous nos échanges.
@Suite(.serialized) @MainActor struct ExchangeTests {
    private let marie = "marie.zoe@exemple.example"
    /// Inbox pleine d'autres personnes : les sujets de Zoé sont plus loin que ce que ce Mac a lu.
    private func crowded() async throws -> (box: Mailbox, server: DemoServer) {
        try await mailbox { server, me in
            for i in 0..<40 { await server.put("o\(i)", "o\(i)", from: "O <o\(i)@exemple.example>", to: me, days: 0.1 + Double(i) / 100, ["INBOX"]) }
            await server.put("a1", "loin", from: "Zoé <\(zoe)>", to: me, days: 90, ["INBOX", "UNREAD"])
            await server.put("a2", "loin", from: me, to: zoe, days: 89, ["SENT", "INBOX"])
            await server.put("b1", "groupe", from: "Tom <\(tom)>", to: "\(me), \(zoe)", days: 80, ["INBOX", "UNREAD"])
            await server.put("c1", "range", from: "Zoé <\(zoe)>", to: me, days: 70, [])
            await server.put("d1", "marie", from: "Marie <\(marie)>", to: me, days: 60, ["INBOX", "UNREAD"])
            await server.put("e1", "ecrit", from: me, to: zoe, days: 2, ["SENT"])
        }
    }
    private func inInbox(_ server: DemoServer) async -> Set<String> { Set(await server.kept().filter { $0.value.contains("INBOX") }.keys) }

    @Test func archivesEverythingAtOnce() async throws {
        let (box, server) = try await crowded()
        let before = await inInbox(server)
        try await ready(box)
        await box.archiveAll(try contact(box, Z))
        #expect(box.notice?.text == "2 sujets archivés")
        await box.settle()
        // Ni Marie, dont l'adresse contient celle de Zoé, ni les autres.
        #expect(await inInbox(server) == before.subtracting(["a1", "a2", "b1"]))
        #expect(await unread(server) == ["d1"])
        box.undoLast()
        await box.settle()
        // Ce qui était déjà archivé le reste.
        #expect(await inInbox(server) == before)
        #expect(await unread(server) == ["a1", "b1", "d1"])
        await box.archiveAll(try contact(box, Z))
        await box.settle()
        await box.archiveAll(try contact(box, Z))
        #expect(box.notice?.text == "Aucun échange avec Zoé dans Inbox")
    }

    private func unread(_ server: DemoServer) async -> Set<String> { Set(await server.kept().filter { $0.value.contains("UNREAD") }.keys).intersection(["a1", "a2", "b1", "c1", "d1", "e1", "f1", "f2"]) }

    /// Archiver, c'est en avoir fini : l'e-mail n'est plus à lire. « Annuler » remet les deux, sans toucher à ce qui était déjà lu.
    @Test func archivedMeansRead() async throws {
        let (box, server) = try await crowded()
        let before = await server.kept()
        try await ready(box)
        // Un sujet à deux messages, dont un seul est à lire.
        let found = try #require(await box.exchanges(with: contact(box, Z)))
        let loin = try #require(found.threads.first { $0.id == "loin" })
        // Une réponse que ce Mac n'a pas encore vue : elle ne part pas avec le reste.
        await server.put("f1", "loin", from: "Zoé <\(zoe)>", to: box.me.email, days: 0, ["INBOX", "UNREAD"])
        box.archive([loin])
        await box.settle()
        #expect(await server.kept()["a1"]?.isDisjoint(with: ["INBOX", "UNREAD"]) == true)
        #expect(await server.kept()["f1"]?.isSuperset(of: ["INBOX", "UNREAD"]) == true)
        box.undoLast()
        await box.settle()
        #expect(await server.kept().filter { $0.key != "f1" } == before)
    }

    /// Archiver une personne marque aussi comme lu ce qui était déjà archivé avec elle, qu'il en reste dans Inbox ou non.
    @Test func archivedPeopleHaveNothingUnread() async throws {
        let (box, server) = try await crowded()
        await server.put("f1", "vieux", from: "Zoé <\(zoe)>", to: box.me.email, days: 700, ["UNREAD"])
        let before = await server.kept()
        try await ready(box)
        await box.archiveAll(try contact(box, Z))
        await box.settle()
        #expect(await unread(server) == ["d1"] && box.notice?.text == "2 sujets archivés")
        box.undoLast()
        await box.settle()
        #expect(await server.kept() == before)
        // Plus rien dans Inbox, un ancien pas lu.
        await box.archiveAll(try contact(box, Z))
        await server.put("f2", "autre", from: "Zoé <\(zoe)>", to: box.me.email, days: 600, ["UNREAD"])
        await box.archiveAll(try contact(box, Z))
        await box.settle()
        #expect(await unread(server) == ["d1"] && box.notice?.text == "Marqué comme lu")
    }

    /// Ceux d'avant : archivés sans être lus, même loin de ce que ce Mac connaît. Rien d'autre ne bouge.
    @Test func readsWhatWasArchivedUnread() async throws {
        let (box, server) = try await crowded()
        await server.put("f1", "vieux", from: "Tom <\(tom)>", to: box.me.email, days: 700, ["UNREAD"])
        await server.put("f2", "jete", from: "Tom <\(tom)>", to: box.me.email, days: 3, ["UNREAD", "TRASH"])
        try await ready(box)
        await box.sync()
        box.askUnread(true)
        try await wait("vérifié") { !box.unreadScan.isReading && box.hasUnreadArchives }
        let before = await server.kept(), ids = try #require(await box.unreadArchives())
        #expect(ids.contains("f1") && Set(ids).isDisjoint(with: ["a1", "b1", "c1", "d1", "f2"]))
        #expect(await server.kept() == before)
        box.readArchives(ids)
        await box.settle()
        #expect(await unread(server) == ["a1", "b1", "d1", "f2"] && box.notice?.isError != true)
        #expect(await inInbox(server) == Set(before.filter { $0.value.contains("INBOX") }.keys))
        try await wait("plus de bouton") { !box.hasUnreadArchives }
        box.undoLast()
        await box.settle()
        #expect(await server.kept() == before)
    }

    @Test func readsEverythingAtOnce() async throws {
        let (box, server) = try await crowded()
        try await ready(box)
        await box.markAllRead(try contact(box, Z))
        await box.settle()
        let left = Set(await server.kept().filter { $0.value.contains("UNREAD") }.keys)
        #expect(left.isDisjoint(with: ["a1", "b1"]) && left.contains("d1") && box.notice?.text == "2 messages marqués comme lus")
        box.undoLast()
        await box.settle()
        #expect(Set(await server.kept().filter { $0.value.contains("UNREAD") }.keys).isSuperset(of: ["a1", "b1", "d1"]))
    }

    @Test func trashesEverythingThenBringsItBack() async throws {
        let (box, server) = try await crowded()
        let before = await inInbox(server)
        try await ready(box)
        box.open(Z)
        let zoe = try contact(box, Z), found = try #require(await box.exchanges(with: zoe))
        #expect(Set(found.threads.map(\.id)) == ["loin", "groupe", "range", "ecrit"] && found.isWhole && found.limit.isEmpty)
        #expect(found.threads.filter { !box.others(than: zoe, in: $0).isEmpty }.map(\.id) == ["groupe"])
        box.trashAll(zoe, found)
        // Plus rien avec elle : elle quitte le carnet, sans attendre Gmail.
        #expect(box.openKey == nil)
        try await wait("partie") { !box.directory.contains { $0.id == Z } }
        await box.settle()
        #expect(Set(await server.kept().filter { $0.value.contains("TRASH") }.keys).isSuperset(of: ["a1", "a2", "b1", "c1", "e1"]))
        #expect(await server.kept()["d1"]?.contains("TRASH") == false)
        box.undoLast()
        try await wait("revenue") { box.directory.contains { $0.id == Z } }
        await box.settle()
        #expect(await inInbox(server) == before)
        #expect(await server.kept().filter { ["a1", "a2", "b1", "c1", "e1"].contains($0.key) && $0.value.contains("TRASH") }.isEmpty)
    }

    /// La question est restée ouverte, quelqu'un a répondu dans un sujet de groupe : cette réponse n'a été comptée ni vue, elle reste.
    @Test func sparesWhatArrivesDuringTheQuestion() async throws {
        let (box, server) = try await crowded()
        try await ready(box)
        let zoe = try contact(box, Z), found = try #require(await box.exchanges(with: zoe))
        await server.put("b2", "groupe", from: "Tom <\(tom)>", to: box.me.email, days: 0, ["INBOX", "UNREAD"])
        for syncs in [false, true] {
            if syncs { await box.sync() }
            box.trashAll(zoe, found)
            await box.settle()
            let kept = await server.kept()
            #expect(kept["b1"]?.contains("TRASH") == true && kept["b2"] == ["INBOX", "UNREAD"])
            box.undoLast()
            await box.settle()
            let back = await server.kept()
            #expect(back["b1"] == ["INBOX", "UNREAD"] && back["b2"] == ["INBOX", "UNREAD"])
        }
    }

    /// Son dernier e-mail n'est pas sur ce Mac : c'est bien lui qui redevient non lu, pas un plus ancien.
    @Test func marksTheRealLastMail() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a0", "envoi", from: me, to: zoe, days: 1, ["SENT"])
            await server.put("a1", "vieux", from: "Zoé <\(zoe)>", to: me, days: 300, [])
            await server.put("a2", "recent", from: "Zoé <\(zoe)>", to: me, days: 200, [])
            await server.put("b0", "tom", from: me, to: tom, days: 1, ["SENT"])
        }
        try await ready(box)
        await box.markUnread(try contact(box, Z))
        await box.settle()
        #expect(await server.kept().filter { $0.value.contains("UNREAD") && $0.key.hasPrefix("a") }.map(\.key) == ["a2"])
        await box.markUnread(try contact(box, T))
        #expect(box.notice?.text.hasSuffix("ne t’a pas encore écrit") == true)
    }

    /// Sans réseau : ce que ce Mac connaît, tout de suite, et en le disant.
    @Test func archivesWhatItKnowsWithoutNetwork() async throws {
        let transport = Flaky(), me = "camille@atelier-roche.example"
        await transport.demo.put("a1", "recu", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX"])
        let box = try await open(transport)
        try await ready(box)
        transport.isCut = true
        await box.archiveAll(try contact(box, Z))
        #expect(box.notice?.text == "Archivé, parmi ceux que ce Mac connaît")
        await box.settle()
        #expect(await transport.demo.kept()["a1"]?.contains("INBOX") == true)
        transport.isCut = false
        await box.sync()
        await box.settle()
        #expect(await transport.demo.kept()["a1"]?.contains("INBOX") == false)
    }

    /// Un seul geste à la fois : un double clic n'archive pas deux fois.
    @Test func oneGestureAtATime() async throws {
        let (box, _) = try await crowded()
        try await ready(box)
        let zoe = try contact(box, Z)
        async let first = box.exchanges(with: zoe), second = box.exchanges(with: zoe)
        let answers = await [first, second]
        #expect(answers.count { $0 != nil } == 1 && !box.isGathering && box.notice?.text.hasPrefix("Une recherche est déjà en cours") == true)
    }
}

extension DemoServer {
    /// Change les libellés sans le dire à la synchro, comme un changement trop ancien pour elle.
    fileprivate func quietly(_ id: String, _ labels: [String]) {
        for i in messages.indices where messages[i].id == id { messages[i].labelIds = labels }
    }
}
