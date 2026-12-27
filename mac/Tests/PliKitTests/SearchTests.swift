import Foundation
import Testing
@testable import PliKit

private let me: Set<String> = ["camille@atelier-roche.example", "contact@atelier-roche.example"]
private let labels = [MailLabel(id: "Label_1", name: "Clients", isUser: true), MailLabel(id: "Label_12", name: "Clients/Lumen", isUser: true)]
private let day: Double = 86_400

private func query(_ text: String, now: Date = Date()) -> Query? { Query(text, mine: me, labels: labels, now: now) }

@Suite struct QueryTests {
    @Test func words() {
        #expect(query("devis lumen") == .all([.words("devis"), .words("lumen")]))
        #expect(query("\"bon de commande\"") == .words("bon de commande", whole: true))
        // Guillemet pas encore refermé : on est en train d'écrire.
        #expect(query("\"bon de comm") == .words("bon de comm"))
        #expect(query("rdv 10:30") == .all([.words("rdv"), .words("10:30")]))
        #expect(query("https://pli.example/a") == .words("https://pli.example/a"))
        #expect(query("") == nil && query("  ") == nil && query("&") == nil && query("from:") == nil)
        #expect(query("a")?.isTooShort == true && query("ab")?.isTooShort == false && query("from:a") != nil)
    }

    @Test func operators() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        #expect(query("from:me") == .label("SENT") && query("from:lea") == .words("lea", [.sender]))
        #expect(query("from:\"léa marchand\"") == .words("léa marchand", [.sender], whole: true))
        #expect(query("subject:(devis lumen)") == .all([.words("devis", [.subject]), .words("lumen", [.subject])]))
        #expect(query("is:unread") == .label("UNREAD") && query("is:read") == .not(.label("UNREAD")) && query("has:attachment") == .files)
        #expect(query("label:clients") == .label("Label_1") && query("label:clients-lumen") == .label("Label_12") && query("in:inbox") == .label("INBOX"))
        #expect(query("newer_than:7d", now: now) == .since(now - 7 * day) && query("older_than:1y", now: now) == .before(now - 365 * day))
        #expect(query("larger:5M") == .over(5 * 1_048_576) && query("smaller:20k") == .under(20 * 1024))
        #expect(query("after:2026/12/24") == .since(Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 24))!))
        #expect(query("in:trash devis")?.looksElsewhere == true && query("devis")?.looksElsewhere == false)
    }

    @Test func combinations() {
        #expect(query("devis -lumen") == .all([.words("devis"), .not(.words("lumen"))]))
        #expect(query("devis OR facture lumen") == .all([.any([.words("devis"), .words("facture")]), .words("lumen")]))
        #expect(query("from:(lea OR hugo)") == .any([.words("lea", [.sender]), .words("hugo", [.sender])]))
        #expect(query("from:(lea AND hugo)") == .all([.words("lea", [.sender]), .words("hugo", [.sender])]))
        #expect(query("{from:lea from:hugo}") == .any([.words("lea", [.sender]), .words("hugo", [.sender])]))
        #expect(query("(devis facture) OR contrat") == .any([.all([.words("devis"), .words("facture")]), .words("contrat")]))
    }

    /// Mieux vaut attendre Gmail que répondre à côté.
    @Test(arguments: ["bcc:lea", "list:equipe", "rfc822msgid:abc", "label:inconnu", "has:drive", "newer_than:demain", "devis AROUND 3 lumen", "is:muted"])
    func onlyGmailKnows(_ text: String) { #expect(query(text) == nil) }
}

private func message(_ id: String, _ thread: String, from: String = "lea@courriel.example", name: String = "Léa Marchand", days: Double = 1, _ labelIds: [String] = ["INBOX"], subject: String = "Sujet", text: String = "Bonjour", html: String = "", files: [String] = []) -> Message {
    let camille = Address(name: "", email: "camille@atelier-roche.example")
    var made = Message(meta: MessageMeta(id: id, threadId: thread, labelIds: labelIds, date: Date(timeIntervalSinceNow: -days * day), from: Address(name: name, email: from), to: [camille], cc: [], subject: subject, snippet: "", bulk: false))
    (made.text, made.html) = (text, html)
    made.attachments = files.enumerated().map { Attachment(id: "\(id)-\($0.offset)", messageId: id, name: $0.element, mime: "application/pdf", size: 3_000_000, inline: false) }
    return made
}

@Suite struct IndexTests {
    private func find(_ library: Library, _ text: String, none: [Query] = []) async -> [String]? {
        guard let asked = query(text) else { return nil }
        return await library.search([asked], none: none, most: 50)?.map(\.id)
    }

    @Test func findsWithoutAccentsOrCapitals() async {
        let library = Library(url: nil)
        await library.keep([
            message("a", "A", days: 1, subject: "Devis pour l'été", text: "Voici le chiffrage du gîte à Étretat."),
            message("b", "B", from: "hugo@courriel.example", name: "Hugo Delmas", days: 2, subject: "Photos", html: "<p>Les <b>tirages</b> du mari&eacute;</p><style>.caché{}</style>", files: ["contrat-signé.pdf"]),
        ])
        #expect(await find(library, "etretat") == ["a"])
        #expect(await find(library, "GITE") == ["a"])
        #expect(await find(library, "ete") == ["a"])
        // Le début d'un mot suffit, sauf entre guillemets.
        #expect(await find(library, "chiffr") == ["a"])
        #expect(await find(library, "\"chiffr\"") == [])
        #expect(await find(library, "\"chiffrage du gîte\"") == ["a"])
        #expect(await find(library, "marie tirag") == ["b"])
        #expect(await find(library, "caché") == [])
        #expect(await find(library, "from:hugo") == ["b"])
        #expect(await find(library, "to:camille") == ["a", "b"])
        #expect(await find(library, "contrat") == ["b"])
        #expect(await find(library, "filename:contrat") == ["b"])
        #expect(await find(library, "has:attachment") == ["b"])
        #expect(await find(library, "larger:1M") == ["b"])
        #expect(await find(library, "-from:hugo") == ["a"])
        #expect(await find(library, "devis OR photos") == ["a", "b"])
        #expect(await find(library, "devis photos") == [])
    }

    /// Une invitation ne compte pas comme document, seule ou à côté d'un autre fichier.
    @Test func tellsDocumentsFromInvitations() async {
        let library = Library(url: nil)
        await library.keep([
            message("a", "A", days: 1, files: ["invite.ics"]), message("b", "B", days: 2, files: ["Invite.ICS", "ordre du jour.pdf"]),
            message("c", "C", days: 3, files: ["event.ics", "invite.ics"]), message("d", "D", days: 4), message("e", "E", days: 5, files: ["plan.ics.pdf"]),
        ])
        #expect(await library.search([.documents], most: 50)?.map(\.id) == ["b", "e"])
        #expect(await library.search([.files], most: 50)?.map(\.id) == ["a", "b", "c", "e"])
    }

    @Test func leavesOutTrashSpamAndDrafts() async {
        let library = Library(url: nil)
        await library.keep([message("a", "A", days: 1, ["TRASH"]), message("b", "B", days: 2, ["SPAM"]), message("c", "C", ["DRAFT"]), message("d", "D", days: 3, ["Label_12"])])
        #expect(await find(library, "bonjour") == ["d"])
        #expect(await find(library, "in:trash bonjour") == ["a"])
        #expect(await find(library, "in:anywhere bonjour") == ["a", "b", "d"])
        // Un identifiant ne se confond pas avec un autre qui commence pareil.
        #expect(await find(library, "label:clients") == [])
        #expect(await find(library, "label:clients-lumen") == ["d"])
    }

    /// Une copie faite avant l'index se rattrape toute seule, et une seconde fois ne change rien.
    @Test func catchesUpWithAnOlderCopy() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "boite.sqlite")
        let first = Library(url: url)
        let many = (0..<230).map { message("m\($0)", "T\($0)", days: Double($0), text: $0 == 217 ? "aubergine" : "courgette") }
        await first.keep(many)
        await first.keep([ThreadSummary(id: "S", messages: [message("s1", "S", subject: "Potiron").meta])], mine: me)
        await first.write("DELETE FROM words", [[]])
        await first.write("DELETE FROM entries", [[]])
        #expect(await find(first, "aubergine") == [])
        let second = Library(url: url)
        await second.fillIndex()
        #expect(await find(second, "aubergine") == ["m217"])
        #expect(await find(second, "potiron") == ["s1"])
        #expect(await second.search([.words("courgette")], most: 500)?.count == 229)
        await second.fillIndex()
        #expect(await second.search([.words("courgette")], most: 500)?.count == 229)
    }

    @Test func forgetsWhatLeavesTheMac() async {
        let library = Library(url: nil)
        await library.keep([message("a", "A", days: 5), message("b", "B", days: 100)], ahead: true)
        #expect(await find(library, "bonjour") == ["a", "b"])
        await library.trim(before: Date(timeIntervalSinceNow: -31 * day))
        #expect(await find(library, "bonjour") == ["a"])
        await library.remove(threads: ["A"])
        #expect(await find(library, "bonjour") == [])
        await library.keep([message("c", "C")])
        await library.erase()
        #expect(await find(library, "bonjour") == [])
    }

    /// Le résumé d'un message laisse la place à son texte entier, sans doublon.
    @Test func summaryThenText() async {
        let library = Library(url: nil)
        let full = message("a", "A", subject: "Devis", text: "Le montant final est de douze mille euros.")
        var meta = full.meta
        meta.snippet = "Le montant"
        await library.keep([ThreadSummary(id: "A", messages: [meta])], mine: me)
        #expect(await find(library, "montant") == ["a"])
        #expect(await find(library, "douze") == [])
        #expect(await library.readInFull(["a"]).isEmpty)
        await library.keep([full])
        #expect(await find(library, "montant") == ["a"])
        #expect(await find(library, "douze") == ["a"])
        #expect(await library.readInFull(["a"]) == ["a"])
        // Un libellé changé dans Gmail se voit dans la recherche.
        meta.labelIds = ["TRASH"]
        await library.keep([ThreadSummary(id: "A", messages: [meta])], mine: me)
        #expect(await find(library, "douze") == [])
        // Un message effacé dans Gmail ne se retrouve plus.
        await library.keep([ThreadSummary(id: "A", messages: [])], mine: me)
        #expect(await find(library, "in:anywhere douze") == [])
    }

    /// Gmail a refusé un rangement : la recherche retrouve le message là où il est vraiment.
    @Test func refusedDeedLeavesTheIndexRight() async {
        let library = Library(url: nil)
        await library.keep([ThreadSummary(id: "A", messages: [message("a", "A").meta])], mine: me)
        var deed = Deed(messages: ["a"], remove: ["INBOX"])
        deed.n = 1
        await library.save(deed)
        #expect(await find(library, "in:inbox") == [])
        await library.finish(deed, [], mine: me, refused: true)
        #expect(await find(library, "in:inbox") == ["a"])
    }

    @Test func olderPages() async {
        let library = Library(url: nil)
        await library.keep((0..<30).map { message("m\($0)", "T\($0)", days: Double($0)) })
        let first = await library.search([.words("bonjour")], most: 20)!
        let next = await library.search([.words("bonjour")], older: first.last!.date, most: 20)!
        #expect(first.count == 20 && next.count == 10 && Set((first + next).map(\.id)).count == 30)
    }
}
