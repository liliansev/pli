import Foundation
import Testing
@testable import PliKit

func meta(_ id: String, thread: String = "t", from: String, to: [String] = ["moi@x.fr"], cc: [String] = [], labels: [String] = ["INBOX"],
          at minutes: Double = 0, subject: String = "Sujet", bulk: Bool = false) -> MessageMeta {
    MessageMeta(id: id, threadId: thread, labelIds: labels, date: Date(timeIntervalSince1970: 1_760_000_000 + minutes * 60), from: Address(name: "", email: from),
                to: to.map { Address(email: $0) }, cc: cc.map { Address(email: $0) }, subject: subject, snippet: "", bulk: bulk)
}
func message(_ text: String = "", html: String = "", subject: String = "Sujet", from: String = "lea@x.fr", bulk: Bool = false) -> Message {
    Message(meta: meta("m\(abs(text.hashValue ^ html.hashValue))", from: from, subject: subject, bulk: bulk), text: text, html: html)
}
let mine: Set = ["moi@x.fr"]

@Suite struct Regles {
    @Test func empreinteIdentiqueAuWeb() {
        // Valeurs calculées avec lib/hash.ts.
        #expect(stableHash("") == 2_166_136_261)
        #expect(stableHash("a") == 3_826_002_220)
        #expect(stableHash("pli") == 1_782_203_120)
        #expect(stableHash("Hélène 😀") == 3_585_167_680)
    }

    @Test func regroupement() {
        let lea = ThreadSummary(id: "1", messages: [meta("a", thread: "1", from: "lea@x.fr"), meta("b", thread: "1", from: "moi@x.fr", to: ["lea@x.fr"], labels: ["SENT"], at: 5)])
        let lea2 = ThreadSummary(id: "2", messages: [meta("c", thread: "2", from: "lea@x.fr", labels: ["INBOX", "UNREAD"], at: 9)])
        let groupe = ThreadSummary(id: "3", messages: [meta("d", thread: "3", from: "tom@x.fr", to: ["moi@x.fr", "lea@x.fr"], at: 3)])
        let canal = ThreadSummary(id: "4", messages: [meta("e", thread: "4", from: "news@x.fr", at: 1, bulk: true)])
        let notes = ThreadSummary(id: "5", messages: [meta("f", thread: "5", from: "moi@x.fr", labels: ["INBOX", "SENT"], at: 0)])
        let all = [lea, lea2, groupe, canal, notes]
        let found = Conversations.group(all, mine: mine, grouping: .person, view: "INBOX")
        #expect(found.map(\.key) == ["p:lea@x.fr", "g:lea@x.fr+tom@x.fr", "c:news@x.fr", "self"])
        #expect(found[0].threads.count == 2 && found[0].unread == 1)
        #expect(Conversations.group(all, mine: mine, grouping: .subject, view: "INBOX").count == 5)
        #expect(Conversations.group([lea], mine: mine, grouping: .person, view: "SENT")[0].last.id == "b")
    }

    @Test func personnesEtNotifications() {
        func side(_ messages: MessageMeta..., choices: [String: String] = [:]) -> Shelf {
            Shelf.of(messages, who: Conversations.identify(messages, mine: mine), mine: mine, choices: choices).displayed(in: [])
        }
        for email in ["lea@x.fr", "noemie@x.fr", "norbert.reply@x.fr", "contact@x.fr", "alertine@x.fr"] { #expect(side(meta("a", from: email)) == .people, "\(email)") }
        for email in ["noreply@x.fr", "no-reply@x.fr", "ne-pas-repondre@x.fr", "donotreply@x.fr", "compte.noreply@x.fr", "notifications@x.fr", "alerts+12@x.fr", "mailer-daemon@x.fr", "account@x.fr", "security-alerts@x.fr"] {
            #expect(side(meta("a", from: email)) == .news, "\(email)")
        }
        #expect(side(meta("a", from: "news@x.fr", bulk: true)) == .news)
        #expect(side(meta("a", from: "bonjour@boutique.fr", labels: ["INBOX", "CATEGORY_PROMOTIONS"])) == .news)
        // Une vraie personne que Gmail range mal, ou à qui on a répondu.
        #expect(side(meta("a", from: "lea@gmail.com", labels: ["INBOX", "CATEGORY_UPDATES"])) == .people)
        #expect(side(meta("a", from: "aide@x.fr", labels: ["INBOX", "CATEGORY_UPDATES"]), meta("b", from: "moi@x.fr", to: ["aide@x.fr"], at: 2)) == .people)
        #expect(side(meta("a", from: "noreply@x.fr"), choices: ["noreply@x.fr": "people"]) == .people)
        #expect(Shelf.company("Contact@Boutique.fr") == "boutique.fr" && Shelf.company("lea@gmail.com") == nil && Shelf.company("lea") == nil)
    }

    /// Carré pour un service, rond pour quelqu'un : l'en-tête d'envoi en masse n'en décide pas.
    @Test func personneOuService() {
        func isService(_ messages: MessageMeta..., view: String = "INBOX", knows: String? = nil) -> Bool? {
            Conversations.group([ThreadSummary(id: "t", messages: messages)], mine: mine, grouping: .person, view: view) { $0 == knows }.first?.isService
        }
        // Le même service, avec ou sans l'en-tête.
        #expect(isService(meta("a", from: "bonjour@outil.example", bulk: true)) == true)
        #expect(isService(meta("a", from: "bonjour@outil.example", labels: ["INBOX", "CATEGORY_UPDATES"])) == true)
        #expect(isService(meta("a", from: "noreply@outil.example")) == true)
        // Une réponse d'absence : la personne reste une personne si je la connais.
        #expect(isService(meta("a", from: "lea@x.fr", bulk: true)) == true)
        #expect(isService(meta("a", from: "lea@x.fr", bulk: true), knows: "lea@x.fr") == false)
        // Tout ce qui va dans Inbox est rond, un groupe et mes notes ne sont jamais un service.
        #expect(isService(meta("a", from: "contact@x.fr")) == false)
        #expect(isService(meta("a", from: "noreply@x.fr"), meta("b", from: "moi@x.fr", to: ["noreply@x.fr"], at: 2)) == false)
        #expect(isService(meta("a", from: "noreply@x.fr", cc: ["lea@x.fr"])) == false)
        #expect(isService(meta("a", from: "moi@x.fr")) == false)
        // Dans la corbeille aussi, quelqu'un reste quelqu'un.
        #expect(isService(meta("a", from: "lea@x.fr", labels: ["TRASH"]), view: "TRASH") == false)
        #expect(isService(meta("a", from: "noreply@x.fr", labels: ["TRASH"]), view: "TRASH") == true)
    }

    @Test func regleGmail() throws {
        // Une règle complète faite sur le site de Gmail ressort identique, y compris ce que Pli ne montre pas.
        let json = #"{"id":"r1","criteria":{"from":"a@x.fr OR b@x.fr","to":"moi","subject":"Ta \"facture\"","query":"livraison","negatedQuery":"urgent promo","hasAttachment":true,"excludeChats":true,"size":10485760,"sizeComparison":"larger"},"action":{"addLabelIds":["Label_4","Label_5","STARRED","IMPORTANT","CATEGORY_UPDATES"],"removeLabelIds":["INBOX","UNREAD","SPAM"],"forward":"compta@x.fr"}}"#
        let rule = try JSONDecoder().decode(FilterRule.self, from: Data(json.utf8))
        let draft = RuleDraft(rule)
        #expect(draft.criteria == rule.criteria && draft.action.forward == "compta@x.fr" && draft.size == 10 && draft.unit == .mega)
        #expect(Set(draft.action.addLabelIds!) == Set(rule.action.addLabelIds!) && Set(draft.action.removeLabelIds!) == Set(rule.action.removeLabelIds!))
        #expect(rule.criteria.search == #"from:(a@x.fr OR b@x.fr) to:moi subject:"Ta  facture " livraison has:attachment larger:10485760 -{urgent promo} -in:sent -in:drafts -in:chats"#)
        let sent = try #require(try JSONSerialization.jsonObject(with: JSONEncoder().encode(rule)) as? NSDictionary)
        #expect(sent == (try JSONSerialization.jsonObject(with: Data(json.utf8)) as? NSDictionary))
        let words = rule.words([MailLabel(id: "Label_4", name: "Clients", isUser: true)])
        #expect(words.when.hasSuffix("sans « urgent promo », avec pièce jointe, plus de 10 Mo") && words.then.hasPrefix("archiver, marquer comme lu") && words.then.contains("transférer à compta@x.fr, libellé « Clients »"))

        #expect(!RuleDraft(from: "a@x.fr").isReady && RuleDraft().criteria.search == nil)
        #expect(rule.aims(at: "B@x.fr") && !rule.aims(at: "c@x.fr") && FilterRule(id: "", criteria: FilterCriteria(from: "@x.fr"), action: FilterAction()).aims(at: "c@x.fr"))
    }

    @Test func dossiers() {
        let archive = ThreadSummary(id: "1", messages: [meta("a", from: "lea@x.fr", labels: [])])
        let corbeille = ThreadSummary(id: "2", messages: [meta("b", from: "lea@x.fr", labels: ["TRASH", "INBOX"])])
        let brouillon = ThreadSummary(id: "3", messages: [meta("c", from: "moi@x.fr", labels: ["DRAFT"])])
        #expect(belongs(archive, to: "ARCHIVE") && !belongs(archive, to: "INBOX"))
        #expect(belongs(corbeille, to: "TRASH") && !belongs(corbeille, to: "INBOX"))
        #expect(!belongs(brouillon, to: "INBOX"))
    }

    @Test func destinataires() {
        var recu = message(from: "lea@x.fr")
        recu.meta.to = [Address(email: "moi@x.fr"), Address(email: "tom@x.fr")]
        recu.meta.cc = [Address(email: "ines@x.fr"), Address(email: "lea@x.fr")]
        let tous = Replying.recipients(recu, mine: mine)
        #expect(tous.to.map(\.email) == ["lea@x.fr"] && tous.cc.map(\.email) == ["tom@x.fr", "ines@x.fr"])
        #expect(Replying.recipients(recu, mine: mine, all: false).cc.isEmpty)
        recu.replyTo = [Address(email: "liste@x.fr")]
        #expect(Replying.recipients(recu, mine: mine).to.map(\.email) == ["liste@x.fr"])
        var envoye = message(from: "moi@x.fr")
        envoye.meta.to = [Address(email: "moi@x.fr")]
        #expect(Replying.recipients(envoye, mine: mine).to.map(\.email) == ["moi@x.fr"])
    }

    @Test func miseEnForme() {
        #expect(stripSubjectPrefix("Re: RE : Fwd: [atelier] Bonjour") == "[atelier] Bonjour")
        #expect(formatSize(1_572_864) == "1,5 Mo" && formatSize(2048) == "2 Ko")
        #expect(initials(Address(name: "Léa Marchand", email: "l@x.fr")) == "LM")
        let lus = readTypedAddresses("Léa <LEA@x.fr>, tom@x.fr ; pasbon")
        #expect(lus.valid == [Address(name: "Léa", email: "lea@x.fr"), Address(email: "tom@x.fr")] && lus.rest == "pasbon")
    }

    @Test func recherche() {
        #expect(Excerpt.words("from:lea Été \"gîte du lac\" -spam OR") == ["ete", "gite du lac"])
        #expect(Excerpt.mark("Un été d'été", ["ete"]).filter(\.hit).map(\.text) == ["été", "été"])
        let long = String(repeating: "mot ", count: 30) + "la facture du solde"
        #expect(Excerpt.around(long, ["facture"])?.hasPrefix("… mot") == true)
        #expect(Excerpt.around("rien", ["facture"]) == nil)
        #expect(Excerpt.after("Ton récap", in: "TON RÉCAP — Trois nouveautés") == "Trois nouveautés")
        #expect(Excerpt.after("Ton export", in: "Ton export est prêt.") == "est prêt.")
        #expect(Excerpt.after("Facture", in: "Factures de novembre, à régler") == "Factures de novembre, à régler")
        #expect(Excerpt.after("Merci", in: "Merci !") == "Merci !")
        #expect(Excerpt.after("", in: "Bonjour") == "Bonjour")
    }

    @Test func libelles() {
        let all = ["Clients", "Clients bis", "Clients/Dupont", "Seul/Enfant", "Clients/Dupont/Paris", "Clients/Nord/Lille"]
            .map { MailLabel(id: $0, name: $0, isUser: true) }
        let rows = LabelRow.visible(all, folded: [])
        #expect(rows.map(\.title) == ["Clients", "Dupont", "Paris", "Nord/Lille", "Clients bis", "Seul/Enfant"])
        #expect(rows.map(\.depth) == [0, 1, 2, 1, 0, 0])
        #expect(rows.filter(\.hasChildren).map(\.title) == ["Clients", "Dupont"])
        #expect(LabelRow.visible(all, folded: ["Clients"]).map(\.title) == ["Clients", "Clients bis", "Seul/Enfant"])
        #expect(LabelRow.visible(all, folded: ["Clients/Dupont"]).map(\.title) == ["Clients", "Dupont", "Nord/Lille", "Clients bis", "Seul/Enfant"])
    }

    /// Sans couleur dans Gmail, chaque libellé reçoit la sienne, et un nouveau venu ne change pas celle des autres.
    @Test func couleursDesLibelles() {
        let red = LabelColors.all[0].color
        var labels = (1...8).map { MailLabel(id: "Label_\($0)", name: "Libellé \($0)", isUser: true) }
        labels[2].color = red
        let shown = LabelColors.spread(labels)
        #expect(Set(shown.map(\.shownColor.backgroundColor)).count == 8)
        #expect(shown[2].shownColor == red && shown[2].tint == nil)
        let more = LabelColors.spread([MailLabel(id: "Label_12", name: "Ajouté", isUser: true)] + labels)
        #expect(more.dropFirst().map(\.shownColor) == shown.map(\.shownColor))
        #expect(LabelColors.spread([MailLabel(id: "INBOX", name: "INBOX", isUser: false)])[0].tint == nil)
    }

    @Test func manageNestedLabels() throws {
        let labels = ["Clients", "Clients/Devis", "Clients/Devis/Signés", "Clients/Nord/Lille", "Devis", "Clients bis"]
            .map { MailLabel(id: $0, name: $0, isUser: true) } + [MailLabel(id: "INBOX", name: "Inbox", isUser: false)]
        let rows = LabelRow.settings(labels, search: "")
        #expect(rows.count == 6)
        #expect(LabelRow.settings(labels, search: "  signes ").map(\.title) == ["Signés"])
        #expect(LabelRow.settings(labels, search: "clients/devis").map(\.title) == ["Devis", "Signés"])
        for row in rows {
            let draft = LabelDraft(row)
            #expect(draft.path == row.label.name && !draft.changed)
            #expect(draft.problem(in: labels) == nil)
        }
        let parentRow = try #require(rows.first)
        let parent = LabelDraft(parentRow)
        #expect(parent.parents(in: labels).map(\.name) == ["Devis", "Clients bis"])
        let child = try #require(rows.first { $0.id == "Clients/Devis" })
        var draft = LabelDraft(child)
        #expect(draft.name == "Devis" && draft.parent == "Clients")
        draft.name = "   "
        #expect(!draft.changed)
        draft.name = "  deVIS "
        draft.parent = ""
        #expect(draft.problem(in: labels) != nil)
        draft.parent = "Clients bis"
        #expect(draft.changed && draft.path == "Clients bis/deVIS" && draft.problem(in: labels) == nil)
        #expect(draft.problem(in: labels.filter { $0.name != "Clients bis" }) != nil)
        #expect(draft.problem(in: labels.filter { $0.name != "Clients/Devis" }) != nil)
    }

    @Test func dates() {
        let now = Date()
        #expect(Dates.list(now, now: now).contains(":"))
        #expect(Dates.list(now.addingTimeInterval(-86_400), now: now) == "hier")
        let first = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1, hour: 9))!, before = Calendar.current.date(byAdding: .day, value: -10, to: first)!, after = Calendar.current.date(byAdding: .day, value: 10, to: first)!
        #expect(Dates.moment(first, now: before) == "vendredi 1er janvier à 09:00" && Dates.brief(first, now: before) == "1er janv. 09:00")
        #expect(Dates.list(first, now: after) == "1er janv." && Dates.dayLabel(first, now: after) == "vendredi 1er janvier" && Dates.today(first) == "Vendredi 1er janvier")
        #expect(Dates.full(first) == "vendredi 1er janvier 2027 à 09:00")
        #expect(Dates.dayLabel(now, now: now) == "Aujourd’hui")
    }
}
