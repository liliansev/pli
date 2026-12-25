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
}
