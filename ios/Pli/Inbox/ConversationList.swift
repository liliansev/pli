import PliKit
import SwiftUI

/// Les discussions de la liste en cours, avec leurs gestes. Sert à Inbox, à ses dossiers et à la recherche.
struct ConversationList: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var files: [Piece] = []
    @State private var expandsFiles = false
    /// Les catégories sont calculées sur place à partir de la liste « Tous ».
    /// Une vérification en cours ne retire pas ce qu’on a déjà lu.
    @State private var inboxReadThrough = false
    /// Une ligne qui part ou arrive se voit bouger ; une autre liste, elle, se pose d'un coup.
    private struct ListContext: Equatable {
        let view: String
        let shelf: Shelf
        let search: String
        let criteria: Criteria
        let isEmpty: Bool
    }
    @State private var settled: ListContext?
    /// Pages lues d'affilée sans rien trouver à montrer. Au bout de quelques-unes, on ne lit pas toute la boîte pour rien : on demande.
    @State private var barren = 0
    private static let patience = 6
    /// La personne a demandé la suite : sa recherche passe devant les lectures de fond.
    @State private var asked = false

    var body: some View {
        FloatingList {
            if !files.isEmpty && app.picked == nil {
                let shownFiles = expandsFiles ? files : Array(files.prefix(3))
                Section {
                    HStack {
                        Text("Pièces jointes").font(.pli(15, 700)).accessibilityAddTraits(.isHeader)
                        Spacer()
                        if files.count > 3 {
                            Button(expandsFiles ? "Réduire" : "Tout voir") { expandsFiles.toggle() }.buttonStyle(.word).font(.pli(14, 600))
                        }
                    }.frame(minHeight: 40).padding(.horizontal, 14).cardRow()
                    ForEach(shownFiles) { piece in
                        FileRow(box: box, file: piece.file, author: displayName(piece.from) + " · " + Dates.list(piece.date))
                            .padding(.horizontal, 4).accessibilityHint("Ouvrir la pièce jointe")
                            .cardRow(isLast: piece.id == shownFiles.last?.id)
                    }
                }
            }
            if box.isDraftList { DraftRows(box: box) }
            else if box.shown.isEmpty {
                let status = listStatus
                if status == .loading || status == .ready && goesOn {
                    // La recherche laisse 320 ms entre la frappe et la requête.
                    // Laisser aussi le temps d’une réponse rapide évite de montrer la roue entre deux lettres.
                    ReadingProgress(delay: box.isSearching ? .milliseconds(600) : .milliseconds(260))
                        .accessibilityLabel("Chargement des discussions")
                        .frame(maxWidth: .infinity).padding(.top, 90).plainRow()
                        .task(id: status == .ready ? box.loaded : nil) {
                            if box.status == .ready, goesOn { await seek() }
                        }
                } else if files.isEmpty || status != .ready { empty(status).plainRow() }
            } else {
                if box.isElsewhere, !app.session.isPresentation { Section { Text("Gmail efface ces e-mails au bout de 30 jours.").font(.pli(13)).foregroundStyle(Theme.muted).padding(.horizontal, 14).plainRow() } }
                Section { ForEach(box.shown) { conversation in
                    let isPicked = app.picked.map { $0[conversation.key] != nil }
                    Button { if app.picked == nil { app.open(conversation.key) } else { pick(conversation) } } label: { ConversationRow(box: box, conversation: conversation, isPicked: isPicked) }
                        .buttonStyle(.row).pickable(isPicked, isOn: app.canPick) { pick(conversation) }
                        .cardRow(isFirst: conversation.key == box.shown.first?.key, isLast: conversation.key == box.shown.last?.key)
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) { trailing(conversation) }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) { leading(conversation) }
                        .contextMenu { ConversationMenu(box: box, conversation: conversation) }
                        .task { await box.prepare(conversation) }
                } }
                if box.hasMore { Section { more.plainRow() } }
            }
        }
        // La suite qui se coche toute seule ne fait pas vibrer l'iPhone à chaque page.
        .sensoryFeedback(trigger: app.pickedDrafts?.count ?? app.picked?.count) { _, _ in app.reach == .reading ? nil : .selection }
        .motion(settled == showing ? .snappy(duration: 0.25) : nil, value: box.isDraftList ? box.shownDrafts.map(\.id) : box.shown.map(\.key))
        // Un brouillon gardé sur l'iPhone faute de réseau change de nom quand Gmail le reçoit : il reste coché.
        .onChange(of: box.isDraftList ? box.shownDrafts.map(\.id) : []) { if let picked = app.pickedDrafts { app.pickedDrafts = Set(picked.map(box.draftName)) } }
        .onChange(of: showing) { (barren, asked) = (0, false) }
        .onChange(of: inboxResult, initial: true) { if let inboxResult { inboxReadThrough = inboxResult } }
        .onChange(of: box.searchText) { expandsFiles = false }
        .task(id: showing) {
            settled = nil
            do { try await Task.sleep(for: .milliseconds(300)) } catch { return }
            settled = showing
        }
        // Relire la première page oublierait les suivantes : ce qu'on vient de cocher jusqu'au bout reste là.
        .refreshable { if app.reach == nil { await box.refresh() } }
    }
    private var goesOn: Bool { box.hasMore && !box.moreFailed && barren < Self.patience }
    private func seek() async {
        let before = box.shown.count, context = showing
        await box.loadMore(asked: asked)
        guard context == showing else { return }
        if box.shown.count > before { (barren, asked) = (0, false) } else { barren += 1 }
    }
    private func goOn() {
        (barren, asked) = (0, true)
        if box.moreFailed { Task { await seek() } }
    }
    private var showing: ListContext {
        ListContext(view: box.view, shelf: box.shelf, search: box.search, criteria: box.criteria,
                    isEmpty: box.isDraftList ? box.shownDrafts.isEmpty : box.shown.isEmpty)
    }

    private var isInbox: Bool { box.view == Folder.inbox.rawValue && !box.isSearching }
    /// Seule une lecture réussie de « Tous », jusqu’à la dernière page, permet de
    /// conclure qu’une catégorie est vide avant la réponse du serveur.
    private var inboxResult: Bool? {
        guard isInbox, !box.toSort.more else { return false }
        guard box.criteria.isEmpty, !box.splits, box.status != .loading else { return nil }
        return box.status == .ready && !box.hasMore
    }
    /// Pendant une actualisation, conserver le résultat vide de cette même liste.
    /// Une nouvelle recherche ou un nouveau dossier repart de zéro.
    private var listStatus: LoadStatus {
        guard box.status == .loading, !box.hasMore else { return box.status }
        if box.loaded > 0 { return .ready }
        if isInbox, box.visibleCriteria.isEmpty, inboxReadThrough, !box.toSort.more { return .ready }
        return .loading
    }

    private func pick(_ conversation: Conversation) {
        var picked = app.picked ?? [:]
        if picked.removeValue(forKey: conversation.key) == nil { picked[conversation.key] = conversation }
        app.picked = picked
    }

    @ViewBuilder private func empty(_ status: LoadStatus) -> some View {
        switch status {
        case .loading: EmptyView()
        case .failed(let text): EmptyState(title: "La liste ne se charge pas", text: text, action: "Réessayer") { Task { await box.refresh() } }.padding(.top, 90)
        case .ready where box.hasMore:
            // Tout n'est pas lu : on ne peut pas dire qu'il n'y a rien.
            EmptyState(title: box.moreFailed ? "La recherche s’est arrêtée" : "Pas encore trouvé", text: box.moreFailed ? "Gmail n’a pas répondu. Ce qui est déjà lu est gardé." : "Rien dans les messages les plus récents. Pli peut continuer plus loin.", action: box.moreFailed ? "Réessayer" : "Chercher plus loin", run: goOn)
                .padding(.top, box.criteria.isEmpty ? 90 : 56)
        case .ready where isInbox && box.visibleCriteria.isEmpty:
            let title = box.toSort.count > 0 || box.toSort.more ? "Catégorie vide" : "Tout est trié"
            EmptyState(title: title, text: "Aucune discussion n’attend ici.", isDone: true).padding(.top, 90)
        case .ready:
            let words = emptiness
            EmptyState(title: words.title, text: words.text)
                // Assez haut pour se lire au-dessus de la feuille des filtres.
                .padding(.top, box.criteria.isEmpty ? 90 : 56)
        }
    }
    private var emptiness: (title: String, text: String) {
        if !box.criteria.isEmpty { return ("Rien ne correspond", "Retire un filtre pour en voir plus.") }
        if box.isSearching { return ("Aucun résultat", "Essaie un nom, un mot du message ou une adresse.") }
        return switch Folder(rawValue: box.view) {
        case .starred: ("Aucun favori", "")
        case .sent: ("Aucun message envoyé", "")
        case .archive: ("Aucune archive", "")
        case .spam: ("Aucun spam", "")
        case .trash: ("La corbeille est vide", "")
        default: ("Rien ici", "")
        }
    }

    /// La suite arrive en faisant défiler. Si elle n'arrive pas, on la redemande.
    @ViewBuilder private var more: some View {
        if goesOn { ReadingProgress().frame(maxWidth: .infinity).frame(height: 64).task(id: box.loaded) { await seek() } }
        else { Button("Voir la suite", action: goOn).buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 20) }
    }

    @ViewBuilder private func trailing(_ conversation: Conversation) -> some View {
        if box.isElsewhere {
            Button(box.rescueTitle, systemImage: "arrow.uturn.backward") { box.rescue(box.scope(conversation)) }.tint(Theme.swipe)
        } else if isInbox {
            swipe(app.inboxSwipes.left, conversation)
            if let extra = app.inboxSwipes.leftExtra { swipe(extra, conversation) }
        } else {
            if conversation.inInbox { swipe(.archive, conversation) }
            swipe(.trash, conversation)
        }
    }
    @ViewBuilder private func leading(_ conversation: Conversation) -> some View {
        if isInbox {
            swipe(app.inboxSwipes.right, conversation)
            if let extra = app.inboxSwipes.rightExtra { swipe(extra, conversation) }
        } else if !box.isElsewhere {
            swipe(.todo, conversation)
            swipe(.read, conversation)
        }
    }
    @ViewBuilder private func swipe(_ action: InboxSwipes.Action, _ conversation: Conversation) -> some View {
        switch action {
        case .archive:
            Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.tint(Theme.swipe)
        case .todo:
            Button("À faire", systemImage: "checklist") { app.plan(conversation) }.tint(Theme.swipe)
        case .read:
            Button(conversation.unread > 0 ? "Lu" : "Non lu", systemImage: conversation.unread > 0 ? "envelope.open" : "envelope.badge") { box.mark([conversation], read: conversation.unread > 0) }.tint(Theme.swipeQuiet)
        case .trash:
            Button("Corbeille", systemImage: "trash") { box.dismiss([conversation], .trash) }.tint(Theme.swipeDanger)
        }
    }
}

/// Les actions d'une discussion, au même endroit partout : appui long dans une liste, menu en haut de la discussion.
struct ConversationMenu: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var conversation: Conversation
    /// Dans la discussion ouverte, ranger ramène à la liste.
    var isOpen = false

    var body: some View {
        let threads = box.scope(conversation), stars = conversation.starred
        // Ouverte sans être dans la liste, une discussion archivée n'a rien à ranger ici.
        let sorts = !threads.isEmpty
        if box.isDirectory, let contact = box.directory.first(where: { $0.id == conversation.key }) { ContactMenu(box: box, contact: contact) }
        else if box.isElsewhere {
            Button(box.rescueTitle, systemImage: "arrow.uturn.backward") { leave(); box.rescue(threads) }
        } else {
            Section {
                if !isOpen { Button("À faire…", systemImage: "checklist") { app.plan(conversation) } }
                let waits = conversation.unread > 0 && !isOpen
                if sorts { Button(waits ? "Marquer comme lu" : "Marquer comme non lu", systemImage: waits ? "envelope.open" : "envelope.badge") { leave(); box.mark([conversation], read: waits) } }
                Button(stars ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: stars ? "star.slash" : "star") {
                    if stars { box.change(messages: conversation.threads.flatMap(\.messages).filter { $0.has("STARRED") }.map(\.id), remove: ["STARRED"]) } else { box.star(conversation.last.id, true) }
                }
            }
            Section {
                Button("Libellés…", systemImage: "tag") { app.panel = .labels([conversation]) }
                RuleMenu(people: conversation.people)
                if !isOpen, app.canPick { Button("Sélectionner", systemImage: "checkmark.circle") { app.picked = [conversation.key: conversation] } }
            }
            if sorts { Section {
                if !isOpen, conversation.inInbox { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) } }
                if isOpen, !conversation.inInbox { Button("Remettre dans Inbox", systemImage: "tray.and.arrow.down") { box.unarchive(threads) } }
                Button("Signaler comme spam", systemImage: "exclamationmark.shield") { dismiss(.spam) }
                Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { dismiss(.trash) }.tint(.red)
            } }
        }
    }
    private func leave() { if isOpen { app.opened = nil; box.close() } }
    private func dismiss(_ how: Mailbox.Dismissal) { isOpen ? app.file(conversation, how) : box.dismiss([conversation], how) }
}
