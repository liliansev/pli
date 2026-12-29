import PliKit
import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        ConversationList(box: box) { VStack(alignment: .leading, spacing: 0) { shelves; FilterChips(box: box) } }
            .navigationTitle(title)
            .onChange(of: "\(box.view) \(box.shelf)") { app.picked = nil }.onChange(of: box.criteria) { app.picked = nil }
            // Un nouveau message en tête : ses fichiers se demandent avec lui.
            .task(id: "\(box.shown.first?.last.id ?? "") \(box.isConfirmed) \(box.preferences.ignoresInvitations)") { if isInbox { await box.lookFiles() } }
            .toolbar { if let picked = app.picked {
                ToolbarItem(placement: .topBarLeading) { let isAll = box.shown.allSatisfy { picked[$0.key] != nil }; Button(isAll ? "Aucune" : "Toutes") { app.picked = isAll ? [:] : Dictionary(box.shown.map { ($0.key, picked[$0.key] ?? $0) }) { old, _ in old } }.font(.pli(15, 600)) }
                ToolbarItem(placement: .topBarTrailing) { Button("OK") { app.picked = nil }.font(.pli(15, 700)) }
            } else {
                ToolbarItem(placement: .topBarTrailing) { Button { app.showsFolders = true } label: { TopIcon("Dossiers et libellés", "folder") } }.sharedBackgroundVisibility(.hidden)
                if box.isOffline { ToolbarItem(placement: .topBarTrailing) { OfflineMark() } }
                else if box.isElsewhere, !box.shown.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Vider", action: empty).font(.pli(15, 600)) } }
                if box.canFilter {
                    let isOn = box.saved == nil ? !box.criteria.isEmpty : box.isChanged
                    ToolbarItem(placement: .topBarTrailing) { Button { app.panel = .filters } label: { TopIcon("Filtrer", isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") }.accessibilityValue(isOn ? "Un filtre est en place" : "") }.sharedBackgroundVisibility(.hidden)
                }
                if !box.isDraftList { ToolbarItem(placement: .topBarTrailing) { Menu { more } label: { TopIcon("Autres actions", "ellipsis") } }.sharedBackgroundVisibility(.hidden) }
            } }
            .alert("Renommer la vue", isPresented: $isNaming) {
                TextField("Nom", text: $name)
                Button("Renommer") { if var view = box.saved, !name.allSatisfy(\.isWhitespace) { view.name = name; box.save(view) } }
                Button("Annuler", role: .cancel) {}
            }
    }
    private var title: String {
        if let picked = app.picked { let count = box.shown.count { picked[$0.key] != nil }; return count == 0 ? "Sélectionner" : plural(count, "choisie") }
        return isInbox ? "Inbox" : box.title
    }
    @ViewBuilder private var more: some View {
        Button("Sélectionner", systemImage: "checkmark.circle") { app.picked = [:] }.disabled(box.shown.isEmpty)
        if isInbox {
            Section {
                Button("Faire le ménage…", systemImage: "sparkles") { app.panel = .clutter }
                Button("Repartir à neuf…", systemImage: "archivebox") { app.panel = .fresh }
            }
        }
        if let view = box.saved {
            Section {
                Button("Renommer la vue…", systemImage: "pencil") { name = view.name; isNaming = true }
                Button("Supprimer la vue", systemImage: "trash", role: .destructive) { box.remove(view) }
            }
        }
    }
    /// La corbeille ou les spams, effacés de Gmail pour de bon : c'est dit avant.
    private func empty() {
        let isTrash = box.view == Folder.trash.rawValue
        app.ask(isTrash ? "Vider la corbeille ?" : "Supprimer tous les spams ?", "Tous les messages de ce dossier seront effacés de Gmail. Impossible de revenir en arrière.", isTrash ? "Vider la corbeille" : "Supprimer les spams") { Task { await box.emptyFolder() } }
    }
    private var isInbox: Bool { box.view == Folder.inbox.rawValue }

    /// Tout Inbox, puis ses catégories. Le reste de Gmail est derrière le dossier, en haut.
    private var shelves: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if box.preferences.splitsInbox {
                    ForEach([.people] + box.sideShelves, id: \.self) { side in
                        choice(side == .people ? "Tous les mails" : side.title, count: box.unread(Folder.inbox.rawValue, side), isOn: isInbox && box.shelf == side) { box.setView(Folder.inbox.rawValue, side) }
                    }
                } else { choice("Tous les mails", count: box.unread(Folder.inbox.rawValue), isOn: isInbox) { box.setView(Folder.inbox.rawValue) } }
            }.padding(.bottom, 2)
        }.scrollIndicators(.hidden).contentMargins(.horizontal, 16, for: .scrollContent)
    }
    private func choice(_ title: String, count: Int, isOn: Bool, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { pill(title, count: isOn ? 0 : count, isOn: isOn) }.buttonStyle(.word).accessibilityAddTraits(isOn ? .isSelected : [])
    }
    private func pill(_ title: String, count: Int, isOn: Bool) -> some View {
        HStack(spacing: 6) {
            Text(title).font(.pli(14, 600))
            if count > 0 { Text(count > 99 ? "99+" : "\(count)").font(.pli(13, 600)).monospacedDigit().foregroundStyle(Theme.muted) }
        }
        .foregroundStyle(isOn ? Theme.onPrimary : Theme.foreground).padding(.horizontal, 13).padding(.vertical, 4).frame(minHeight: 32).pill(isOn ? Theme.primary : Theme.accent).frame(minHeight: 44).contentShape(.rect)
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
    var body: some View { Label("Hors connexion", systemImage: "wifi.slash").labelStyle(.titleAndIcon).font(.pli(12, 600)).foregroundStyle(Theme.muted).padding(.horizontal, 6) }
}
