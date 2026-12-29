import Foundation

/// Un fichier d'un e-mail, et ce qu'il vaut : une vraie pièce jointe, une photo glissée dans le texte, ou le logo d'une signature.
public struct Piece: Codable, Hashable, Sendable, Identifiable {
    public enum Role: Int, Codable, Sendable {
        /// Logo de signature, pictogramme, certificat : personne n'a voulu l'envoyer.
        case decor
        /// Une image du message cité dessous. Elle est déjà dans la discussion.
        case quoted
        /// Une image de la mise en page d'une newsletter.
        case layout
        /// Une photo glissée dans le texte.
        case photo
        /// Jointe exprès.
        case joined
    }
    public var file: Attachment
    /// Sa place parmi les fichiers du message : deux peuvent porter le même nom et le même poids.
    public var place: Int
    public var thread: String
    public var date: Date
    public var from: Address
    public var role: Role

    public var id: String { "\(file.stableKey)/\(place)" }
    public var mark: String { file.mark }
    /// Le premier avis, message par message. Toute la discussion peut le corriger.
    var isShown: Bool { role == .photo || role == .joined }
    /// Le nom que donne un appareil photo ou une capture d'écran : jamais un logo.
    var isShot: Bool { shotName.test(file.name) }
}

/// Ce qu'on montre d'un message, et ce qu'on met de côté.
public struct Pieces: Hashable, Sendable {
    public var photos: [Attachment] = []
    public var files: [Attachment] = []
    public var isEmpty: Bool { photos.isEmpty && files.isEmpty }
    public var count: Int { photos.count + files.count }
    public var all: [Attachment] { photos + files }

    public init(photos: [Attachment] = [], files: [Attachment] = []) { (self.photos, self.files) = (photos, files) }
}

private let shotName = Pattern(#"^(?:img[_ -]?\d|dsc[nf]?[_ -]?\d|pxl_|mvimg_|\d{8}[_-]\d{6}|whatsapp image|signal-\d|screen ?shot|capture|photo\b|image\d{1,2}\.(?:jpe?g|heic|png)$)"#, .caseInsensitive)
/// Les noms qu'un logiciel de messagerie donne tout seul aux images d'un e-mail.
private let automaticName = Pattern(#"^(?:image\d{3,}|outlook-[\w-]+|att\d{5,})\.(?:png|gif|jpe?g|bmp)$"#, .caseInsensitive)
private let emblemName = Pattern(#"^(?:logo|signature|facebook|linkedin|twitter|instagram|youtube|whatsapp|tiktok|pinterest)\b"#, .caseInsensitive)
/// Ce que les logiciels ajoutent derrière le message : un certificat, une clé, un bout de pied de page.
private let machineName = Pattern(#"^(?:smime\.p7s|(?:openpgp_)?signature\.asc|att\d{5,}\.(?:txt|html?))$"#, .caseInsensitive)
private let machineType = Pattern(#"pkcs7-signature|pgp-(?:signature|keys)"#, .caseInsensitive)

/// « Cordialement, » seul sur sa ligne : la suite est une signature.
let goodbye = Pattern(#"^(?:--|(?:(?:bien|très|avec|mes|nos|sincères|meilleures|best|kind|warm|many)\s+)*(?:cordialement|cdlt|cdt|cordiales salutations|salutations(?: distinguées)?|bien à (?:toi|vous)|à bientôt|amicalement|(?:très )?(?:belle|bonne) (?:journée|soirée|fin de journée|réception|semaine)|merci d.avance|regards|wishes|sincerely|cheers))(?:\s+à (?:toi|vous|tous))?[\s,.!:)]*$"#, .caseInsensitive)
/// Un message cité ou transmis commence : ce n'est plus la même signature.
private let nextLetter = Pattern(#"^[\s*>]*(?:(?:De|From)[\s*]*:|(?:Le|On)\s.{6,200}\s(?:a écrit|wrote)\s*:?\s*$|-{3,}\s*(?:Forwarded|Message))"#, .caseInsensitive)
let lineTags: Set = ["p", "div", "li", "tr", "td", "h1", "h2", "h3", "h4", "h5", "h6", "blockquote", "ul", "ol", "table", "section", "article", "pre", "hr", "br"]
/// « width: 100% » n'est pas une largeur de 100 points.
private let widthStyle = Pattern(#"(?:^|[;\s])width\s*:\s*([\d.]+)(?![\d.]*\s*%)\s*(px|pt|in|cm|em)?"#, .caseInsensitive)
private let heightStyle = Pattern(#"(?:^|[;\s])height\s*:\s*([\d.]+)(?![\d.]*\s*%)\s*(px|pt|in|cm|em)?"#, .caseInsensitive)
private let plainLength = Pattern(#"^\s*([\d.]+)\s*(?:px)?\s*$"#)

/// Une image telle que l'e-mail la pose dans son texte.
struct ShownImage {
    var width: Double?
    var height: Double?
    var isLinked = false
    /// Après « Cordialement ».
    var isAfter = false
    /// Avant un « Cordialement » : elle fait partie du propos.
    var isBefore = false

    init(_ node: HTMLNode, linked: Bool, after: Bool) {
        func side(_ name: String, _ style: Pattern) -> Double? {
            if let found = style.first(node.attributes["style"] ?? ""), let value = Double(found[1]) {
                return value * (["pt": 4 / 3, "in": 96, "cm": 37.8, "em": 14][found[2].lowercased()] ?? 1)
            }
            return plainLength.first(node.attributes[name] ?? "").flatMap { Double($0[1]) }
        }
        (width, height) = (side("width", widthStyle), side("height", heightStyle))
        (isLinked, isAfter) = (linked, after)
    }

    /// Affichée à la taille d'un logo.
    var isSmall: Bool {
        switch (width, height) {
        case (let width?, let height?): max(width, height) <= 200 || (width <= 320 && height <= 120)
        case (let side?, nil), (nil, let side?): side <= 200
        case (nil, nil): false
        }
    }
    /// Trop grande pour une signature. Sans taille écrite, son poids en décide.
    func isLarge(_ bytes: Int) -> Bool { width.map { $0 > 400 } ?? height.map { $0 > 300 } ?? (bytes > 150_000) }
}

func reference(_ value: String) -> String? {
    let value = value.trimmed
    guard value.lowercased().hasPrefix("cid:") else { return nil }
    let id = String(value.dropFirst(4))
    return (id.removingPercentEncoding ?? id).lowercased()
}

private let anyReference = Pattern(#"\bcid:[^"'\s<>)]+"#, .caseInsensitive)
/// Ce HTML montre cette image, même si son identifiant y est écrit autrement : « %40 » pour « @ », ou d'autres majuscules.
func calls(_ html: String, _ cid: String) -> Bool {
    html.contains("cid:\(cid)") || anyReference.matches(html).contains { reference($0[0]) == cid.lowercased() }
}

extension Message {
    /// Les images glissées dans le texte, avec leur rang parmi les pièces jointes.
    public var embedded: [(place: Int, file: Attachment)] {
        attachments.enumerated().compactMap { index, file in file.cid.flatMap { calls(html, $0) ? (index, file) : nil } }
    }
}
extension Reader {
    /// Met ces adresses à la place des images glissées dans l'e-mail, quelle que soit la façon dont il écrit leur identifiant. « image1 » n'est pas « image10 ».
    public static func placing(_ pictures: [(cid: String, address: String)], in html: String) -> String {
        let known = Dictionary(pictures.map { ($0.cid.lowercased(), $0.address) }) { first, _ in first }
        var out = "", from = html.startIndex
        for match in anyReference.matches(html) {
            guard let id = reference(match[0]), let address = known[id] else { continue }
            out += html[from..<match.range.lowerBound] + address
            from = match.range.upperBound
        }
        return out + html[from...]
    }
}

/// Les images que ce morceau d'e-mail montre, par leur identifiant.
func images(in body: HTMLNode) -> [String: ShownImage] {
    var found: [(id: String, shown: ShownImage)] = []
    var line = ""
    var isAfter = false
    /// Les images vues depuis le début de cette lettre.
    var start = 0
    func endLine() {
        let text = line.trimmed
        line = ""
        guard !text.isEmpty, text.utf8.count < 400 else { return }
        if nextLetter.test(text) { (isAfter, start) = (false, found.count) }
        else if text.utf8.count < 80, goodbye.test(text.replacingOccurrences(of: "\u{a0}", with: " ")) {
            for at in start..<found.count where !isAfter { found[at].shown.isBefore = true }
            isAfter = true
        }
    }
    func walk(_ node: HTMLNode, _ linked: Bool) {
        if node.isText { line += node.text; return }
        let breaks = lineTags.contains(node.tag)
        if breaks { endLine() }
        if node.tag == "img", let id = reference(node.attributes["src"] ?? "") { found.append((id, ShownImage(node, linked: linked, after: isAfter))) }
        for child in node.children { walk(child, linked || (node.tag == "a" && node.attributes["href"] != nil)) }
        if breaks { endLine() }
    }
    walk(body, false)
    endLine()
    return Dictionary(found.map { ($0.id, $0.shown) }) { first, _ in first }
}

extension Reader {
    private final class Judged { let list: [Piece]; init(_ list: [Piece]) { self.list = list } }
    nonisolated(unsafe) private static let judged = NSCache<NSString, Judged>()
    /// À augmenter quand ces règles changent : ce que le Mac avait noté est relu.
    static let pieceRules = 3

    /// Tous les fichiers d'un message, chacun avec ce qu'il vaut.
    static func pieces(_ message: Message) -> [Piece] {
        guard !message.attachments.isEmpty else { return [] }
        let key = "\(message.id)/\(message.html.utf8.count)/\(message.attachments.count)" as NSString
        if let known = judged.object(forKey: key) { return known.list }
        let roles = roles(message)
        let list = zip(message.attachments, roles).enumerated().map { place, piece in
            Piece(file: piece.0, place: place, thread: message.threadId, date: message.date, from: message.from, role: piece.1)
        }
        judged.setObject(Judged(list), forKey: key)
        return list
    }

    static func roles(_ message: Message) -> [Piece.Role] {
        let files = message.attachments
        // Rien n'est appelé dans le texte : inutile de le lire.
        guard files.contains(where: { $0.isPicture && $0.cid != nil }), message.html.range(of: "cid:", options: .caseInsensitive) != nil else { return files.map(judge) }
        // Un e-mail démesuré vient d'une machine.
        guard message.html.utf8.count <= 1_500_000 else { return files.map { $0.inline && $0.isPicture ? .layout : judge($0) } }
        let places = places(message)
        return files.map { file in
            guard file.isPicture, let cid = file.cid?.lowercased() else { return judge(file) }
            if message.bulk, places.all.contains(cid) { return .layout }
            if places.signed.contains(cid) { return .decor }
            if let shown = places.own[cid] { return judge(file, shown) }
            return places.all.contains(cid) ? .quoted : judge(file)
        }
    }

    /// Une image posée dans le texte.
    static func judge(_ file: Attachment, _ shown: ShownImage) -> Piece.Role {
        if shotName.test(file.name) { return .photo }
        if file.size <= 3000 { return .decor }
        let isLarge = shown.isLarge(file.size)
        if shown.isLinked || shown.isAfter { return isLarge ? .photo : .decor }
        // Collée dans Gmail, ou suivie d'un « Cordialement » : elle illustre le propos, même petite.
        if shown.isBefore || file.cid?.hasPrefix("ii_") == true { return .photo }
        return shown.isSmall || file.size <= 12_000 ? .decor : .photo
    }

    /// Un fichier joint. Au moindre doute on le montre : un « logo.png » peut être ce qu'on attendait.
    private static func judge(_ file: Attachment) -> Piece.Role {
        if machineName.test(file.name) || machineType.test(file.mime) { return .decor }
        guard file.isPicture else { return .joined }
        if automaticName.test(file.name) { return file.size < 150_000 ? .decor : .joined }
        return emblemName.test(file.name) && file.size < 20_000 ? .decor : .joined
    }
}

extension Pieces {
    /// Ce qu'on montre parmi les fichiers de toute une discussion. `marks` : ce que la personne a décidé elle-même, image par image.
    /// `skipsInvitations` : une invitation d'agenda se range à côté, comme une signature.
    ///
    /// Une image revenue dans le texte de plusieurs sujets est une signature que rien d'autre ne trahissait.
    /// Revenue plus loin dans le même sujet, elle est recopiée d'une réponse à l'autre.
    static func sort(_ all: [Piece], marks: [String: Bool], skipsInvitations: Bool = false) -> (shown: [Piece], aside: [Piece]) {
        struct Print: Hashable { var from: String; var mark: String }
        let photos = all.filter { $0.role == .photo && !$0.isShot }
        let logos = Set(all.filter { $0.role == .decor && $0.file.isPicture }.map(\.mark))
        let threads = Dictionary(grouping: photos) { Print(from: $0.from.email, mark: $0.mark) }.mapValues { Set($0.map(\.thread)).count }
        var first: [String: Piece] = [:]
        for piece in photos {
            let key = "\(piece.thread)/\(piece.mark)"
            if first[key].map({ (piece.date, piece.id) < ($0.date, $0.id) }) ?? true { first[key] = piece }
        }
        var shown: [Piece] = [], aside: [Piece] = []
        for piece in all where piece.role != .layout && piece.role != .quoted {
            if skipsInvitations, piece.file.isInvitation { aside.append(piece); continue }
            let isLogo: Bool
            if piece.file.isPicture, let decided = marks[piece.mark] { isLogo = decided }
            else if piece.role == .photo, !piece.isShot {
                if logos.contains(piece.mark) || threads[Print(from: piece.from.email, mark: piece.mark)] ?? 0 > 1 { isLogo = true }
                else if first["\(piece.thread)/\(piece.mark)"]?.id != piece.id { continue }
                else { isLogo = false }
            } else { isLogo = piece.role == .decor }
            if isLogo { aside.append(piece) } else { shown.append(piece) }
        }
        return (shown, aside)
    }
}
