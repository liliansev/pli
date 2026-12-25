import Foundation

/// Une ligne de la barre latérale. Le menu d'attribution garde toujours tous les libellés.
public struct LabelRow: Identifiable, Sendable {
    public let label: MailLabel
    public let title: String
    public let depth: Int
    public let hasChildren: Bool
    public let folded: Bool
    public var id: String { label.id }

    static func visible(_ labels: [MailLabel], folded: Set<String>) -> [LabelRow] {
        let own = labels.filter(\.isUser)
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
                let branch = children[label.id] != nil
                let closed = branch && folded.contains(label.id)
                rows.append(LabelRow(label: label, title: title, depth: depth, hasChildren: branch, folded: closed))
                if branch && !closed { append(label.id, depth + 1) }
            }
        }
        append(nil, 0)
        return rows
    }
}

extension Mailbox {
    public var labelRows: [LabelRow] {
        LabelRow.visible(labels, folded: Set(preferences.foldedLabels[me.email] ?? []))
    }

    public func toggleLabel(_ id: String) {
        guard labelRows.contains(where: { $0.id == id && $0.hasChildren }) else { return }
        var folded = Set(preferences.foldedLabels[me.email] ?? [])
        if !folded.insert(id).inserted { folded.remove(id) }
        preferences.foldedLabels[me.email] = folded.sorted()
    }

    public func expandCurrentLabel(_ expand: Bool) -> Bool {
        guard !isSearching, let item = labelRows.first(where: { $0.id == view }),
              item.hasChildren, item.folded == expand else { return false }
        toggleLabel(item.id)
        return true
    }
}
