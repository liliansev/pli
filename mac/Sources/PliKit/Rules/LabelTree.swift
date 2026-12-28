import Foundation

/// Une ligne de la barre latérale ou des réglages.
public struct LabelRow: Identifiable, Sendable {
    public let label: MailLabel
    public let title: String
    public let depth: Int
    public let childCount: Int
    public var hasChildren: Bool { childCount > 0 }
    public let folded: Bool
    public var id: String { label.id }

    /// La recherche porte aussi sur les parents, même repliés dans la barre latérale.
    public static func settings(_ labels: [MailLabel], search: String, order: [String]? = nil) -> [LabelRow] {
        let rows = visible(labels, folded: [], order: order)
        let query = search.trimmed
        return query.isEmpty ? rows : rows.filter { $0.label.name.localizedStandardContains(query) }
    }

    static func visible(_ labels: [MailLabel], folded: Set<String>, order: [String]? = nil) -> [LabelRow] {
        let own = Arrangement.arranged(labels.filter(\.isUser), order, \.id)
        let ids = Dictionary(own.map { ($0.name, $0.id) }, uniquingKeysWith: { first, _ in first })
        var children: [String?: [(MailLabel, String)]] = [:]
        for label in own {
            // Garder les parties du chemin qui n'ont pas de parent dans Gmail.
            var path = label.name[...]
            var parent: String?
            var title = label.name
            while let slash = path.lastIndex(of: "/") {
                path = path[..<slash]
                if let id = ids[String(path)] {
                    parent = id
                    title = String(label.name[label.name.index(after: slash)...])
                    break
                }
            }
            children[parent, default: []].append((label, title))
        }
        var rows: [LabelRow] = []
        func append(_ parent: String?, _ depth: Int) {
            for (label, title) in children[parent] ?? [] {
                let count = children[label.id]?.count ?? 0
                let closed = count > 0 && folded.contains(label.id)
                rows.append(LabelRow(label: label, title: title, depth: depth, childCount: count, folded: closed))
                if count > 0 && !closed { append(label.id, depth + 1) }
            }
        }
        append(nil, 0)
        return rows
    }
}

/// Gmail conserve le chemin entier. Séparer le nom de son parent dans l'éditeur,
/// sans perdre les segments dont le libellé parent n'existe plus.
public struct LabelDraft: Identifiable {
    public let id = UUID()
    public let original: MailLabel?
    public var name: String
    public var parent: String
    public var color: LabelColor

    public init(_ row: LabelRow? = nil, name: String = "") {
        original = row?.label
        self.name = row?.title ?? name
        parent = row.map { String($0.label.name.dropLast($0.title.count + 1)) } ?? ""
        color = row?.label.shownColor ?? LabelColors.all[5].color
    }

    public var path: String { parent.isEmpty ? name.trimmed : parent + "/" + name.trimmed }
    public var changed: Bool { !name.trimmed.isEmpty && (path != original?.name || color != original?.shownColor) }

    public func parents(in labels: [MailLabel]) -> [MailLabel] {
        labels.filter { label in
            guard label.isUser else { return false }
            guard let original else { return true }
            return label.id != original.id && !label.name.hasPrefix(original.name + "/")
        }
    }

    public func problem(in labels: [MailLabel]) -> String? {
        if let original, !labels.contains(where: { $0.id == original.id && $0.name == original.name }) {
            return "Ce libellé a changé dans Gmail. Rouvre la liste pour le retrouver."
        }
        if !parent.isEmpty && !parents(in: labels).contains(where: { $0.name == parent }) {
            return "Choisis un autre libellé parent."
        }
        if !name.trimmed.isEmpty, labels.contains(where: { $0.id != original?.id && $0.name.localizedCaseInsensitiveCompare(path) == .orderedSame }) {
            return "Ce nom existe déjà à cet emplacement."
        }
        return nil
    }
}

extension Mailbox {
    public var labelRows: [LabelRow] {
        LabelRow.visible(labels, folded: Set(preferences.foldedLabels[me.email] ?? []), order: preferences.labelOrder[me.email])
    }
    /// Pour les réglages : tous, dans le même ordre que la barre latérale.
    public func labelRows(matching search: String) -> [LabelRow] { LabelRow.settings(labels, search: search, order: preferences.labelOrder[me.email]) }

    public func toggleLabel(_ id: String) {
        guard labelRows.contains(where: { $0.id == id && $0.hasChildren }) else { return }
        var folded = Set(preferences.foldedLabels[me.email] ?? [])
        if !folded.insert(id).inserted { folded.remove(id) }
        preferences.foldedLabels[me.email] = folded.sorted()
    }

    /// Flèche droite déplie la ligne choisie, flèche gauche la replie.
    public func expandCurrent(_ expand: Bool) -> Bool {
        if !isHome, splits, shelf == .news, sideShelves.count > 1 {
            guard isFolded(.news) == expand else { return false }
            toggle(.news)
            return true
        }
        guard !isSearching, !isFolded(.labels), let item = labelRows.first(where: { $0.id == view }),
              item.hasChildren, item.folded == expand else { return false }
        toggleLabel(item.id)
        return true
    }
}
