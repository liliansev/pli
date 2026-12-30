import Foundation

/// Ce qu'un bouton ou un raccourci sait mettre en forme.
public enum Format: CaseIterable, Sendable { case bold, italic, strike, title, bullets, numbers, quote, link, code }

/// Les gestes d'écriture : mettre en gras, continuer une liste, décaler un élément.
extension Markdown {
    /// Un remplacement à faire dans le champ, et la sélection qui suit.
    public struct Edit: Hashable, Sendable {
        public var range: NSRange
        public var text: String
        public var selection: NSRange
    }
    private typealias Change = (range: NSRange, text: String)

    /* --- Styles --- */

    /// Les mises en forme de la sélection, pour allumer leurs boutons.
    public static func active(in text: String, _ selection: NSRange) -> Set<Format> {
        let (whole, all) = (text as NSString, lines(text))
        let touched = lines(all, selection)
        var out: Set<Format> = []
        for (format, style) in styles where covers(touched, style, selection, whole) { out.insert(format) }
        if link(in: all, selection) != nil { out.insert(.link) }
        let filled = touched.filter { $0.range.length > 0 }
        if filled.isEmpty { return out }
        for format in [Format.title, .bullets, .numbers, .quote] where filled.allSatisfy({ has($0, format) }) { out.insert(format) }
        if filled.allSatisfy({ $0.kind == .code || $0.kind == .fence }) { out.insert(.code) }
        return out
    }

    /// Met en forme la sélection, ou retire la mise en forme si elle y est déjà. Sans sélection, c'est le mot sous le curseur.
    public static func toggle(_ format: Format, in text: String, _ selection: NSRange) -> Edit {
        let (whole, all) = (text as NSString, lines(text))
        let touched = lines(all, selection)
        if let style = styles[format], format != .code || (touched.count == 1 && touched[0].kind != .code && touched[0].kind != .fence) {
            return toggle(style, touched, whole, selection)
        }
        return format == .code ? toggleBlock(all, touched, whole, selection) : toggleLines(format, touched, whole, selection)
    }

    private static let styles: [Format: Style] = [.bold: .bold, .italic: .italic, .strike: .strike, .code: .code]
    private static func signs(_ style: Style) -> String { style == .bold ? "**" : style == .italic ? "_" : style == .strike ? "~~" : "`" }

    private static func lines(_ all: [Line], _ selection: NSRange) -> [Line] {
        all.filter { line in
            guard line.range.location <= selection.upperBound, line.range.upperBound >= selection.location else { return false }
            // Une sélection qui s'arrête au tout début d'une ligne ne la prend pas.
            return selection.length == 0 || line.range.location < selection.upperBound || line.range.location == selection.location
        }
    }
    /// La part de la sélection qui porte du texte dans cette ligne, sans les espaces du bord.
    private static func piece(_ line: Line, _ selection: NSRange, _ whole: NSString) -> NSRange? {
        var from = max(line.prefix.upperBound, selection.location)
        var to = min(line.range.upperBound, selection.upperBound)
        guard from <= to else { return nil }
        func isBlank(_ at: Int) -> Bool { Unicode.Scalar(whole.character(at: at))?.properties.isWhitespace ?? false }
        if selection.length == 0 {
            while from > line.prefix.upperBound, isWord(whole.character(at: from - 1)) { from -= 1 }
            while to < line.range.upperBound, isWord(whole.character(at: to)) { to += 1 }
            // Curseur au bord d'un mot : on écrit la suite, on ne reprend pas ce qui précède.
            if from == selection.location || to == selection.location { return NSRange(location: selection.location, length: 0) }
        } else {
            while from < to, isBlank(from) { from += 1 }
            while to > from, isBlank(to - 1) { to -= 1 }
            if from == to { return nil }
        }
        return NSRange(location: from, length: to - from)
    }
    private static func wholeWords(_ piece: NSRange, _ line: Line, _ whole: NSString) -> NSRange {
        var (from, to) = (piece.location, piece.upperBound)
        while from > line.prefix.upperBound, isWord(whole.character(at: from - 1)) { from -= 1 }
        while to < line.range.upperBound, isWord(whole.character(at: to)) { to += 1 }
        return NSRange(location: from, length: to - from)
    }
    /// Un curseur seul est dans le style tant qu'il est entre ses deux signes ; une sélection peut les comprendre.
    private static func holds(_ span: Span, _ piece: NSRange) -> Bool {
        piece.length == 0 ? span.open.upperBound <= piece.location && span.close.location >= piece.location
            : span.open.location <= piece.location && span.close.upperBound >= piece.upperBound
    }

    private static func covers(_ touched: [Line], _ style: Style, _ selection: NSRange, _ whole: NSString) -> Bool {
        let pieces = touched.compactMap { line in piece(line, selection, whole).map { (line, $0) } }
        return !pieces.isEmpty && pieces.allSatisfy { line, piece in line.spans.contains { $0.style == style && holds($0, piece) } }
    }

    private static func toggle(_ style: Style, _ touched: [Line], _ whole: NSString, _ selection: NSRange) -> Edit {
        let sign = signs(style)
        let isOn = covers(touched, style, selection, whole)
        var changes: [Change] = []
        for line in touched where line.kind != .fence && line.kind != .code {
            guard var piece = piece(line, selection, whole) else { continue }
            let near = line.spans.filter { $0.style == style && $0.open.location <= piece.upperBound && $0.close.upperBound >= piece.location }
            if isOn {
                for span in near where holds(span, piece) {
                    // Curseur au bout du passage : on en sort, comme en éteignant le gras avant de continuer.
                    if piece.length == 0, piece.location == span.close.location { return finish(whole, whole as String, NSRange(location: span.close.upperBound, length: 0)) }
                    changes += [(span.open, ""), (span.close, "")]
                }
                continue
            }
            if piece.length == 0 {
                let length = (sign as NSString).length
                // Juste après un passage qu'on vient de fermer : on y rentre, au lieu d'en ouvrir un autre collé au premier.
                if let span = near.first(where: { $0.close.upperBound == piece.location }) { return finish(whole, whole as String, NSRange(location: span.close.location, length: 0)) }
                let around = NSRange(location: piece.location - length, length: length * 2)
                if around.location >= line.prefix.upperBound, around.upperBound <= line.range.upperBound, whole.substring(with: around) == sign + sign {
                    return finish(whole, whole.replacingCharacters(in: around, with: ""), NSRange(location: around.location, length: 0))
                }
                // Collé à un mot, un signe seul ne se lirait pas : il prend ce mot. Sinon, rien à entourer, les signes s'ouvrent autour du curseur.
                if style == .italic { piece = wholeWords(piece, line, whole) }
                return finish(whole, whole.replacingCharacters(in: piece, with: sign + whole.substring(with: piece) + sign), NSRange(location: selection.location + length, length: 0))
            }
            // Un signe seul se pose au bord d'un mot : on prend le mot entier.
            if style == .italic { piece = wholeWords(piece, line, whole) }
            // Ce qui l'est déjà en partie ne se met pas deux fois.
            for span in near { changes += [(span.open, ""), (span.close, "")]; piece = NSUnionRange(piece, NSUnionRange(span.open, span.close)) }
            changes += [(NSRange(location: piece.location, length: 0), sign), (NSRange(location: piece.upperBound, length: 0), sign)]
        }
        let edit = rewrite(whole, changes, selection)
        return finish(whole, edit.text, edit.selection)
    }

    /* --- Lignes entières --- */

    private static func has(_ line: Line, _ format: Format) -> Bool {
        switch (format, line.kind) {
        case (.title, .title): true
        case (.bullets, .item(let number, _)): number == nil
        case (.numbers, .item(let number, _)): number != nil
        case (.quote, _): line.quote > 0
        default: false
        }
    }
    /// Les signes de citation du début de la ligne, puis le reste du préfixe.
    private static func split(_ line: Line, _ whole: NSString) -> (quote: String, rest: String) {
        let prefix = whole.substring(with: line.prefix)
        guard line.quote > 0, let last = prefix.lastIndex(of: ">") else { return ("", prefix) }
        let end = prefix.index(last, offsetBy: 2, limitedBy: prefix.endIndex) ?? prefix.endIndex
        return (String(prefix[..<end]), String(prefix[end...]))
    }

    private static func toggleLines(_ format: Format, _ touched: [Line], _ whole: NSString, _ selection: NSRange) -> Edit {
        let usable = touched.filter { $0.kind != .code && $0.kind != .fence }
        let filled = usable.filter { $0.range.length > 0 }
        let targets = filled.isEmpty ? Array(usable.prefix(1)) : filled
        let isOn = !targets.isEmpty && targets.allSatisfy { has($0, format) }
        var changes: [Change] = []
        var number = 0
        for line in targets {
            let (quote, rest) = split(line, whole)
            var (marks, kept) = (quote, rest)
            let indent = String(rest.prefix { $0 == " " || $0 == "\t" })
            switch format {
            case .quote: marks = isOn ? "" : quote.isEmpty ? "> " : quote
            case .title: kept = isOn ? "" : "## "
            case .bullets: kept = isOn ? "" : indent + "- "
            default: number += 1; kept = isOn ? "" : indent + "\(number). "
            }
            changes.append((line.prefix, marks + kept))
        }
        let edit = rewrite(whole, changes, selection)
        return finish(whole, edit.text, edit.selection)
    }

    /// Plusieurs lignes de code tiennent entre deux lignes « ``` ».
    private static func toggleBlock(_ all: [Line], _ touched: [Line], _ whole: NSString, _ selection: NSRange) -> Edit {
        var changes: [Change] = []
        let fences = all.filter { $0.kind == .fence }.map(\.range)
        let blocks = stride(from: 0, to: fences.count - 1, by: 2).map { (top: fences[$0], bottom: fences[$0 + 1]) }
        if let block = blocks.first(where: { $0.top.location <= selection.upperBound && $0.bottom.upperBound >= selection.location }) {
            changes = [block.top, block.bottom].map { line in
                // La dernière ligne du texte part avec le retour qui la précède.
                (line.upperBound < whole.length ? NSRange(location: line.location, length: line.length + 1) : NSRange(location: line.location - 1, length: line.length + 1), "")
            }
        } else if let first = touched.first, let last = touched.last {
            changes = [(NSRange(location: first.range.location, length: 0), "```\n"), (NSRange(location: last.range.upperBound, length: 0), "\n```")]
        }
        let edit = rewrite(whole, changes, selection)
        return finish(whole, edit.text, edit.selection)
    }

    /* --- Listes --- */

    /// Retour à la ligne dans une liste ou une citation : la suivante commence déjà. Sur une ligne vide, on en sort. `nil` : un retour ordinaire.
    public static func newline(in text: String, _ selection: NSRange) -> Edit? {
        let (whole, all) = (text as NSString, lines(text))
        guard let at = all.firstIndex(where: { $0.range.location <= selection.location && $0.range.upperBound >= selection.location }) else { return nil }
        let line = all[at]
        guard line.prefix.length > 0, selection.location >= line.prefix.upperBound else { return nil }
        if case .title = line.kind { return nil }
        if line.body.length == 0, selection.length == 0 {
            let edit = rewrite(whole, [(line.prefix, "")], selection)
            return finish(whole, edit.text, edit.selection)
        }
        var (next, rest) = split(line, whole)
        if case .item(let number, _) = line.kind, let number {
            rest = rest.replacingOccurrences(of: "\(number)", with: "\(number + 1)")
        }
        next += rest
        let start = selection.location + 1 + (next as NSString).length
        let edit = rewrite(whole, [(selection, "\n" + next)], selection)
        let counted = recount(edit.text, from: at + 1, NSRange(location: start, length: 0))
        return finish(whole, counted.text, counted.selection)
    }

    /// Décale les éléments de liste sélectionnés. `nil` : la sélection n'est pas dans une liste, ou déjà au bord.
    public static func indent(in text: String, _ selection: NSRange, by step: Int) -> Edit? {
        let (whole, all) = (text as NSString, lines(text))
        let touched = lines(all, selection)
        guard let first = all.firstIndex(where: { $0.range == touched.first?.range }) else { return nil }
        // Rien au-dessus où s'accrocher, ou déjà un cran plus loin : la touche Tab garde alors son rôle.
        if step > 0 {
            guard first > 0, case .item(_, let above) = all[first - 1].kind, case .item(_, let own) = all[first].kind, !isDeeper(own, than: above) else { return nil }
        }
        var changes: [Change] = []
        for line in touched {
            guard case .item = line.kind else { return nil }
            let start = line.range.location + (split(line, whole).quote as NSString).length
            if step > 0 { changes.append((NSRange(location: start, length: 0), "    ")); continue }
            var length = 0
            while length < 4, whole.character(at: start + length) == 32 { length += 1 }
            if length == 0, whole.character(at: start) == 9 { length = 1 }
            if length > 0 { changes.append((NSRange(location: start, length: length), "")) }
        }
        if changes.isEmpty { return nil }
        let edit = rewrite(whole, changes, selection)
        let counted = recount(edit.text, from: first, edit.selection)
        return finish(whole, counted.text, counted.selection)
    }

    /// Renumérote une liste à partir d'une ligne, niveau par niveau.
    private static func recount(_ text: String, from start: Int, _ selection: NSRange) -> (text: String, selection: NSRange) {
        let (whole, all) = (text as NSString, lines(text))
        func item(_ i: Int) -> (number: Int?, indent: Int)? { if all.indices.contains(i), case .item(let number, let indent) = all[i].kind { (number, indent) } else { nil } }
        var top = start
        while item(top - 1) != nil { top -= 1 }
        var levels: [(indent: Int, last: Int?)] = []
        var changes: [Change] = []
        var i = top
        while let (number, indent) = item(i) {
            while levels.count > 1, let last = levels.last, indent < last.indent { levels.removeLast() }
            let deeper = levels.last.map { isDeeper(indent, than: $0.indent) } ?? true
            if deeper { levels.append((indent, nil)) }
            var shown = number
            if let number {
                if i >= start, i > top { shown = (levels[levels.count - 1].last ?? 0) + 1 }
                if let shown, shown != number {
                    let digits = whole.range(of: "\(number)", range: all[i].prefix)
                    if digits.location != NSNotFound { changes.append((digits, "\(shown)")) }
                }
            }
            levels[levels.count - 1].last = shown
            i += 1
        }
        return rewrite(whole, changes, selection)
    }

    /* --- Liens --- */

    /// Le lien sous la sélection : ce qu'il occupe, son texte et son adresse. Une adresse écrite seule n'a pas de texte.
    public static func link(in text: String, _ selection: NSRange) -> (range: NSRange, label: String, address: String)? {
        let whole = text as NSString
        guard let found = link(in: lines(text), selection) else { return nil }
        let label = found.label.map(whole.substring) ?? ""
        return (found.range, label.replacingOccurrences(of: "\\[", with: "[").replacingOccurrences(of: "\\]", with: "]"), found.address)
    }
    private static func link(in all: [Line], _ selection: NSRange) -> (range: NSRange, label: NSRange?, address: String)? {
        func holds(_ range: NSRange) -> Bool { range.location <= selection.location && range.upperBound >= selection.upperBound }
        for line in all where holds(line.range) {
            if let link = line.links.first(where: { holds($0.range) }) { return (link.range, link.label, link.href) }
            if let run = line.runs.first(where: { $0.href != nil && !$0.style.contains(.mark) && holds($0.range) }), let href = run.href { return (run.range, nil, href) }
        }
        return nil
    }
    /// Pose un lien, ou le retire quand l'adresse est vide.
    public static func setLink(in text: String, _ range: NSRange, label: String, address: String) -> Edit {
        let whole = text as NSString
        let (label, address) = (label.replacingOccurrences(of: "\n", with: " ").trimmed, address.trimmed)
        var written = label
        if !address.isEmpty {
            let shown = label.isEmpty ? address : label
            written = shown == address && address.contains("://") ? address : self.written(link: shown, to: address)
        }
        return finish(whole, whole.replacingCharacters(in: range, with: written), NSRange(location: range.location + (written as NSString).length, length: 0))
    }

    /* --- Récrire --- */

    /// Applique des changements qui ne se chevauchent pas, et déplace la sélection avec le texte qu'elle tient.
    private static func rewrite(_ whole: NSString, _ changes: [Change], _ selection: NSRange) -> (text: String, selection: NSRange) {
        let sorted = changes.enumerated().sorted { ($0.element.range.location, $0.element.range.length, $0.offset) < ($1.element.range.location, $1.element.range.length, $1.offset) }.map(\.element)
        var out = ""
        var (at, start, end) = (0, selection.location, selection.upperBound)
        for (range, text) in sorted {
            guard range.location >= at else { continue }
            let grown = (text as NSString).length - range.length
            // Un signe posé juste au bord reste en dehors de la sélection.
            if range.upperBound <= selection.location { start += grown } else if range.location < selection.location { start -= selection.location - range.location }
            if range.upperBound < selection.upperBound || (range.upperBound == selection.upperBound && (range.length > 0 || selection.length == 0)) { end += grown }
            else if range.location < selection.upperBound { end -= selection.upperBound - range.location }
            out += whole.substring(with: NSRange(location: at, length: range.location - at)) + text
            at = range.upperBound
        }
        out += whole.substring(from: at)
        return (out, NSRange(location: max(start, 0), length: max(end - start, 0)))
    }

    /// Le plus petit remplacement qui mène d'un texte à l'autre : le reste du champ ne bouge pas, et l'annulation non plus.
    private static func finish(_ before: NSString, _ after: String, _ selection: NSRange) -> Edit {
        let next = after as NSString
        let shortest = min(before.length, next.length)
        var head = 0
        while head < shortest, before.character(at: head) == next.character(at: head) { head += 1 }
        var tail = 0
        while tail < shortest - head, before.character(at: before.length - 1 - tail) == next.character(at: next.length - 1 - tail) { tail += 1 }
        // Ne jamais couper un emoji en deux.
        while head > 0, before.length > head, before.rangeOfComposedCharacterSequence(at: head).location < head { head -= 1 }
        while tail > 0, before.rangeOfComposedCharacterSequence(at: before.length - tail).location < before.length - tail { tail -= 1 }
        return Edit(range: NSRange(location: head, length: before.length - head - tail), text: next.substring(with: NSRange(location: head, length: next.length - head - tail)), selection: selection)
    }
}
