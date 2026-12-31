import Foundation

/// Ce qui se déplace à la souris dans la barre latérale. Une ligne ne va que parmi les siennes.
public struct SideItem: Hashable, Sendable {
    public enum Kind: String, Sendable { case line, shelf, folder, view, label, group }
    public var kind: Kind
    public var id: String
    public init(_ kind: Kind, _ id: String) { (self.kind, self.id) = (kind, id) }
}

/// Où on lâche une ligne : devant une autre, derrière, ou dedans.
public enum Landing: Hashable, Sendable {
    case before(String), after(String), inside(String)
    public var target: String { switch self { case .before(let id), .after(let id), .inside(let id): id } }
}

/// Les lignes de tous les jours, en haut de la barre latérale.
public enum SideLine: String, CaseIterable, Sendable {
    case home = "HOME", inbox = "INBOX", starred = "STARRED", todos = "TODOS", contacts = "CONTACTS", news = "NEWS"
}

enum Arrangement {
    /// L'ordre choisi d'abord. Une nouvelle venue se place derrière celle qu'elle suit d'habitude, pas tout en bas.
    static func arranged<Item>(_ items: [Item], _ order: [String]?, _ id: (Item) -> String) -> [Item] {
        guard let order, !order.isEmpty else { return items }
        let known = Dictionary(items.map { (id($0), $0) }, uniquingKeysWith: { first, _ in first })
        var seen: Set<String> = []
        var ids = order.filter { known[$0] != nil && seen.insert($0).inserted }
        var last: String?
        for item in items {
            let one = id(item)
            if seen.insert(one).inserted { ids.insert(one, at: last.flatMap { ids.firstIndex(of: $0) }.map { $0 + 1 } ?? 0) }
            last = one
        }
        return ids.compactMap { known[$0] }
    }
    /// `block` part d'où il est et se pose là. Rien si ça ne change rien.
    static func moving(_ block: [String], in ids: [String], to place: Landing) -> [String]? {
        var rest = ids.filter { !block.contains($0) }
        guard let at = rest.firstIndex(of: place.target) else { return nil }
        if case .before = place { rest.insert(contentsOf: block, at: at) } else { rest.insert(contentsOf: block, at: at + 1) }
        return rest == ids ? nil : rest
    }
}

extension LabelRow {
    /// Le libellé et tout ce qu'il contient, dans l'ordre de l'écran.
    static func block(_ id: String, in rows: [LabelRow]) -> [String] {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return [] }
        return [id] + rows[(at + 1)...].prefix { $0.depth > rows[at].depth }.map(\.id)
    }

    /// Ceux du même parent, dans l'ordre de l'écran.
    static func siblings(_ id: String, in rows: [LabelRow]) -> [String] {
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return [] }
        let depth = rows[at].depth, start = rows[..<at].lastIndex { $0.depth < depth }.map { $0 + 1 } ?? 0
        return rows[start...].prefix { $0.depth >= depth }.filter { $0.depth == depth }.map(\.id)
    }
    /// Le chemin de son parent, vide au premier niveau.
    var parentPath: String { String(label.name.dropLast(title.count + 1)) }

    /// Ce que veut la souris au-dessus d'une ligne. `y` : de 0 en haut à 1 en bas. `depth` : le niveau sous la souris, pour sortir d'un groupe par le bas.
    /// Au milieu, le libellé entre dans la ligne ; vers les bords, il se glisse à côté.
    public static func landing(of moved: String, over row: LabelRow, in rows: [LabelRow], y: Double, depth: Int) -> (place: Landing, depth: Int)? {
        let block = block(moved, in: rows)
        guard !block.contains(row.id), let at = rows.firstIndex(where: { $0.id == row.id }) else { return nil }
        if y < 0.28 { return (.before(row.id), row.depth) }
        let next = rows[(at + 1)...].first { !block.contains($0.id) }
        guard y > 0.72 else { return (.inside(row.id), row.depth + 1) }
        // Sous un groupe ouvert, la place suivante est la première dedans.
        if let next, next.depth > row.depth { return (.before(next.id), next.depth) }
        if row.hasChildren, !row.folded { return (.inside(row.id), row.depth + 1) }
        let level = max(next?.depth ?? 0, min(depth, row.depth))
        let owner = rows[...at].last { $0.depth <= level } ?? row
        return (.after(owner.id), owner.depth)
    }
}

extension Mailbox {
    private func order(_ kind: SideItem.Kind) -> [String]? { preferences.sideOrder[kind.rawValue] }

    /// Le Mac propose Favoris juste sous Inbox. Un ancien rangement explicite des dossiers reste prioritaire.
    private var favoritesInFolders: Bool {
        #if os(macOS)
        order(.folder)?.contains(Folder.starred.rawValue) == true
        #else
        true
        #endif
    }
    private var primaryLines: [SideLine] {
        let rows = SideLine.allCases.filter { $0 != .starred || !favoritesInFolders }
        return Arrangement.arranged(rows, order(.line), \.rawValue)
    }
    public var sideLines: [SideLine] {
        primaryLines.filter { $0 != .news || !sideShelves.isEmpty }
    }
    public var sideFolders: [Folder] {
        let rows = Folder.tidy.filter { $0 != .starred || favoritesInFolders }
        return Arrangement.arranged(rows, order(.folder), \.rawValue)
    }
    public var sideGroups: [SideGroup] { Arrangement.arranged([.folders, .views, .labels], order(.group), \.rawValue) }
    /// Notifications et les catégories choisies dans les réglages.
    public var sideShelves: [Shelf] {
        guard preferences.splitsInbox else { return [] }
        return [.news] + Arrangement.arranged(preferences.inboxShelves.filter { $0 != .people && $0 != .news }, order(.shelf), \.rawValue)
    }
    /// L'ordre de départ, avec ou sans libellés déplacés.
    public var isRearranged: Bool { !preferences.sideOrder.isEmpty || preferences.labelOrder[me.email] != nil }

    private func siblings(_ item: SideItem) -> [String] {
        switch item.kind {
        case .line: primaryLines.map(\.rawValue)
        case .shelf: Arrangement.arranged(Shelf.optional, order(.shelf), \.rawValue).map(\.rawValue)
        case .folder: sideFolders.map(\.rawValue)
        case .group: sideGroups.map(\.rawValue)
        case .view: views.map(\.id)
        case .label:
            // Seulement ceux du même niveau, sous le même parent.
            LabelRow.siblings(item.id, in: allLabelRows)
        }
    }
    var allLabelRows: [LabelRow] { LabelRow.visible(labels, folded: [], order: preferences.labelOrder[me.email]) }

    /// Pose une ligne ailleurs. L'ordre reste sur ce Mac ; seul un libellé qui change de parent change aussi dans Gmail.
    public func move(_ item: SideItem, to place: Landing) {
        guard item.id != place.target else { return }
        if item.kind == .label { return moveLabel(item.id, to: place) }
        guard let ids = Arrangement.moving([item.id], in: siblings(item), to: place) else { return }
        if item.kind == .view { views = Arrangement.arranged(views, ids, \.id) } else { preferences.sideOrder[item.kind.rawValue] = ids }
    }
    /// D'un cran, pour qui n'a pas de souris. Faux : elle est déjà au bout.
    @discardableResult public func nudge(_ item: SideItem, down: Bool) -> Bool {
        var ids = siblings(item)
        if item.kind == .line, sideShelves.isEmpty { ids.removeAll { $0 == SideLine.news.rawValue } }
        if item.kind == .shelf { ids.removeAll { id in !sideShelves.contains { $0.rawValue == id } } }
        guard let at = ids.firstIndex(of: item.id), ids.indices.contains(at + (down ? 1 : -1)) else { return false }
        move(item, to: down ? .after(ids[at + 1]) : .before(ids[at - 1]))
        return true
    }
    /// La barre latérale comme au premier jour. Les libellés gardent leur nom et leur parent, qui sont dans Gmail.
    public func resetOrder() {
        preferences.sideOrder = [:]
        preferences.labelOrder[me.email] = nil
    }

    private func moveLabel(_ id: String, to place: Landing) {
        let rows = allLabelRows, block = LabelRow.block(id, in: rows)
        guard let row = rows.first(where: { $0.id == id }), !block.contains(place.target), let target = rows.first(where: { $0.id == place.target }) else { return }
        let parent = if case .inside = place { target.label.name } else { target.parentPath }
        let name = parent.isEmpty ? row.title : parent + "/" + row.title
        // Ses sous-libellés changent de nom avec lui : aucun ne doit en rencontrer un autre.
        let names = renames(id, to: name), moving = Set(names.map(\.id))
        guard !labels.contains(where: { other in !moving.contains(other.id) && names.contains { $0.name.localizedCaseInsensitiveCompare(other.name) == .orderedSame } }) else {
            return say("Il y a déjà un libellé « \(row.title) » à cet endroit.")
        }
        // Derrière un libellé, c'est aussi derrière tout ce qu'il contient.
        let last = LabelRow.block(target.id, in: rows).last { !block.contains($0) } ?? target.id
        let spot: Landing = if case .before = place { place } else { .after(last) }
        let was = preferences.labelOrder[me.email], next = Arrangement.moving(block, in: rows.map(\.id), to: spot) ?? was, old = row.label.name
        guard name != old else { preferences.labelOrder[me.email] = next; return }
        if case .inside = place, let folded = preferences.foldedLabels[me.email] { preferences.foldedLabels[me.email] = folded.filter { $0 != target.id } }
        rename(id, to: name, order: next) { [weak self] in
            self?.show(parent.isEmpty ? "« \(row.title) » n’est plus un sous-libellé" : "« \(row.title) » rangé dans « \(parent) »") { self?.rename(id, to: old, order: was) }
        }
    }
    /// À l'écran tout de suite, dans Gmail ensuite, l'un après l'autre. Un refus ramène tout, noms et ordre, à ce que Gmail a vraiment, et abandonne les suivants.
    private func rename(_ id: String, to name: String, order: [String]?, done: @escaping () -> Void = {}) {
        let names = renames(id, to: name), before = labelWork?.task
        if labelWork == nil { labelBase = (UUID(), labels.filter(\.isUser).map { ($0.id, $0.name) }, preferences.labelOrder[me.email]) }
        let old = names.compactMap { new in labels.first { $0.id == new.id }.map { ($0.id, $0.name) } }, turn = UUID(), run = labelBase?.run
        call(names)
        preferences.labelOrder[me.email] = order
        let task = Task {
            await before?.value
            // Un refus a pu vider la file, et un nouveau geste en ouvrir une autre.
            guard !isClosed, let base = labelBase, base.run == run else { return }
            do {
                try await sendNames(names, old)
                labelBase = (base.run, base.names.map { one in names.first { $0.id == one.id } ?? one }, order)
                if labelWork?.turn == turn { (labelWork, labelBase) = (nil, nil); await loadLabels() }
                done()
            } catch {
                call(base.names)
                preferences.labelOrder[me.email] = base.order
                (labelWork, labelBase) = (nil, nil)
                await loadLabels()
                showError(error)
            }
        }
        labelWork = (turn, task)
    }
    /// Tous, ou aucun : si Gmail refuse en chemin, ceux déjà passés reprennent leur nom.
    func sendNames(_ names: [(id: String, name: String)], _ old: [(id: String, name: String)], color: LabelColor? = nil) async throws {
        var sent: [String] = []
        do {
            for one in names {
                try await api.updateLabel(one.id, one.name, sent.isEmpty ? color : nil)
                sent.append(one.id)
            }
        } catch {
            for id in sent.reversed() { if let was = old.first(where: { $0.id == id }) { try? await api.updateLabel(id, was.name, nil) } }
            throw error
        }
    }
    private func call(_ names: [(id: String, name: String)]) {
        for one in names { if let at = labels.firstIndex(where: { $0.id == one.id }) { labels[at].name = one.name } }
    }
    /// Pour Gmail, un sous-libellé n'est qu'un nom : quand celui de son parent change, le sien doit suivre.
    func renames(_ id: String, to name: String) -> [(id: String, name: String)] {
        guard let old = labels.first(where: { $0.id == id })?.name else { return [] }
        return [(id, name)] + (name == old ? [] : labels.filter { $0.isUser && $0.name.hasPrefix(old + "/") }.map { ($0.id, name + $0.name.dropFirst(old.count)) })
    }
}
