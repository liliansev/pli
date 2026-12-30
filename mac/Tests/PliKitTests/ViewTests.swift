import Foundation
import Testing
@testable import PliKit

private let lea = "p:lea.marchand@courriel.example"
private let names = [MailLabel(id: "Label_1", name: "Clients", isUser: true), MailLabel(id: "Label_2", name: "Projets/Été & co", isUser: true)]
/// Les listes demandées à Gmail, groupe par groupe : « libellé|recherche ».
private func ask(_ folder: String, _ change: (inout Criteria) -> Void) -> [[String]] { Criteria(change).plan(in: folder, names).groups.map { $0.lists.map { "\($0.label ?? "")|\($0.q ?? "")" } } }
private func refused(_ text: String) -> String? { Criteria { $0.without = text }.plan(in: "ALL", names).minus.first?.q }
private func words(_ text: String) -> String? { Criteria { $0.words = text }.plan(in: "ALL", names).groups.first?.lists.first?.q }

@MainActor @Suite struct ViewTests {
    @Test func oneListPerCriterion() {
        let nothing = [["|label:pli-libelle-supprime"]]
        #expect(ask("INBOX") { $0.unread = true } == [["INBOX|is:unread", "|is:unread"], ["INBOX|"]])
        // Deux messages du même fil peuvent répondre chacun à un critère.
        #expect(ask("ALL") { ($0.unread, $0.files) = (true, true) } == [["|is:unread"], ["|has:attachment"]])
        // Sans les invitations, il faut deux listes : ce qui n'en a pas, et ce qui porte aussi un document.
        let documents = Criteria { $0.files = true }.plan(in: "INBOX", names, skipsInvitations: true).groups[0]
        #expect(documents.enough == 2 && documents.lists.count == 4 && documents.lists[0] == Search(q: "has:attachment -filename:ics") && documents.lists[1].q?.hasPrefix("has:attachment filename:ics {filename:pdf ") == true)
        #expect(ask("ALL") { $0.labels = ["Label_1", "Label_2"] } == [["Label_1|", "Label_2|"]])
        #expect(ask("Label_1") { $0.starred = true } == [["|is:starred"], ["Label_1|"]] && ask("SENT") { $0.unread = true } == [["|is:unread"], ["SENT|"]])
        #expect(ask("ARCHIVE") { $0.words = "devis" } == [["|(devis)"], ["|-in:inbox -in:sent -in:draft"]])
        // La date n'est demandée qu'une fois.
        #expect(ask("INBOX") { ($0.turn, $0.period) = (.answer, .month) } == [["INBOX|newer_than:30d"], ["INBOX|"]])
        #expect(ask("INBOX") { $0.period = .week } == [["INBOX|newer_than:7d", "SENT|newer_than:7d"], ["INBOX|"]])
        #expect(ask("INBOX") { $0.period = .overMonth } == [["INBOX|older_than:30d"]])
        // « En attente » part de mes envois, alias compris.
        let waiting = Criteria { ($0.turn, $0.period) = (.waiting, .month) }
        #expect(waiting.plan(in: "ALL", names).sent == Search(q: "in:sent newer_than:30d") && waiting.plan(in: "ALL", names).groups.isEmpty)
        #expect(!waiting.plan(in: "ARCHIVE", names).groups.isEmpty)
        // Un libellé supprimé ne montre pas toute la boîte.
        #expect(ask("ALL") { $0.labels = ["Label_9"] } == nothing && ask("Label_9") { $0.unread = true } == nothing)
    }

    @Test func typedTextIsUnderstood() {
        #expect(ask("ALL") { $0.who = "Léa Marchand, from:studio.fr ; -\"" } == [[#"|{from:"Léa Marchand" to:"Léa Marchand" cc:"Léa Marchand" from:studio.fr to:studio.fr cc:studio.fr}"#]])
        #expect(ask("ALL") { $0.who = "\"" } == [["|"]])
        #expect(words("devis OR facture") == "(devis OR facture)" && words("\"bon de commande") == "(\"bon de commande\")" && words("(devis") == "(devis)" && words("\"") == nil)
        // Sans virgule, une suite de mots est une phrase : « de » seul n'écarte rien.
        #expect(refused("bon de commande") == "{\"bon de commande\"}")
        #expect(refused("facture, bon de commande") == "{facture \"bon de commande\"}")
        #expect(refused("facture OR devis") == "{facture devis}" && refused("(facture devis)") == "{\"facture devis\"}")
        #expect(refused(#"promo "prix fou" -solde"#) == #"{promo "prix fou" solde}"# && refused(" , ") == nil)
    }

    @Test func readsAndWrites() throws {
        let full = Criteria { ($0.kind, $0.turn, $0.unread, $0.labels, $0.period, $0.who) = (.people, .answer, true, ["Label_1", "Label_9"], .overYear, " léa ") }
        #expect(full.parts(names).map(\.text) == ["Non lus", "À répondre", "Contacts", "Avec léa", "Clients", "Libellé supprimé", "Plus d’un an"])
        #expect(full.parts(names)[4].without.labels == ["Label_9"] && Criteria { $0.who = "  " }.isEmpty)
        #expect(try JSONDecoder().decode(Criteria.self, from: JSONEncoder().encode(full)) == full)
        // Une vue écrite ailleurs, avec un critère que cette version ne connaît pas.
        let other = try JSONDecoder().decode(SavedView.self, from: Data(#"{"id":"vue-1","name":"A","scope":"ALL","criteria":{"kind":"robot","unread":true,"period":"3m","neuf":1}}"#.utf8))
        #expect(other.criteria == Criteria { ($0.unread, $0.period) = (true, .quarter) })
        #expect(Criteria.Period.week.holds(Date(timeIntervalSinceNow: -86_400)) && !Criteria.Period.overMonth.holds(Date(timeIntervalSinceNow: -86_400)))
    }

    /// Une suggestion de recherche est un filtre : partout, sans mot, et le retirer ramène d'où l'on venait.
    @Test func searchingWithAFilterAlone() async throws {
        let box = try await open()
        let inbox = box.shown.map(\.key)
        box.roam(Criteria { $0.starred = true })
        try await wait("liste lue") { box.status == .ready }
        #expect(box.isSearching && box.search.isEmpty && !box.shown.isEmpty)
        #expect(box.shown.allSatisfy { row in row.threads.contains { $0.messages.contains { $0.has("STARRED") } } })
        // Un mot tapé s'y ajoute.
        let all = box.shown.count
        box.searchText = "devis"
        try await wait("mot cherché") { box.search == "devis" && box.status == .ready }
        #expect(box.criteria.starred && box.shown.count <= all)
        box.searchText = ""
        #expect(!box.isSearching && box.criteria.isEmpty)
        // Le filtre retiré, il ne reste rien à chercher.
        box.roam(Criteria { $0.starred = true })
        box.filter(Criteria())
        try await wait("Inbox revenue") { box.status == .ready }
        #expect(!box.isSearching && box.shown.map(\.key) == inbox)
        box.roam(Criteria { $0.files = true })
        box.setView(Folder.inbox.rawValue)
        #expect(!box.isSearching && box.criteria.isEmpty)
    }

    @Test func filtersCombine() async throws {
        let box = try await open()
        let all = box.shown
        func show(_ change: (inout Criteria) -> Void) async throws -> [Conversation] {
            box.filter(Criteria(change))
            try await wait("liste lue") { box.status == .ready && !box.hasMore }
            return box.shown
        }
        let unread = try await show { $0.unread = true }
        #expect(Set(unread.map(\.key)) == Set(all.filter { $0.unread > 0 }.map(\.key)) && !unread.isEmpty)
        let both = try await show { ($0.unread, $0.kind) = (true, .people) }
        #expect(!both.isEmpty && both.count < unread.count && both.allSatisfy { box.shelf(of: $0) == .people })
        #expect(try await show { $0.kind = .group }.allSatisfy { $0.kind == .group })
        let files = try await show { $0.files = true }
        #expect(!files.isEmpty && files.count < all.count)
        #expect(try await show { $0.who = "lea.marchand@courriel.example" }.contains { $0.key == lea })
        #expect(try await show { $0.labels = ["Label_1"] }.allSatisfy { $0.labelIds.contains("Label_1") })

        // Chaque discussion attend quelqu'un, ou personne. Jamais les deux.
        let answer = try await show { $0.turn = .answer }, waiting = try await show { $0.turn = .waiting }
        #expect(!answer.isEmpty && !waiting.isEmpty && Set(answer.map(\.key)).isDisjoint(with: waiting.map(\.key)))
        #expect((answer + waiting).allSatisfy { $0.kind != .me && box.shelf(of: $0) == .people })
        box.filter(Criteria())
        #expect(box.shown == all)
    }

    @Test func pendingFilterStaysWithItsOriginalList() async throws {
        let box = try await open()
        defer { box.stop() }
        box.split(true)
        let unread = Criteria { $0.unread = true }
        box.filter(unread, from: box.filterContext)
        #expect(box.criteria == unread)
        let people = box.filterContext
        box.setView("INBOX", .news)
        box.filter(unread, from: people)
        #expect(box.criteria.isEmpty)
        let news = box.filterContext
        box.setView("STARRED")
        box.filter(unread, from: news)
        #expect(box.criteria.isEmpty)
        let favorites = box.filterContext
        box.filter(Criteria { $0.files = true })
        box.filter(unread, from: favorites)
        #expect(box.criteria.files && !box.criteria.unread)

        box.setView("INBOX")
        let panel = box.filterContext
        let row = try #require(box.shown.first)
        box.open(row.key)
        box.filter(unread, from: panel)
        #expect(box.openKey == row.key && box.criteria.isEmpty)
    }

    @Test func searchIsIndependentFromTheSavedViewUnderneath() async throws {
        let box = try await open()
        defer { box.stop() }
        let view = SavedView(name: "À lire", criteria: Criteria { $0.unread = true })
        box.save(view)
        let panel = box.filterContext
        box.searchText = "Karim"
        try await wait { box.isSearching && box.status == .ready }
        box.filter(view.criteria, from: panel)
        #expect(box.saved == nil && !box.isChanged && box.criteria.isEmpty)
        #expect(box.canCreateViewFromList && box.draftView.criteria.words == "Karim")
        await box.loadLabels()
        #expect(box.isSearching && box.draftView.scope == "ALL")
        box.searchText = ""
        #expect(box.saved == view && box.criteria == view.criteria && !box.canCreateViewFromList)
    }

    @Test func viewsAreKeptAndUndone() async throws {
        let box = try await open()
        box.save(SavedView(name: " Non lus ", criteria: Criteria { $0.unread = true }))
        let view = try #require(box.views.first)
        #expect(box.view == view.id && box.title == "Non lus" && box.folder == "INBOX")
        try await wait("comptée") { box.unread(view.id) == box.shown.count && box.status == .ready && !box.shown.isEmpty }
        #expect(box.shown.allSatisfy { $0.unread > 0 })

        // Lire une discussion la garde sous les yeux, puis elle quitte la vue.
        let (first, count) = (box.shown[0].key, box.shown.count)
        box.open(first)
        try await wait("lue") { box.shown.first { $0.key == first }?.unread == 0 }
        #expect(box.shown.count == count && box.unread(view.id) == count - 1)
        box.step(1)
        #expect(!box.shown.contains { $0.key == first } && box.openKey != nil && box.openKey != first)

        // Changer les filtres ne change pas la vue tant qu'on ne l'enregistre pas.
        box.filter(box.criteria.with { $0.starred = true })
        #expect(box.isChanged && box.saved == view)
        box.restoreView()
        #expect(!box.isChanged)
        var next = view
        (next.name, next.criteria) = ("Favoris non lus", view.criteria.with { $0.starred = true })
        box.save(next)
        #expect(box.views == [next] && box.title == "Favoris non lus" && box.criteria.starred && !box.isChanged)
        box.undoLast()
        #expect(box.views == [view] && !box.criteria.starred)

        // Quitter la vue rend la boîte entière. La supprimer s'annule.
        box.setView("INBOX")
        #expect(box.criteria.isEmpty && box.shown.count == 13)
        box.setView(view.id)
        await box.loadLabels()
        #expect(box.view == view.id)
        box.remove(view)
        #expect(box.views.isEmpty && box.view == "INBOX")
        box.undoLast()
        #expect(box.views == [view] && box.view == view.id && box.criteria == view.criteria)
        box.save(SavedView(name: "B", criteria: Criteria { $0.files = true }))
        box.move(SideItem(.view, box.views[1].id), to: .before(view.id))
        #expect(box.views.map(\.name) == ["B", "Non lus"])
        box.preferences.forgetTexts("quelquun@autre.example")
        #expect(box.views.count == 2)
        box.preferences.forgetTexts(box.me.email)
        #expect(box.views.isEmpty)
    }

    @Test func newMailEntersTheView() async throws {
        // Elle répond d'elle-même, mais pas avant qu'on ait vu la liste vide.
        let box = try await open(Flaky(answerAfter: 1.5))
        box.save(SavedView(name: "En attente", scope: "ALL", criteria: Criteria { $0.turn = .waiting }))
        try await wait("lue") { box.status == .ready && !box.shown.isEmpty }
        let quiet = "p:coucou@paniers.example"
        #expect(!box.shown.contains { $0.key == quiet })
        // J'écris à quelqu'un : la discussion entre dans la vue sans rien relire.
        func write(to email: String) async {
            let model = box.composers[box.compose()]!
            (model.typedTo, model.subject, model.text) = (email, "Alors ?", "Tu viens ?")
            let (view, filter) = (box.view, box.criteria)
            #expect(await model.send())
            // Un nouveau message ramène à la boîte : on revient à la liste d'avant.
            box.setView(view)
            box.filter(filter)
            box.close()
        }
        await write(to: String(quiet.dropFirst(2)))
        try await wait("envoyé") { box.outbox.isEmpty && box.shown.contains { $0.key == quiet } }

        // Léa attend ma réponse. Je lui écris dans un autre sujet, puis elle répond.
        box.setView("INBOX")
        box.filter(Criteria { $0.turn = .answer })
        try await wait("à répondre") { box.status == .ready && box.shown.contains { $0.key == lea } }
        await write(to: String(lea.dropFirst(2)))
        try await wait("plus rien à répondre") { box.outbox.isEmpty && !box.shown.contains { $0.key == lea } }
        try await Task.sleep(for: .milliseconds(1600))
        await box.sync()
        try await wait("répondu") { box.shown.contains { $0.key == lea } }

        // Archiver depuis une vue ne range que les sujets qu'elle montre.
        box.setView("INBOX")
        box.filter(Criteria { $0.unread = true })
        try await wait("lue") { box.status == .ready }
        let one = try #require(box.shown.first { $0.key == lea } ?? box.shown.first)
        #expect(box.scope(one).allSatisfy { thread in thread.messages.contains { $0.has("UNREAD") } })
    }

    @Test func becomesAView() async throws {
        let box = try await open()
        box.split(true)
        box.setView("INBOX", .news)
        box.filter(Criteria { $0.unread = true })
        #expect(box.draftView.criteria == Criteria { ($0.unread, $0.kind) = (true, .channel) } && box.draftView.scope == "INBOX")
        let shown = Set(box.shown.map(\.key))
        box.save(SavedView(name: "V", scope: box.draftView.scope, criteria: box.draftView.criteria))
        try await wait("même liste") { box.status == .ready && Set(box.shown.map(\.key)) == shown }
        box.setView("STARRED")
        #expect(box.draftView.scope == "ALL" && box.draftView.criteria.starred)
        box.searchText = "gîte"
        try await wait("trouvé") { box.isSearching && box.status == .ready && !box.shown.isEmpty }
        #expect(box.criteria.isEmpty && box.draftView.criteria == Criteria { $0.words = "gîte" } && box.draftView.scope == "ALL")

        let view = SavedView(scope: "ALL", criteria: Criteria { $0.files = true })
        await box.look(view)
        #expect(box.found(view)?.isReady == true && box.found(view)!.count > 0)
        box.stopLooking()
        #expect(box.found(view) == nil)
    }
}
