import Foundation

/// Expression régulière au comportement proche de celles du web, dont viennent les règles de Pli.
struct Pattern: @unchecked Sendable {
    private let regex: NSRegularExpression

    init(_ pattern: String, _ options: NSRegularExpression.Options = []) {
        // Les motifs sont écrits dans le code : une erreur ici est une faute de frappe, vue au premier test.
        regex = try! NSRegularExpression(pattern: pattern, options: options)
    }

    struct Match {
        let range: Range<String.Index>
        let groups: [String?]
        subscript(_ index: Int) -> String { groups[index] ?? "" }
    }

    private func convert(_ result: NSTextCheckingResult, in text: String) -> Match? {
        guard let range = Range(result.range, in: text) else { return nil }
        return Match(range: range, groups: (0..<result.numberOfRanges).map { Range(result.range(at: $0), in: text).map { String(text[$0]) } })
    }
    private func all(_ text: String) -> NSRange { NSRange(text.startIndex..., in: text) }

    func test(_ text: String) -> Bool { regex.firstMatch(in: text, range: all(text)) != nil }
    func first(_ text: String) -> Match? { regex.firstMatch(in: text, range: all(text)).flatMap { convert($0, in: text) } }
    func matches(_ text: String) -> [Match] { regex.matches(in: text, range: all(text)).compactMap { convert($0, in: text) } }
    func replace(_ text: String, _ template: String = "") -> String {
        regex.stringByReplacingMatches(in: text, range: all(text), withTemplate: template)
    }
}

extension String {
    /// « lundi 4 janvier » devient « Lundi 4 janvier ».
    public var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var trimmedStart: String { String(drop(while: \.isWhitespace)) }
    var trimmedEnd: String {
        var end = endIndex
        while end > startIndex, self[index(before: end)].isWhitespace { end = index(before: end) }
        return String(self[..<end])
    }
    /// Sans accents ni majuscules, pour comparer.
    public var folded: String { folding(options: [.diacriticInsensitive, .caseInsensitive], locale: nil).lowercased() }
    var lines: [String] { split(separator: "\n", omittingEmptySubsequences: false).map(String.init) }
    /// Pour Swift, « \r\n » ne ferait qu'un seul caractère : on ne garde que des fins de ligne simples.
    var unixLines: String { replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n") }
}

/// Une adresse ne finit par « ) » que si elle l'a ouverte : « …/Paris_(Texas) », mais pas « (voir https://x.fr) ».
func wholeLink(_ range: Range<String.Index>, in text: String) -> Range<String.Index> {
    var end = range.upperBound
    guard end < text.endIndex, text[end] == ")" else { return range }
    var open = text[range].reduce(0) { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }
    while open > 0, end < text.endIndex, text[end] == ")" { (end, open) = (text.index(after: end), open - 1) }
    return range.lowerBound..<end
}

extension Array where Element: Hashable {
    var unique: [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}
