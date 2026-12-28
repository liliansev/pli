import Foundation

private let bodyTag = Pattern("<body[\\s>]", .caseInsensitive)
private let concealed = Pattern(#"display:none|visibility:hidden|font-size:[01](px|pt|em|%)?(;|$)|max-height:0|opacity:0(;|$)|mso-hide:all"#)
private let wide = Pattern(#"(^|;)width:(100%|(\d+)px)"#)

/// Les lettres et les chiffres seuls : ni accents, ni majuscules, ni emoji, ni ponctuation.
private func bare(_ text: some StringProtocol) -> String {
    String(String.UnicodeScalarView(String(text).folded.unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }))
}

extension Reader {
    nonisolated(unsafe) private static let titles = NSCache<NSString, NSNumber>()

    /// Un e-mail mis en page qui affiche lui-même son objet, dès ses premières lignes : le redire au-dessus n'apprend rien.
    /// Une grande image placée avant repousse le titre trop bas pour compter.
    public static func showsSubject(_ message: Message) -> Bool {
        let key = "\(message.id)/\(message.html.utf8.count)" as NSString
        if let known = titles.object(forKey: key) { return known.boolValue }
        let found = findsTitle(message)
        titles.setObject(NSNumber(value: found), forKey: key)
        return found
    }

    private static func findsTitle(_ message: Message) -> Bool {
        // Un objet très long est souvent abrégé dans l'e-mail.
        let title = String(bare(stripSubjectPrefix(message.subject)).prefix(40))
        guard title.count >= 6, !message.html.isEmpty else { return false }
        // Le haut de l'e-mail suffit, même s'il est coupé au milieu d'une balise.
        let start = bodyTag.first(message.html)?.range.lowerBound ?? message.html.startIndex
        let most = 200 + title.count
        var seen = ""
        /// Faux quand la suite est trop bas.
        func read(_ node: HTMLNode) -> Bool {
            if node.isText { seen += bare(node.text); return seen.count < most }
            let style = (node.attributes["style"] ?? "").lowercased().filter { !$0.isWhitespace }
            if concealed.test(style) || node.attributes["hidden"] != nil || ["style", "script", "title", "head", "template"].contains(node.tag) { return true }
            if node.tag == "img" {
                let said = wide.first(style)
                let width = said.map { $0[2] == "100%" ? 999 : Int($0[3]) ?? 0 } ?? node.attributes["width"].map { $0.hasSuffix("%") ? 999 : Int($0.prefix { $0.isNumber }) ?? 0 } ?? 0
                if width > 240 { return false }
            }
            return node.children.allSatisfy(read)
        }
        _ = read(HTMLNode.parse(String(message.html[start...].prefix(60_000))))
        return seen.contains(title)
    }
}
