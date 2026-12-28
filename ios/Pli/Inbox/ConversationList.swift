import PliKit
import SwiftUI

/// Les discussions de la liste en cours, avec leurs gestes. Sert à Inbox, à ses dossiers et à la recherche.
struct ConversationList<Header: View>: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Ce qui défile au-dessus des discussions.
    @ViewBuilder var header: Header
    /// Une ligne qui part ou arrive se voit bouger ; une autre liste, elle, se pose d'un coup.
    @State private var settled = ""

    var body: some View {
        List {
            header.plainRow()
            if box.isDraftList { DraftRows(box: box) } else if box.shown.isEmpty { empty.plainRow() } else {
                ForEach(box.shown) { conversation in
                    Button { app.open(conversation.key) } label: { ConversationRow(box: box, conversation: conversation) }
                        .buttonStyle(.row).plainRow()
                        .swipeActions(edge: .trailing, allowsFullSwipe: true) { trailing(conversation) }
                        .swipeActions(edge: .leading, allowsFullSwipe: true) { leading(conversation) }
                        .contextMenu { ConversationMenu(box: box, conversation: conversation) }
                        .task { await box.prepare(conversation) }
                }
                if box.hasMore { more.plainRow() }
            }
        }
        .listStyle(.plain).environment(\.defaultMinListRowHeight, 0).scrollContentBackground(.hidden).background(Theme.background)
        .animation(settled == showing ? .snappy(duration: 0.25) : nil, value: box.isDraftList ? box.shownDrafts.map(\.id) : box.shown.map(\.key))
        .task(id: showing) { try? await Task.sleep(for: .milliseconds(300)); if !Task.isCancelled { settled = showing } }
        .refreshable { await box.refresh() }
    }
    private var showing: String { "\(box.view) \(box.shelf) \(box.searchText) \(box.isDraftList ? box.shownDrafts.isEmpty : box.shown.isEmpty)" }

    @ViewBuilder private var empty: some View {
        switch box.status {
        case .loading: RowSkeletons()
        case .failed(let text): EmptyState(title: "La liste ne se charge pas", text: text, action: "Réessayer") { Task { await box.refresh() } }.padding(.top, 90)
        case .ready:
            let words = emptiness
            EmptyState(title: words.title, text: words.text, isDone: box.view == Folder.inbox.rawValue && !box.isSearching).padding(.top, 90)
        }
    }
    private var emptiness: (title: String, text: String) {
        if box.isSearching { return ("Aucun résultat", "Essaie un nom, un mot du message ou une adresse.") }
        return switch Folder(rawValue: box.view) {
        case .inbox: box.shelf == .people ? ("Tout est trié", "Aucune discussion n’attend dans Inbox.") : ("Rien ici", "Aucun e-mail automatique n’attend.")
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
        if box.moreFailed { Button("Voir la suite") { Task { await box.loadMore(asked: true) } }.buttonStyle(.pli()).frame(maxWidth: .infinity).padding(.vertical, 20) }
        else { ProgressView().frame(maxWidth: .infinity).frame(height: 64).id(box.loaded).task { await box.loadMore() } }
    }

    @ViewBuilder private func trailing(_ conversation: Conversation) -> some View {
        if box.isElsewhere {
            Button(box.view == "SPAM" ? "Pas un spam" : "Restaurer", systemImage: "arrow.uturn.backward") { box.view == "SPAM" ? box.notSpam(box.scope(conversation)) : box.untrash(box.scope(conversation)) }.tint(Theme.primary)
        } else {
            if conversation.inInbox { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) }.tint(Theme.primary) }
            Button("Corbeille", systemImage: "trash") { box.dismiss([conversation], .trash) }.tint(Theme.destructive)
        }
    }
    @ViewBuilder private func leading(_ conversation: Conversation) -> some View {
        if !box.isElsewhere {
            Button("À faire", systemImage: "checklist") { app.plan(conversation) }.tint(Theme.primary)
            Button(conversation.unread > 0 ? "Lu" : "Non lu", systemImage: conversation.unread > 0 ? "envelope.open" : "envelope.badge") { box.toggleRead([conversation]) }.tint(Theme.muted)
        }
    }
}

extension View {
    /// Une ligne de liste sans marge, ni trait, ni fond du système.
    func plainRow() -> some View { listRowInsets(EdgeInsets()).listRowSeparator(.hidden).listRowBackground(Color.clear) }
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
            Button(box.view == "SPAM" ? "Pas un spam" : "Restaurer", systemImage: "arrow.uturn.backward") { leave(); box.view == "SPAM" ? box.notSpam(threads) : box.untrash(threads) }
        } else {
            Section {
                if !isOpen { Button("À faire…", systemImage: "checklist") { app.plan(conversation) } }
                if sorts { Button(conversation.unread > 0 && !isOpen ? "Marquer comme lu" : "Marquer comme non lu", systemImage: conversation.unread > 0 && !isOpen ? "envelope.open" : "envelope.badge") {
                    if isOpen { leave(); box.markUnread(conversation) } else { box.toggleRead([conversation]) }
                } }
                Button(stars ? "Retirer des favoris" : "Ajouter aux favoris", systemImage: stars ? "star.slash" : "star") {
                    if stars { box.change(messages: conversation.threads.flatMap(\.messages).filter { $0.has("STARRED") }.map(\.id), remove: ["STARRED"]) } else { box.star(conversation.last.id, true) }
                }
            }
            if sorts { Section {
                if !isOpen, conversation.inInbox { Button("Archiver", systemImage: "archivebox") { box.dismiss([conversation], .archive) } }
                if isOpen, !conversation.inInbox { Button("Remettre dans Inbox", systemImage: "tray.and.arrow.down") { box.unarchive(threads) } }
                Button("Signaler comme spam", systemImage: "exclamationmark.shield") { dismiss(.spam) }
                Button("Mettre à la corbeille", systemImage: "trash", role: .destructive) { dismiss(.trash) }
            } }
        }
    }
    private func leave() { if isOpen { app.opened = nil; box.close() } }
    private func dismiss(_ how: Mailbox.Dismissal) { isOpen ? app.file(conversation, how) : box.dismiss([conversation], how) }
}
