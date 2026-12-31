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
    var box: Mailbox
    /// Par-dessus la liste, dans une fenêtre étroite.
    var isDrawer = false
    @State private var hovered: String?
    @State private var shuffle = Shuffle()
    @FocusState private var focused: Bool
    private static let home = "HOME"
    private var selected: String? { box.isHome ? Self.home : box.isSearching ? nil : box.splits ? box.shelf.sidebarID : box.view }

    var body: some View {
        VStack(spacing: 0) {
            top
            list
            footer
        }
        .foregroundStyle(Color.primary)
        .padding(.bottom, 8)
        // La discussion a son propre papier. La barre reste neutre, même dans le tiroir.
        .background {
            SideStyle.background.ignoresSafeArea()
                .shadow(color: .black.opacity(isDrawer ? 0.22 : 0), radius: 16, x: 4)
        }
    }

    private var list: some View {
        List(selection: Binding { selected } set: { if let view = $0 { show(view) } }) {
            // Ce qui sert tous les jours. Vides ou pas, ces lignes restent : une qui apparaît ferait descendre les autres sous la souris.
            ForEach(box.sideLines.filter { $0 != .todos && $0 != .contacts }, id: \.self) { line($0) }
            ForEach(box.sideGroups, id: \.self) { group($0) }
        }
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first, ids.count == 1 { EntryList(groups: entries(id)) }
        }
        .listStyle(.sidebar).scrollContentBackground(.hidden).scrollIndicators(.never).focused($focused)
        .onKeyPress(keys: [.leftArrow, .rightArrow]) { key in
            box.expandCurrent(key.key == .rightArrow) ? .handled : .ignored
        }
        .shuffles(shuffle)
        // Une ligne à moitié cachée s'efface au lieu d'être tranchée.
        .mask { VStack(spacing: 0) { Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 18) } }
    }

    @ViewBuilder private func line(_ line: SideLine) -> some View {
        switch line {
        case .home:
            row(Self.home, "Aujourd’hui", count: 0) { icon("sun.max") }.modifier(moves(.line, line.rawValue, "Aujourd’hui"))
                // Déjà choisie, la ligne ne dit plus rien à la liste : un clic doit pourtant refermer la discussion.
                .contentShape(.rect).onTapGesture { box.goHome(); app.showsDrawer = false }
        case .inbox: row(Folder.inbox.rawValue, Folder.inbox.title, count: box.unread(Folder.inbox.rawValue), more: box.preferences.splitsInbox && box.waitsForMore, loud: true) { icon(Folder.inbox.symbol) }.modifier(moves(.line, line.rawValue, Folder.inbox.title))
        case .starred: row(line.rawValue, Folder.starred.title, count: 0) { icon(Folder.starred.symbol) }.modifier(moves(.line, line.rawValue, Folder.starred.title))
        case .todos: row(Folder.todos.rawValue, Folder.todos.title, count: box.dueTodos.count) { icon(Folder.todos.symbol) }.modifier(moves(.line, line.rawValue, Folder.todos.title))
        case .contacts: row(Folder.contacts.rawValue, Folder.contacts.title, count: 0) { icon(Folder.contacts.symbol) }.modifier(moves(.line, line.rawValue, Folder.contacts.title))
        case .news: news
        }
    }

    @ViewBuilder private func group(_ group: SideGroup) -> some View {
        switch group {
        case .folders:
            Section {
                ForEach(box.shown(box.sideFolders, in: .folders) { $0.rawValue == selected }, id: \.rawValue) { folder in
                    row(folder.rawValue, folder.title, count: folder == .draft ? box.draftCount : folder == .trash || folder == .sent ? 0 : box.unread(folder.rawValue)) { icon(folder.symbol) }.modifier(moves(.folder, folder.rawValue, folder.title))
                }
            } header: { heading(.folders, "Dossiers", folds: box.folds(box.sideFolders) { $0.rawValue == selected }) }
        case .views where !box.views.isEmpty:
            Section {
                ForEach(box.shown(box.views, in: .views) { $0.id == selected }) { view in
                    let count = box.viewCounts[view.id]
                    row(view.id, view.name, count: count?.count ?? 0, more: count?.more ?? false) { icon(view.symbol) }.modifier(moves(.view, view.id, view.name)).tip("\(view.name) : \(view.criteria.parts(box.labels).map(\.text).joined(separator: ", "))")
                }
            } header: { heading(.views, "Vues", folds: box.folds(box.views) { $0.id == selected }) { headingButton("Nouvelle vue…", "plus") { app.newView() } } }
        case .labels:
            let rows = box.labelRows
            Section {
                ForEach(box.shown(rows, in: .labels) { $0.id == selected }) { labelRow($0, rows) }
            } header: { heading(.labels, "Libellés", folds: box.folds(rows) { $0.id == selected }) { headingButton("Gérer les libellés", "slider.horizontal.3") { app.settings(.labels) } } }
        default: EmptyView()
        }
    }
    private func moves(_ kind: SideItem.Kind, _ id: String, _ title: String, _ rows: [LabelRow] = []) -> Movable {
        Movable(box: box, shuffle: shuffle, item: SideItem(kind, id), title: title, rows: rows, tint: .primary)
    }

    private func show(_ view: String) {
        if view == Self.home { box.goHome() }
        else if let shelf = Shelf.allCases.first(where: { $0.sidebarID == view }) { box.setView("INBOX", shelf) }
        else { box.setView(view) }
    }

    private func icon(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: 14 * SideStyle.scale)) }

    /// Notifications, et sous elle les catégories choisies dans les réglages.
    @ViewBuilder private var news: some View {
        let shelves = box.sideShelves, folded = box.isFolded(.news)
        if shelves.count > 1 {
            let title = Shelf.news.title
            foldable(row(Shelf.news.sidebarID, title, count: box.foldedNews, more: box.waitsForMore, folds: true) { icon(Shelf.news.symbol) }, isFolded: folded, folds: box.folds(Array(shelves.dropFirst())) { $0.sidebarID == selected },
                     hint: "\(folded ? "Déplier" : "Replier") les autres catégories", moves: moves(.line, SideLine.news.rawValue, title), open: { box.setView("INBOX", .news) }, toggle: { box.toggle(.news) })
            ForEach(box.shown(Array(shelves.dropFirst()), in: .news) { $0.sidebarID == selected }, id: \.self) { shelf in
                row(shelf.sidebarID, shelf.title, count: box.unread(Folder.inbox.rawValue, shelf), more: box.waitsForMore) { icon(shelf.symbol) }.padding(.leading, 14).modifier(moves(.shelf, shelf.rawValue, shelf.title))
            }
        } else if let shelf = shelves.first {
            row(shelf.sidebarID, shelf.title, count: box.unread(Folder.inbox.rawValue, shelf), more: box.waitsForMore) { icon(shelf.symbol) }.modifier(moves(.line, SideLine.news.rawValue, shelf.title))
        }
    }

    @ViewBuilder private func labelRow(_ item: LabelRow, _ rows: [LabelRow]) -> some View {
        // Replié, le groupe ne montre qu'une ligne : rien où la déplacer.
        let moves = moves(.label, item.id, item.title, box.isFolded(.labels) ? [] : rows)
        let unread = item.label.unread > 0 ? plural(item.label.unread, "non lu", "non lus") : ""
        let line = row(item.id, item.title, count: 0, folds: item.hasChildren && !box.isFolded(.labels)) {
            RoundedRectangle(cornerRadius: 1)
                .fill(Color(nsColor: NSColor(hex: item.label.shownColor.backgroundColor) ?? .gray))
                .frame(width: 3, height: 12 * SideStyle.scale)
                .accessibilityHidden(true)
        }
            .padding(.leading, CGFloat(min(item.depth, 4)) * 14)
            .tip(item.label.name + (unread.isEmpty ? "" : " · " + unread))
            .accessibilityValue(unread)
        // Groupe replié, il ne reste que cette ligne : rien à déplier dessous.
        if item.hasChildren, !box.isFolded(.labels) {
            foldable(line, isFolded: item.folded, hint: "\(item.folded ? "Déplier" : "Replier") les sous-libellés de \(item.title)", moves: moves, open: { box.setView(item.id) }, toggle: { box.toggleLabel(item.id) })
        } else { line.modifier(moves) }
    }

    /// Un clic ouvre la ligne et montre ce qu'elle contient. Le chevron seul permet de regarder dedans sans quitter la discussion.
    private func foldable(_ line: some View, isFolded: Bool, folds: Bool = true, hint: String, moves: Movable, open: @escaping () -> Void, toggle: @escaping () -> Void) -> some View {
        line.padding(.trailing, 25).contentShape(.rect).modifier(moves)
            .onTapGesture { open(); toggle() }
            .accessibilityAction(named: Text(hint), toggle)
            .overlay(alignment: .trailing) {
                Button(action: toggle) {
                    SideChevron(isFolded: isFolded).frame(width: 22, height: 22).contentShape(.rect)
                }.buttonStyle(.pliTouch).foregroundStyle(Color.secondary).tip(hint).accessibilityLabel(hint).opacity(folds ? 1 : 0).disabled(!folds).accessibilityHidden(!folds)
            }
    }
    /// Le titre d'un groupe. Quand il cache ou montre quelque chose, il se clique ; sinon, c'est un simple titre.
    private func heading(_ group: SideGroup, _ title: String, folds: Bool, @ViewBuilder _ action: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 0) {
            SideTitle(title: title, isFolded: box.isFolded(group), folds: folds) { box.toggle(group) }
                .buttonStyle(group == .views ? .pliTouch(8) : .pliTouch(8, veil: 0))
            action()
        }.foregroundStyle(Color.secondary).modifier(moves(.group, group.rawValue, title)).padding(.vertical, -3).padding(.trailing, 8)
    }
    private func headingButton(_ help: String, _ symbol: String, _ run: @escaping () -> Void) -> some View {
        Button(action: run) { Image(systemName: symbol).frame(width: 26, height: 24).contentShape(.rect) }.buttonStyle(.pliTouch).tip(help).accessibilityLabel(help)
    }
    private func entries(_ id: String) -> [[Entry]] {
        if let view = box.views.first(where: { $0.id == id }) {
            return [[Entry("Modifier la vue…", "slider.horizontal.3") { app.edit(view) }], [Entry("Supprimer la vue", "trash", destructive: true) { box.remove(view) }]]
        }
        guard let label = box.labels.first(where: { $0.id == id && $0.isUser }) else { return [] }
        return [[Entry("Nouvelle vue…", "plus") { app.newView(SavedView(scope: label.id)) }, Entry("Gérer les libellés…", "tag") { app.settings(.labels) }]]
    }

    private func row(_ id: String, _ title: String, count: Int, more: Bool = false, loud: Bool = false, folds: Bool = false, @ViewBuilder icon: () -> some View) -> some View {
        let active = id == selected, scale = SideStyle.scale
        return HStack(spacing: 9) {
            icon().frame(width: 18)
            Text(title).font(.pli(14 * scale, active ? 600 : 400)).lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 { Text("\(count)\(more ? "+" : "")").font(.pli(12 * scale, loud ? 600 : 400)).monospacedDigit().foregroundStyle(loud ? SideStyle.signal : Color.secondary) }
        }
        .foregroundStyle(Color.primary.opacity(active || Look.shared.isFirm ? 1 : 0.84))
        .frame(height: SideStyle.height - 8).background(NoSystemSelection()).tag(id)
        .pointed { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
        .listRowBackground(SideHighlight(active: active, key: id, hasKeys: active && NSApp.isFullKeyboardAccessEnabled && focused, hovered: $hovered))
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(count > 0 ? (id == "DRAFT" ? plural(count, "brouillon") : id == "TODOS" ? plural(count, "tâche") : (more ? "au moins " : "") + plural(count, "non lu", "non lus")) : "")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { show(id) }
        // Dans le tiroir, la ligne déjà ouverte ne change rien à l'écran : la choisir referme quand même.
        .contentShape(.rect).gesture(TapGesture().onEnded { app.showsDrawer = false }, including: isDrawer && active && !folds && id != Self.home ? .all : .subviews)
    }

    private var top: some View {
        VStack(spacing: 10) {
            Button { app.showsDrawer = false; app.write() } label: {
                SideCommand(title: app.writesTodo ? "Nouvelle tâche" : "Écrire", symbol: app.writesTodo ? "plus" : "square.and.pencil", detail: "⌘N", marked: !app.writesTodo)
            }
            .buttonStyle(.pliTouch(6, veil: 0.06))
            .tip(app.writesTodo ? "Nouvelle tâche (⌘N)" : "Nouveau message (⌘N)")
            Divider().padding(.horizontal, 8)
        }.padding(.horizontal, 10).padding(.top, 8).padding(.bottom, 6)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            Divider().padding(.horizontal, 8)
            SortCall(box: box)
            if Updates.shared.isReady {
                Button { Updates.shared.act() } label: { SideCommand(title: "Mettre à jour", symbol: "arrow.down.circle") }
                    .buttonStyle(.pliTouch(6, veil: 0.06)).tip("Une nouvelle version est prête : Pli se relance avec. Sinon, elle s’installera quand tu quitteras.")
            }
            Divider().padding(.horizontal, 8)
            account
        }.padding(.horizontal, 10)
    }

    private var account: some View {
        let demo = app.session.isPresentation
        let name = box.me.name.isEmpty ? box.me.email : box.me.name
        let subtitle = demo ? "Mode démo" : box.me.demo ? "Démonstration" : box.me.name.isEmpty ? "" : box.me.email
        return Menu {
            Button("Réglages…", systemImage: "gearshape") { app.showsDrawer = false; app.settings(.general) }
            if box.me.demo && !demo {
                Button("Continuité avec l’iPhone…", systemImage: "iphone") { app.showsDrawer = false; app.settings(.general) }
            }
            Divider()
            Button("Toutes les tâches", systemImage: Folder.todos.symbol) { box.setView(Folder.todos.rawValue); app.showsDrawer = false }
            Button("Contacts", systemImage: Folder.contacts.symbol) { box.setView(Folder.contacts.rawValue); app.showsDrawer = false }
            if demo {
                Divider()
                Button("Recevoir un message", systemImage: "envelope.badge") {
                    app.showsDrawer = false
                    Task { await app.session.receiveExample() }
                }.disabled(!box.isConfirmed)
                Button("Réinitialiser la démo…", systemImage: "arrow.counterclockwise") { app.restartDemo() }
            }
        } label: {
            HStack(spacing: 9) {
                Avatar(kind: .person, people: [Address(name: box.me.name, email: box.me.email)], size: 30).environment(\.trustsSenders, true)
                VStack(alignment: .leading, spacing: 1) {
                    Text(name).font(.pli(13 * SideStyle.scale, 600)).lineLimit(1)
                    if !subtitle.isEmpty {
                        Text(subtitle).font(.pli(11.5 * SideStyle.scale)).foregroundStyle(Color.secondary).lineLimit(1).truncationMode(.middle)
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "ellipsis").font(.system(size: 14)).foregroundStyle(Color.secondary)
            }.padding(.horizontal, 7).frame(height: 40 * SideStyle.scale).contentShape(.rect)
        }.menuStyle(.button).buttonStyle(.pliTouch(6, veil: 0.06)).menuIndicator(.hidden)
            .accessibilityLabel("\(name), compte et réglages").accessibilityValue(subtitle)
            .tip(demo ? "Réglages (⌘,) et commandes de la démo" : "Compte et réglages (⌘,)")
    }
}

/// La barre suit la taille de texte et l'apparence du Mac, indépendamment des réglages de la discussion.
@MainActor private enum SideStyle {
    static let background = Theme.color(.init(0.96, 0.003, 260), .init(0.113, 0.006, 260))
    static let active = Theme.color(.init(0.888, 0.006, 260), .init(0.243, 0.019, 262))
    static let signal = Theme.color(.init(0.46, 0.11, 80), .init(0.86, 0.15, 92))
    static var scale: CGFloat { max(1, Look.shared.scale) }
    static var height: CGFloat { 34 * scale }
}

/// Les commandes suivent les mêmes alignements que les destinations de la liste.
struct SideCommand: View {
    let title: String
    let symbol: String
    var detail = ""
    var marked = false
    var body: some View {
        let scale = SideStyle.scale
        HStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 14 * scale)).frame(width: 18)
                .foregroundStyle(marked ? SideStyle.signal : Color.primary.opacity(0.84))
            Text(title).font(.pli(14 * scale, 500)).lineLimit(1)
            if !detail.isEmpty {
                ViewThatFits(in: .horizontal) {
                    Text(detail).font(.pli(12 * scale)).monospacedDigit().foregroundStyle(Color.secondary).fixedSize()
                    Color.clear.frame(width: 0, height: 0)
                }.frame(maxWidth: .infinity, alignment: .trailing).layoutPriority(-1).accessibilityHidden(true)
            } else { Spacer(minLength: 0) }
        }.foregroundStyle(Color.primary).padding(.horizontal, 9).frame(height: SideStyle.height).contentShape(.rect)
    }
}

/// Le fond d'une ligne. Comparé ici, pas dans la barre : la souris ne redessine que des fonds.
private struct SideHighlight: View {
    var active: Bool
    var key: String
    var hasKeys = false
    @Binding var hovered: String?
    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 6, style: .continuous)
        shape.fill(active && !Look.shared.isFirm ? SideStyle.active : Color.primary.opacity(active ? 0.18 : hovered == key ? 0.06 : 0))
            .overlay { if hasKeys { shape.strokeBorder(Color.primary.opacity(0.8), lineWidth: 2) } }
            .padding(.horizontal, 10)
    }
}

private struct SideChevron: View {
    var isFolded: Bool
    var body: some View { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(isFolded ? 0 : 90)) }
}

/// Un titre qui replie son groupe. La flèche ne reste que s'il cache des lignes ; déplié, elle vient avec la souris, comme dans Mail et le Finder.
private struct SideTitle: View {
    var title: String
    var isFolded: Bool
    var folds: Bool
    var toggle: () -> Void
    @Environment(\.accessibilityReduceMotion) private var still
    @State private var over = false

    var body: some View {
        if folds {
            Button(action: toggle) { face.overlay(alignment: .trailing) { SideChevron(isFolded: isFolded).opacity(isFolded || over ? 1 : 0).offset(x: 17).accessibilityHidden(true) }.padding(.leading, 4).row }
                .padding(.leading, -4).pointed { over = $0 }
                .animation(still ? nil : .easeOut(duration: 0.14), value: over).animation(still ? nil : .snappy(duration: 0.18), value: isFolded)
                .tip(isFolded ? "Déplier \(title)" : "Replier \(title)").accessibilityLabel(title).accessibilityValue(isFolded ? "replié" : "déplié").accessibilityAddTraits(.isHeader)
        } else { face.row.accessibilityAddTraits(.isHeader) }
    }
    private var face: some View { Text(title).font(.pli(12 * SideStyle.scale, 600)) }
}
private extension View {
    var row: some View { frame(maxWidth: .infinity, alignment: .leading).frame(height: 24).contentShape(.rect) }
}
