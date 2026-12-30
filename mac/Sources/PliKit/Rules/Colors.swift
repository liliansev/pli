import Foundation

public enum LabelColors {
    /// Gmail n'accepte que les couleurs de sa propre palette.
    public static let all: [(name: String, color: LabelColor)] = [
        ("Rouge", "#fb4c2f", "#ffffff"), ("Orange", "#ffad47", "#000000"), ("Jaune", "#fad165", "#000000"), ("Vert", "#16a766", "#ffffff"),
        ("Menthe", "#43d692", "#000000"), ("Bleu", "#4a86e8", "#ffffff"), ("Violet", "#a479e2", "#ffffff"), ("Rose", "#f691b3", "#000000"),
    ].map { ($0.0, LabelColor(textColor: $0.2, backgroundColor: $0.1)) }

    public static func automatic(_ name: String) -> LabelColor { all[Int(stableHash(name) % UInt32(all.count))].color }

    /// Répartit les couleurs manquantes : deux libellés ne partagent la même que s'il n'en reste plus.
    /// Les plus anciens choisissent d'abord, un nouveau libellé ne change donc pas la couleur des autres.
    static func spread(_ labels: [MailLabel]) -> [MailLabel] {
        var labels = labels
        var used = Dictionary(labels.compactMap(\.color).map { ($0.backgroundColor, 1) }, uniquingKeysWith: +)
        let bare = labels.indices.filter { labels[$0].isUser && labels[$0].color == nil }
        for i in bare.sorted(by: { (labels[$0].id.count, labels[$0].id) < (labels[$1].id.count, labels[$1].id) }) {
            let start = Int(stableHash(labels[i].name) % UInt32(all.count))
            let choices = all.indices.map { all[(start + $0) % all.count].color }
            guard let color = choices.min(by: { used[$0.backgroundColor, default: 0] < used[$1.backgroundColor, default: 0] }) else { continue }
            labels[i].tint = color
            used[color.backgroundColor, default: 0] += 1
        }
        return labels
    }
}

extension MailLabel {
    /// Gmail laisse souvent un libellé sans couleur : on lui en donne une, toujours la même.
    public var shownColor: LabelColor { color ?? tint ?? LabelColors.automatic(name) }
    public var shortName: String { name.split(separator: "/").last.map(String.init) ?? name }
}
