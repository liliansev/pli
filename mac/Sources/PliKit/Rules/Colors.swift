import Foundation

public enum LabelColors {
    /// Gmail n'accepte que les couleurs de sa propre palette.
    public static let all: [(name: String, color: LabelColor)] = [
        ("Rouge", "#fb4c2f", "#ffffff"), ("Orange", "#ffad47", "#000000"), ("Jaune", "#fad165", "#000000"), ("Vert", "#16a766", "#ffffff"),
        ("Menthe", "#43d692", "#000000"), ("Bleu", "#4a86e8", "#ffffff"), ("Violet", "#a479e2", "#ffffff"), ("Rose", "#f691b3", "#000000"),
    ].map { ($0.0, LabelColor(textColor: $0.2, backgroundColor: $0.1)) }

    public static func automatic(_ name: String) -> LabelColor { all[Int(stableHash(name) % UInt32(all.count))].color }
}

extension MailLabel {
    /// Gmail laisse souvent un libellé sans couleur : on lui en donne une, toujours la même.
    public var shownColor: LabelColor { color ?? LabelColors.automatic(name) }
    public var shortName: String { name.split(separator: "/").last.map(String.init) ?? name }

    /// « Clients/Dupont » est rangé sous « Clients » : seule la fin du nom compte, sauf si le parent n'existe pas.
    public func place(in all: [MailLabel]) -> (title: String, depth: Int) {
        let names = Set(all.map(\.name))
        let parts = name.split(separator: "/", omittingEmptySubsequences: false).map(String.init)
        func path(_ count: Int) -> String { parts.prefix(count).joined(separator: "/") }
        var start = parts.count - 1
        while start > 0, !names.contains(path(start)) { start -= 1 }
        let depth = start > 0 ? (1...start).filter { names.contains(path($0)) }.count : 0
        return (parts[start...].joined(separator: "/"), depth)
    }
}
