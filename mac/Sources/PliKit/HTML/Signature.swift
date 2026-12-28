import Foundation

/// La signature d'un message, quand rien ne la marque : un nom, un métier, des coordonnées et des logos, tout à la fin.
/// Au moindre doute, tout reste visible : mieux vaut une signature de trop qu'une phrase cachée. Une ligne qu'on ne reconnaît pas est donc une phrase.
enum Signature {
    /// Une ligne du message, et d'où elle vient dans la page.
    struct Line {
        var text: String
        /// Tout ce qui la compose, dans l'ordre : elle peut finir au milieu d'une balise.
        var nodes: [HTMLNode] = []
        /// Un logo, une bannière.
        var isPicture = false
        /// Une photo, où qu'elle soit posée.
        var isPhoto = false
        /// Une image jointe que rien ne désigne comme un logo, tant qu'aucun « Cordialement » ne la précède.
        var isOwn = false
    }
    /// Où elle commence. `isBare` : seulement « Envoyé de mon iPhone », qui ne vaut pas un bouton.
    struct Found: Equatable { var start: Int; var isBare = false }

    private enum Kind { case picture, contact, place, company, legal, device, closing, label, prose }

    private static let email = Pattern(#"[^\s<>\[\]():;,"*|]+@[^\s<>\[\]():;,"*|]+\.[a-z]{2,}"#)
    private static let site = Pattern(#"\b(?:https?://|www\.)\S+|\b[a-z0-9][a-z0-9-]*(?:\.[a-z0-9-]+)*\.(?:com|fr|net|org|eu|io|co|be|ch|ca|lu|de|es|it|uk|nl|pt|info|biz|app|dev|shop|paris|tech|agency|studio)\b(?:/\S*)?"#)
    private static let phone = Pattern(#"(?:(?:\+|\b00)[ .-]?\(?\d[\d .()-]{7,}\d\b|\b0\d(?:[ .-]?\d{2}){4}\b|(?:\(\d{3}\) ?|\b\d{3}[ .-])\d{3}[ .-]\d{4}\b)(?:[ ,/–-]{0,3}(?:poste|ext\.?) ?\d{1,5}\b)?"#)
    /// En texte simple, un lien est souvent écrit deux fois.
    private static let echo = Pattern(#"<(?:mailto:|tel:|https?://)[^>]{0,500}>|\[cid:[^\]]{0,200}\]"#)
    private static let street = Pattern(#"\b(?:rue|avenue|boulevard|route|chemin|allee|impasse|quai|square|cours|place|faubourg|zone industrielle|zone d'activites?|cs|bp) (?:de |du |des |d'|la |le |l'|\d)|\b\d{1,4},? (?:bis |ter )?(?:rue|avenue|av\.|boulevard|bd|place|chemin|route|allee|impasse|quai|square|cours) |\b\d{1,5} [a-z' ]{2,30} (?:street|st|road|rd|avenue|ave|lane|drive)\b"#)
    /// « 69003 Lyon », mais pas « 12500 TTC ». Se lit avec ses majuscules.
    private static let postal = Pattern(#"\b\d{5}\b[ ,-]+(?!(?:TTC|HT|EUR|CHF|USD|GBP|KG|KM)\b)\p{Lu}"#)
    /// Un lieu où l'on se retrouve, ou de quoi y entrer.
    private static let venue = Pattern(#"^(?:a |au |aux |la |le |l'|a la |chez )*(?:salle|gymnase|stade|terrain|ecole|college|lycee|mairie|eglise|restaurant|cafe|bar|brasserie|hotel|gare|parking|theatre|cinema|piscine|musee|parc|plage|club)\b|\b(?:code|digicode|interphone|porte|etage|entree|total|montant|ttc|parking|metro|arret)\b"#)
    /// Un lien vers une page précise a été envoyé exprès, sauf celui d'un réseau ou d'un agenda.
    private static let page = Pattern(#"\b(?:https?://)?(?:www\.)?(?!(?:[a-z]+\.)?(?:linkedin|facebook|instagram|twitter|x|youtube|tiktok|pinterest|calendly|cal|wa)\.(?:com|me|fr)\b)[a-z0-9-]+(?:\.[a-z0-9-]+)+/[^\s/]"#)
    private static let business = Pattern(#"\b(?:siret|siren|rcs|naf|ape|tva|vat|orias|rpps|adeli|agrement)\b|\bcapital (?:social )?de\b|\bcarte professionnelle\b"#)
    private static let bank = Pattern(#"\b(?:iban|bic|rib|swift)\b|\b[a-z]{2}\d{2}(?: ?\d{4}){3}"#)
    /// Un jour, une heure, un rendez-vous : on y tient.
    private static let moment = Pattern(#"\b\d{1,2} ?h(?: ?\d{2})?\b|\b\d{1,2}:\d{2}\b|\b\d{1,2} ?[ap]m\b|\ble \d{1,2}\b|\b(?:lundi|mardi|mercredi|jeudi|vendredi|samedi|dimanche|demain|aujourd'hui|hier|monday|tuesday|wednesday|thursday|friday|saturday|sunday|tomorrow|today|rendez-vous|rdv|reunion|meeting)\b"#)
    private static let booking = Pattern(#"^(?:prendre|prenez|reserver|reservez|planifier|book|schedule)\b.{0,20}\b(?:rendez-vous|rdv|reunion|creneau|meeting|call|appel)(?: (?:avec|with) [a-z]+)?$"#)
    private static let hours = Pattern(#"\blundi (?:au|a|-) (?:jeudi|vendredi|samedi|dimanche)\b|\bmonday (?:to|-) (?:friday|saturday)\b"#)
    /// Une personne parle.
    private static let speech = Pattern(#"\b(?:je|j'|tu|t'|on|il|elle|ils|elles|ne|n'|pas|plus|c'est|c'etait|ca|merci|svp|stp|oui|non|ok|voici|voila|i|i'm|i'll|you|we|please|thanks|yes|don't|here)(?:\b|(?<='))|[€$%!?]|\beuros?\b"#)
    /// Le nom d'une case de formulaire : la réponse est sur la ligne d'après.
    private static let field = Pattern(#"^(?:nom|prenom|nom complet|nom et prenom|name|full name|first name|last name|message|sujet|objet|subject|demande|description|details?|commentaires?|comments?|besoin|budget|projet|societe|entreprise|company|ville|city|votre .{2,30}|your .{2,30})$"#)
    private static let tags: Set = ["tel", "telephone", "mob", "mobile", "portable", "port", "gsm", "cell", "fax", "phone", "bureau", "office", "direct", "directe", "standard", "courriel", "email", "mail", "web", "site", "website", "internet", "adresse", "address", "skype", "whatsapp", "linkedin", "instagram", "facebook", "mailto", "horaires", "ligne", "youtube", "twitter", "tiktok", "pinterest", "t", "m", "p", "e", "w", "f", "b"]
    private static let device = Pattern(#"^(?:envoye|sent) (?:de|depuis|a partir de|a partir d'|avec|via|from|with|using) ?(?:[a-z']+ ){0,4}(?:iphone|ipad|android|mobile|telephone|smartphone|portable|samsung|galaxy|huawei|xiaomi|pixel|blackberry|outlook|proton ?mail|yahoo mail|gmail mobile|mail orange|mail pour windows|mail for windows|courrier pour windows)\b[^\d?!:,.]{0,25}\.?$|^(?:telecharger|obtenir|obtenez|get) outlook (?:pour|for) (?:ios|android|mac|windows)$"#)
    private static let green = Pattern(#"^[^a-z]*(?:p )?(?:pensez|pensons|please consider|please think|consider|think)\b.{0,40}\b(?:environnement|environment|planete)\b|\b(?:avant d'imprimer|n'imprimez(?: pas)?|before printing|do not print) (?:ce|cet|this) (?:message|mail|e-?mail|courriel|courrier|document)\b"#)
    private static let scanned = Pattern(#"\b(?:virus|scanned|analyse|verifie)\b.{0,120}\b(?:avast|avg|mcafee|norton|mailscanner|kaspersky|bitdefender)\b|\b(?:ce|cet|this) (?:message|mail|e-?mail|courriel|courrier)\b.{0,80}\bvirus\b"#)
    private static let notice = Pattern(#"\b(?:ce|cet|le present|this) (?:message|mail|e-?mail|courriel|courrier|communication|transmission)\b"#)
    /// Quelqu'un parle à quelqu'un : ce n'est pas une mention légale.
    private static let personal = Pattern(#"\?|\b(?:je|j'|tu|ton|ta|tes|toi|i|i'm|i've|can|could|peux|pourrais|pouvez|on)(?:\b|(?<='))"#)
    private static let secrecy = ["confidenti", "destinataire", "recipient", "addressee", "erreur", "error", "detrui", "supprim", "delete", "destroy", "interdit", "prohibited", "unauthori", "strictement", "strictly", "privileged", "rgpd", "gdpr", "donnees personnelles", "piece jointe", "pieces jointes", "attachment"]
    private static let postscript = Pattern(#"^p\.? ?-?s\b"#)
    /// Le message donne exprès ces coordonnées, ou en parle.
    private static let given = Pattern(#"\bcoordonnees\b|\b(?:mon|mes|notre|nos|mon nouveau|ma nouvelle|ma|le|son|sa|ses) (?:numero|adresse|portable|telephone|tel|mail|e-?mail|contact|infos?|informations)\b|\b(?:me|nous|le|la|les|lui) (?:joindre|contacter|appeler|rappeler)\b|\b(?:appelle|appelez|contacte|contactez)\b|\b(?:my|our|his|her) (?:number|address|phone|email|contact|details|info)\b|\b(?:reach|call|contact) (?:me|us|him|her)\b|\bsignature\b"#)
    /// La ligne juste au-dessus annonce un contact.
    private static let announcing = Pattern(#"\b(?:contacts?|numeros?|telephone|appel(?:er)?|joindre|adresse|call|number|phone)\b"#)
    private static let titles: Set = ["mr", "mme", "mlle", "dr", "me", "pr", "mrs", "ms", "maitre", "madame", "monsieur", "docteur", "professeur"]
    /// Ces adresses-là sont à tout le monde : elles ne disent rien de l'expéditeur.
    private static let shared: Set = ["gmail", "googlemail", "outlook", "hotmail", "live", "msn", "yahoo", "icloud", "me", "mac", "orange", "wanadoo", "free", "sfr", "laposte", "proton", "protonmail", "gmx", "aol", "bbox", "neuf"]

    private static func flat(_ text: String) -> String { echo.replace(text.replacingOccurrences(of: "\u{a0}", with: " ")).trimmed.folded.replacingOccurrences(of: "’", with: "'") }
    private static func words(_ text: String) -> [String] { text.split { !$0.isLetter }.map(String.init).filter { $0.count > 1 } }

    private static func isLegal(_ flat: String) -> Bool {
        guard !personal.test(flat) else { return false }
        return green.test(flat) || scanned.test(flat) || flat.count >= 80 && notice.test(flat) && secrecy.count(where: flat.contains) >= 3
    }

    private static func kind(_ line: Line) -> Kind {
        if line.isPhoto { return .prose }
        let text = line.text.replacingOccurrences(of: "\u{a0}", with: " ").trimmed
        if text.isEmpty { return line.isPicture ? .picture : .label }
        let flat = flat(String(text.prefix(700)))
        if device.test(flat) { return .device }
        if isLegal(flat) { return .legal }
        if text.utf8.count < 80, goodbye.test(text) { return .closing }
        guard text.count <= 160, !postscript.test(flat), !bank.test(flat), Ask.find(text) == nil else { return .prose }
        if booking.test(flat) { return .label }
        // « Appelle-moi au 06… » est une phrase : une ligne de coordonnées n'a presque rien d'autre.
        guard !page.test(flat) else { return .prose }
        let rest = site.replace(email.replace(phone.replace(flat))), isContact = rest != flat
        if business.test(rest) || hours.test(rest) && !speech.test(rest) { return .company }
        guard !moment.test(rest), !speech.test(rest), !field.test(rest.trimmed) else { return .prose }
        // « Message : », « Code : » : ce qui suit répond à quelque chose. « Tél. : », non.
        if let colon = rest.firstIndex(of: ":"), let name = rest[..<colon].split(whereSeparator: { !$0.isLetter }).last, !tags.contains(String(name)) { return .prose }
        let isPlace = street.test(rest) || postal.test(text)
        guard !isPlace || !venue.test(rest), isPlace || !rest.contains(where: \.isNumber), words(rest).count <= (isPlace ? 14 : 9) else { return .prose }
        if isContact { return .contact }
        if isPlace { return .place }
        let ends = text.last.map { ".…;,:".contains($0) } == true && !initials.test(flat)
        return text.count <= 80 && !ends ? .label : .prose
    }
    /// Un réseau, une prise de rendez-vous, ou un nom propre comme « Menuiserie des Tilleuls » : ce qu'on trouve sous des coordonnées. « Apporte les clés » n'en est pas.
    private static func isBadge(_ text: String) -> Bool {
        let flat = flat(text)
        if booking.test(flat) || words(flat).allSatisfy({ tags.contains($0) || linking.contains($0) }) { return true }
        let long = text.split { !$0.isLetter }.filter { $0.count > 3 }
        return long.count > 1 && long.allSatisfy { $0.first?.isUppercase == true } || text.count > 3 && text == text.uppercased()
    }
    private static let linking: Set = ["suivez", "nous", "sur", "retrouvez", "et", "and", "follow", "us", "on", "notre", "nos", "our", "visitez", "visit"]
    /// « S.A.R.L. »
    private static let initials = Pattern(#"\b[a-z]\.$"#)

    static func find(_ all: [Line], from: Address) -> Found? {
        // Une signature tient en quelques lignes : inutile de relire tout un roman.
        let shown = all.indices.filter { all[$0].isPicture || all[$0].isPhoto || !all[$0].text.trimmed.isEmpty }.suffix(60).map { $0 }
        guard shown.count > 1 else { return nil }
        let kinds = shown.map { kind(all[$0]) }
        func speaks(before at: Int) -> Bool { all[..<shown[at]].contains { $0.text.contains(where: \.isLetter) } }

        var floor = shown.count
        while floor > 0, kinds[floor - 1] != .prose, kinds[floor - 1] != .closing { floor -= 1 }
        if let start = whole(all, shown, kinds, floor, from), speaks(before: start) { return Found(start: shown[start]) }

        var tail = shown.count
        while tail > 0, kinds[tail - 1] == .device || kinds[tail - 1] == .legal { tail -= 1 }
        return tail < shown.count && speaks(before: tail) ? Found(start: shown[tail], isBare: kinds[tail...].allSatisfy { $0 == .device }) : nil
    }

    /// Le nom de l'expéditeur, sans ce que son logiciel y ajoute. Sans nom, son adresse le dit souvent.
    private static func names(_ from: Address) -> Set<String> {
        var name = flat(from.name)
        for mark in ["(", "|", " - ", " – ", " via ", " chez "] { if let cut = name.range(of: mark) { name = String(name[..<cut.lowerBound]) } }
        let found = words(name)
        if !found.isEmpty, !name.contains("@") { return Set(found) }
        let parts = from.email.lowercased().prefix { $0 != "@" }.split { ".-_".contains($0) }.map(String.init)
        return parts.count > 1 && parts.allSatisfy { $0.count > 1 && $0.allSatisfy(\.isLetter) } ? Set(parts) : []
    }

    private static func whole(_ all: [Line], _ shown: [Int], _ kinds: [Kind], _ floor: Int, _ from: Address) -> Int? {
        let zone = floor..<shown.count, isClosed = floor > 0 && kinds[floor - 1] == .closing
        guard zone.contains(where: { kinds[$0] == .contact }) else { return nil }
        let names = names(from), address = from.email.lowercased()
        func said(_ at: Int) -> [String] { words(site.replace(email.replace(flat(all[shown[at]].text)))).filter { !titles.contains($0) } }
        /// « Hugo Lambert », « LAMBERT Hugo, chef d'atelier » : la ligne commence par lui.
        func isNamed(_ at: Int) -> Bool { names.count > 1 && Set(said(at).prefix(names.count)) == names }
        func holds(_ text: String, _ range: Range<Int>) -> Bool { !text.isEmpty && range.contains { all[shown[$0]].text.lowercased().contains(text) } }
        func calls(_ range: Range<Int>) -> Bool { range.contains { phone.test(flat(all[shown[$0]].text)) } }

        var start: Int
        if let named = zone.first(where: isNamed) {
            // Ses coordonnées suivent de près : ailleurs, ce nom est dans une liste.
            guard (named..<shown.count).lazy.filter({ kinds[$0] != .picture }).prefix(6).contains(where: { kinds[$0] == .contact }) else { return nil }
            // Juste après « Cordialement », le nom est la fin du message : il reste. « Hugo », puis « Hugo Lambert » : seul le second part.
            start = isClosed && named == floor && said(named).count == names.count && kinds[named] == .label ? named + 1 : named
        } else if isClosed {
            let domain = String(address.drop { $0 != "@" }.dropFirst()), isTheirs = !domain.isEmpty && !shared.contains(String(domain.prefix { $0 != "." }))
            let first = zone.first { kinds[$0] == .label } ?? floor, signs = !names.isDisjoint(with: said(first)) && said(first).count <= 3
            guard signs || holds(address, zone) || isTheirs && holds(domain, zone) && calls(zone) else { return nil }
            start = kinds[floor] == .label && said(floor).count <= 3 && floor + 1 < shown.count ? floor + 1 : floor
        } else {
            // Rien que des coordonnées, d'un seul tenant : il faut son adresse et un téléphone.
            guard let last = zone.last(where: { holds(address, $0..<$0 + 1) }) else { return nil }
            start = last
            while start > floor, [.contact, .place, .company, .picture].contains(kinds[start - 1]) { start -= 1 }
            guard calls(start..<shown.count) else { return nil }
        }
        while start > floor, kinds[start - 1] == .picture, isClosed || !all[shown[start - 1]].isOwn { start -= 1 }
        guard start < shown.count, (start..<shown.count).contains(where: { kinds[$0] == .contact }) else { return nil }
        // Quelqu'un d'autre a aussi son numéro ici : c'est une liste.
        func others(_ at: Int) -> Bool {
            let named = echo.replace(all[shown[at]].text).split { !$0.isLetter && $0 != "'" && $0 != "’" }.filter { word in word.count > 2 && !tags.contains(flat(String(word))) && !names.contains(flat(String(word))) }
            return named.count > 1 && named.allSatisfy { $0.first?.isUppercase == true }
        }
        let called = (start..<shown.count).filter { calls($0..<$0 + 1) }
        guard !called.contains(where: { !isNamed($0) && !holds("@", $0..<$0 + 1) && others($0) }),
              !called.dropFirst().contains(where: { at in kinds[at - 1] == .label && !isNamed(at - 1) && all[shown[at - 1]].text.contains(where: \.isLetter) && at - 1 > called[0] && others(at - 1) }) else { return nil }
        // Sous les coordonnées, on écrit parfois encore un mot.
        let last = (start..<shown.count).last { [.contact, .place, .company].contains(kinds[$0]) } ?? start
        guard !(last + 1..<shown.count).contains(where: { kinds[$0] == .label && !isBadge(all[shown[$0]].text.trimmed) }) else { return nil }
        // Une signature bavarde n'en est sans doute pas une.
        let labels = (start..<shown.count).filter { kinds[$0] == .label && !isNamed($0) }
        guard labels.count <= 7, labels.reduce(0, { $0 + said($1).count }) <= 32 else { return nil }
        // Des coordonnées qu'on m'envoie exprès se lisent sans rien ouvrir.
        let before = all[..<shown[start]].map(\.text).joined(separator: "\n"), above = shown[..<start].last { !all[$0].text.trimmed.isEmpty }
        guard !given.test(flat(String(before.suffix(3000)))), before.trimmed.last != ":", above.map({ kind(all[$0]) == .label && announcing.test(flat(all[$0].text)) }) != true else { return nil }
        return start
    }
}

extension Signature {
    /// Le message, ligne par ligne, telles qu'elles s'affichent.
    static func lines(_ body: HTMLNode, _ files: [Attachment]) -> [Line] {
        var lines: [Line] = [], now = Line(text: "")
        func end() { if !now.nodes.isEmpty { lines.append(now) }; now = Line(text: "") }
        func walk(_ node: HTMLNode) {
            if node.isText {
                if now.nodes.isEmpty, node.text.allSatisfy(\.isWhitespace) { return }
                now.nodes.append(node)
                now.text += node.text
                return
            }
            let breaks = lineTags.contains(node.tag)
            if breaks { end() }
            if node.tag == "img" {
                let linked = node.hasAncestor { $0.tag == "a" }, cid = reference(node.attributes["src"] ?? "")
                let file = cid.flatMap { cid in files.first { $0.cid?.lowercased() == cid } }
                now.nodes.append(node)
                if let file, Reader.judge(file, ShownImage(node, linked: linked, after: true)) == .photo { now.isPhoto = true } else { now.isPicture = true }
                if let file, Reader.judge(file, ShownImage(node, linked: linked, after: false)) == .photo { now.isOwn = true }
            }
            node.children.forEach(walk)
            if breaks { end() }
        }
        walk(body)
        end()
        return lines
    }

    /// Détache du message la signature qui le termine.
    static func take(_ body: HTMLNode, _ message: Message) -> (node: HTMLNode, isBare: Bool)? {
        let lines = lines(body, message.attachments)
        guard let found = find(lines, from: message.from), let leaf = lines[found.start].nodes.first else { return nil }
        // La première ligne que contient chaque morceau de la page.
        var first: [ObjectIdentifier: Int] = [:]
        for at in lines.indices.reversed() {
            for part in lines[at].nodes {
                var node: HTMLNode? = part
                while let current = node, first[ObjectIdentifier(current)] != at { first[ObjectIdentifier(current)] = at; node = current.parent }
            }
        }
        // Logo d'un côté, nom de l'autre : un tableau part en entier, tant qu'il ne contient rien du message.
        let floor = lines[..<found.start].lastIndex { line in
            let kind = kind(line)
            return !line.text.trimmed.isEmpty && (kind == .prose || kind == .closing) || line.isPhoto
        } ?? lines.firstIndex { $0.text.contains(where: \.isLetter) } ?? 0
        var start = found.start, cut = leaf, node: HTMLNode? = leaf
        while let current = node, current !== body {
            // Un nom de société au-dessus du sien, oui. Plus, c'est déjà le message.
            if current.tag == "table", let at = first[ObjectIdentifier(current)], at > floor, lines[at..<max(at, found.start)].count(where: { !$0.text.trimmed.isEmpty }) <= 2 { start = min(start, at); cut = current }
            node = current.parent
        }
        // Le plus grand morceau qui ne contient qu'elle.
        while let parent = cut.parent, parent !== body, let at = first[ObjectIdentifier(parent)], at >= start { cut = parent }
        return (cut.cutToEnd(of: body), found.isBare)
    }
}
