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

private let imageTags = Pattern(#"<img\b[^>]*>"#, .caseInsensitive)
private let remoteSource = Pattern(#"(?<=[\s"'])src\s*=\s*("\s*(https?:)?//[^"]*"|'\s*(https?:)?//[^']*'|(https?:)?//[^\s>]*)"#, .caseInsensitive)
private let sourceSet = Pattern(#"(?<=[\s"'])srcset\s*=\s*("[^"]*"|'[^']*'|[^\s>]+)"#, .caseInsensitive)
private let named = Pattern(#"(?<=[\s"'])(class|id)\s*="#, .caseInsensitive)
private let sides = ["width", "height"].map { side in
    [Pattern(#"[\s"';]"# + side + #"\s*:\s*([\d.]+)(px)?\s*(!important)?\s*[;"']"#, .caseInsensitive), Pattern(#"[\s"']"# + side + #"\s*=\s*["']?\s*([\d.]+)(px)?\s*["'\s/>]"#, .caseInsensitive)]
}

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
        guard remoteSource.test(tag) || sourceSet.test(tag) else { return false }
        // Le style l'emporte sur l'attribut, comme dans un navigateur.
        let sizes = sides.map { side in side.lazy.compactMap { $0.first(tag).flatMap { Double($0[1]) } }.first }
        guard let width = sizes[0], let height = sizes[1], width <= 2, height <= 2 else { return false }
        // Zéro point et un nom : une image pour téléphone, que la mise en page agrandit quand il le faut.
        return (width > 0 && height > 0) || !named.test(tag)
    }

    nonisolated(unsafe) private static let pages: NSCache<NSString, NSString> = {
        let cache = NSCache<NSString, NSString>()
        cache.countLimit = 40
        return cache
    }()
    /// Le HTML à afficher.
    public static func page(_ message: Message) -> String {
        let key = "\(message.id)/\(message.html.utf8.count)" as NSString
        if let known = pages.object(forKey: key) { return known as String }
        let html = withoutTrackers(message.html)
        pages.setObject(html as NSString, forKey: key)
        return html
    }
}
