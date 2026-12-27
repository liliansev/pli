import PliKit
import SwiftUI

extension Shelf {
    var symbol: String {
        switch self {
        case .people: "tray"
        case .news: "bell"
        case .social: "person.2"
        case .promotions: "megaphone"
        case .newsletters: "newspaper"
        }
    }

    fileprivate var sidebarID: String { self == .people ? "INBOX" : "INBOX/\(rawValue)" }
}

private extension Folder {
    var symbol: String {
        switch self {
        case .inbox: "tray"
        case .todos: "checklist"
        case .reminders: "clock"
        case .contacts: "person.crop.circle"
        case .starred: "star"
        case .sent: "paperplane"
        case .draft: "doc.text"
        case .archive: "archivebox"
        case .spam: "exclamationmark.shield"
        case .trash: "trash"
        }
    }
}

struct Sidebar: View {
    @Environment(AppModel.self) private var app
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    private var side: Theme.Side { .of(scheme) }
    private static let home = "HOME"
    private var selected: String? { box.isHome ? Self.home : box.isSearching ? nil : box.splits ? box.shelf.sidebarID : box.view }

    var body: some View {
        List(selection: Binding { selected } set: { view in
            guard let view else { return }
            if view == Self.home { box.goHome() }
            else if let shelf = Shelf.allCases.first(where: { $0.sidebarID == view }) { box.setView("INBOX", shelf) }
            else { box.setView(view) }
        }) {
            // Ce qui sert tous les jours. Vides ou pas, ces lignes restent : une qui apparaît ferait descendre les autres sous la souris.
            row(Self.home, "Accueil", count: 0) { icon("house") }
                // Déjà choisie, la ligne ne dit plus rien à la liste : un clic doit pourtant refermer la discussion.
                .contentShape(.rect).onTapGesture { box.goHome() }
            row(Folder.inbox.rawValue, Folder.inbox.title, count: box.unread(Folder.inbox.rawValue), more: box.preferences.splitsInbox && box.waitsForMore, loud: true) { icon(Folder.inbox.symbol) }
            row(Folder.todos.rawValue, Folder.todos.title, count: box.openTodos.count) { icon(Folder.todos.symbol) }
            row(Folder.reminders.rawValue, Folder.reminders.title, count: box.reminderCount) { icon(Folder.reminders.symbol) }
            row(Folder.contacts.rawValue, Folder.contacts.title, count: 0) { icon(Folder.contacts.symbol) }
            news
            Section {
                ForEach(box.shown(Folder.tidy, in: .folders) { $0.rawValue == selected }, id: \.rawValue) { folder in
                    row(folder.rawValue, folder.title, count: folder == .draft ? box.draftCount : folder == .trash || folder == .sent ? 0 : box.unread(folder.rawValue)) { icon(folder.symbol) }
                }
            } header: { heading(.folders, "Dossiers") }
            if !box.views.isEmpty {
                Section {
                    let views = box.shown(box.views, in: .views) { $0.id == selected }
                    ForEach(views) { view in
                        let count = box.viewCounts[view.id]
                        row(view.id, view.name, count: count?.count ?? 0, more: count?.more ?? false) { icon(view.symbol) }.help("\(view.name) : \(view.criteria.parts(box.labels).map(\.text).joined(separator: ", "))")
                    }.onMove { if !box.isFolded(.views) { box.moveViews($0, $1) } }
                } header: { heading(.views, "Vues") { headingButton("Nouvelle vue…", "plus") { app.newView() } } }
            }
            Section {
                ForEach(box.shown(box.labelRows, in: .labels) { $0.id == selected }) { labelRow($0) }
            } header: { heading(.labels, "Libellés") { headingButton("Gérer les libellés", "slider.horizontal.3") { app.settings(.labels) } } }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, ids.count == 1 { EntryList(groups: entries(id)) }
        }
        .listStyle(.sidebar).scrollContentBackground(.hidden).scrollIndicators(.never)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            box.expandCurrent(key.key == .rightArrow) ? .handled : .ignored
        }
        .safeAreaInset(edge: .top, spacing: 0) { top }
        .safeAreaInset(edge: .bottom, spacing: 0) { footer }
        .environment(\.colorScheme, .dark)
        .background { side.background.ignoresSafeArea() }
    }

    private func icon(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: 13)) }

    /// Notifications, et sous elle les catégories choisies dans les réglages.
    @ViewBuilder private var news: some View {
        let shelves = box.sideShelves, folded = box.isFolded(.news)
        if shelves.count > 1 {
            let title = Shelf.news.title
            foldable(row(Shelf.news.sidebarID, title, count: box.foldedNews, more: box.waitsForMore) { icon(Shelf.news.symbol) }, isFolded: folded,
                     hint: "\(folded ? "Déplier" : "Replier") les autres catégories", open: { box.setView("INBOX", .news) }, toggle: { box.toggle(.news) })
            ForEach(box.shown(Array(shelves.dropFirst()), in: .news) { $0.sidebarID == selected }, id: \.self) { shelf in
                row(shelf.sidebarID, shelf.title, count: box.unread(Folder.inbox.rawValue, shelf), more: box.waitsForMore) { icon(shelf.symbol) }.padding(.leading, 14)
            }
        } else if let shelf = shelves.first {
            row(shelf.sidebarID, shelf.title, count: box.unread(Folder.inbox.rawValue, shelf), more: box.waitsForMore) { icon(shelf.symbol) }
        }
    }

    @ViewBuilder private func labelRow(_ item: LabelRow) -> some View {
        let line = row(item.id, item.title, count: item.label.unread) { LabelDot(label: item.label) }
            .padding(.leading, CGFloat(min(item.depth, 4)) * 14)
            .help(item.label.name)
        // Groupe replié, il ne reste que cette ligne : rien à déplier dessous.
        if item.hasChildren, !box.isFolded(.labels) {
            foldable(line, isFolded: item.folded, hint: "\(item.folded ? "Déplier" : "Replier") les sous-libellés de \(item.title)", open: { box.setView(item.id) }, toggle: { box.toggleLabel(item.id) })
        } else { line }
    }

    /// Un clic ouvre la ligne et montre ce qu'elle contient. Le chevron seul permet de regarder dedans sans quitter la discussion.
    private func foldable(_ line: some View, isFolded: Bool, hint: String, open: @escaping () -> Void, toggle: @escaping () -> Void) -> some View {
        line.padding(.trailing, 22).contentShape(.rect)
            .onTapGesture { open(); toggle() }
            .accessibilityAction(named: Text(hint), toggle)
            .overlay(alignment: .trailing) {
                Button(action: toggle) {
                    chevron(isFolded).foregroundStyle(side.text).frame(width: 24, height: Look.shared.density.side).contentShape(.rect)
                }.buttonStyle(.plain).help(hint).accessibilityLabel(hint)
            }
    }
    private func chevron(_ isFolded: Bool) -> some View { Image(systemName: isFolded ? "chevron.right" : "chevron.down").font(.system(size: 10, weight: .semibold)) }

    /// Le titre d'un groupe le replie et le déplie.
    private func heading(_ group: SideGroup, _ title: String, @ViewBuilder _ action: () -> some View = { EmptyView() }) -> some View {
        let folded = box.isFolded(group)
        return HStack(spacing: 0) {
            Button { box.toggle(group) } label: {
                HStack(spacing: 5) { Text(title).font(.pli(11.5, 600)); chevron(folded).scaleEffect(0.85); Spacer(minLength: 0) }.frame(height: 24).contentShape(.rect)
            }.help(folded ? "Déplier \(title)" : "Replier \(title)").accessibilityLabel(title).accessibilityValue(folded ? "replié" : "déplié").accessibilityAddTraits(.isHeader)
            action()
        }.buttonStyle(.plain).foregroundStyle(side.text.opacity(0.75)).padding(.vertical, -3).padding(.trailing, 4)
    }
    private func headingButton(_ help: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol).frame(width: 26, height: 24).contentShape(.rect) }.help(help).accessibilityLabel(help)
    }
    private func entries(_ id: String) -> [[Entry]] {
        if let view = box.views.first(where: { $0.id == id }) {
            return [[Entry("Modifier la vue…", "slider.horizontal.3") { app.edit(view) }], [Entry("Supprimer la vue", "trash", destructive: true) { box.remove(view) }]]
        }
        guard let label = box.labels.first(where: { $0.id == id && $0.isUser }) else { return [] }
        return [[Entry("Nouvelle vue…", "plus") { app.newView(SavedView(scope: label.id)) }, Entry("Gérer les libellés…", "tag") { app.settings(.labels) }]]
    }

    private func row(_ id: String, _ title: String, count: Int, more: Bool = false, loud: Bool = false, @ViewBuilder icon: () -> some View) -> some View {
        let active = id == selected
        return HStack(spacing: 9) {
            icon().frame(width: 18)
            Text(title).font(.pli(13, active ? 600 : 500)).lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 { Text("\(count)\(more ? "+" : "")").font(.pli(11.5, loud ? 700 : 500)).monospacedDigit().foregroundStyle(loud ? Theme.signal : side.text.opacity(0.8)) }
        }
        .foregroundStyle(active ? .white : side.text).frame(height: Look.shared.density.side).background(NoSystemSelection()).tag(id)
        .listRowBackground(RoundedRectangle(cornerRadius: 8).fill(active ? side.accent : .clear).padding(.horizontal, 10))
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(count > 0 ? (id == "DRAFT" ? plural(count, "brouillon") : id == "TODOS" ? plural(count, "tâche") : id == "REMINDERS" ? plural(count, "discussion") : (more ? "au moins " : "") + plural(count, "non lu", "non lus")) : "")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
    }

    private var top: some View {
        Button { app.compose() } label: { Label("Écrire", systemImage: "square.and.pencil").font(.pli(13, 600)).frame(maxWidth: .infinity) }
            .buttonStyle(SideButton(side: side)).help("Nouveau message (⌘N)")
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10).background { side.background.ignoresSafeArea() }
    }

    private var footer: some View {
        VStack(spacing: 10) {
            // La seule chose qui appelle, toujours à l'écran : les libellés défilent au-dessus. Alignée sur les lignes de la liste.
            SortCall(box: box).padding(.horizontal, -2)
            if box.me.demo {
                Button { Task { await app.session.signOut() } } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Boîte de démonstration").font(.pli(12, 600)).foregroundStyle(.white)
                        Text("Quitter la démo").font(.pli(11.5)).foregroundStyle(side.text)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(side.accent.opacity(0.7), in: .rect(cornerRadius: 10)).contentShape(.rect)
                }.buttonStyle(.plain)
            }
            HStack(spacing: 9) {
                Avatar(kind: .person, people: [Address(name: box.me.name, email: box.me.email)], size: 26)
                VStack(alignment: .leading, spacing: 0) {
                    Text(box.me.name.isEmpty ? box.me.email : box.me.name).font(.pli(12.5, 600)).foregroundStyle(.white).lineLimit(1)
                    if !box.me.name.isEmpty { Text(box.me.email).font(.pli(11)).foregroundStyle(side.text.opacity(0.85)).lineLimit(1).truncationMode(.middle) }
                }
                Spacer(minLength: 0)
                Button { app.settings(.general) } label: { Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 26, height: 26).contentShape(.rect) }
                    .buttonStyle(.plain).foregroundStyle(side.text).help("Réglages (⌘,)").accessibilityLabel("Réglages")
            }
        }.padding(.horizontal, 12).padding(.vertical, 10).background { side.background.ignoresSafeArea() }
            // Un libellé à moitié caché s'efface au lieu d'être tranché.
            .overlay(alignment: .top) {
                LinearGradient(colors: [side.background.opacity(0), side.background], startPoint: .top, endPoint: .bottom)
                    .frame(height: 18).offset(y: -18).allowsHitTesting(false)
            }
    }
}

/// Un bouton posé sur l'encre de la barre latérale.
private struct SideButton: ButtonStyle {
    var side: Theme.Side
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, side: side) }
    private struct Face: View {
        let configuration: Configuration
        let side: Theme.Side
        @State private var over = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            configuration.label.foregroundStyle(.white).frame(height: 32).background(side.accent, in: shape)
                .overlay { shape.fill(.white.opacity(configuration.isPressed ? 0.12 : over ? 0.06 : 0)) }
                .contentShape(shape).contentShape(.focusEffect, shape).onHover { over = $0 }
        }
    }
}
