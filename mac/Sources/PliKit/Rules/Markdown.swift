import Foundation

/// La mise en forme écrite au clavier : `**gras**`, `_italique_`, `~~barré~~`, code, liens, titres, listes et citations.
///
/// Une seule lecture sert au champ d'écriture et à l'e-mail envoyé : ce qu'on voit est ce qui part.
public enum Markdown {
    public struct Style: OptionSet, Hashable, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let bold = Style(rawValue: 1), italic = Style(rawValue: 2), strike = Style(rawValue: 4), code = Style(rawValue: 8)
        /// Un signe de mise en forme : visible en écrivant, absent de l'e-mail.
        public static let mark = Style(rawValue: 16)
    }
    /// Un morceau de ligne d'un seul style. Les positions sont celles du texte entier, comptées comme le fait AppKit.
    public struct Run: Hashable, Sendable {
        public var range: NSRange
        public var style: Style
        public var href: String?
    }
    public enum Kind: Hashable, Sendable {
        case text, title(Int), item(number: Int?, indent: Int), code
        /// La ligne « ``` » qui ouvre ou ferme un bloc de code.
        case fence
    }
    /// Deux signes qui se répondent, et ce qu'ils font du texte entre eux.
    struct Span: Hashable, Sendable { var style: Style; var open: NSRange; var close: NSRange }
    struct Link: Hashable, Sendable { var range: NSRange; var label: NSRange; var href: String }

    public struct Line: Sendable {
        public var range: NSRange
        public var kind = Kind.text
        /// Niveaux de citation.
        public var quote = 0
        /// Les signes du début : « > », « ## », « - ».
        public var prefix: NSRange
        public var runs: [Run] = []
        var spans: [Span] = []
        var links: [Link] = []
        var body: NSRange { NSRange(location: prefix.upperBound, length: range.upperBound - prefix.upperBound) }
    }

    private static let fence = Pattern(#"^\s*```[^`]*$"#)
    private static let quoted = Pattern(#"^>+(?: |$)"#)
    private static let title = Pattern(#"^(#{1,6}) +"#)
    private static let item = Pattern(#"^([ \t]*)(?:[-*]|(\d{1,3})[.)])[ \t]+"#)

    public static func lines(_ text: String) -> [Line] {
        let whole = text as NSString
        var out: [Line] = []
        var at = 0
        for content in whole.components(separatedBy: "\n") {
            let length = (content as NSString).length
            out.append(Line(range: NSRange(location: at, length: length), prefix: NSRange(location: at, length: 0)))
            at += length + 1
        }
        // Un bloc de code n'existe qu'une fois refermé : trois accents graves tapés seuls ne changent rien à la suite.
        var opened: Int?
        for i in out.indices where fence.test(whole.substring(with: out[i].range)) {
            guard let first = opened else { opened = i; continue }
            for k in first...i { out[k].kind = k == first || k == i ? .fence : .code }
            opened = nil
        }
        for i in out.indices { read(&out[i], whole) }
        return out
    }

    private static func read(_ line: inout Line, _ whole: NSString) {
        switch line.kind {
        case .fence: line.runs = [Run(range: line.range, style: .mark)]; return
        case .code: line.runs = [Run(range: line.range, style: .code)]; return
        default: break
        }
        var rest = whole.substring(with: line.range)
        func take(_ match: Pattern.Match) {
            line.prefix.length += (match[0] as NSString).length
            rest = String(rest[match.range.upperBound...])
        }
        while let match = quoted.first(rest) { line.quote += match[0].count { $0 == ">" }; take(match) }
        if let match = title.first(rest) { line.kind = .title(min(match[1].count, 3)); take(match) }
        else if let match = item.first(rest) {
            line.kind = .item(number: Int(match[2]), indent: match[1].reduce(0) { $0 + ($1 == "\t" ? 4 : 1) })
            take(match)
        }
        (line.runs, line.spans, line.links) = inline(rest, line.prefix.upperBound)
    }

    /* --- Dans la ligne --- */

    /// La dernière lettre d'une adresse n'est ni une ponctuation ni un signe de mise en forme.
    private static let addresses = Pattern(#"\bhttps?://[^\s<>"']+[^\s<>"'.,;:!?)\]}*~`]"#)
    private static let fullAddress = Pattern(#"^(?:https?://\S{2,}|mailto:\S+|tel:\S+)$"#, .caseInsensitive)
    private static let bareAddress = Pattern(#"^(?:[a-z0-9-]+\.)+[a-z]{2,}(?:[/?#:]\S*)?$"#, .caseInsensitive)

    /// L'adresse d'un lien, telle qu'elle partira. Vide de sens : `nil`.
    public static func address(_ typed: String) -> String? {
        let typed = typed.trimmed
        if isEmail(typed) { return "mailto:\(typed)" }
        if fullAddress.test(typed) { return typed }
        return bareAddress.test(typed) ? "https://\(typed)" : nil
    }

    private static let (back, tick, star, low, tilde) = (UInt16(92), UInt16(96), UInt16(42), UInt16(95), UInt16(126))
    private static let (open, close, left, right) = (UInt16(91), UInt16(93), UInt16(40), UInt16(41))
    private static let escapable = Set("\\`*_~[]()#>-.".utf16)

    private static func isSpace(_ unit: UInt16?) -> Bool { unit.map { Unicode.Scalar($0)?.properties.isWhitespace ?? false } ?? true }
    static func isWord(_ unit: UInt16?) -> Bool {
        guard let properties = unit.flatMap(Unicode.Scalar.init)?.properties else { return false }
        return properties.isAlphabetic || properties.numericType != nil
    }

    /// Une suite de signes identiques, qui peut ouvrir ou fermer un style.
    private struct Stop { var unit: UInt16; var start: Int; var count: Int; let original: Int; var opens: Bool; var closes: Bool }

    private static func inline(_ line: String, _ offset: Int) -> (runs: [Run], spans: [Span], links: [Link]) {
        let units = Array(line.utf16)
        guard !units.isEmpty else { return ([], [], []) }
        func place(_ range: Range<Int>) -> NSRange { NSRange(location: offset + range.lowerBound, length: range.count) }
        func words(_ range: Range<Int>) -> String { String(decoding: units[range], as: UTF16.self) }
        // Une ligne démesurée est du texte collé, pas de la mise en forme.
        guard units.count <= 10_000 else { return ([Run(range: place(0..<units.count), style: [])], [], []) }

        var styles = [Style](repeating: [], count: units.count)
        var target = [Int](repeating: -1, count: units.count)
        var hrefs: [String] = []
        var (spans, links, stops): ([Span], [Link], [Stop]) = ([], [], [])
        func mark(_ range: Range<Int>, _ style: Style) { for i in range { styles[i].insert(style) } }
        func aim(_ range: Range<Int>, _ href: String) { hrefs.append(href); for i in range { target[i] = hrefs.count - 1 } }

        // Où commence et où finit chaque adresse écrite seule.
        var urls: [Int: Int] = [:]
        if line.contains("://") {
            for match in addresses.matches(line) {
                let range = NSRange(wholeLink(match.range, in: line), in: line)
                urls[range.location] = range.upperBound
            }
        }
        /// La fin d'un libellé de lien, et là où la lecture reprend.
        var label: (end: Int, next: Int)?
        var i = 0
        while i < units.count {
            if let inside = label, i == inside.end { (i, label) = (inside.next, nil); continue }
            if label == nil, let end = urls[i] { aim(i..<end, words(i..<end)); i = end; continue }
            let unit = units[i]
            switch unit {
            case back where i + 1 < units.count && escapable.contains(units[i + 1]):
                mark(i..<i + 1, .mark)
                i += 2
            case tick:
                guard let end = units[(i + 1)...].firstIndex(of: tick), end > i + 1, label.map({ end < $0.end }) ?? true else { i += 1; continue }
                mark(i + 1..<end, .code); mark(i..<i + 1, .mark); mark(end..<end + 1, .mark)
                spans.append(Span(style: .code, open: place(i..<i + 1), close: place(end..<end + 1)))
                i = end + 1
            case open where label == nil:
                guard let found = link(units, i), let href = address(words(found.url)) else { i += 1; continue }
                mark(i..<i + 1, .mark); mark(found.label.upperBound..<found.end, .mark)
                aim(found.label, href)
                links.append(Link(range: place(i..<found.end), label: place(found.label), href: words(found.url)))
                label = (found.label.upperBound, found.end)
                i += 1
            case star, low, tilde:
                var end = i
                while end < units.count, units[end] == unit { end += 1 }
                let (before, after) = (i > 0 ? units[i - 1] : nil, end < units.count ? units[end] : nil)
                // « 2*3*4 » et « nom_de_fichier » ne sont pas de l'italique : un signe seul se pose au bord d'un mot.
                let edge = unit == low || end - i == 1
                // Une espace avant le signe qui finit la ligne : la suite est en train de s'écrire, le style ne clignote pas. Ailleurs, « *.png et *.jpg » reste du texte.
                let writing = before == 32 && after == nil
                let stop = Stop(unit: unit, start: i, count: end - i, original: end - i,
                                opens: !isSpace(after) && !(edge && isWord(before)), closes: (!isSpace(before) || writing) && !(edge && isWord(after)))
                if stop.count <= (unit == tilde ? 2 : 3) { stops.append(stop) }
                i = end
            default: i += 1
            }
        }
        for (style, opening, closing) in pair(&stops) {
            mark(opening.upperBound..<closing.lowerBound, style)
            mark(opening, .mark); mark(closing, .mark)
            spans.append(Span(style: style, open: place(opening), close: place(closing)))
        }
        // Le code reste tel quel : un signe qui l'enjambe ne le change pas.
        var runs: [Run] = []
        var from = 0
        for i in 1...units.count where i == units.count || styles[i] != styles[from] || target[i] != target[from] {
            runs.append(Run(range: place(from..<i), style: styles[from], href: target[from] < 0 ? nil : hrefs[target[from]]))
            from = i
        }
        return (runs, spans, links)
    }

    /// `[texte](adresse)` à partir du crochet ouvrant.
    private static func link(_ units: [UInt16], _ start: Int) -> (label: Range<Int>, url: Range<Int>, end: Int)? {
        var i = start + 1
        while i < units.count, units[i] != close {
            if units[i] == open { return nil }
            i += units[i] == back ? 2 : 1
        }
        guard i > start + 1, i + 1 < units.count, units[i + 1] == left else { return nil }
        let label = start + 1..<i
        let from = i + 2
        var depth = 1
        var end = from
        while end < units.count {
            if units[end] == left { depth += 1 } else if units[end] == right { depth -= 1 }
            if depth == 0 { return (label, from..<end, end + 1) }
            end += 1
        }
        return nil
    }

    /// Chaque signe fermant cherche, en remontant, celui qui l'a ouvert.
    private static func pair(_ stops: inout [Stop]) -> [(Style, Range<Int>, Range<Int>)] {
        var out: [(Style, Range<Int>, Range<Int>)] = []
        for c in stops.indices where stops[c].closes {
            var o = c - 1
            while o >= 0, stops[c].count > 0 {
                let unit = stops[c].unit
                // « **gras* » attend son dernier signe : pas d'italique en passant.
                let fits = stops[o].original == stops[c].original || (unit != tilde && max(stops[o].original, stops[c].original) == 3)
                guard stops[o].unit == unit, stops[o].opens, stops[o].count > 0, fits else { o -= 1; continue }
                let use = unit == tilde ? stops[c].count : min(stops[o].count, stops[c].count) > 1 ? 2 : 1
                let end = stops[o].start + stops[o].count
                out.append((unit == tilde ? .strike : use == 2 ? .bold : .italic, end - use..<end, stops[c].start..<stops[c].start + use))
                stops[o].count -= use
                stops[c].start += use
                stops[c].count -= use
                for k in (o + 1)..<c { stops[k].count = 0 }
            }
        }
        return out
    }
}

/* --- L'e-mail --- */

private let mono = "font-family:ui-monospace,Menlo,Consolas,monospace"

extension Markdown {
    /// Le HTML envoyé. Les styles sont écrits dans les balises : une messagerie ne lit rien d'autre.
    public static func html(_ text: String) -> String {
        let text = text.unixLines
        return html(lines(text)[...], text as NSString, 0)
    }

    private static func html(_ lines: ArraySlice<Line>, _ text: NSString, _ level: Int) -> String {
        var out = ""
        var i = lines.startIndex
        /// Avance tant que les lignes vont ensemble.
        func block(_ belongs: (Line) -> Bool) -> ArraySlice<Line> {
            let start = i
            while i < lines.endIndex, belongs(lines[i]) { i += 1 }
            return lines[start..<i]
        }
        while i < lines.endIndex {
            let line = lines[i]
            if line.quote > level {
                out += "<blockquote style=\"margin:0;border-left:3px solid #d4d4d8;padding-left:12px\">\(html(block { $0.quote > level }, text, level + 1))</blockquote>"
                continue
            }
            switch line.kind {
            case .text:
                i += 1
                out += inline(line, text) + (i < lines.endIndex ? "<br>" : "")
            case .title(let size):
                i += 1
                out += "<h\(size) style=\"margin:0;font-size:\([1.5, 1.25, 1.1][size - 1])em;line-height:1.35\">\(inline(line, text))</h\(size)>"
            case .item:
                out += list(block { if case .item = $0.kind { $0.quote == level } else { false } }, text)
            case .fence, .code:
                i += 1
                let code = block { $0.kind == .code }
                if i < lines.endIndex { i += 1 }
                out += "<pre style=\"margin:0;padding:10px 12px;border-radius:8px;background:#f4f4f5;color:#18181b;white-space:pre-wrap;\(mono);font-size:.92em\"><code>\(code.map { escapeHtml(text.substring(with: $0.range)) }.joined(separator: "\n"))</code></pre>"
            }
        }
        return out
    }

    private static func inline(_ line: Line, _ text: NSString) -> String {
        var out = ""
        var link: String?
        func aim(_ href: String?) {
            guard href != link else { return }
            out += (link == nil ? "" : "</a>") + (href.map { "<a href=\"\(escapeHtml($0))\">" } ?? "")
            link = href
        }
        for run in line.runs where !run.style.contains(.mark) {
            aim(run.href)
            var piece = escapeHtml(text.substring(with: run.range))
            if run.style.contains(.code) { piece = "<code style=\"padding:1px 4px;border-radius:4px;background:#f4f4f5;color:#18181b;\(mono);font-size:.92em\">\(piece)</code>" }
            if run.style.contains(.strike) { piece = "<s>\(piece)</s>" }
            if run.style.contains(.italic) { piece = "<i>\(piece)</i>" }
            if run.style.contains(.bold) { piece = "<b>\(piece)</b>" }
            out += piece
        }
        aim(nil)
        return out
    }

    /// Deux espaces de plus que la ligne du dessus : une sous-liste.
    static func isDeeper(_ indent: Int, than other: Int) -> Bool { indent >= other + 2 }

    private static func list(_ lines: ArraySlice<Line>, _ text: NSString) -> String {
        var out = ""
        var levels: [(indent: Int, tag: String, next: Int, typed: Int?)] = []
        func leave() { out += "</li></\(levels.removeLast().tag)>" }
        for line in lines {
            guard case .item(let number, let indent) = line.kind else { continue }
            let tag = number == nil ? "ul" : "ol"
            while levels.count > 1, let last = levels.last, indent < last.indent { leave() }
            var opens = levels.last.map { isDeeper(indent, than: $0.indent) } ?? true
            if !opens { if levels[levels.count - 1].tag == tag { out += "</li>" } else { leave(); opens = true } }
            if opens {
                let first = number ?? 1
                out += "<\(tag)\(number != nil && first != 1 ? " start=\"\(first)\"" : "") style=\"margin:0 0 0 24px;padding:0\"><li>"
                levels.append((indent, tag, first + 1, number))
            } else {
                // Un numéro répété, ou un « 1. » partout, suit les autres ; tout autre numéro tapé reste ce qu'il est.
                let level = levels[levels.count - 1]
                let own = number.map { $0 == level.typed || $0 == 1 ? level.next : $0 } ?? level.next
                out += own == level.next ? "<li>" : "<li value=\"\(own)\">"
                (levels[levels.count - 1].next, levels[levels.count - 1].typed) = (own + 1, number)
            }
            out += inline(line, text)
        }
        while !levels.isEmpty { leave() }
        return out
    }
}

/* --- Depuis un e-mail --- */

extension Markdown {
    private static let bullet = Pattern(#"^( *)• "#)
    private static let special = Pattern(#"[\\`*_~\[]"#)
    private static let inLabel = Pattern(#"[\\`*_~]"#)
    /// `[texte](adresse)`, même si l'un des deux contient des crochets ou des parenthèses.
    static func written(link label: String, to address: String) -> String {
        let safe = label.replacingOccurrences(of: "[", with: "\\[").replacingOccurrences(of: "]", with: "\\]")
        return "[\(safe)](\(address.replacingOccurrences(of: "(", with: "%28").replacingOccurrences(of: ")", with: "%29").replacingOccurrences(of: " ", with: "%20")))"
    }

    /// Un texte mis en forme ailleurs, réécrit avec les signes qui le redonnent.
    static func source(_ segments: [Segment]) -> String {
        var out = ""
        for segment in segments {
            for (i, piece) in segment.text.lines.enumerated() {
                if i > 0 { out += "\n" }
                if piece.isEmpty { continue }
                let atStart = out.isEmpty || out.hasSuffix("\n")
                if atStart { out += (segment.quote ? "> " : "") + (segment.title > 0 ? String(repeating: "#", count: segment.title) + " " : "") }
                out += written(atStart ? bullet.replace(piece, "$1- ") : piece, segment)
            }
        }
        return out
    }
    private static func written(_ piece: String, _ style: Segment) -> String {
        let core = piece.trimmed
        // Les signes se posent contre les mots : les espaces restent dehors.
        guard !core.isEmpty, let found = piece.range(of: core) else { return piece }
        var text = core
        let hasSigns = lines(core).contains { $0.runs.contains { $0.style != [] } }
        let label = style.href.map { $0 != core } == true
        if style.code { text = "`\(text)`" } else if hasSigns { text = (label ? inLabel : special).replace(text, #"\\$0"#) }
        if style.strike { text = "~~\(text)~~" }
        if style.italic { text = "_\(text)_" }
        if style.bold { text = "**\(text)**" }
        if let href = style.href, label { text = written(link: text, to: href) }
        return piece[..<found.lowerBound] + text + piece[found.upperBound...]
    }
}
