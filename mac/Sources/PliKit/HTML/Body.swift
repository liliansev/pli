import Foundation

public struct Segment: Hashable, Sendable {
    public var text: String
    public var href: String?
    public var bold = false
    public var italic = false
    public var strike = false
    public var code = false
    /// Niveau de titre, de 1 à 3. Zéro : du texte courant.
    public var title = 0
    public var quote = false
    public init(_ text: String) { self.text = text }
    func with(_ text: String) -> Segment { var next = self; next.text = text; return next }
    func sameStyle(_ other: Segment) -> Bool { with("") == other.with("") }
}

/// Ce qu'on montre d'un message dans sa bulle.
public enum MessageBody: Hashable, Sendable {
    public struct Plain: Hashable, Sendable {
        public var segments: [Segment]
        public var plain: String
        /// L'e-mail complet contient autre chose : citation, signature.
        public var hasMore: Bool
        public var forwarded: Bool
        public var emojiOnly: Bool
    }
    case text(Plain)
    /// Newsletter, billet, facture : la mise en page compte.
    case rich
}

/// Un message cité sous une réponse.
public struct Quoted: Hashable, Sendable {
    public var who = ""
    /// Vide quand l'e-mail cité ne donne que le nom.
    public var email = ""
    public var when = ""
    public var segments: [Segment] = []
}
public struct Letter: Hashable, Sendable {
    public var segments: [Segment]
    public var history: [Quoted]
}

private let quoteClasses: Set = ["gmail_quote", "gmail_quote_container", "gmail_extra", "moz-cite-prefix", "yahoo_quoted", "protonmail_quote"]
private let signatureClasses: Set = ["gmail_signature", "gmail_signature_prefix", "moz-signature", "protonmail_signature_block"]
private func isQuote(_ node: HTMLNode) -> Bool { node.hasClass(quoteClasses) || (node.tag == "blockquote" && node.attributes["type"] == "cite") }
private func isSignature(_ node: HTMLNode) -> Bool { node.hasClass(signatureClasses) || node.id == "Signature" || node.id == "ms-outlook-mobile-signature" }

/// Lignes qui annoncent une citation dans un texte brut.
private let quoteStart = [
    Pattern(#"^\s*Le\s.{6,120}\sa écrit\s*:?\s*$"#, .caseInsensitive),
    Pattern(#"^\s*On\s.{6,120}\swrote\s*:\s*$"#, .caseInsensitive),
    Pattern(#"^\s*-{2,}\s*(Original Message|Message d'origine|Message original|Forwarded message|Message transféré)\s*-{2,}"#, .caseInsensitive),
    Pattern(#"^_{20,}\s*$"#),
]
private let forwardedMark = Pattern(#"-{3,}\s*(Forwarded message|Message transféré)\s*-{3,}"#, .caseInsensitive)
private let fromLine = Pattern(#"^[\s*]*(De|From)[\s*]*:"#, .caseInsensitive)
private let sentLine = Pattern(#"(Envoyé|Sent|Date)[\s*]*:"#, .caseInsensitive)
private let subjectLine = Pattern(#"(Objet|Subject)[\s*]*:"#, .caseInsensitive)
/// Outlook ne balise pas l'historique : il pose un en-tête « De, Envoyé, À, Objet », puis tout le reste.
private func isHeader(_ text: String) -> Bool {
    fromLine.test(text) && sentLine.test(String(text.prefix(600))) && subjectLine.test(String(text.prefix(1200)))
}
private let attribution = Pattern(#"^\s*(Le|On)\s[\s\S]{6,200}\s(a écrit|wrote)\s*:?\s*$"#, .caseInsensitive)
/// Un formulaire de contact aussi peut lister « De, Date, Objet » : on ne coupe que dans une réponse ou un transfert.
private let answer = Pattern(#"^\s*(re|r|ré|rép|aw|tr|fw|fwd|wg)\s*:"#, .caseInsensitive)
private let transfer = Pattern(#"^\s*(tr|fw|fwd|wg)\s*:"#, .caseInsensitive)
private let blocks: Set = ["p", "div", "li", "tr", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "table", "section", "article", "pre", "hr"]
private let urls = Pattern(#"\b(?:https?://|www\.)[^\s<>"']+[^\s<>"'.,;:!?)\]}]"#)
private let safe = Pattern(#"^(https?:|mailto:|tel:)"#, .caseInsensitive)
private let spaces = Pattern(#"[\t\n\r ]+"#)
private let manyLines = Pattern(#"\n{3,}"#)
/// Dans Outlook, un paragraphe est une simple ligne : l'espace vient d'un paragraphe vide.
private let outlookClass = Pattern(#"\bx?_?Mso"#)
/// Un trait à gauche : une citation écrite dans le message. Sans lui, « blockquote » n'est souvent qu'un retrait.
private let leftBar = Pattern(#"border-left"#)
private let noMargin = Pattern(#"margin(-bottom)?:\s*0"#)

public func safeHref(_ href: String) -> String? { safe.test(href.trimmed) ? href.trimmed : nil }

private func linkify(_ segment: Segment) -> [Segment] {
    guard segment.href == nil, !segment.code else { return [segment] }
    var out: [Segment] = []
    var at = segment.text.startIndex
    func piece(_ text: Substring, _ href: String? = nil) {
        var next = segment
        (next.text, next.href) = (String(text), href)
        out.append(next)
    }
    for match in urls.matches(segment.text) {
        if match.range.lowerBound > at { piece(segment.text[at..<match.range.lowerBound]) }
        piece(segment.text[match.range], match[0].hasPrefix("www.") ? "https://\(match[0])" : match[0])
        at = match.range.upperBound
    }
    if at < segment.text.endIndex { piece(segment.text[at...]) }
    return out
}

/// Ce qu'une balise change au texte qu'elle contient.
private func styled(_ node: HTMLNode, _ style: Segment) -> Segment {
    var next = style
    switch node.tag {
    case "b", "strong": next.bold = true
    case "i", "em": next.italic = true
    case "s", "del", "strike": next.strike = true
    case "code": next.code = true
    case "h1": next.title = 1
    case "h2": next.title = 2
    case "h3", "h4", "h5", "h6": next.title = 3
    case "blockquote": if leftBar.test(node.attributes["style"] ?? "") { next.quote = true }
    case "a": next.href = safeHref(node.attributes["href"] ?? "") ?? next.href
    default: break
    }
    return next
}

/// Un numéro démesuré ferait déborder le compte : l'e-mail d'un inconnu ne doit pas arrêter l'app.
private func listNumber(_ value: String?) -> Int? { value.flatMap { Int($0.trimmed) }.flatMap { (-1_000_000...1_000_000).contains($0) ? $0 : nil } }

/// Met à plat un morceau d'e-mail : du texte, ses liens et ses emphases.
private func flatten(_ root: HTMLNode) -> [Segment] {
    var segments: [Segment] = []
    let bare = Segment("")
    func push(_ text: String, _ style: Segment) {
        if text.isEmpty { return }
        if let last = segments.last, last.sameStyle(style) { segments[segments.count - 1].text += text; return }
        var next = style
        next.text = text
        segments.append(next)
    }
    /// Une puce vient d'être posée : le texte la suit sur la même ligne, même s'il est dans son propre paragraphe.
    var bulleted = false
    func breakLine() { if !bulleted, let last = segments.last, !last.text.hasSuffix("\n") { push("\n", bare) } }
    func read(_ node: HTMLNode, _ style: Segment, _ raw: Bool) {
        let text = raw ? node.text.unixLines : spaces.replace(node.text, " ")
        let atStart = bulleted || segments.last?.text.hasSuffix("\n") ?? true
        let shown = atStart && !raw ? text.trimmedStart : text
        if !shown.isEmpty { bulleted = false }
        push(shown, style)
    }
    /// Où en est chaque liste numérotée, comme l'afficherait un navigateur.
    var counts: [ObjectIdentifier: Int] = [:]
    func number(_ item: HTMLNode) -> Int? {
        guard let list = item.parent, list.tag == "ol" else { return nil }
        let own = listNumber(item.attributes["value"]) ?? counts[ObjectIdentifier(list)] ?? listNumber(list.attributes["start"]) ?? 1
        counts[ObjectIdentifier(list)] = own + 1
        return own
    }
    func bullet(_ item: HTMLNode, _ depth: Int) {
        bulleted = false
        breakLine()
        push(String(repeating: "   ", count: max(depth - 1, 0)) + (number(item).map { "\($0). " } ?? "• "), bare)
        bulleted = true
    }
    func endParagraph(_ node: HTMLNode) {
        if node.parent?.tag == "li" { return }
        let line = outlookClass.test(node.classes) || noMargin.test(node.attributes["style"] ?? "")
        if !line || node.textContent.trimmed.isEmpty { push("\n", bare) }
    }
    // Un e-mail piégé imbrique ses balises très loin : chaque étage doit peser le moins possible.
    func walk(_ node: HTMLNode, _ style: Segment, _ depth: Int, _ raw: Bool) {
        if node.isText { return read(node, style, raw) }
        if node.tag == "br" { bulleted = false; return push("\n", bare) }
        let block = blocks.contains(node.tag)
        if block { breakLine() }
        if node.tag == "li" { bullet(node, depth) }
        let next = styled(node, style)
        for child in node.children { walk(child, next, node.tag == "ul" || node.tag == "ol" ? depth + 1 : depth, raw || node.tag == "pre") }
        if node.tag == "li" { bulleted = false }
        if block { breakLine() }
        if node.tag == "p" { endParagraph(node) }
    }
    walk(root, bare, 0, false)
    return segments
}
private func textOf(_ node: HTMLNode) -> String { flatten(node).map(\.text).joined() }

/// Retire du message l'historique cité, et rend son texte.
private func takeHistory(_ body: HTMLNode, _ subject: String) -> (forwarded: Bool, history: String) {
    var history: [String] = []
    var start = body.all { $0.id.hasSuffix("appendonsend") || $0.id.hasSuffix("divRplyFwdMsg") }.first
    if start == nil, answer.test(subject) {
        // Le voisin de chacun, une fois pour toutes.
        var following: [ObjectIdentifier: HTMLNode] = [:]
        for parent in [body] + body.descendants {
            let elements = parent.children.filter { !$0.isText }
            for (node, next) in zip(elements, elements.dropFirst()) { following[ObjectIdentifier(node)] = next }
        }
        start = body.all { ["p", "div", "td"].contains($0.tag) }.prefix(4000).first { block in
            var text = block.textContent
            guard fromLine.test(text) else { return false }
            // L'en-tête tient dans un bloc, ou sur une ligne par paragraphe.
            var next = following[ObjectIdentifier(block)]
            for _ in 0..<5 { if let node = next { text += "\n" + node.textContent; next = following[ObjectIdentifier(node)] } }
            return isHeader(text)
        }
    }
    if let start { history.append(textOf(start.cutToEnd(of: body))) }
    let quotes = body.all(isQuote)
    let forwarded = (start != nil && transfer.test(subject)) || quotes.contains { forwardedMark.test($0.textContent) }
    for quote in quotes where !quote.hasAncestor(isQuote) { history.append(textOf(quote)) }
    HTMLNode.remove(quotes)
    // « Le … a écrit : » suivi d'une citation sans marque particulière.
    var taken: [HTMLNode] = []
    for parent in [body] + body.all({ $0.children.contains { $0.tag == "blockquote" } }) where !parent.hasAncestor({ node in taken.contains { $0 === node } }) {
        var before: [HTMLNode] = []
        for node in parent.children where !node.isText {
            if node.tag == "blockquote", let intro = before.last, attribution.test(intro.textContent) {
                history.append(textOf(intro) + "\n" + textOf(node))
                taken += [before.removeLast(), node]
            } else { before.append(node) }
        }
    }
    HTMLNode.remove(taken)
    return (forwarded, history.joined(separator: "\n"))
}

private struct Source { var segments: [Segment]; var forwarded: Bool; var hasMore: Bool; var history: String }

private func fromHtml(_ message: Message, signed: Bool) -> Source {
    let body = HTMLNode.parse(message.html)
    HTMLNode.remove(body.all { unread.contains($0.tag) })
    let (forwarded, history) = takeHistory(body, message.subject)
    let signatures = body.all(isSignature)
    if !signed { HTMLNode.remove(signatures) }
    return Source(segments: flatten(body), forwarded: forwarded, hasMore: !history.trimmed.isEmpty || !signatures.isEmpty, history: history)
}

private let quoteMarks = Pattern(#"^[> ]+"#, .anchorsMatchLines)
private let quotedFrom = Pattern(#"^[\s*>]*(De|From)[\s*]*:"#, .caseInsensitive)
private func startsHeader(_ lines: [String], _ i: Int) -> Bool {
    quotedFrom.test(lines[i]) && isHeader(quoteMarks.replace(lines[i..<min(lines.count, i + 8)].joined(separator: "\n")))
}
private let quotedOrEmpty = Pattern(#"^\s*(>.*)?$"#)

private func fromText(_ message: Message, signed: Bool) -> Source {
    let lines = message.text.unixLines.lines
    let answering = answer.test(message.subject)
    let start = lines.indices.first { i in
        quoteStart.contains { $0.test(lines[i]) }
            || (i + 1 < lines.count && quoteStart.prefix(2).contains { $0.test(lines[i] + " " + lines[i + 1]) })
            || (answering && startsHeader(lines, i))
    }
    var end = start ?? lines.count
    while end > 0, quotedOrEmpty.test(lines[end - 1]) { end -= 1 }
    let history = lines[end...].joined(separator: "\n")
    let signature = lines[..<end].firstIndex(of: "-- ")
    let kept = lines[..<(signed ? end : signature ?? end)].joined(separator: "\n").trimmedEnd
    return Source(
        segments: [Segment(kept)],
        forwarded: forwardedMark.test(message.text) || (start.map { transfer.test(message.subject) && startsHeader(lines, $0) } ?? false),
        hasMore: !history.trimmed.isEmpty || signature != nil, history: history)
}

/* --- Les messages cités, un par un --- */

private let addressInName = Pattern(#"\s*[<\[(]?(?:mailto:)?[^\s<\[(]+@[^\s>\])]+[>\])]*"#)
private let stars = Pattern(#"["*]"#)
private let brackets = Pattern(#"[<>"*]"#)
private let anyEmail = Pattern(#"[^\s<>\[\]():;,"*]+@[^\s<>\[\]():;,"*]+"#)
private func nameOnly(_ value: String) -> String {
    let name = stars.replace(addressInName.replace(value)).trimmed
    return name.isEmpty ? brackets.replace(value).trimmed : name
}
private func emailOnly(_ value: String) -> String { anyEmail.first(value)?[0].lowercased() ?? "" }

private let englishDay = Pattern(#"\b(Mon|Tue|Wed|Thu|Fri|Sat|Sun).*\d{4}"#)
/// Une date anglaise est redite en français ; les autres restent telles qu'écrites.
private func quotedDate(_ value: String) -> String {
    if englishDay.test(value), let date = Dates.fromEnglish(value.trimmed) { return Dates.full(date) }
    return value.replacingOccurrences(of: "*", with: "").trimmed
}

private let intro = Pattern(#"^(?:Le|On)\s+(.*?\d{1,2}\s?[:h]\s?\d{2}(?::\d{2})?(?:\s?[AP]M)?),?\s+(.+?)\s+(?:a écrit|wrote)\s*:?\s*$"#, .caseInsensitive)
private let introStart = Pattern(#"^\s*(Le|On)\s"#)
private let leadingQuote = Pattern(#"^(\s*>)+\s?"#)
private let whenLine = Pattern(#"^[\s*]*(?:Envoyé|Sent|Date)[\s*]*:(.*)$"#, .caseInsensitive)
private let objectLine = Pattern(#"^[\s*]*(Objet|Subject)[\s*]*:"#, .caseInsensitive)
private let toLine = Pattern(#"^[\s*]*(À|To|Cc)[\s*]*:"#, .caseInsensitive)
private let beforeColon = Pattern(#"^[^:]*:"#)
private let looseBlanks = Pattern(#"\n\s*\n\s*(\n\s*)+"#)

private func splitHistory(_ text: String) -> [Quoted] {
    let lines = text.unixLines.replacingOccurrences(of: "\u{a0}", with: " ").lines.map { leadingQuote.replace($0).trimmedEnd }
    var parts: [(from: Quoted, lines: [String])] = [(Quoted(), [])]
    func open(_ who: String, _ when: String) {
        parts.append((Quoted(who: nameOnly(who), email: emailOnly(who), when: quotedDate(when)), []))
    }
    var i = 0
    while i < lines.count {
        defer { i += 1 }
        if forwardedMark.test(lines[i]) || quoteStart.dropFirst(2).contains(where: { $0.test(lines[i]) }) { continue }
        if startsHeader(lines, i) {
            var last = i
            var when = ""
            for j in i..<min(lines.count, i + 8) {
                if when.isEmpty { when = whenLine.first(lines[j])?[1] ?? "" }
                // Gmail met « À : » et « Cc : » après l'objet.
                if objectLine.test(lines[j]) || (last > i && j == last + 1 && toLine.test(lines[j])) { last = j }
            }
            open(beforeColon.replace(lines[i]), when)
            i = last
            continue
        }
        // L'annonce est souvent coupée sur deux ou trois lignes.
        if introStart.test(lines[i]) {
            var found: (match: Pattern.Match, span: Int)?
            for span in 1...3 where found == nil && i + span <= lines.count {
                let line = lines[i..<(i + span)].joined(separator: " ").trimmed
                // Une annonce tient en une phrase.
                if line.utf8.count < 500, let match = intro.first(line) { found = (match, span) }
            }
            if let found {
                open(found.match[2], found.match[1])
                i += found.span - 1
                continue
            }
        }
        parts[parts.count - 1].lines.append(lines[i])
    }
    return parts.compactMap { part in
        let body = looseBlanks.replace(part.lines.joined(separator: "\n"), "\n\n").trimmed
        guard !body.isEmpty else { return nil }
        var quoted = part.from
        quoted.segments = linkify(Segment(body))
        return quoted
    }
}

/* --- Lecture --- */

private let bodyEnd = Pattern(#"</body>[\s\S]*$"#, .caseInsensitive)
/// Là où commence le message transmis ou cité, chez Gmail et les autres.
private let quoteOpening = #"<(div|blockquote)\b[^>]*\b(class\s*=\s*["'][^"'>]*\b(gmail_quote|gmail_extra|moz-cite-prefix|yahoo_quoted|protonmail_quote)|type\s*=\s*["']cite|id\s*=\s*["'][^"'>]*(appendonsend|divRplyFwdMsg))"#

/// Mise en page (newsletter, billet, facture) ou simple message écrit à la main ?
private func isRich(_ message: Message) -> Bool {
    guard !message.html.isEmpty else { return false }
    // Aucune personne n'écrit autant : autant laisser WebKit s'en charger.
    if message.html.utf8.count > 1_500_000 { return true }
    let body = HTMLNode.parse(message.html)
    _ = takeHistory(body, message.subject)
    HTMLNode.remove(body.all(isSignature))
    let tables = body.all { $0.tag == "table" }.count
    let images = body.all { $0.tag == "img" }.count
    // Les signatures d'entreprise ont souvent un tableau et un logo : on est plus tolérant avec une personne.
    return message.bulk ? tables + images > 0 : tables > 3 || images > 3
}

/// Une ligne qui annonce un message recopié, un trait, ou rien.
private let announces = Pattern(#"^[\s>*|]*+((De|From|Von|Envoyé|Sent|Gesendet|Date|À|To|An|Cc|Cci|Bcc|Objet|Subject|Betreff)[\s*]*+:.*|[-_=\s]*+|--.*--\s*)$"#, .caseInsensitive)
/// « Mes réponses ci-dessous, en rouge » : elles sont dans la copie, qu'il faut donc garder.
private let within = Pattern(#"\b(ci-dessous|ci-apres|en (rouge|bleu|vert|gras|couleur)|dans (le|ton|votre) (texte|corps|mail|message)|below|in-?line|in (red|blue|green|bold))\b"#)
/// Ce qu'une page porte sans le montrer.
private let unread: Set = ["style", "script", "title", "head", "template"]
private let titleSize = Pattern(#"(?:^|;)\s*font(?:-size)?\s*:[^;]*?\b(\d+(?:\.\d+)?)(px|pt)"#, .caseInsensitive)
/// Un titre d'affiche. Personne n'en met dans un message écrit à la main ; un nom en gras dans une signature n'atteint pas cette taille.
private func isHeadline(_ node: HTMLNode) -> Bool {
    let isBig = ["h1", "h2", "h3"].contains(node.tag) || titleSize.first(node.attributes["style"] ?? "").map { (Double($0[1]) ?? 0) * ($0[2].lowercased() == "pt" ? 4 / 3 : 1) >= 22 } == true
    return isBig && node.textContent.count(where: \.isLetter) >= 8
}
/// Le lien qu'un envoi en nombre doit porter. Un groupe de discussion en a un aussi, mais des personnes y écrivent.
private let optOut = Pattern(#"\bunsubscribe\b(?! from this group)|\bopt[- ]out\b|\b(se |vous |me )?desabonn(er|ez|ement)\b(?! de ce groupe)|\bdesinscri(re|vez|ption)\b|\bview (this |it |the )?(e-?mail |message )?in (your |a )?browser\b"#)

private func read(_ message: Message, signed: Bool) -> Source {
    message.html.isEmpty ? fromText(message, signed: signed) : fromHtml(message, signed: signed)
}

private func tidy(_ source: [Segment]) -> [Segment] {
    var segments = source.map { segment in
        var next = segment
        next.text = manyLines.replace(segment.text.replacingOccurrences(of: "\u{a0}", with: " "), "\n\n")
        return next
    }
    if !segments.isEmpty {
        segments[0].text = segments[0].text.trimmedStart
        segments[segments.count - 1].text = segments[segments.count - 1].text.trimmedEnd
    }
    return segments
}

private let loneMark = Pattern(#"(?:^|\n)[ \t]*--\s*$"#)
/// Une signature faite d'un seul logo : une fois l'image écartée, il ne reste que les deux tirets qui l'annonçaient. `nil` s'il n'y en a pas.
private func withoutMark(_ source: [Segment]) -> [Segment]? {
    guard let last = source.lastIndex(where: { !$0.text.trimmed.isEmpty }), loneMark.test(source[last].text),
          source[last].text.trimmed != "--" || last == 0 || source[last].text.hasPrefix("\n") || source[last - 1].text.hasSuffix("\n") else { return nil }
    var segments = Array(source[...last])
    segments[last].text = loneMark.replace(segments[last].text, "")
    return segments
}

private func isEmojiOnly(_ text: String) -> Bool {
    let shown = text.filter { !$0.isWhitespace }
    guard !shown.isEmpty, shown.count <= 8 else { return false }
    return shown.allSatisfy { c in
        guard let first = c.unicodeScalars.first else { return false }
        return first.properties.isEmojiPresentation || (first.properties.isEmoji && c.unicodeScalars.count > 1)
    }
}

public enum Reader {
    private final class Box { let body: MessageBody; init(_ body: MessageBody) { self.body = body } }
    private final class Sheet { let letter: Letter?; init(_ letter: Letter?) { self.letter = letter } }
    nonisolated(unsafe) private static let letters = NSCache<NSString, Sheet>()
    nonisolated(unsafe) private static let designs = NSCache<NSString, NSNumber>()
    nonisolated(unsafe) private static let plains = NSCache<NSString, NSString>()
    // NSCache se protège lui-même des accès simultanés.
    nonisolated(unsafe) private static let cache = NSCache<NSString, Box>()

    /// Un message ne change jamais une fois reçu : sa lecture non plus.
    public static func body(_ message: Message) -> MessageBody {
        let key = "\(message.id)/\(message.html.utf8.count)/\(message.text.utf8.count)" as NSString
        if let known = cache.object(forKey: key) { return known.body }
        let body = parse(message)
        cache.setObject(Box(body), forKey: key)
        return body
    }

    static func parse(_ message: Message) -> MessageBody {
        if isRich(message) { return .rich }
        let source = read(message, signed: false)
        let bare = withoutMark(source.segments)
        let segments = tidy(bare ?? source.segments)
        let plain = manyLines.replace(segments.map(\.text).joined(), "\n\n").trimmed
        return .text(.init(
            segments: segments.flatMap(linkify).filter { !$0.text.isEmpty }, plain: plain, hasMore: source.hasMore || bare != nil,
            // Sans ce repère, un « pour info » cacherait le message qu'il transmet.
            forwarded: source.forwarded, emojiOnly: isEmojiOnly(plain)))
    }

    /// Une publicité ou une annonce : une mise en page, avec un gros titre ou un lien de désinscription. Une signature chargée n'en est pas une.
    static func isDesigned(_ message: Message) -> Bool {
        guard message.html.utf8.count <= 1_500_000, case .rich = body(message) else { return false }
        let key = "\(message.id)/\(message.html.utf8.count)" as NSString
        if let known = designs.object(forKey: key) { return known.boolValue }
        let body = HTMLNode.parse(message.html)
        HTMLNode.remove(body.all { unread.contains($0.tag) })
        _ = takeHistory(body, message.subject)
        HTMLNode.remove(body.all(isSignature))
        let found = body.all(isHeadline).first != nil || optOut.test(textOf(body).folded)
        designs.setObject(NSNumber(value: found), forKey: key)
        return found
    }

    /// Le message, sa signature, puis les messages cités. Une newsletter se lit dans sa mise en page : `nil`.
    public static func letter(_ message: Message) -> Letter? {
        let key = "\(message.id)/\(message.html.utf8.count)/\(message.text.utf8.count)" as NSString
        if let known = letters.object(forKey: key) { return known.letter }
        let letter = compose(message)
        letters.setObject(Sheet(letter), forKey: key)
        return letter
    }
    private static func compose(_ message: Message) -> Letter? {
        if isRich(message) { return nil }
        let source = read(message, signed: true)
        return source.forwarded ? nil : Letter(segments: tidy(source.segments).flatMap(linkify), history: splitHistory(source.history))
    }

    /// Le texte à chercher ou à copier.
    public static func plain(_ message: Message) -> String {
        if case .text(let body) = body(message) { return body.plain }
        let key = "\(message.id)/\(message.html.utf8.count)/\(message.text.utf8.count)" as NSString
        if let known = plains.object(forKey: key) { return known as String }
        var plain = message.text
        let own = alone(message)
        // Une signature pleine de logos fait passer une réponse pour une affiche : l'échange recopié dessous n'est pas de cette personne pour autant.
        if own != nil || plain.isEmpty {
            let page = own ?? HTMLNode.parse(message.html)
            HTMLNode.remove(page.all { isSignature($0) || unread.contains($0.tag) })
            plain = manyLines.replace(textOf(page).replacingOccurrences(of: "\u{a0}", with: " "), "\n\n").trimmed
        }
        plains.setObject(plain as NSString, forKey: key)
        return plain
    }
    /// Cette réponse, sans l'échange qu'elle recopie : il est déjà dans la discussion. `nil` : rien à retirer, un message transmis, ou des réponses glissées dans la copie.
    private static func alone(_ message: Message) -> HTMLNode? {
        guard !message.bulk, message.html.utf8.count <= 1_500_000, answer.test(message.subject), !transfer.test(message.subject), case .rich = body(message) else { return nil }
        let body = HTMLNode.parse(message.html)
        HTMLNode.remove(body.all { unread.contains($0.tag) })
        let history = takeHistory(body, message.subject).history, text = textOf(body)
        return history.trimmed.isEmpty || text.trimmed.isEmpty || within.test(text.folded) ? nil : body
    }
    /// Sa mise en page, pour la bulle.
    static func ownPage(_ message: Message) -> String? {
        guard let body = alone(message) else { return nil }
        // Le trait et les lignes vides qui séparaient la copie s'en vont avec elle.
        for _ in 0..<200 {
            let last = body.last
            guard last !== body, last.isText ? last.text.trimmed.isEmpty : ["br", "hr", "div", "p", "span"].contains(last.tag) else { break }
            last.remove()
        }
        return styles(in: message.html) + body.html
    }
    /// Ce texte, sans l'échange que certains logiciels recopient sans le marquer. `before` : le début des messages précédents, écrits par d'autres.
    static func own(_ text: String, before: [String]) -> String {
        var end = text.endIndex
        for start in before {
            let words = start.split { $0.isWhitespace || $0 == "\u{a0}" }.prefix(10)
            // Trop court, un message peut se redire sans être recopié.
            guard words.count >= 5 else { continue }
            let pattern = words.map { NSRegularExpression.escapedPattern(for: String($0)) }.joined(separator: #"[\s\u00a0>*_|]+"#)
            guard let found = text.range(of: pattern, options: [.regularExpression, .caseInsensitive]), found.lowerBound < end,
                  text[..<found.lowerBound].contains(where: \.isLetter) else { continue }
            end = found.lowerBound
        }
        guard end < text.endIndex else { return text }
        // Ce qui annonçait la copie s'en va avec elle : « De, Envoyé, À, Objet », ou « Le … a écrit ».
        var lines = String(text[..<end]).unixLines.lines
        while !lines.isEmpty {
            if announces.test(lines[lines.count - 1]) { lines.removeLast(); continue }
            guard let count = (1...3).first(where: { $0 <= lines.count && attribution.test(lines.suffix($0).joined(separator: " ")) }) else { break }
            lines.removeLast(count)
        }
        return lines.joined(separator: "\n").trimmedEnd
    }

    /// Le texte à chercher, sans ce que la réponse recopie : le mot se trouve ainsi dans le message qui l'a dit le premier.
    /// `fresh` : sans garder la lecture en mémoire, pour les messages que personne ne regarde.
    static func searchable(_ message: Message, fresh: Bool) -> String {
        guard case .text(let body) = fresh ? parse(message) : body(message) else {
            return String((message.html.isEmpty ? message.text : textOf(HTMLNode.parse(message.html))).prefix(30_000))
        }
        // Un message transmis est la nouvelle elle-même, pas un rappel.
        return String((body.forwarded ? body.plain + "\n" + read(message, signed: false).history : body.plain).prefix(30_000))
    }

    /// Où l'e-mail pose ses images : dans son propos, dans une signature déclarée, ou n'importe où, citation comprise.
    static func places(_ message: Message) -> (own: [String: ShownImage], signed: Set<String>, all: Set<String>) {
        let body = HTMLNode.parse(message.html)
        let all = Set(images(in: body).keys)
        // Un message transmis est la nouvelle elle-même : ses photos comptent autant que les miennes.
        let own = takeHistory(body, message.subject).forwarded ? HTMLNode.parse(message.html) : body
        let signatures = own.all(isSignature)
        let signed = signatures.reduce(into: Set<String>()) { $0.formUnion(images(in: $1).keys) }
        HTMLNode.remove(signatures)
        return (images(in: own), signed, all)
    }

    /// Un e-mail cité ne donne souvent qu'un nom : on le rapproche des personnes de l'échange, pour garder leur couleur.
    public static func author(_ quoted: Quoted, known: [Address]) -> Address {
        if !quoted.email.isEmpty { return known.first { $0.email.lowercased() == quoted.email } ?? Address(name: quoted.who, email: quoted.email) }
        func bare(_ name: String) -> [String] { name.folded.split { $0.isWhitespace || $0 == "," }.map(String.init).sorted() }
        return known.first { !$0.name.isEmpty && bare($0.name) == bare(quoted.who) } ?? Address(name: quoted.who, email: quoted.who)
    }

    /// Un message que je viens d'écrire, tel qu'il s'affichera chez son destinataire.
    public static func written(_ text: String) -> [Segment] {
        tidy(flatten(HTMLNode.parse(Markdown.html(text)))).flatMap(linkify).filter { !$0.text.isEmpty }
    }

    /// Le début d'un texte tapé, sur une ligne et sans ses signes, pour une liste.
    public static func start(_ text: String) -> String {
        written(String(text.prefix(300))).map(\.text).joined().split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    /// Un brouillon rouvert, tel qu'on l'avait laissé.
    struct Unfinished {
        /// Le texte comme on l'a tapé, avec ses signes de mise en forme.
        var typed: String
        /// La signature n'est pas dans ce texte : elle devra revenir.
        var signed: Bool
        /// Le message transmis ou cité dessous, en HTML.
        var below: String?
    }
    static func unfinished(_ message: Message) -> Unfinished {
        let text = message.text.unixLines
        let html = bodyEnd.replace(message.html.unixLines)
        if html.isEmpty {
            let read = read(message, signed: false)
            return Unfinished(typed: Markdown.source(read.segments), signed: text.lines.contains("-- "), below: rebuilt(read.history))
        }
        let quote = html.range(of: quoteOpening, options: [.regularExpression, .caseInsensitive])?.lowerBound
        let own = String(html[..<(quote ?? html.endIndex)])
        var found = Unfinished(typed: text, signed: !HTMLNode.parse(own).all(isSignature).isEmpty, below: quote.map { String(html[$0...]) })
        // Écrit par Pli : le texte simple est la saisie même, suivie de la signature ou du message transmis. On s'en assure en le remettant en forme.
        var ends = [text.endIndex]
        for mark in ["\n\n-- \n", "\n\n---------- ", "\n\nLe "] {
            var from = text.startIndex
            while ends.count < 20, let found = text.range(of: mark, range: from..<text.endIndex) { ends.append(found.lowerBound); from = found.upperBound }
        }
        for end in ends where html.hasPrefix(Compose.body(String(text[..<end]))) {
            found.typed = String(text[..<end])
            return found
        }
        guard case .text(let body) = body(message) else {
            // Mise en page trop riche pour être retapée : le texte simple contient déjà tout, signature et citation comprises.
            return Unfinished(typed: text, signed: false, below: nil)
        }
        found.typed = Markdown.source(body.segments)
        // Une citation sans marque connue, retirée du texte, revient sous une forme simple plutôt que de se perdre.
        if found.below == nil { found.below = rebuilt(read(message, signed: false).history) }
        return found
    }
    private static func rebuilt(_ history: String) -> String? {
        history.trimmed.isEmpty ? nil : "<div class=\"gmail_quote\">\(escapeHtml(history.trimmed).replacingOccurrences(of: "\n", with: "<br>"))</div>"
    }
    /// De qui est le message transmis ou cité, et ce qu'il dit.
    static func quoted(_ below: String) -> Quoted? { splitHistory(textOf(HTMLNode.parse(below))).first }

    /// Du HTML en texte simple.
    public static func plain(html: String) -> String { manyLines.replace(textOf(HTMLNode.parse(html)), "\n\n").trimmed }
}
