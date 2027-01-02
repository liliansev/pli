import Foundation
import Testing
@testable import PliKit

@Suite struct ContactRules {
    private let mine: Set<String> = ["moi@a.example"]
    private func meta(_ id: String, from: Address, to: [Address], cc: [Address] = [], at: Double = 0) -> MessageMeta {
        MessageMeta(id: id, threadId: "t", labelIds: ["INBOX"], date: Date(timeIntervalSince1970: at), from: from, to: to, cc: cc, subject: "S", snippet: "", bulk: false)
    }
    private let me = Address(name: "Moi", email: "moi@a.example"), lea = Address(name: "Léa Martin", email: "lea@b.example"), tom = Address(name: "Tom", email: "tom@b.example")

    @Test func copiedStrangersAreNotContacts() {
        let received = ThreadSummary(id: "t", messages: [meta("1", from: lea, to: [me], cc: [tom])])
        #expect(Contacts.faces(of: received, mine: mine).map(\.person.email) == ["lea@b.example"])
        // Lui avoir écrit suffit.
        let sent = ThreadSummary(id: "t", messages: [meta("1", from: me, to: [lea], cc: [tom])])
        #expect(Contacts.faces(of: sent, mine: mine).map(\.person.email) == ["lea@b.example", "tom@b.example"])
    }

    @Test func machinesAreNotContacts() {
        for email in ["no-reply@b.example", "noreply@b.example", "ne-pas-repondre@b.example", "unsubscribe@b.example", "bounces+12@b.example"] {
            let sent = ThreadSummary(id: "t", messages: [meta("1", from: me, to: [Address(name: "", email: email)])])
            #expect(Contacts.faces(of: sent, mine: mine).allSatisfy { $0.tie == .automatic }, "\(email)")
        }
        // Des noms qui y ressemblent restent des personnes.
        for email in ["noemie@b.example", "nora.replyer@b.example", "bounthy@b.example", "norbert@b.example"] {
            let sent = ThreadSummary(id: "t", messages: [meta("1", from: me, to: [Address(name: "", email: email)])])
            #expect(Contacts.faces(of: sent, mine: mine).allSatisfy { $0.tie == .written }, "\(email)")
        }
    }

    @Test func iKnowThoseIWroteToAndThoseWhoWroteThemselves() {
        var known: Set<String> = []
        var away = meta("3", from: tom, to: [me])
        away.bulk = true
        Contacts.meet(ThreadSummary(id: "t", messages: [away]), mine: mine, known: &known)
        #expect(known.isEmpty)
        Contacts.meet(ThreadSummary(id: "t", messages: [meta("1", from: lea, to: [me], cc: [tom])]), mine: mine, known: &known)
        #expect(known == [lea.email])
        Contacts.meet(ThreadSummary(id: "t", messages: [meta("2", from: me, to: [tom, me, Address(email: "no-reply@b.example")])]), mine: mine, known: &known)
        #expect(known == [lea.email, tom.email])
        for email in ["contact@b.example", "Support+42@b.example", "hello@b.example", "sav@b.example"] { #expect(Contacts.isDesk(email), "\(email)") }
        for email in ["lea@b.example", "helene@b.example", "infante@b.example", "teamrat@b.example", "savannah@b.example"] { #expect(!Contacts.isDesk(email), "\(email)") }
    }

    @Test func theNameAPersonUsesWins() {
        let thread = ThreadSummary(id: "t", messages: [
            meta("1", from: me, to: [Address(name: "martin l.", email: lea.email)], at: 1), meta("2", from: lea, to: [me], at: 2), meta("3", from: me, to: [Address(name: "", email: lea.email)], at: 3),
        ])
        let face = Contacts.faces(of: thread, mine: mine)[0]
        #expect(face.person.name == "Léa Martin" && face.date == Date(timeIntervalSince1970: 3) && face.tie == .author)
    }

    private func contact(_ name: String, _ email: String, _ day: Double = 0) -> Contact { Contact(address: Address(name: name, email: email), last: Date(timeIntervalSince1970: day), topics: 1) }

    @Test func findsByNameOrAddress() {
        let list = [contact("Léa Martin", "lea@b.example"), contact("Jean-Marc Éluard", "jm@c.example"), contact("", "compta@verdier.example")]
        func found(_ text: String) -> [String] { Contacts.find(text, in: list).map(\.address.email) }
        #expect(found("lea") == ["lea@b.example"] && found("MARTIN lé") == ["lea@b.example"])
        #expect(found("marc") == ["jm@c.example"] && found("eluard") == ["jm@c.example"])
        #expect(found("verdier") == ["compta@verdier.example"])
        #expect(found("artin").isEmpty && found("  ").count == 3)
    }

    @Test func sortsAndCutsByLetter() {
        let list = [contact("Zoé", "z@b.example", 3), contact("élodie", "e@b.example", 1), contact("Eric", "er@b.example", 2), contact("42 rue", "q@b.example", 9)]
        #expect(Contacts.sorted(list, .recent).map(\.address.email) == ["q@b.example", "z@b.example", "er@b.example", "e@b.example"])
        let groups = Contacts.groups(Contacts.sorted(list, .name), .name)
        #expect(groups.map(\.letter) == ["E", "Z", "#"] && groups[0].contacts.map(\.name) == ["élodie", "Eric"])
    }

    @Test func sortsByAddressAndByMails() {
        func one(_ email: String, _ mails: Int, _ day: Double) -> Contact { Contact(address: Address(name: "Zoé", email: email), last: Date(timeIntervalSince1970: day), topics: 1, mails: mails) }
        let list = [one("b@b.example", 2, 1), one("4@b.example", 9, 1), one("a@b.example", 2, 5), one("c@b.example", 0, 9)]
        let byAddress = Contacts.sorted(list, .email)
        #expect(byAddress.map(\.address.email) == ["a@b.example", "b@b.example", "c@b.example", "4@b.example"])
        #expect(Contacts.groups(byAddress, .email).map(\.letter) == ["A", "B", "C", "#"])
        // À égalité, le dernier échange d'abord.
        #expect(Contacts.sorted(list, .mails).map(\.address.email) == ["4@b.example", "a@b.example", "b@b.example", "c@b.example"])
    }

    /// On compte ce qu'on s'écrit, dans les deux sens. Un envoi automatique n'est pas un échange.
    @Test func countsWhatPeopleWrite() {
        var receipt = meta("4", from: lea, to: [me])
        receipt.bulk = true
        let thread = ThreadSummary(id: "t", messages: [meta("1", from: lea, to: [me]), meta("2", from: me, to: [lea], cc: [tom]), meta("3", from: lea, to: [me]), receipt])
        #expect(Contacts.faces(of: thread, mine: mine).map { [$0.person.email: $0.mails] } == [["lea@b.example": 3], ["tom@b.example": 1]])
    }
}

@Suite struct TopicRules {
    @Test func neighboursNeverShareAColour() {
        for seed in 0..<40 {
            let topics = (0..<12).map { "s\(seed)-\($0)" }
            let order = (0..<60).map { topics[($0 * 7 + seed) % 12] } + topics
            let hues = Topics.paint(order, [:])
            for (a, b) in zip(order, order.dropFirst()) where a != b { #expect(hues[a] != nil && hues[a] != hues[b], "\(a) et \(b)") }
        }
    }

    @Test func aTopicKeepsItsColour() {
        let first = Topics.paint(["c", "d", "c"], [:])
        let next = Topics.paint(["a", "b", "a", "c", "d", "c", "e"], first)
        #expect(next["c"] == first["c"] && next["d"] == first["d"])
        #expect(Topics.paint(["c", "d", "c"], [:]) == first)
    }

    /// Seul, un sujet a la couleur de son identifiant, quels que soient les autres sujets de la discussion.
    @Test func aTopicLooksTheSameEverywhere() {
        for seed in 0..<20 {
            let one = "s\(seed)", alone = Topics.paint([one], [:])[one]
            #expect(Topics.paint([one, "suivant"], [:])[one] == alone && Topics.paint([one, one, one], [:])[one] == alone)
        }
    }

    @Test func onePointOfOverflowDoesNotShiftAWholeHeader() {
        for gap: CGFloat in [84, 92] {
            func offset(_ top: CGFloat) -> CGFloat { Timeline.openingOffset(first: top, bottom: 500, context: gap) }
            #expect(offset(530) == 500)
            #expect(offset(500) - offset(499) == 2)
            #expect(offset(300) == 300 - gap)
            #expect(offset(10) == 0)
        }
    }

    @Test func twoTopicsAreFarApart() {
        for seed in 0..<20 {
            let hues = Topics.paint(["x\(seed)", "y\(seed)"], [:])
            let gap = abs(hues["x\(seed)"]! - hues["y\(seed)"]!)
            #expect(min(gap, 360 - gap) >= 95)
        }
    }

    @Test func cutsIntoChapters() {
        let me: Set<String> = ["moi@a.example"], lea = Address(name: "Léa", email: "lea@b.example"), mine = Address(name: "", email: "moi@a.example")
        func thread(_ id: String, _ days: [Double]) -> ThreadSummary {
            ThreadSummary(id: id, messages: days.map { MessageMeta(id: "\(id)\($0)", threadId: id, labelIds: ["INBOX"], date: Date(timeIntervalSince1970: $0 * 60), from: lea, to: [mine], cc: [], subject: id, snippet: "", bulk: false) })
        }
        let items = Timeline.build([thread("a", [1, 2, 5]), thread("b", [3, 4])], bodies: [:], view: "ALL", mine: me)
        #expect(items.map(\.thread.id) == ["a", "a", "b", "b", "a"])
        #expect(items.map(\.opens) == [true, false, true, false, true])
        #expect(items.map(\.closes) == [false, true, false, true, true])
        #expect(items.map(\.resumes) == [false, false, false, false, true])
        // Un message pas encore montré ne laisse pas un chapitre ouvert.
        #expect(Timeline.chapters(Array(items.dropFirst(3))).map(\.resumes) == [false, false])
        #expect(Timeline.chapters(items.filter { $0.thread.id == "a" }).map(\.opens) == [true, false, false])
    }
}

@Suite(.serialized) @MainActor struct DirectoryTests {
    private let tom = "tom@exemple.example", T = "p:tom@exemple.example"
    private func ready(_ box: Mailbox) async throws {
        box.setView(Folder.contacts.rawValue)
        try await wait("carnet lu") { box.directoryStatus == .ready && !box.scan.isReading }
    }
    private func shown(_ box: Mailbox) -> Set<String> { Set(box.timeline.map(\.meta.threadId)) }

    /// Reçu, envoyé, archivé et à plusieurs : tout se retrouve chez la personne.
    @Test func oneContactShowsEverything() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "recu", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX"])
            await server.put("b1", "archive", from: "Zoé <\(zoe)>", to: me, days: 40, [])
            await server.put("c1", "envoye", from: me, to: zoe, days: 60, ["SENT"])
            await server.put("d1", "groupe", from: me, to: "\(zoe), \(tom)", days: 20, ["SENT"])
            await server.put("e1", "autre", from: "Tom <\(tom)>", to: me, days: 2, ["INBOX"])
            await server.put("f1", "jete", from: "Zoé <\(zoe)>", to: me, days: 3, ["TRASH"])
        }
        // Déjà ouverte dans Inbox : ce qu'on pouvait y ranger ne suit pas dans le carnet.
        try await quiet(box)
        box.open(Z)
        try await wait("ouverte dans Inbox") { !box.timeline.isEmpty && !box.isLoadingConversation }
        #expect(!box.scope(box.current!).isEmpty)
        try await ready(box)
        #expect(box.listedContacts.map(\.id).filter { [Z, T].contains($0) } == [Z, T])
        #expect(box.listedContacts.first { $0.id == Z }?.name == "Zoé")
        box.open(Z)
        try await wait("tous les échanges") { shown(box) == ["recu", "archive", "envoye", "groupe"] }
        #expect(box.identity?.title == "Zoé" && box.identity?.kind == .person)
        #expect(box.timeline.first { $0.meta.threadId == "groupe" }?.isShared == true)
        #expect(box.others(in: box.timeline.first { $0.meta.threadId == "groupe" }!.thread).map(\.email) == [tom])
        // Rien à ranger d'un geste : le carnet n'est pas une liste de discussions.
        #expect(box.scope(box.current!).isEmpty)
        let before = await server.kept()
        box.dismiss(box.selected, .trash)
        box.dismiss(box.selected, .archive)
        box.toggleRead(box.selected)
        await box.settle()
        #expect(await server.kept() == before)
        // Inbox, elle, n'a gardé que ce qui y est.
        box.setView("INBOX")
        try await quiet(box)
        #expect(box.shown.first { $0.key == Z }?.threads.map(\.id).contains("recu") == true && box.shown.contains { $0.key == T })
    }

    /// Une réponse partie du carnet va à la personne, jamais au groupe sans le choisir.
    @Test func neverAnswersAGroupByItself() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "deux", from: "Zoé <\(zoe)>", to: me, days: 9, ["INBOX"])
            await server.put("b1", "groupe", from: "Zoé <\(zoe)>", to: "\(me), \(tom)", days: 1, ["INBOX"])
        }
        try await ready(box)
        box.open(Z)
        try await wait { shown(box) == ["deux", "groupe"] }
        #expect(box.topic(Z)?.id == "deux")
        var reply = box.reply(Z)
        reply.topic = .thread("groupe")
        box.setReply(reply, Z)
        #expect(box.topic(Z)?.id == "groupe")
        // Que des échanges à plusieurs : on ouvre un nouveau sujet avec elle seule.
        box.open(T)
        try await wait { shown(box) == ["groupe"] }
        #expect(box.topic(T) == nil && box.canSend(T) == false)
    }

    /// Les adresses qui en contiennent une autre ne se mélangent pas.
    @Test func lookalikeAddressesStayApart() async throws {
        let twin = "marie.zoe@exemple.example"
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "zoe", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX"])
            await server.put("b1", "marie", from: "Marie-Zoé <\(twin)>", to: me, days: 2, ["INBOX"])
        }
        try await ready(box)
        box.open(Z)
        try await wait { !box.isLoadingConversation && !box.timeline.isEmpty }
        #expect(shown(box) == ["zoe"])
        box.contactText = "marie"
        #expect(box.listedContacts.map(\.address.email) == [twin])
        box.contactText = ""
        #expect(box.listedContacts.count >= 2)
    }

    /// Ouvrir quelqu'un ne marque lu que ce qui est affiché.
    @Test func readsOnlyWhatIsOnScreen() async throws {
        let (box, server) = try await mailbox { server, me in
            for i in 0..<9 { await server.put("m\(i)", "s\(i)", from: "Zoé <\(zoe)>", to: me, days: Double(i + 1), ["INBOX", "UNREAD"]) }
        }
        try await ready(box)
        box.open(Z)
        try await wait { shown(box).count == Mailbox.pageOfThreads && !box.isLoadingConversation }
        let seen = Set(box.timeline.map(\.id))
        try await wait("lus") { box.timeline.allSatisfy { !$0.meta.has("UNREAD") } }
        await box.settle()
        let left = await server.kept().filter { $0.value.contains("UNREAD") && $0.key.hasPrefix("m") }.keys
        #expect(Set(left).isDisjoint(with: seen) && !left.isEmpty)
        // Un sujet ancien s'atteint depuis les infos, même caché.
        let first = box.reach("s8")
        #expect(first == "m8" && shown(box).count == 9)
    }

    @Test func worksWithoutNetwork() async throws {
        let transport = Flaky()
        let library = Library(url: nil)
        await transport.demo.put("a1", "recu", from: "Zoé <\(zoe)>", to: "camille@atelier-roche.example", days: 1, ["INBOX"])
        await transport.demo.put("b1", "archive", from: "Zoé <\(zoe)>", to: "camille@atelier-roche.example", days: 30, [])
        let first = try await open(transport, library: library)
        try await ready(first)
        first.open(Z)
        try await wait { shown(first) == ["recu", "archive"] }
        await first.settle()
        first.setView("INBOX")
        transport.isCut = true
        first.setView(Folder.contacts.rawValue)
        try await wait { first.listedContacts.contains { $0.id == Z } }
        first.open(Z)
        try await wait("échanges gardés") { shown(first) == ["recu", "archive"] }
    }

    /// Une personne à qui je n'ai fait qu'écrire, il y a longtemps, entre au carnet en remontant mes envois.
    @Test func climbsMySentMail() async throws {
        let (box, _) = try await mailbox { server, me in
            for i in 0..<70 { await server.put("m\(i)", "s\(i)", from: me, to: "p\(i)@exemple.example", days: Double(i + 1), ["SENT"]) }
            await server.put("robot", "robot", from: "Boutique <no-reply@boutique.example>", to: me, days: 1, ["INBOX"])
        }
        try await ready(box)
        while !box.scan.isOver { await box.readContacts(asked: true) }
        try await wait("tous") { (0..<70).allSatisfy { i in box.directory.contains { $0.address.email == "p\(i)@exemple.example" } } }
        #expect(!box.directory.contains { $0.address.email.hasPrefix("no-reply") })
    }

    /// Vingt contacts, puis vingt de plus à la demande. Une seule visite lit tout ce que j'ai envoyé.
    @Test func showsTwentyAtATime() async throws {
        let (box, _) = try await mailbox { server, me in
            for i in 10..<80 { await server.put("m\(i)", "s\(i)", from: me, to: "p\(i)@exemple.example", days: Double(i), ["SENT"]) }
            for i in 0..<3 { await server.put("n\(i)", "s70", from: "P <p70@exemple.example>", to: me, days: 69 - Double(i), ["INBOX"]) }
        }
        func rows() -> [String] { box.shownContacts.map(\.address.email) }
        try await ready(box)
        try await wait("tout lu") { box.scan.isOver && box.directory.count >= 70 }
        #expect(rows().count == 20 && box.hiddenContacts == box.listedContacts.count - 20)
        box.showMoreContacts()
        #expect(rows().count == 40)
        // Changer l'ordre ou chercher repart du début.
        box.contactOrder = .mails
        let counts = box.listedContacts.map(\.mails)
        #expect(rows().count == 20 && counts == counts.sorted(by: >) && box.listedContacts.first { $0.id == "p:p70@exemple.example" }?.mails == 4)
        box.showMoreContacts()
        box.contactText = "exemple"
        #expect(rows().count == 20)
        box.contactText = "p7"
        #expect(Set(rows()) == Set((70..<80).map { "p\($0)@exemple.example" }) && box.hiddenContacts == 0)
        box.contactText = ""
        // La personne ouverte reste dans la liste, à sa place, sans ramener toutes celles d'avant.
        box.contactOrder = .email
        box.open("p:p79@exemple.example")
        #expect(rows().count == 21 && rows().last == "p79@exemple.example" && rows() == rows().sorted())
        // Au bout de la page, « suivant » amène la suite.
        let edge = box.listedContacts[19].id
        box.open(edge)
        box.step(1)
        #expect(rows().count == 40 && box.openKey == box.listedContacts[20].id)
        box.showAllContacts()
        box.showMoreContacts()
        #expect(rows().count == box.listedContacts.count && box.hiddenContacts == 0)
        box.setView("INBOX")
        box.setView(Folder.contacts.rawValue)
        #expect(rows().count == 20)
    }

    /// Le carnet est lu d'avance, et une lecture commencée se termine au lancement suivant sans le rouvrir.
    @Test func theDirectoryIsReadyBeforeItOpens() async throws {
        let library = Library(url: nil), transport = Flaky()
        for i in 0..<120 { await transport.demo.put("m\(i)", "s\(i)", from: "camille@atelier-roche.example", to: "p\(i)@exemple.example", days: Double(i + 1), ["SENT"]) }
        let first = try await open(transport, library: library)
        try await quiet(first)
        #expect(!first.scan.hasStarted)
        // Le réseau tombe après la première page.
        transport.meanwhile = { request in if request.query.contains(where: { $0.0 == "pageToken" }) { transport.isCut = true } }
        first.setView(Folder.contacts.rawValue)
        try await wait("coupée") { first.scan.hasFailed && !first.scan.isReading }
        await first.settle()
        (transport.meanwhile, transport.isCut) = (nil, false)

        let second = try await open(transport, library: library)
        await second.restore()
        try await wait("terminée") { second.scan.isOver && second.directory.count >= 120 }
        #expect(!second.isDirectory && second.directoryStatus == .ready)
    }

    /// Un carnet d'avant le compte des e-mails : personne ne disparaît, et ce que ce Mac garde encore se recompte.
    @Test func countsAnOlderDirectory() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)/boite.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let mine: Set<String> = ["moi@a.example"], me = Address(name: "", email: "moi@a.example"), person = Address(name: "Zoé", email: zoe)
        func meta(_ i: Int, _ from: Address, _ to: Address) -> MessageMeta {
            MessageMeta(id: "m\(i)", threadId: "t", labelIds: ["INBOX"], date: Date(timeIntervalSince1970: Double(i)), from: from, to: [to], cc: [], subject: "S", snippet: "", bulk: false)
        }
        do {
            let library = Library(url: url)
            await library.keep([ThreadSummary(id: "t", messages: [meta(1, person, me), meta(2, me, person), meta(3, person, me)])], mine: mine)
            await library.ageContacts()
        }
        let library = Library(url: url)
        // « perdu » n'est plus sur ce Mac : il compte pour un e-mail.
        #expect(Dictionary(uniqueKeysWithValues: await library.contacts().map { ($0.address.email, $0.mails) }) == [zoe: 1, tom: 1])
        await library.fillContacts(mine: mine)
        #expect(Dictionary(uniqueKeysWithValues: await library.contacts().map { ($0.address.email, $0.mails) }) == [zoe: 3, tom: 1])
    }

    /// Une réponse d'absence arrive dans Notifications : la personne y garde son avatar rond, dès l'ouverture suivante aussi.
    @Test func someoneIKnowIsNotAService() async throws {
        let library = Library(url: nil)
        let transport = Flaky()
        for (id, from) in [("away", "Zoé <\(zoe)>"), ("shop", "Boutique <commandes@boutique.example>")] {
            await transport.demo.put(id, id, from: from, to: "camille@atelier-roche.example", days: 1, ["INBOX"], headers: ["Auto-Submitted": "auto-replied"])
        }
        await transport.demo.put("m1", "m1", from: "camille@atelier-roche.example", to: "\(zoe), commandes@boutique.example", days: 200, ["SENT"])
        func shapes(_ box: Mailbox) -> [String: Bool] {
            Dictionary(box.conversations.filter { [zoe, "commandes@boutique.example"].contains($0.people.first?.email) }.map { ($0.people[0].email, $0.isService) }, uniquingKeysWith: { a, _ in a })
        }
        let first = try await open(transport, library: library)
        try await quiet(first)
        #expect(shapes(first) == [zoe: true, "commandes@boutique.example": true])
        // Mon ancien envoi est lu en remplissant le carnet.
        first.setView(Folder.contacts.rawValue)
        try await wait("carnet") { first.directory.contains { $0.address.email == zoe } }
        first.setView("INBOX")
        try await wait("ronde") { shapes(first) == [zoe: false, "commandes@boutique.example": true] }
        first.open("c:\(zoe)")
        try await wait("en-tête") { first.identity?.isService == false }
        first.open("c:commandes@boutique.example")
        try await wait("en-tête du service") { first.identity?.isService == true }
        await first.settle()

        let second = try await open(transport, library: library)
        await second.restore()
        try await wait("relue") { shapes(second) == [zoe: false, "commandes@boutique.example": true] }
    }

    /// Une réponse préparée sur un message de groupe ne suit pas dans la discussion à deux, qui a la même clé.
    @Test func aGroupReplyStaysInTheDirectory() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "deux", from: "Zoé <\(zoe)>", to: me, days: 9, ["INBOX"])
            await server.put("b1", "groupe", from: "Zoé <\(zoe)>", to: "\(me), \(tom)", days: 1, ["INBOX"])
        }
        try await ready(box)
        box.open(Z)
        try await wait { box.timeline.contains { $0.id == "b1" && $0.message != nil } }
        var reply = box.reply(Z)
        reply.target = box.timeline.first { $0.id == "b1" }?.message
        box.setReply(reply, Z)
        #expect(box.topic(Z)?.id == "groupe" && box.readers(of: reply.target!, all: true).map(\.email) == [tom])
        #expect(box.readers(of: reply.target!, all: false).isEmpty)

        box.setView("INBOX")
        try await quiet(box)
        box.open(Z)
        try await wait { !box.timeline.isEmpty && !box.isLoadingConversation }
        #expect(shown(box) == ["deux"] && box.reply(Z).target == nil && box.topic(Z)?.id == "deux")
        box.setReplyText("Juste pour toi", Z)
        await box.sendReply(Z)
        let sent = try #require(box.outbox.last { $0.key == Z })
        #expect((sent.input.to + sent.input.cc).map(\.email) == [zoe] && sent.input.replyToId == "a1")
    }

    /// Une réaction se montre sur le message visé : elle est lue avec lui.
    @Test func reactionsAreReadToo() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "x", from: me, to: zoe, days: 2, ["SENT"])
            await server.put("a2", "x", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX", "UNREAD"], "Zoé a réagi avec 👍", emoji: "👍", headers: ["In-Reply-To": "<a1@t>"])
        }
        try await ready(box)
        box.open(Z)
        try await wait("réaction posée") { box.timeline.count == 1 && box.timeline[0].reactions.first?.emoji == "👍" }
        try await wait("lue") { box.timeline[0].thread.messages.allSatisfy { !$0.has("UNREAD") } }
        await box.settle()
        #expect(await server.kept()["a2"]?.contains("UNREAD") == false)
    }

    /// Le réseau tombe pendant la première lecture : elle reprend toute seule.
    @Test func readingResumesAfterAFailure() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        try await quiet(box)
        transport.isCut = true
        box.setView(Folder.contacts.rawValue)
        try await wait("échec") { box.scan.hasFailed && !box.scan.isReading }
        transport.isCut = false
        await box.refresh()
        try await wait("reprise") { !box.scan.hasFailed && !box.scan.isReading && box.scan.hasStarted }
        #expect(!box.listedContacts.isEmpty)
    }

    /// Une adresse de plus : le carnet repart de zéro, sans croire qu'il a déjà tout lu.
    @Test func aNewAliasRestartsTheReading() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "vieux", from: me, to: zoe, days: 300, ["SENT"])
        }
        try await ready(box)
        while !box.scan.isOver { await box.readContacts(asked: true) }
        await box.restartContacts()
        try await wait("relue") { box.scan.hasStarted && !box.scan.isReading && box.directory.contains { $0.id == Z } }
    }

    /// Inbox rangée par sujet : le carnet reste rangé par personne.
    @Test func staysByPersonWhenInboxIsBySubject() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "un", from: "Zoé <\(zoe)>", to: me, days: 1, ["INBOX"])
            await server.put("b1", "deux", from: me, to: zoe, days: 5, ["SENT"])
        }
        box.regroup(.subject)
        try await quiet(box)
        #expect(box.shown.contains { $0.key == "t:un" })
        try await ready(box)
        box.open(Z)
        try await wait("tout, par personne") { shown(box) == ["un", "deux"] }
        #expect(box.identity?.kind == .person && box.topic(Z)?.id == "un")
        box.setView("INBOX")
        try await quiet(box)
        #expect(box.shown.contains { $0.key == "t:un" } && box.openKey == nil)
    }

    @Test func meetsSomeoneFromElsewhere() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "groupe", from: "Zoé <\(zoe)>", to: "\(me), \(tom)", days: 1, ["INBOX"])
            await server.put("b1", "vieux", from: "Tom <\(tom)>", to: me, days: 90, [])
        }
        try await quiet(box)
        box.meet(Address(name: "Tom", email: tom))
        #expect(box.isDirectory && box.openKey == T)
        try await wait { shown(box) == ["groupe", "vieux"] }
        // La recherche dans les messages quitte le carnet, puis y revient.
        box.searchText = "vieux"
        try await wait("recherche") { !box.isDirectory }
        box.searchText = ""
        try await wait("retour au carnet") { box.isDirectory }
    }
}

extension Library {
    /// Remet le carnet tel que l'écrivaient les versions sans compte, avec un échange dont le résumé n'est plus là.
    fileprivate func ageContacts() {
        for sql in ["ALTER TABLE faces DROP COLUMN mails", "INSERT INTO faces VALUES ('perdu', '', '', 0, 0)", "INSERT INTO faces VALUES ('perdu', 'tom@exemple.example', 'Tom', 5, 1)"] {
            #expect(Self.run(db, sql), "\(sql)")
        }
    }
}
