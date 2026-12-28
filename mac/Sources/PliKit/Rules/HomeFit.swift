import Foundation

/// Ce que l'accueil montre pour tenir dans la fenêtre sans défiler. Il raccourcit d'abord les textes, puis les listes ; « Tout voir » rend le reste.
public struct HomeFit: Equatable, Sendable {
    /// Combien de personnes dans chaque liste.
    public var answers = most, chases = most
    /// Les lignes d'une demande, dans la liste.
    public var lines = 2
    /// Celles du message ouvert, et ce qu'une ligne contient à peu près.
    public var quote = 9, across = 56
    /// Une tâche tient sur deux lignes au lieu de trois.
    public var isTight = false
    /// Ce qui reste une fois tout posé.
    var spare = Double.infinity

    /// Au-delà, la liste dépasserait ce qu'on lit d'un coup d'œil.
    public static let most = 5
    /// Un message ouvert garde au moins trois lignes.
    static let least = 3
    /// Mesurés à l'écran : une carte vide, un titre, la personne ouverte avec son champ, l'écart entre deux listes, une ligne de plus, une tâche.
    static let card = 22.0, title = 32.0, open = 193.0, between = 12.0, line = 21.0, row = [1: 53.0, 2: 69.0], todo = 77.0

    public init() {}
    /// `room` : la hauteur laissée à ces cartes. `width` : la largeur de celle des gens.
    public init(answers all: Int, chases others: Int, todos: Int, room: Double, width: Double) {
        isTight = Self.card + Self.title + Self.todo * Double(todos) > room
        across = max(20, Int((width - 95) / 7.8))
        (answers, chases) = (min(all, Self.most), min(others, Self.most))
        if height > room { lines = 1 }
        // La personne ouverte reste toujours, et une relance aussi.
        while height > room, answers > 1 || chases > 1 { if chases >= answers { chases -= 1 } else { answers -= 1 } }
        spare = room - height
        quote = min(quote, Self.least + max(0, Int(spare / Self.line)))
    }
    /// Une relance s'ouvre : elle prend la place qui reste, et les autres se serrent s'il en manque.
    public var opened: HomeFit {
        guard spare.isFinite else { return self }
        var next = self
        let left = spare - (Self.open - (Self.row[lines] ?? 0))
        if left < 0 { next.lines = 1 }
        next.quote = min(quote, Self.least + max(0, Int(left / Self.line)))
        return next
    }
    var height: Double {
        let line = Self.row[lines] ?? 0
        return Self.card + (answers > 0 ? Self.title + Self.open + line * Double(answers - 1) : 0)
            + (answers > 0 && chases > 0 ? Self.between : 0) + (chases > 0 ? Self.title + line * Double(chases) : 0)
    }

    /// Le message ouvert, resserré autour de sa demande s'il est trop long. La demande reste entière.
    public func trim(_ parts: [Excerpt.Part]) -> [Excerpt.Part] {
        let text = parts.map(\.text).joined(), ask = parts.first(where: \.hit)?.text ?? ""
        let takes = text.lines.reduce(0) { $0 + max(1, ($1.count + across - 1) / across) }
        guard takes > quote, !ask.isEmpty else { return parts }
        func flat(_ text: String) -> String { text.lines.joined(separator: " ") }
        let left = max(0, (quote - 1) * across - ask.count)
        return Ask.passage(flat(text), flat(ask), before: left * 2 / 3, after: left / 3)
    }
}
