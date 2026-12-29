import Foundation

/// Ce qu'un expéditeur mal intentionné peut glisser dans un e-mail : un fichier qui ment sur son nom, une image qui prévient qu'on l'a ouvert.

extension Attachment {
    /// Le nom à montrer et à donner au fichier. `name` reste celui de Gmail : il sert à retrouver la pièce jointe.
    public var title: String {
        let safe = Self.safe(name)
        return safe.isEmpty ? "piece-jointe" : safe
    }

    /// Sans les signes invisibles qui retournent un nom (« facture⟲fdp.sh » se lirait « facturehs.pdf »),
    /// ni ce qui en ferait un chemin ou un fichier caché, et pas plus long que ce que le Mac accepte.
    static func safe(_ name: String) -> String {
        // Le liant des emojis composés est invisible lui aussi, mais il ne trompe personne.
        let kept = name.unicodeScalars.filter { $0 == "\u{200D}" || !(CharacterSet.controlCharacters.contains($0) || CharacterSet.newlines.contains($0) || CharacterSet.illegalCharacters.contains($0)) }
        let flat = String(String.UnicodeScalarView(kept)).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        let whole = String(flat.split(whereSeparator: \.isWhitespace).joined(separator: " ").drop { $0 == "." || $0 == " " })
        guard whole.utf8.count > limit else { return whole }
        let ext = (whole as NSString).pathExtension
        let end = ext.isEmpty || ext.utf8.count > 20 ? "" : ".\(ext)"
        var stem = whole.dropLast(end.count)
        while stem.utf8.count + end.utf8.count > limit { stem = stem.dropLast() }
        return stem + end
    }
    private static let limit = 200
}

// Rien ne traverse un « < » et rien ne revient en arrière : un e-mail fait de milliers de balises ouvertes ne doit pas figer l'app.
private let imageTags = Pattern(#"<img\b(?:[^<>"']++|"[^"<]*+"|'[^'<]*+')*+>"#, .caseInsensitive)
/// Tout ce qui n'est pas déjà dans l'e-mail, même écrit avec des codes à la place des signes.
private let remoteSource = Pattern(#"(?<=[\s"'])src\s*=\s*(?!["']?\s*(?:data|cid):)("[^"]*"|'[^']*'|[^\s>]+)"#, .caseInsensitive)
private let sourceSet = Pattern(#"(?<=[\s"'])srcset\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)"#, .caseInsensitive)
private let named = Pattern(#"(?<=[\s"'])(class|id)\s*="#, .caseInsensitive)
private let sides = ["width", "height"].map { side in
    [Pattern(#"[\s"';]"# + side + #"\s*:\s*([\d.]+)(px)?\s*(!important)?\s*[;"']"#, .caseInsensitive), Pattern(#"[\s"']"# + side + #"\s*=\s*["']?\s*([\d.]+)(px)?\s*["'\s/>]"#, .caseInsensitive)]
}
private let distant = Pattern(#"\b(?:src|srcset|background|poster)\s*=\s*["']?\s*(?:https?:|//)|url\(\s*(?:["']|&quot;|&#39;)?\s*(?:https?:|//)|<(?:image|use)\b[^<>]*href"#, .caseInsensitive)
/// Un champ de l'e-mail qui réclame le clavier dès l'ouverture.
private let grabsKeys = Pattern(#""[^"]*+"|'[^']*+'|(?<=[\s"'/])(autofocus)(?=[\s=/>])"#, .caseInsensitive)
private let anyTag = Pattern(#"<[a-z](?:[^<>"']++|"[^"]*+"|'[^']*+')*+>"#, .caseInsensitive)

extension Reader {
    /// Une image vide, à la place de celle qu'on ne charge pas.
    public static let blank = "data:image/gif;base64,R0lGODlhAQABAAAAACH5BAEKAAEALAAAAAABAAEAAAICTAEAOw=="

    /// L'e-mail sans ses pixels espions : des images d'un point, là seulement pour dire à l'expéditeur quand et d'où on l'a ouvert.
    /// Leur place est gardée, la mise en page ne bouge donc pas. Un pixel qui n'annonce pas sa taille passe : « Bloquer les images distantes » les arrête tous.
    static func withoutTrackers(_ html: String) -> String {
        var out = "", at = html.startIndex
        for match in imageTags.matches(html) where isTracker(match[0]) {
            out += html[at..<match.range.lowerBound] + sourceSet.replace(remoteSource.replace(match[0], "src=\"\(blank)\""))
            at = match.range.upperBound
        }
        return at == html.startIndex ? html : out + html[at...]
    }
    private static func isTracker(_ tag: String) -> Bool {
        guard tag.utf8.count < 6000, remoteSource.test(tag) || sourceSet.test(tag) else { return false }
        // Le style l'emporte sur l'attribut, comme dans un navigateur.
        let sizes = sides.map { side in side.lazy.compactMap { $0.first(tag).flatMap { Double($0[1]) } }.first }
        guard let width = sizes[0], let height = sizes[1], width <= 2, height <= 2 else { return false }
        // Zéro point et un nom : une image pour téléphone, que la mise en page agrandit quand il le faut.
        return (width > 0 && height > 0) || !named.test(tag)
    }

    /// Aucun champ ne prend le clavier. Le mot « autofocus » écrit dans le texte ou dans une adresse y reste.
    private static func calm(_ html: String) -> String {
        guard html.range(of: "autofocus", options: .caseInsensitive) != nil else { return html }
        var out = "", at = html.startIndex
        for tag in anyTag.matches(html) where tag[0].range(of: "autofocus", options: .caseInsensitive) != nil {
            out += html[at..<tag.range.lowerBound]
            var from = tag[0].startIndex
            for word in grabsKeys.matches(tag[0]) where !word[1].isEmpty {
                out += tag[0][from..<word.range.lowerBound] + "data-calme"
                from = word.range.upperBound
            }
            out += tag[0][from...]
            at = tag.range.upperBound
        }
        return out + html[at...]
    }

    /// Ce que la page a le droit de charger. Les mots entre apostrophes droites sont du langage web : un signe de travers, et WebKit retire toute la mise en forme.
    public static func policy(images: Bool) -> String {
        "default-src 'none'; base-uri 'none'; form-action 'none'; img-src data:\(images ? " https: http:" : ""); style-src 'unsafe-inline'\(images ? " https:" : ""); font-src data:\(images ? " https:" : "")"
    }

    /// Ce que la page affiche, et si l'e-mail va chercher des images ailleurs.
    public struct Page: Sendable { public var html: String; public var hasRemote: Bool }
    private final class Kept { let page: Page; init(_ page: Page) { self.page = page } }
    nonisolated(unsafe) private static let pages: NSCache<NSString, Kept> = {
        let cache = NSCache<NSString, Kept>()
        cache.countLimit = 40
        return cache
    }()
    /// `images` : faux quand on les bloque. Même une simple prise de contact avec un serveur dirait alors qu'on lit.
    /// `own` : dans la discussion, sans l'échange que la réponse recopie dessous. En grand, l'e-mail est entier.
    public static func page(_ message: Message, images: Bool, own: Bool = false) -> Page {
        let key = "\(message.id)/\(message.html.utf8.count)/\(images)/\(own)" as NSString
        if let known = pages.object(forKey: key) { return known.page }
        var html = calm(withoutTrackers(own ? ownPage(message) ?? message.html : message.html))
        let hasRemote = distant.test(html)
        if !images { html = html.replacingOccurrences(of: "<link", with: "<x-link", options: .caseInsensitive) }
        let page = Page(html: html, hasRemote: hasRemote)
        pages.setObject(Kept(page), forKey: key)
        return page
    }

    /// Ce qu'une page porte avant son corps, et qui ne se lit pas.
    private static let pageHead = Pattern(#"<!doctype[^>]*>|<html\b[^>]*>|<head\b[\s\S]*?</head>|<head\b[\s\S]*$|<title\b[^<]*</title>|<style\b[\s\S]*?</style>"#, .caseInsensitive)

    /// Les feuilles de style de cette page, dans l'ordre. Celles en commentaire ne s'adressent qu'à Outlook. Une seule lecture, même d'un e-mail piégé.
    static func styles(in html: some StringProtocol) -> String {
        let bytes = Array(html.utf8)
        func reads(_ word: StaticString, at start: Int) -> Bool {
            let count = word.utf8CodeUnitCount
            guard start + count <= bytes.count else { return false }
            return (0..<count).allSatisfy { let byte = bytes[start + $0]; return (byte >= 65 && byte <= 90 ? byte + 32 : byte) == word.utf8Start[$0] }
        }
        var styles = "", at = 0
        while at < bytes.count {
            guard bytes[at] == 60 else { at += 1; continue } // « < »
            let isNote = reads("<!--", at: at)
            guard isNote || reads("<style", at: at) || reads("<link", at: at) else { at += 1; continue }
            let end: StaticString = isNote ? "-->" : reads("<link", at: at) ? ">" : "</style>"
            var close = at + 4
            while close < bytes.count, bytes[close] != end.utf8Start[0] || !reads(end, at: close) { close += 1 }
            guard close < bytes.count else { break }
            close += end.utf8CodeUnitCount
            if !isNote { styles += String(decoding: bytes[at..<close], as: UTF8.self) }
            at = close
        }
        return styles
    }

    /// Un e-mail écrit autour d'une pièce jointe arrive en plusieurs pages entières, l'une derrière l'autre. WebKit les réunit ; pour lire le texte ou le transférer, on le fait ici.
    static func oneBody(_ html: String) -> String {
        guard let first = html.range(of: "</html>", options: .caseInsensitive), html[first.upperBound...].contains(where: { !$0.isWhitespace }) else { return html }
        var rest = html[...], parts: [String] = []
        while let end = rest.range(of: "</html>", options: .caseInsensitive) { parts.append(String(rest[..<end.lowerBound])); rest = rest[end.upperBound...] }
        parts.append(String(rest))
        let bodies = parts.filter { !$0.trimmed.isEmpty }.map { part -> String in
            guard let open = part.range(of: "<body", options: .caseInsensitive), let start = part[open.upperBound...].firstIndex(of: ">") else { return part }
            let styles = styles(in: part[..<open.lowerBound])
            let inner = part[part.index(after: start)...]
            // Une réponse qui cite une page entière commence avant cette page : son texte passe devant.
            return styles + pageHead.replace(String(part[..<open.lowerBound])) + (inner.range(of: "</body>", options: [.caseInsensitive, .backwards]).map { String(inner[..<$0.lowerBound]) } ?? String(inner))
        }
        return "<html><body>" + bodies.joined(separator: "\n") + "</body></html>"
    }
}

extension Attachment {
    /// Un programme, ou un raccourci qui en ouvre un : il s'enregistre, il ne s'ouvre pas d'un clic.
    public var isRisky: Bool { Self.risky.contains((title as NSString).pathExtension.lowercased()) }
    private static let risky: Set = [
        "app", "command", "tool", "terminal", "sh", "bash", "zsh", "csh", "ksh", "fish", "scpt", "scptd", "applescript", "jxa", "workflow", "action", "shortcut", "webloc", "inetloc", "fileloc", "url", "desktop",
        "pkg", "mpkg", "dmg", "iso", "jar", "jnlp", "py", "rb", "pl", "php", "js", "mobileconfig", "prefpane", "osax", "service", "plugin", "kext", "exe", "msi", "bat", "cmd", "com", "scr", "ps1", "vbs", "hta", "lnk", "reg",
    ]
}

public enum LinkCheck {
    private static let address = Pattern(#"^(https?://)?((?:[\p{L}\p{N}_-]+\.)+[\p{L}\p{N}-]{2,})(?::\d+)?(?:[/?#]\S*)?$"#, .caseInsensitive)
    /// Sans « https:// » ni « www. », un point ne fait pas une adresse : « facture.pdf » n'en est pas une.
    private static let endings: Set = ["com", "fr", "net", "org", "eu", "io", "co", "be", "ch", "ca", "lu", "de", "es", "it", "uk", "nl", "pt", "us", "info", "biz", "app", "dev", "shop", "bank"]
    private static let shared: Set = ["co", "com", "org", "net", "gov", "gouv", "ac", "asso", "edu"]

    /// Le nom de domaine, sous sa forme sans déguisement : une lettre cyrillique y devient « xn-- ».
    public static func host(_ url: URL) -> String { (url.host(percentEncoded: true) ?? "").lowercased() }
    static func company(_ host: String) -> String {
        let parts = host.split(separator: ".")
        return parts.suffix(parts.count > 2 && parts[parts.count - 1].count == 2 && shared.contains(String(parts[parts.count - 2])) ? 3 : 2).joined(separator: ".")
    }
    /// Le texte affiche l'adresse d'un site, et le lien en ouvre un autre.
    public static func lie(_ text: String, _ url: URL) -> (shown: String, real: String)? {
        guard url.scheme?.lowercased().hasPrefix("http") == true, let match = address.first(text.trimmed) else { return nil }
        let bare = match[2].lowercased()
        guard !match[1].isEmpty || bare.hasPrefix("www.") || endings.contains(bare.split(separator: ".").last.map(String.init) ?? ""), let shown = URL(string: "https://\(bare)").map(host), !shown.isEmpty else { return nil }
        let real = host(url)
        return company(shown) == company(real) ? nil : (bare, real)
    }
    /// L'adresse telle qu'on la montre au survol.
    public static func shown(_ url: URL) -> String {
        let text = url.absoluteString
        return text.count > 180 ? text.prefix(179) + "…" : text
    }
}

extension Set where Element == String {
    /// Vraiment envoyé par moi. N'importe qui peut écrire mon adresse dans « De » : Gmail ne pose « Envoyé » que sur ce qui est parti de mon compte.
    /// Un vieux message importé d'une autre boîte n'a ni l'un ni l'autre : on le croit.
    public func wrote(_ meta: MessageMeta) -> Bool { contains(meta.from.email) && !usurped(meta) }
    public func usurped(_ meta: MessageMeta) -> Bool {
        contains(meta.from.email) && !meta.has("SENT") && !meta.has("DRAFT") && meta.labelIds.contains { $0 == "INBOX" || $0 == "UNREAD" || $0 == "SPAM" || $0.hasPrefix("CATEGORY_") }
    }
}
