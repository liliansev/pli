import Foundation

/// Un caractère donne toujours un caractère : les positions trouvées restent valables dans le texte d'origine.
private func fold(_ text: String) -> [Character] { text.map { String($0).folded.first ?? $0 } }

private func find(_ word: [Character], in text: [Character], from: Int = 0) -> Int? {
    guard !word.isEmpty, from <= text.count - word.count else { return nil }
    return (from...(text.count - word.count)).first { text[$0] == word[0] && text[$0..<($0 + word.count)].elementsEqual(word) }
}

private let terms = Pattern(#"-?\w+:"[^"]*"|-?\w+:\S+|-?"[^"]*"|\S+"#)
private let command = Pattern(#"^(\w+:|(OR|AND|AROUND)$)"#)

public enum Excerpt {
    /// Les mots cherchés, sans les opérateurs Gmail (`from:`, `has:`…) ni les exclusions.
    public static func words(_ query: String) -> [String] {
        terms.matches(query).map { $0[0] }
            .filter { !$0.hasPrefix("-") && !command.test($0) }
            .map { String(fold($0.filter { !"\"(){}".contains($0) })) }
            .filter { $0.count > 1 }
            .unique
    }

    public struct Part: Hashable, Sendable {
        public var text: String
        public var hit: Bool
        public init(text: String, hit: Bool) { (self.text, self.hit) = (text, hit) }
    }

    /// Découpe un texte autour des mots trouvés, pour les surligner.
    public static func mark(_ text: String, _ words: [String]) -> [Part] {
        guard !words.isEmpty, !text.isEmpty else { return [Part(text: text, hit: false)] }
        let source = Array(text)
        let flat = fold(text)
        let wanted = words.map(Array.init)
        var parts: [Part] = []
        var at = 0
        while at < source.count {
            let found = wanted.compactMap { word in find(word, in: flat, from: at).map { (start: $0, length: word.count) } }
            // Le premier mot rencontré ; à égalité, le plus long.
            guard let (start, length) = found.min(by: { ($0.start, -$0.length) < ($1.start, -$1.length) }) else { break }
            if start > at { parts.append(Part(text: String(source[at..<start]), hit: false)) }
            parts.append(Part(text: String(source[start..<(start + length)]), hit: true))
            at = start + length
        }
        if at < source.count { parts.append(Part(text: String(source[at...]), hit: false)) }
        return parts
    }

    public static func has(_ text: String, _ words: [String]) -> Bool {
        let flat = fold(text)
        return words.contains { find(Array($0), in: flat) != nil }
    }

    /// Une newsletter commence souvent par répéter son objet, écrit juste au-dessus : la suite seule.
    public static func after(_ subject: String, in text: String) -> String {
        guard !subject.isEmpty, let same = text.range(of: subject, options: [.anchored, .caseInsensitive]) else { return text }
        let rest = text[same.upperBound...]
        // « Factures de novembre » ne répète pas l'objet « Facture ».
        if let next = rest.first, next.isLetter || next.isNumber { return text }
        let news = rest.drop { !$0.isLetter && !$0.isNumber }
        return news.count < 6 ? text : String(news)
    }

    /// Le passage qui contient le premier mot trouvé, coupé proprement.
    public static func around(_ text: String, _ words: [String]) -> String? {
        let clean = Array(text.split(whereSeparator: \.isWhitespace).joined(separator: " "))
        let flat = fold(String(clean))
        guard let at = words.compactMap({ find(Array($0), in: flat) }).min() else { return nil }
        if at < 24 { return String(clean.prefix(160)) }
        let start = clean[(at - 20)..<at].firstIndex(of: " ").map { $0 + 1 } ?? at
        return "… " + String(clean[start..<min(clean.count, at + 140)])
    }
}
