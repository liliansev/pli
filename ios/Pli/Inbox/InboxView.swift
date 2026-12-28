import PliKit
import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox

    var body: some View {
        ConversationList(box: box) { shelves }
            .safeAreaInset(edge: .bottom, spacing: 0) { FloatingActions(box: box, sorts: isInbox) }
            .navigationTitle(isInbox ? "Inbox" : box.title)
            .toolbar {
                if box.isOffline { ToolbarItem(placement: .topBarTrailing) { OfflineMark() } }
                else if box.isElsewhere, !box.shown.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Vider", action: empty).font(.pli(16, 600)) } }
            }
    }
    /// La corbeille ou les spams, effacés de Gmail pour de bon : c'est dit avant.
    private func empty() {
        let isTrash = box.view == Folder.trash.rawValue
        app.ask(isTrash ? "Vider la corbeille ?" : "Supprimer tous les spams ?", "Tous les messages de ce dossier seront effacés de Gmail. Impossible de revenir en arrière.", isTrash ? "Vider la corbeille" : "Supprimer les spams") { Task { await box.emptyFolder() } }
    }
    private var isInbox: Bool { box.view == Folder.inbox.rawValue }

    /// Où regarder : les catégories de la boîte, puis le reste de Gmail derrière un seul bouton.
    private var shelves: some View {
        ScrollViewReader { reader in
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if box.preferences.splitsInbox {
                    ForEach(box.preferences.inboxShelves, id: \.self) { side in
                        choice(side == .people ? "Personnes" : side.title, count: box.unread(Folder.inbox.rawValue, side), isOn: isInbox && box.shelf == side) { box.setView(Folder.inbox.rawValue, side) }
                    }
                } else { choice("Inbox", count: box.unread(Folder.inbox.rawValue), isOn: isInbox) { box.setView(Folder.inbox.rawValue) } }
                folders.id("dossiers")
            }.padding(.vertical, 6)
        }.scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
        // Un nom de dossier plus long que « Dossiers » sortait de l'écran.
        .onChange(of: box.view, initial: true) { if !isInbox { Task { withAnimation(.snappy(duration: 0.25)) { reader.scrollTo("dossiers", anchor: .trailing) } } } }
        }
    }
    private var folders: some View {
        Menu {
            Section { ForEach([Folder.starred, .sent, .draft, .archive, .spam, .trash], id: \.self) { folder in item(folder.title, folder.symbol, folder.rawValue) } }
            let own = box.labels.filter(\.isUser)
            if !own.isEmpty { Section("Libellés") { ForEach(own) { item($0.name, "tag", $0.id) } } }
        } label: { pill(isInbox ? "Dossiers" : box.title, count: 0, isOn: !isInbox, symbol: "chevron.down") }
    }
    private func item(_ title: String, _ symbol: String, _ view: String) -> some View {
        Button(title, systemImage: box.view == view ? "checkmark" : symbol) { box.setView(view) }
    }
    private func choice(_ title: String, count: Int, isOn: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { pill(title, count: isOn ? 0 : count, isOn: isOn) }.buttonStyle(.word).accessibilityAddTraits(isOn ? .isSelected : [])
    }
    private func pill(_ title: String, count: Int, isOn: Bool, symbol: String? = nil) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.pli(15, 600))
            if count > 0 { Text(count > 99 ? "99+" : "\(count)").font(.pli(14, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
            if let symbol { Image(systemName: symbol).font(.system(size: 11, weight: .bold)) }
        }
        .foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).padding(.horizontal, 15).frame(height: 36).background(isOn ? Theme.primary : Theme.accent, in: .capsule).frame(minHeight: 44).contentShape(.rect)
    }
}

extension Folder {
    var symbol: String {
        switch self {
        case .inbox: "tray"; case .todos: "checklist"; case .contacts: "person.2"; case .starred: "star"; case .sent: "paperplane"
        case .draft: "doc.text"; case .archive: "archivebox"; case .spam: "exclamationmark.shield"; case .trash: "trash"
        }
    }
}

struct OfflineMark: View {
    var body: some View { Label("Hors connexion", systemImage: "wifi.slash").labelStyle(.titleAndIcon).font(.pli(13, 600)).foregroundStyle(Theme.muted).padding(.horizontal, 6) }
}

/// Sous le pouce : trier, et écrire. L'avis de la dernière action se pose juste au-dessus.
struct FloatingActions: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    var sorts = true

    var body: some View {
        VStack(spacing: 10) {
            NoticeBar(box: box)
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                if sorts, box.toSort.count > 0 {
                    Button { app.sort() } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "rectangle.stack").font(.system(size: 16, weight: .semibold))
                            Text("Faire le tri").font(.pli(16, 700))
                            Text(box.toSort.more ? "\(box.toSort.count)+" : "\(box.toSort.count)").font(.pli(15, 600)).monospacedDigit().opacity(0.7)
                        }.foregroundStyle(Theme.onSignal).padding(.horizontal, 20).frame(height: 52)
                    }
                    .buttonStyle(.plain).glassEffect(.regular.tint(Theme.signal).interactive(), in: .capsule)
                }
                Button { app.write() } label: { Image(systemName: "square.and.pencil").font(.system(size: 19, weight: .medium)).foregroundStyle(Theme.foreground).frame(width: 52, height: 52) }
                    .buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Nouveau message")
            }.padding(.horizontal, 16)
        }.padding(.bottom, 10)
    }
}
