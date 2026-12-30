import Foundation

extension Mailbox {
    /// La ligne résume le dernier message, même si une demande plus ancienne reste sur l'accueil.
    /// On ne déclenche jamais la lecture du fil pour afficher l'aperçu.
    public func actionPreview(_ conversation: Conversation) -> String? {
        let last = conversation.last
        guard conversation.kind != .me, conversation.kind != .channel, !conversation.isService,
              shelf(of: conversation) == .people, isShown(last, in: "ALL"), !mine.wrote(last),
              reactions[last.id] != true, preferences.settled[me.email]?[last.id] == nil,
              !outbox.contains(where: { answeredThread($0) == last.threadId }) else { return nil }
        // Une lecture complète a pu écarter une question dans la signature ou le texte cité.
        let known = guessed.contains(last.id) ? nil : asks[last.id]
        let text = known ?? bodies[last.id].map(asked) ?? Ask.find(last.snippet)
        return text?.isEmpty == false ? text : nil
    }

    /// Une entrée par discussion. L'accueil a déjà vérifié les réponses, retraits et relances échues.
    /// Les relances les plus en retard d'abord, puis les non-lus et les favoris.
    public var catchUp: [Home.Item] {
        var seen = Set<String>()
        let items = (home.answers + home.chases).filter { seen.insert($0.id).inserted }
        func priority(_ item: Home.Item) -> Int {
            if item.todo != nil { return 0 }
            if item.message.has("UNREAD") || item.conversation.starred { return 1 }
            return 2
        }
        return items.sorted { a, b in
            if priority(a) != priority(b) { return priority(a) < priority(b) }
            if let left = a.todo?.moment, let right = b.todo?.moment { return left < right }
            return a.message.date > b.message.date
        }
    }
}

/// Réponses de cet appareil. Effacer la dernière réponse laisse la liste vide.
public enum QuickPhrases {
    public static var items: [String] {
        get { read(from: .standard) }
        set { save(newValue, in: .standard) }
    }
    public static func read(from defaults: UserDefaults, key: String = "pli.v2.quickPhrases") -> [String] {
        defaults.stringArray(forKey: key) ?? ["Bien reçu, merci !", "C’est bon pour moi.", "Je regarde ça et je te réponds demain."]
    }
    public static func save(_ items: [String], in defaults: UserDefaults, key: String = "pli.v2.quickPhrases") {
        defaults.set(items.map(\.trimmed).filter { !$0.isEmpty }.unique, forKey: key)
    }

    private static let boundary = Pattern(#"(?<=[.!?…])\s+"#)
    private static let quote = Pattern(#"^(?:le .+ a ecrit\s*:|on .+ wrote:|--$|-+ (?:message|original)|(?:de|from)\s*:)"#)
    private static let unsure = Pattern(#"\?|(?:^|\s)(?:ne|pas|jamais|peut-etre|si|sauf|eventuellement|probablement|normalement)\b|\bn'"#)
    /// Des actions au présent ou au futur. « Je vais à Paris » ne promet rien.
    private static let promise = Pattern(#"\b(?:"# + [
        #"je (?:m'en (?:occupe|occuperai|charge|chargerai)|m'engage|reviens|reviendrai|prepare|preparerai|regle|reglerai|livre|livrerai|passe|passerai|finalise|finaliserai)"#,
        #"je (?:te |vous |lui |leur |me |nous )?(?:le |la |les |en )?(?:fais|ferai|reponds|repondrai|confirme|confirmerai|transmets|transmettrai|rappelle|rappellerai|partage|partagerai|donne|donnerai|tiens|tiendrai|rends|rendrai|renvoie|renverrai|corrige|corrigerai|verifie|verifierai|valide|validerai)"#,
        #"(?:j'|je (?:t'|vous |lui |leur |(?:te |vous |lui |leur )?l'))(?:envoie|enverrai|appelle|appellerai|adresse|adresserai|expedie|expedierai)"#,
        #"je vais (?:te |vous |lui |leur |t'|l'|m'en )?(?:envoyer|appeler|repondre|faire|confirmer|transmettre|rappeler|partager|donner|revenir|rendre|corriger|verifier|valider|preparer|livrer|regler|occuper|charger)"#,
    ].joined(separator: "|") + #")\b"#)

    /// Proposer la phrase telle qu'écrite, avec sa date. Rien n'est ajouté aux tâches ici.
    public static func commitment(in text: String) -> String? {
        let now = Date()
        for line in String(text.prefix(6000)).unixLines.lines.map(\.trimmed) {
            if quote.test(Due.flat(line)) { break }
            if line.hasPrefix(">") { continue }
            for sentence in boundary.replace(line, "\n").lines {
                let flat = Due.flat(sentence).split(whereSeparator: \.isWhitespace).joined(separator: " ")
                guard !sentence.hasPrefix("«"), !sentence.hasPrefix("\""), promise.test(flat), !unsure.test(flat) else { continue }
                if Due.spot(flat, sent: now, now: now, .current) != nil || TodoPhrase(sentence, now: now).moment != nil { return sentence }
            }
        }
        return nil
    }
}

/// Une seule traduction par saisie, pour l'index, la démo, les pages suivantes et les messages trouvés.
public struct NaturalSearch {
    let text: String
    private(set) var query: String
    private(set) var latest = false

    public static func query(_ text: String) -> String { NaturalSearch(text).query }

    private static let syntax = Pattern(#"[:(){}"|]|(?:^|\s)[+-]|\b(?:OR|AND|AROUND)\b"#)
    private static let article = Pattern(#"^(?:(?:les?|la|des|mes|ma|mon|un|une) |l')"#)
    private static let last = Pattern(#"^derni(?:er|ere)s? "#)
    private static let mail = Pattern(#"^(?:(?:e-?)?mails?|messages?|courriels?)\b"#)
    private static let unread = Pattern(#"\bnon[ -]lu(?:e)?s?\b"#)
    private static let file = Pattern(#"(?<!\S)(?:(?:avec|en) )?(?:(?:des|les|un|une|le|la) )?(pieces? jointes?|pj|fichiers?|documents?|pdfs?|docx?|xlsx?|pptx?|csv|zip|jpe?g|png|heic|photos?|images?)(?!\S)"#)
    private static let person = Pattern(#"(?:^| )((?:recue?s? )?(?:de |d')|(?:envoyee?s? )?a |(?:envoyee?s? )?par |avec )([\p{L}\d@._+'-]+(?: [\p{L}'-]+){0,3})$"#)
    private static let safeAddress = Pattern(#"^[\p{L}\d._%+'-]+@[\p{L}\d.-]+$"#)
    private static let documents = ["factures": "facture", "facture": "facture", "devis": "devis", "contrats": "contrat", "contrat": "contrat"]

    init(_ text: String, contacts: [Contact] = [], now: Date = Date(), calendar: Calendar = .current) {
        (self.text, query) = (text, text)
        // Guillemets, opérateurs, exclusions et groupes restent tels que la personne les a écrits.
        guard !Self.syntax.test(text), !text.isEmpty else { return }
        var rest = Due.flat(text).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        var terms: [String] = []
        func tidy() { rest = rest.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
        if let period = Self.period(in: rest, now: now, calendar) {
            terms.append(period.query)
            rest.removeSubrange(period.range)
            tidy()
        }
        rest = Self.article.replace(rest)
        let recent = Self.last.test(rest)
        rest = Self.last.replace(rest)
        let mails = Self.mail.test(rest)
        rest = Self.mail.replace(rest).trimmed
        if Self.unread.test(rest) {
            rest = Self.unread.replace(rest)
            terms.append("is:unread")
            tidy()
        }
        let files = Self.file.matches(rest)
        if !files.isEmpty {
            terms.append("has:attachment")
            for file in files {
                switch file[1] {
                case "piece jointe", "pieces jointes", "pj", "fichier", "fichiers", "document", "documents": break
                case "image", "images", "photo", "photos": terms.append("{filename:jpg filename:jpeg filename:png filename:heic}")
                case "pdfs": terms.append("filename:pdf")
                default: terms.append("filename:\(file[1])")
                }
            }
            rest = Self.file.replace(rest)
            tidy()
        }

        // Ne pas confondre « bon de commande » avec une personne. Seul un nom entier et
        // sans homonyme peut devenir une adresse du carnet de cette boîte.
        func address(_ name: String) -> String? {
            guard name.count > 1, !name.contains("@") else { return nil }
            let matches = contacts.lazy.filter { contact in
                contact.key == name || contact.key.split(separator: " ").contains(Substring(name))
                    || contact.address.email.prefix(while: { $0 != "@" }) == name
            }.prefix(2)
            guard matches.count == 1, let email = matches.first?.address.email, Self.safeAddress.test(email) else { return nil }
            return email
        }
        if ["recu", "recue", "recus", "recues"].contains(rest) {
            terms.append("-in:sent")
            rest = ""
        } else if ["envoye", "envoyee", "envoyes", "envoyees"].contains(rest) {
            terms.append("in:sent")
            rest = ""
        } else if let found = Self.person.first(rest) {
            let topic = String(rest[..<found.range.lowerBound])
            let name = found[2], known = address(name), link = found[1].trimmed
            let document = Self.documents[topic] != nil || !files.isEmpty
            if known != nil || document || mails || topic.isEmpty || name.contains("@") {
                let who = known ?? (name.contains(" ") ? "\"\(name)\"" : name)
                if link == "avec" || document && !mails && ["de", "d'"].contains(link) { terms.append("{from:\(who) to:\(who)}") }
                else if link.hasSuffix("a") { terms.append("to:\(who)"); if link.hasPrefix("envoye") { terms.append("in:sent") } }
                else { terms.append("from:\(who)") }
                rest = topic
            }
        } else if let who = address(rest) {
            terms.append("{from:\(who) to:\(who)}")
            rest = ""
        }
        if let word = Self.documents[rest], recent || !terms.isEmpty {
            // Le document demandé, même si c'est moi qui l'ai envoyé. Une simple relance
            // qui parle de la facture ne doit pas masquer le PDF dans un échange plus ancien.
            if recent, files.isEmpty { terms.append("has:attachment") }
            terms.append("{\(word) filename:\(word)}")
            rest = ""
        }
        guard !terms.isEmpty else { return }
        if !rest.isEmpty { terms.append(rest) }
        query = terms.joined(separator: " ")
        latest = recent
    }

    private static let relative = Pattern(#"\b(?:depuis |(?:ces|les|des) |(?=\d{1,3} dernier))(\d{1,3}|une?) (?:derniere?s? )?(jours?|semaines?|mois)\b"#)
    private static let calendarPeriod = Pattern(#"\b(depuis |d'|de |du )?(aujourd'hui|hier|ce mois(?:-ci)?|cette semaine|cette annee|(?:la )?semaine (?:derniere|passee)|(?:le )?mois (?:dernier|passe)|l'annee derniere)\b"#)

    private static let months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]
    private static let namedMonth = Pattern(#"\b(depuis |en |(?:du mois )?(?:de |d'))(\#(months.joined(separator: "|")))(?: (20\d\d))?\b"#)

    /// Bornes selon le calendrier local, lundi en début de semaine. Les secondes Unix sont
    /// comprises à l'identique par la démo et l'index, y compris au changement d'heure.
    private static func period(in text: String, now: Date, _ calendar: Calendar) -> (range: Range<String.Index>, query: String)? {
        if let found = relative.first(text), let count = Int(found[1]) ?? (found[1].hasPrefix("un") ? 1 : nil), count > 0 {
            let age = found[2] == "mois" ? "\(count)m" : "\(found[2].hasPrefix("semaine") ? 7 * count : count)d"
            return (found.range, "newer_than:\(age)")
        }
        // « En décembre » en janvier désigne le mois qui vient de passer.
        if let found = namedMonth.first(text), let index = months.firstIndex(of: found[2]) {
            var gregorian = Calendar(identifier: .gregorian)
            gregorian.timeZone = calendar.timeZone
            let month = index + 1
            let year = Int(found[3]) ?? (gregorian.component(.year, from: now) - (month > gregorian.component(.month, from: now) ? 1 : 0))
            guard let start = gregorian.date(from: DateComponents(year: year, month: month, day: 1)),
                  let end = gregorian.date(byAdding: .month, value: 1, to: start) else { return nil }
            return (found.range, bounds(start, end, since: found[1] == "depuis "))
        }
        guard let found = calendarPeriod.first(text) else { return nil }
        var french = calendar
        french.firstWeekday = 2
        let when = found[2]
        let unit: Calendar.Component = when.contains("semaine") ? .weekOfYear : when.contains("mois") ? .month : when.contains("annee") ? .year : .day
        guard let interval = french.dateInterval(of: unit, for: now) else { return nil }
        let past = when == "hier" || when.contains("dernier") || when.contains("passe")
        let start = past ? french.date(byAdding: unit, value: -1, to: interval.start) : interval.start
        guard let start else { return nil }
        let end = past ? interval.start : interval.end
        return (found.range, bounds(start, end, since: found[1] == "depuis "))
    }

    private static func bounds(_ start: Date, _ end: Date, since: Bool) -> String {
        let before = since ? "" : " before:\(Int(end.timeIntervalSince1970))"
        return "after:\(Int(start.timeIntervalSince1970))" + before
    }
}
