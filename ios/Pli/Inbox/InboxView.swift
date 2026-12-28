import PliKit
import SwiftUI

struct InboxView: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    @State private var isNaming = false
    @State private var name = ""

    var body: some View {
        ConversationList(box: box) { VStack(alignment: .leading, spacing: 0) { shelves; FilterChips(box: box) } }
            .safeAreaInset(edge: .bottom, spacing: 0) { if let picked = app.picked { PickBar(box: box, picked: picked) } else { FloatingActions(box: box, sorts: isInbox) } }
            .toolbarVisibility(app.picked == nil ? .automatic : .hidden, for: .tabBar)
            .navigationTitle(title)
            .onChange(of: "\(box.view) \(box.shelf)") { app.picked = nil }.onChange(of: box.criteria) { app.picked = nil }
            // Un nouveau message en tête : ses fichiers se demandent avec lui.
            .task(id: "\(box.shown.first?.last.id ?? "") \(box.isConfirmed) \(box.preferences.ignoresInvitations)") { if isInbox { await box.lookFiles() } }
            .toolbar { if let picked = app.picked {
                ToolbarItem(placement: .topBarLeading) { let isAll = box.shown.allSatisfy { picked[$0.key] != nil }; Button(isAll ? "Aucune" : "Toutes") { app.picked = isAll ? [:] : Dictionary(box.shown.map { ($0.key, picked[$0.key] ?? $0) }) { old, _ in old } }.font(.pli(16, 600)) }
                ToolbarItem(placement: .topBarTrailing) { Button("OK") { app.picked = nil }.font(.pli(16, 700)) }
            } else {
                if box.isOffline { ToolbarItem(placement: .topBarTrailing) { OfflineMark() } }
                else if box.isElsewhere, !box.shown.isEmpty { ToolbarItem(placement: .topBarTrailing) { Button("Vider", action: empty).font(.pli(16, 600)) } }
                if box.canFilter {
                    let isOn = box.saved == nil ? !box.criteria.isEmpty : box.isChanged
                    ToolbarItem(placement: .topBarTrailing) { Button("Filtrer", systemImage: isOn ? "line.3.horizontal.decrease.circle.fill" : "line.3.horizontal.decrease") { app.panel = .filters }.accessibilityValue(isOn ? "Un filtre est en place" : "") }
                }
                if !box.isDraftList { ToolbarItem(placement: .topBarTrailing) { Menu("Autres actions", systemImage: "ellipsis") { more } } }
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

    /// Où regarder : les catégories de la boîte, puis le reste de Gmail derrière un seul bouton.
    private var shelves: some View {
        ScrollViewReader { reader in
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                if box.preferences.splitsInbox {
                    ForEach([.people] + box.sideShelves, id: \.self) { side in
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
        Button { app.showsFolders = true } label: { pill(isInbox ? "Dossiers" : box.title, count: 0, isOn: !isInbox, symbol: "chevron.down") }.buttonStyle(.word).accessibilityHint("Dossiers et libellés")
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
            HStack(spacing: 12) {
                Spacer(minLength: 0)
                if sorts, box.toSort.count > 0 {
                    FloatingButton(title: "Faire le tri", symbol: "rectangle.stack") { app.sort() }.accessibilityValue(box.toSort.more ? "Plus de \(box.toSort.count)" : "\(box.toSort.count)")
                }
                FloatingButton(title: "Nouveau message", symbol: "square.and.pencil", isMain: true) { app.write() }
            }.padding(.horizontal, 16)
        }.padding(.bottom, 10)
    }
}

/// Un rond sous le pouce, sans texte. Le jaune va à celui qui écrit, un seul par écran.
struct FloatingButton: View {
    var title: String
    var symbol: String
    var isMain = false
    var run: () -> Void

    var body: some View {
        Button(action: run) { Image(systemName: symbol).font(.system(size: 21, weight: isMain ? .semibold : .medium)).foregroundStyle(isMain ? Theme.onSignal : Theme.foreground).frame(width: 56, height: 56).contentShape(.circle) }
            .buttonStyle(.plain).glassEffect(isMain ? .regular.tint(Theme.signal).interactive() : .regular.interactive(), in: .circle)
            .accessibilityLabel(title).accessibilityShowsLargeContentViewer { Label(title, systemImage: symbol) }
    }
}
