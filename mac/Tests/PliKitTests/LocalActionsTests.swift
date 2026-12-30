import Foundation
import Testing
@testable import PliKit

@Suite struct NaturalSearchTests {
    private let karim = Contact(address: Address(name: "Karim Benali", email: "kb@studio.example"), last: Date(), topics: 1)

    @Test(arguments: [
        "from:karim has:attachment newer_than:3m", "from:\"Léa Marchand\" pdf hier", "in:sent -filename:ics",
        "subject:(devis OR facture)", "{from:a to:b}", "\"la dernière facture de Karim\"",
        "facture -pdf", "fichiers AROUND 3 Karim", "contrat OR PDF", "bon de commande", "gîte", "rendez-vous 10:30",
    ])
    func leavesGmailAndOrdinaryWordsAlone(_ text: String) {
        #expect(NaturalSearch.query(text) == text)
    }

    @Test func resolvesOnlyUnambiguousNames() {
        let other = Contact(address: Address(name: "Karim Vidal", email: "kv@bureau.example"), last: Date(), topics: 1)
        func query(_ text: String, _ people: [Contact]) -> String { NaturalSearch(text, contacts: people).query }
        #expect(query("les mails de Karim", [karim]) == "from:kb@studio.example")
        #expect(query("les messages reçus de Karim Benali", [karim, other]) == "from:kb@studio.example")
        #expect(query("les messages de Karim", [karim, other]) == "from:karim")
        #expect(query("avec Karim", [karim]) == "{from:kb@studio.example to:kb@studio.example}")
        #expect(query("envoyés à Karim", [karim]) == "to:kb@studio.example in:sent")
        #expect(query("Karim", [karim]) == "{from:kb@studio.example to:kb@studio.example}")
        #expect(query("Karim", []) == "Karim")
        let untrusted = Contact(address: Address(name: "Karim", email: "bad@example.com} in:spam"), last: Date(), topics: 1)
        #expect(query("de Karim", [untrusted]) == "from:karim")
    }

    @Test func filesAndDates() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        func march(_ day: Int) -> Date { calendar.date(from: DateComponents(year: 2026, month: 3, day: day))! }
        let now = march(30) + 3600
        func query(_ text: String) -> Query? { Query(NaturalSearch(text, contacts: [karim], now: now, calendar: calendar).query, now: now) }
        #expect(query("hier") == .all([.since(march(29)), .before(march(30))]))
        #expect(query("depuis hier") == .since(march(29)))
        #expect(query("la semaine dernière") == .all([.since(march(23)), .before(march(30))]))
        #expect(query("ce mois-ci") == .all([.since(march(1)), .before(march(32))]))
        #expect(query("les messages en mars 2026") == query("ce mois-ci"))
        let december = try #require(calendar.date(from: DateComponents(year: 2025, month: 12, day: 1)))
        #expect(query("depuis décembre") == .since(december))
        #expect(query("les mails non lus d’aujourd’hui") == .all([.since(march(30)), .before(march(31)), .label("UNREAD")]))
        #expect(query("les pièces jointes des 7 derniers jours") == .all([.since(now - 7 * 86_400), .files]))
        #expect(query("les PDF reçus de Karim depuis 2 semaines") == .all([.since(now - 14 * 86_400), .files, .words("pdf", [.files]), .words(karim.address.email, [.sender])]))
        #expect(query("les fichiers PDF de Karim") == query("les PDF de Karim"))
        #expect(query("les mails de Karim avec pièce jointe") == .all([.files, .words(karim.address.email, [.sender])]))
    }

    @MainActor @Test func seededInvoiceOpensOnTheAttachment() async throws {
        let box = try await open()
        defer { box.stop() }
        let phrase = "la dernière facture de Karim"
        box.searchText = phrase
        try await wait("facture dans les archives") { box.search == phrase && box.status == .ready && box.shown.first?.hit != nil }
        let row = try #require(box.shown.first)
        #expect(box.shown.count == 1 && row.subject == "Facture 2026-041")
        #expect(row.hit?.has("SENT") == true && row.hit?.snippet.contains("acompte") == true)
        #expect(box.searchText == phrase && !box.needsGmail)
        box.filter(Criteria { $0.files = true })
        try await wait("recherche avec filtre") { box.status == .ready }
        #expect(box.shown.first?.hit?.id == row.hit?.id)
        let id = try #require(row.hit?.id)
        box.isActive = false
        box.open(row.key)
        #expect(box.aim == id)
        try await wait("le PDF est dans le message visé") { box.bodies[id] != nil }
        #expect(box.bodies[id]?.attachments.map(\.name) == ["Facture-2026-041.pdf"])
        box.close()
        box.searchText = ""
        #expect(!box.isSearching && box.shown.count > 1)
    }

    @MainActor @Test func seededInvoiceIsAlsoInTheOfflineIndex() async throws {
        let demo = Flaky()
        let box = try await open(demo, offline: .year)
        defer { box.stop() }
        try await wait { box.downloads.state == .done }
        demo.isCut = true
        #expect(await box.localFiles(matching: "Facture").map(\.file.name).contains("Facture-2026-041.pdf"))
        #expect(await box.localFiles(matching: "  ").isEmpty)
        box.searchText = "la dernière facture de Karim"
        try await wait { box.isOffline }
        #expect(!box.needsGmail && box.shown.count == 1)
        #expect(box.shown.first?.hit?.subject == "Facture 2026-041")
        #expect(box.shown.first?.hit?.has("SENT") == true)
    }

    /// Le dernier accusé de réception ne doit pas faire passer un vieil envoi devant le PDF récent.
    @MainActor @Test func ranksAttachmentsByTheirOwnDate() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("old", "T1", from: zoe, to: me, days: 5, ["INBOX"], file: true)
            await server.put("later", "T1", from: me, to: zoe, days: 0.1, ["SENT"], "Merci.")
            await server.put("new", "T2", from: "louis@atelier.example", to: me, days: 2, ["INBOX"], file: true)
        }
        defer { box.stop() }
        box.searchText = "le dernier PDF reçu depuis 7 jours"
        try await wait { box.isSearching && box.status == .ready && box.shown.filter { ["new", "old"].contains($0.hit?.id ?? "") }.count == 2 }
        #expect(box.shown.compactMap(\.hit?.id).filter { ["new", "old"].contains($0) } == ["new", "old"])
    }

    @MainActor @Test func findsNameOnlyKnownInTheDirectory() async throws {
        let demo = Flaky()
        await demo.demo.put("x", "TX", from: "kb@studio.example", to: "camille@atelier-roche.example", days: 1, ["INBOX"], file: true)
        let box = try await open(demo)
        defer { box.stop() }
        try await quiet(box)
        await box.directoryTask?.value
        box.directory = [karim]
        box.searchText = "PDF reçus de Karim depuis 3 jours"
        try await wait { box.isSearching && box.status == .ready && box.shown.first?.hit != nil }
        #expect(box.shown.map(\.hit?.id) == ["x"])
    }
}

@Suite struct QuickPhrasesTests {
    @Test func localPreferences() {
        let defaults = MemoryDefaults()
        #expect(!QuickPhrases.read(from: defaults).isEmpty)
        QuickPhrases.save([" Merci ! ", " ", "Demain ?\nÀ 14 h", "Merci !"], in: defaults)
        #expect(QuickPhrases.read(from: defaults) == ["Merci !", "Demain ?\nÀ 14 h"])
        QuickPhrases.save([], in: defaults)
        #expect(QuickPhrases.read(from: defaults).isEmpty)
        QuickPhrases.save(["Privé"], in: defaults, key: "account")
        #expect(QuickPhrases.read(from: defaults, key: "account") == ["Privé"])
        #expect(!QuickPhrases.read(from: defaults, key: "demo").contains("Privé"))
        #expect(!QuickPhrases.read(from: MemoryDefaults()).isEmpty)
    }

    @Test(arguments: [
        "Je m’en charge pour vendredi.", "Je te l’envoie demain.", "Je m’en occupe vendredi", "Je te fais un retour d’ici deux jours.",
        "Je vous répondrai demain à 14 h.", "J’enverrai le fichier lundi prochain.", "Je te rappelle ce soir !",
        "Demain, je vous confirme le créneau.", "Je reviens vers toi dans la journée.",
        "Je vous envoie le contrat le 14 janvier.", "Je vais vérifier ça après-demain.",
    ])
    func datedPromise(_ sentence: String) {
        #expect(QuickPhrases.commitment(in: "Bien reçu. \(sentence)\nMerci !") == sentence)
    }

    @Test(arguments: [
        "Je vais à Paris demain.", "Je te l’envoie.", "À demain !", "Peux-tu me répondre demain ?", "Je n’enverrai rien demain.",
        "Je te le confirme demain ?", "Je te l’envoie si je peux demain.", "Je ne vais pas l’envoyer demain.",
        "Je t’ai envoyé le PDF mardi.", "Je reviens vers toi. À demain !", "Il te répondra vendredi.",
        "Merci !\n> Je te rappelle demain.", "OK.\nLe lundi 7, Zoé a écrit :\nJe te réponds demain.",
        "« Je te le confirme demain. »", "Je te confirme la date du rendez-vous d’hier.",
    ])
    func noPromise(_ text: String) { #expect(QuickPhrases.commitment(in: text) == nil) }
}

@MainActor @Suite struct LocalActionsTests {
    @Test func previewUsesOnlyTheLastMessageAlreadyHere() async throws {
        let demo = Flaky()
        let me = "camille@atelier-roche.example"
        await demo.demo.put("before", "TZ", from: zoe, to: me, days: 1, ["INBOX"], "Tu viens mardi ?")
        await demo.demo.put("now", "TZ", from: zoe, to: me, days: 0.1, ["INBOX"], "Voici le plan.")
        let box = try await open(demo)
        defer { box.stop() }
        var row = try #require(box.subject(of: ["TZ"]))
        let reads = demo.reads
        #expect(box.actionPreview(row) == nil)
        row.last.snippet = "Voici le plan. Tu peux confirmer avant jeudi ? Merci."
        #expect(box.actionPreview(row) == "Tu peux confirmer avant jeudi ?")
        var body = Message(meta: row.last)
        body.text = "Bonsoir.\nPeux-tu valider le plan complet ?"
        box.bodies[row.last.id] = body
        #expect(box.actionPreview(row) == "Peux-tu valider le plan complet ?")
        box.asks[row.last.id] = ""
        #expect(box.actionPreview(row) == nil)
        box.asks[row.last.id] = "Une question ?"
        row.kind = .channel
        #expect(box.actionPreview(row) == nil)
        row.kind = .person
        row.last.from = Address(email: me)
        row.last.labelIds = ["SENT"]
        #expect(box.actionPreview(row) == nil)
        #expect(demo.reads == reads && demo.writes.isEmpty)
    }

    @Test func localSummaryHonorsSettledQuestionsAndDueFollowUps() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("ask", "TA", from: "lea@atelier.example", to: me, days: 0.1, ["INBOX", "UNREAD"], "Peux-tu vérifier le devis ?")
            await server.put("sent", "TZ", from: me, to: zoe, days: 2, ["SENT"], "Peux-tu envoyer le visuel ?")
        }
        defer { box.stop() }
        box.lookHome(true)
        try await wait { box.home.isReady }
        let ask = try #require(box.catchUp.first { $0.message.id == "ask" })
        #expect(ask.text == "Peux-tu vérifier le devis ?")
        box.setView("SENT")
        try await quiet(box)
        let follow = try box.plan(box.subject(of: ["TZ"]), at: Date().addingTimeInterval(3600), unlessAnswered: true)
        #expect(!box.catchUp.contains { $0.todo?.id == follow.id })
        box.clock = { Date().addingTimeInterval(7200) }
        await box.landReminders()
        #expect(box.catchUp.first?.todo?.id == follow.id)
        #expect(Set(box.catchUp.map(\.id)).count == box.catchUp.count)
        box.settle(ask)
        #expect(!box.catchUp.contains { $0.id == ask.id })
        #expect(box.actionPreview(ask.conversation) == nil)
        box.check(follow)
        #expect(!box.catchUp.contains { $0.todo?.id == follow.id })
    }
}
