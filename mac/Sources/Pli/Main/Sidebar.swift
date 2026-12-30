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
    @Environment(\.colorScheme) private var scheme
    var box: Mailbox
    /// Par-dessus la liste, dans une fenêtre étroite : il n'y a pas de fond à montrer autour.
    var isDrawer = false
    @State private var hovered: String?
    @State private var shuffle = Shuffle()
    @FocusState private var focused: Bool
    /// En clair, le verre adoucit le bleu : le texte s'éclaircit d'autant.
    private var side: Theme.Side {
        let side = Theme.Side.of(scheme)
        return scheme == .light && Sheer.isOn ? .init(background: side.background, text: .white.opacity(0.94), accent: side.accent, lining: side.lining) : side
    }
    private static let home = "HOME"
    private var selected: String? { box.isHome ? Self.home : box.isSearching ? nil : box.splits ? box.shelf.sidebarID : box.view }

    var body: some View {
        VStack(spacing: 0) {
            top
            list
            footer
        }
        .environment(\.colorScheme, .dark)
        .padding(.horizontal, 7).padding(.bottom, 8)
        .background { panel.ignoresSafeArea() }
    }

    /// La barre flotte sur le fond choisi dans Apparence, qui continue derrière le Aujourd’hui.
    private var panel: some View {
        let shape = RoundedRectangle(cornerRadius: 20, style: .continuous)
        return Color.clear.sheer(shape, plain: side.background, tint: side.background.opacity(scheme == .dark ? 0.6 : 0.72))
            // L'ombre du verre serait tranchée au bord de la colonne : elle reste dedans.
            .clipShape(shape)
            // Par-dessus la fenêtre assombrie, le même fond clair dessous lui garde sa couleur.
            .background { if isDrawer { shape.fill(Theme.chat).shadow(color: .black.opacity(0.35), radius: 18, x: 4) } }
            .padding(8)
            .background { if !isDrawer { Backdrop.Shared(seed: box.ground, isMisty: box.isHome && box.openKey == nil) } }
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
            row(Self.home, "Aujourd’hui", count: box.dueTodos.count) { icon("sun.max") }.modifier(moves(.line, line.rawValue, "Aujourd’hui"))
                // Déjà choisie, la ligne ne dit plus rien à la liste : un clic doit pourtant refermer la discussion.
                .contentShape(.rect).onTapGesture { box.goHome(); app.showsDrawer = false }
        case .inbox: row(Folder.inbox.rawValue, Folder.inbox.title, count: box.unread(Folder.inbox.rawValue), more: box.preferences.splitsInbox && box.waitsForMore, loud: true) { icon(Folder.inbox.symbol) }.modifier(moves(.line, line.rawValue, Folder.inbox.title))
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
        Movable(box: box, shuffle: shuffle, item: SideItem(kind, id), title: title, rows: rows)
    }

    private func show(_ view: String) {
        if view == Self.home { box.goHome() }
        else if let shelf = Shelf.allCases.first(where: { $0.sidebarID == view }) { box.setView("INBOX", shelf) }
        else { box.setView(view) }
    }

    private func icon(_ symbol: String) -> some View { Image(systemName: symbol).font(.system(size: 13 * scale)) }
    /// « Agrandir le texte » vaut aussi ici. Une colonne étroite ne rapetisse pas.
    private var scale: Double { max(1, Look.shared.scale) }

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
        let line = row(item.id, item.title, count: item.label.unread, folds: item.hasChildren && !box.isFolded(.labels)) { LabelDot(label: item.label) }
            .padding(.leading, CGFloat(min(item.depth, 4)) * 14)
            .tip(item.label.name)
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
                }.buttonStyle(.pliTouch).foregroundStyle(side.text).tip(hint).accessibilityLabel(hint).opacity(folds ? 1 : 0).disabled(!folds).accessibilityHidden(!folds)
            }
    }
    /// Le titre d'un groupe. Quand il cache ou montre quelque chose, il se clique ; sinon, c'est un simple titre.
    private func heading(_ group: SideGroup, _ title: String, folds: Bool, @ViewBuilder _ action: () -> some View = { EmptyView() }) -> some View {
        HStack(spacing: 0) {
            SideTitle(title: title, isFolded: box.isFolded(group), folds: folds) { box.toggle(group) }
            action()
        }.foregroundStyle(side.text.opacity(Sheer.isOn ? 0.92 : 0.75)).modifier(moves(.group, group.rawValue, title)).padding(.vertical, -3).padding(.trailing, 8)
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
        let active = id == selected
        return HStack(spacing: 9) {
            icon().frame(width: 18)
            Text(title).font(.pli(13 * scale, active ? 600 : 500)).lineLimit(1)
            Spacer(minLength: 4)
            if count > 0 { Text("\(count)\(more ? "+" : "")").font(.pli(11.5 * scale, loud ? 700 : 500)).monospacedDigit().foregroundStyle(loud ? Theme.signal : side.text.opacity(0.8)) }
        }
        .foregroundStyle(active ? .white : side.text).frame(height: Look.shared.density.side * scale).background(NoSystemSelection()).tag(id)
        .pointed { inside in if inside { hovered = id } else if hovered == id { hovered = nil } }
        .listRowBackground(SideHighlight(fill: active ? Sheer.isOn ? .white.opacity(0.16) : side.accent : nil, key: id, hasKeys: active && NSApp.isFullKeyboardAccessEnabled && focused, hovered: $hovered))
        .accessibilityElement(children: .ignore).accessibilityLabel(title)
        .accessibilityValue(count > 0 ? (id == "DRAFT" ? plural(count, "brouillon") : id == "TODOS" ? plural(count, "tâche") : (more ? "au moins " : "") + plural(count, "non lu", "non lus")) : "")
        .accessibilityAddTraits(active ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction { show(id) }
        // Dans le tiroir, la ligne déjà ouverte ne change rien à l'écran : la choisir referme quand même.
        .contentShape(.rect).gesture(TapGesture().onEnded { app.showsDrawer = false }, including: isDrawer && active && !folds && id != Self.home ? .all : .subviews)
    }

    private var top: some View {
        Button { app.write() } label: { Label(app.writesTodo ? "Nouvelle tâche" : "Écrire", systemImage: app.writesTodo ? "plus" : "square.and.pencil").font(.pli(13, 600)).frame(maxWidth: .infinity) }
            .buttonStyle(SideButton(side: side)).tip(app.writesTodo ? "Nouvelle tâche (⌘N)" : "Nouveau message (⌘N)")
            .padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 10)
    }

    private var footer: some View {
        VStack(spacing: 10) {
            // La seule chose qui appelle, toujours à l'écran : les libellés défilent au-dessus. Alignée sur les lignes de la liste.
            SortCall(box: box).padding(.horizontal, -2)
            if app.session.isPresentation {
                Menu {
                    Button("Recevoir un message", systemImage: "envelope.badge") {
                        app.showsDrawer = false
                        Task { await app.session.receiveExample() }
                    }.disabled(!box.isConfirmed)
                    Divider()
                    Button("Réinitialiser la démo…", systemImage: "arrow.counterclockwise") { app.restartDemo() }
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "play.circle.fill").foregroundStyle(Theme.signal)
                        Text("Mode démo").font(.pli(12.5, 600))
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold))
                    }.foregroundStyle(.white).padding(.horizontal, 10).frame(height: 32)
                        .background(.white.opacity(0.08), in: .rect(cornerRadius: 9)).contentShape(.rect)
                }.menuStyle(.button).buttonStyle(.pliTouch(9)).menuIndicator(.hidden)
                    .tip("Recevoir un message (⇧⌘M) ou recommencer la démo (⇧⌘R)")
            } else if box.me.demo {
                Button { app.settings(.general) } label: {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Démonstration").font(.pli(12, 600)).foregroundStyle(.white)
                        Text("Continuité avec l’iPhone").font(.pli(11.5)).foregroundStyle(side.text)
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.vertical, 8)
                        .background(Sheer.isOn ? .white.opacity(0.08) : side.accent.opacity(0.7), in: .rect(cornerRadius: 10)).contentShape(.rect)
                }.buttonStyle(.pliTouch(10))
            }
            if Updates.shared.isReady {
                Button { Updates.shared.act() } label: { Label("Mettre à jour", systemImage: "arrow.down.circle").font(.pli(12.5, 600)).frame(maxWidth: .infinity) }
                    .buttonStyle(SideButton(side: side)).tip("Une nouvelle version est prête : Pli se relance avec. Sinon, elle s’installera quand tu quitteras.")
            }
            HStack(spacing: 9) {
                Avatar(kind: .person, people: [Address(name: box.me.name, email: box.me.email)], size: 26).environment(\.trustsSenders, true)
                VStack(alignment: .leading, spacing: 0) {
                    Text(box.me.name.isEmpty ? box.me.email : box.me.name).font(.pli(12.5, 600)).foregroundStyle(.white).lineLimit(1)
                    if !box.me.name.isEmpty { Text(box.me.email).font(.pli(11)).foregroundStyle(side.text.opacity(0.85)).lineLimit(1).truncationMode(.middle) }
                }
                Spacer(minLength: 0)
                Button { app.settings(.general) } label: { Image(systemName: "gearshape").font(.system(size: 14)).frame(width: 28, height: 28).contentShape(.rect) }
                    .buttonStyle(.pliTouch(8)).foregroundStyle(side.text).tip("Réglages (⌘,)").accessibilityLabel("Réglages")
            }
        }.padding(.horizontal, 12).padding(.vertical, 10)
    }
}

/// Le fond d'une ligne. Comparé ici, pas dans la barre : la souris ne redessine que des fonds.
private struct SideHighlight: View {
    var fill: Color?
    var key: String
    var hasKeys = false
    @Binding var hovered: String?
    var body: some View { RoundedRectangle(cornerRadius: 8, style: .continuous).fill(fill ?? .white.opacity(hovered == key ? 0.08 : 0)).overlay { if hasKeys { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(.white.opacity(0.8), lineWidth: 2) } }.padding(.horizontal, 10) }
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
                // Le voile a la largeur des lignes, le mot garde sa marge.
                .buttonStyle(.pliTouch(8)).padding(.leading, -4).pointed { over = $0 }
                .animation(still ? nil : .easeOut(duration: 0.14), value: over).animation(still ? nil : .snappy(duration: 0.18), value: isFolded)
                .tip(isFolded ? "Déplier \(title)" : "Replier \(title)").accessibilityLabel(title).accessibilityValue(isFolded ? "replié" : "déplié").accessibilityAddTraits(.isHeader)
        } else { face.row.accessibilityAddTraits(.isHeader) }
    }
    private var face: some View { Text(title).font(.pli(11.5 * max(1, Look.shared.scale), 600)) }
}
private extension View {
    var row: some View { frame(maxWidth: .infinity, alignment: .leading).frame(height: 24).contentShape(.rect) }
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
            let shape = Capsule()
            configuration.label.foregroundStyle(.white).frame(height: 32).sheer(shape, plain: side.accent, tint: .white.opacity(0.1))
                .overlay { shape.fill(.white.opacity(configuration.isPressed ? 0.12 : over ? 0.06 : 0)) }
                .contentShape(shape).contentShape(.focusEffect, shape).pointed { over = $0 }
        }
    }
}
