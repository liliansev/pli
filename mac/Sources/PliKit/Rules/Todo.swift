import Foundation

/// Une chose à faire, née d'un e-mail ou écrite par moi. Elle vit dans Pli : Gmail n'en sait rien.
public struct Todo: Codable, Hashable, Sendable, Identifiable {
    public var id = UUID()
    public internal(set) var title: String
    /// Un jour, sans heure.
    public internal(set) var due: Date?
    /// À venir, cette date ramène l'e-mail dans Inbox.
    public internal(set) var reminder: Reminder?
    /// Le message qui la demande, et son sujet. Vides : je l'ai écrite moi-même.
    public let message: String
    public let thread: String
    /// Le nom de la discussion d'où elle vient.
    public let who: String
    let made: Date
    public internal(set) var done: Date?
    /// Elle revient à cette cadence. Seulement pour celles que j'écris moi-même : un e-mail ne se redemande pas chaque lundi.
    public internal(set) var repeats: Cadence?
    /// J'ai répondu, mais ce n'était pas fini : la question ne se repose qu'à la réponse suivante.
    var heard: Date?
    /// Sa copie dans Rappels, l'app d'Apple, et ce qu'elle disait la dernière fois qu'on l'a comparée.
    var copy: Copy?
    struct Copy: Codable, Hashable, Sendable {
        var id: String
        var title: String
        var due: Date?
        var isDone: Bool
        /// Effacée là-bas : on ne la refait pas.
        var isGone = false
        /// L'heure du retour qu'elle disait, et la mienne ce jour-là : l'une peut être passée ici sans que j'y aie touché.
        var at: String?
        var mine: String?
        /// Un autre appareil la suit aussi.
        var isShared: Bool?
        /// L'heure écrite dans Rappels.
        var time: String?
        /// Sa cadence, telle que son adresse la disait.
        var turns: String?
        init(_ slip: Slip, mine: String? = nil) {
            let trail = TodoLink.trail(slip.note)
            (id, title, due, isDone, at, self.mine, isShared, time) = (slip.id, slip.title, slip.due, slip.isDone, trail?.at, mine, trail?.isShared, slip.time)
            turns = TodoLink.cadence(slip.note)?.code
        }
    }

    /// Avec son heure si l'e-mail revient, sinon le jour.
    public var moment: Date? { reminder?.due ?? due }
    /// Écrite par moi : aucun e-mail derrière elle, ni rien à ouvrir.
    public var isFree: Bool { thread.isEmpty }
    /// Le sujet d'où elle vient, s'il y en a un.
    var origin: [String] { isFree ? [] : [thread] }
}

extension Todo {
    /// Fixe la date. À venir, elle ramènera ces sujets ; passée ou absente, rien ne revient.
    mutating func plan(_ moment: Date?, _ threads: [ThreadSummary] = [], unlessAnswered: Bool = false, now: Date) {
        guard moment != self.moment || unlessAnswered != (reminder?.unlessAnswered == true) else { return }
        let old = reminder
        due = moment.map(Calendar.current.startOfDay)
        reminder = nil
        guard let moment, moment > now else { return }
        var next = Reminder(id: id, threads: threads.isEmpty ? origin : threads.map(\.id), known: Set(threads.flatMap(\.messages).map(\.id)), made: now, due: moment, unlessAnswered: unlessAnswered, stays: true)
        // Son e-mail n'est pas sur ce Mac : ce qu'on en savait vaut toujours, sinon un vieux message passerait pour une réponse.
        if threads.isEmpty, let old { (next.threads, next.known, next.made) = (old.threads, old.known, old.made) }
        reminder = next
    }
    /// Un autre jour, choisi dans une autre app : l'heure du retour reste la même.
    mutating func move(to day: Date?) {
        guard day != due else { return }
        due = day
        guard let one = reminder else { return }
        let hour = Calendar.current.dateComponents([.hour, .minute], from: one.due)
        if !one.landed, let day, let next = Calendar.current.date(bySettingHour: hour.hour ?? 9, minute: hour.minute ?? 0, second: 0, of: day) { reminder?.due = next } else { reminder = nil }
    }
    /// Faite, ou de nouveau à faire. Un retour déjà passé ne se rejoue pas ; une relance n'attend plus que ce qui s'écrira après.
    mutating func set(done date: Date?, _ threads: [ThreadSummary] = [], now: Date) {
        done = date
        guard date == nil, var one = reminder else { return }
        guard !one.landed, one.due > now else { return reminder = nil }
        if one.unlessAnswered { (one.known, one.made) = (one.known.union(threads.flatMap(\.messages).map(\.id)), now) }
        reminder = one
    }
}

/// Une demande reçue, dite du côté de celui qui va la faire.
public enum TodoTitle {
    /// Le dernier mot est de moi : c'est une relance.
    public static func chase(_ who: String, subject: String) -> String { cut("Relancer \(who)" + (subject.isEmpty || subject == "Sans objet" ? "" : " : \(subject)")) }
    /// « Tu peux m'envoyer la facture ? » devient « Envoyer la facture ». Ce qu'on ne sait pas tourner reste dans ses mots.
    /// `who` : la personne qui demande. `ask` : sa phrase, si elle en a une.
    public static func suggest(_ ask: String?, who: String, subject: String) -> String {
        guard let ask, !ask.trimmed.isEmpty else { return subject.isEmpty || subject == "Sans objet" ? "Répondre à \(who)" : cut(subject) }
        let said = clean(ask)
        return cut(turn(said, who) ?? "Répondre à \(who) : « \(said) »")
    }

    private static let start = Pattern(#"^((bonjour|bonsoir|salut|hello|coucou|hey)\b[^,!.:]{0,30}[,!.:]+|et|mais|donc|du coup|sinon|au fait|par contre|d'ailleurs|enfin|aussi|ok|oui|ps ?:|stp|svp|s'il (te|vous) pla[iî]t)(\s*,\s*|\s+)"#, .caseInsensitive)
    private static let please = Pattern(#"[ ,]*\b(stp|svp|s'il (te|vous) pla[iî]t|merci (d'avance|beaucoup|bien)|(si|quand|dès que) (tu peux|vous pouvez|possible))\b(?=\s*([,.!?…]|$))"#, .caseInsensitive)
    private static func clean(_ text: String) -> String {
        var now = text.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{a0}", with: " ").replacingOccurrences(of: "\u{202f}", with: " ").trimmed
        for _ in 0..<3 { now = start.replace(now) }
        return please.replace(now).trimmed
    }
    private static let ending = Pattern(#"[\s.!?…,;:]+$"#)
    private static func bare(_ text: String) -> String { ending.replace(text) }
    private static func upper(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /* --- Tourner la phrase --- */

    private static let infinitives = [
        "dis": "dire", "dites": "dire", "redis": "redire", "redites": "redire", "envoie": "envoyer", "envoies": "envoyer", "envoyez": "envoyer", "renvoie": "renvoyer", "renvoyez": "renvoyer",
        "donne": "donner", "donnez": "donner", "redonne": "redonner", "redonnez": "redonner", "tiens": "tenir", "tenez": "tenir", "confirme": "confirmer", "confirmez": "confirmer", "reconfirme": "reconfirmer",
        "rappelle": "rappeler", "rappelles": "rappeler", "rappelez": "rappeler", "appelle": "appeler", "appelez": "appeler", "transmets": "transmettre", "transmettez": "transmettre",
        "réponds": "répondre", "reponds": "répondre", "répondez": "répondre", "repondez": "répondre", "fais": "faire", "faites": "faire", "refais": "refaire", "refaites": "refaire",
        "explique": "expliquer", "expliquez": "expliquer", "montre": "montrer", "montrez": "montrer", "préviens": "prévenir", "previens": "prévenir", "prévenez": "prévenir", "prevenez": "prévenir",
        "indique": "indiquer", "indiquez": "indiquer", "précise": "préciser", "precise": "préciser", "précisez": "préciser", "precisez": "préciser", "passe": "passer", "passez": "passer", "repasse": "repasser", "laisse": "laisser", "laissez": "laisser",
    ]
    /// On appelle quelqu'un, mais on lui répond.
    private static let direct: Set<String> = ["rappeler", "appeler", "prévenir", "tenir", "recontacter", "contacter", "joindre", "rejoindre", "retrouver", "aider", "informer", "avertir", "ajouter", "inviter"]
    private static let indirect: Set<String> = ["répondre", "dire", "redire", "téléphoner", "écrire", "parler"]

    private static let order = Pattern(#"(?:^|[\s,;])(?:(\p{L}+)[- ](?:moi|nous)|(?:tu|vous) (?:me |m'|nous )(\p{L}+))\b[ ,]*(.*)$"#, .caseInsensitive)
    private static let wish = Pattern(#"(?:^|[\s,;(])(?:tu (?:peux|pourrais|pourras|veux bien)|(?:peux|pourrais|veux)[- ]tu(?: bien)?|vous (?:pouvez|pourriez|pourrez|voulez bien)|(?:pouvez|pourriez|voulez)[- ]vous(?: bien)?|merci (?:de|d')|pri[eè]re (?:de|d')|n'oublie[zs]? pas (?:de|d')|pense[zs]? (?:bien )?[aà]|(?:je|on) (?:te|vous) laisse|il (?:me |nous |te |vous )?(?:faut|faudrait))\s*(.+)$"#, .caseInsensitive)
    private static let english = Pattern(#"(?:^|[\s,;])(?:(?:can|could|would|will) you(?: please)?|please)\s+(\p{L}+)(?:\s+(?:me|us)\b)?\s*(.*)$"#, .caseInsensitive)
    private static let filler = Pattern(#"^(?:(?:bien vouloir|aussi|encore|juste|également|egalement|vite|rapidement|déjà|peut-être|éventuellement|stp|svp)\s+)+"#, .caseInsensitive)
    /// Un verbe à l'infinitif, avec ce qui se glisse devant.
    private static let verb = Pattern(#"^(me |m'|nous |te |t'|vous )?((?:l'|le |la |les |en |y )?)((?!(?:notre|votre|autre|quatre|encore|hier|premier|première|dernier|dernière|entre|contre)\b)\p{L}*(?:er|ir|re|oir))\b\s*(.*)$"#, .caseInsensitive)
    /// Une phrase qui parle encore à celui qui la lit : la retourner demanderait de la conjuguer.
    private static let addresses = Pattern(#"\b(tu|vous|you)\b|-tu\b|-vous\b"#, .caseInsensitive)

    private static func turn(_ said: String, _ who: String) -> String? {
        let text = bare(said)
        if let found = wish.first(text), let inside = verb.first(filler.replace(found[1])) {
            let pronoun = inside[1].lowercased().trimmed
            // « Te connecter » se dit « me connecter » quand c'est moi qui le fais.
            let own = ["te", "t'", "vous"].contains(pronoun) ? (inside[2] + inside[3]).folded.first.map { "aeiouyh".contains($0) } == true ? "m'" : "me " : ""
            return phrase(inside[3], object: own + inside[2], toward: ["me", "m'", "nous"].contains(pronoun), inside[4], who)
        }
        if let found = order.first(text) {
            let word = (found[1] + found[2]).lowercased()
            if let verb = infinitives[word] ?? infinitives[String(word.dropLast())] { return phrase(verb, object: "", toward: true, found[3], who) }
        }
        if let found = english.first(text), found[1].lowercased() != "let" {
            let rest = mirrored(found[2], who, ["your": "my", "yours": "mine", "my": "their", "me": "them"])
            return addresses.test(rest) ? nil : upper("\(found[1]) \(rest)".trimmed)
        }
        return nil
    }
    private static func phrase(_ verb: String, object: String, toward: Bool, _ rest: String, _ who: String) -> String? {
        guard !addresses.test(rest) else { return nil }
        let rest = mirrored(rest, who, ["ton": "mon", "ta": "ma", "tes": "mes", "vos": "mes", "te": "me", "toi": "moi", "mon": "son", "ma": "sa", "mes": "ses"])
        let name = verb.lowercased()
        let person = !toward ? "" : direct.contains(name) ? " \(who)" : indirect.contains(name) ? " à \(who)" : ""
        return upper("\(object)\(verb)\(person) \(rest)".trimmed)
    }
    private static let words = Pattern(#"\p{L}+"#)
    /// « ton » devient « mon », « chez moi » devient « chez Karim », d'un seul passage : rien ne se retourne deux fois.
    private static func mirrored(_ text: String, _ who: String, _ pairs: [String: String]) -> String {
        var out = "", at = text.startIndex
        for match in words.matches(text) {
            let word = text[match.range]
            let next = text[match.range.upperBound...].first
            let flat = word.lowercased()
            let new: String? = flat == "moi" ? who : flat == "t" && next == "'" ? "m" : pairs[flat]
            out += text[at..<match.range.lowerBound] + (new ?? String(word))
            at = match.range.upperBound
        }
        return out + text[at...]
    }

    static let longest = 140
    private static func cut(_ text: String) -> String {
        let one = text.lines.map(\.trimmed).filter { !$0.isEmpty }.joined(separator: " ")
        guard one.count > longest else { return one }
        let head = one.prefix(longest)
        return (head.lastIndex(of: " ").map { String(head[..<$0]) } ?? String(head)) + "…"
    }
}

/// La date qu'une phrase annonce, s'il y en a une et qu'elle n'est pas passée.
public enum Due {
    private static let days = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let months = ["janvier", "fevrier", "mars", "avril", "mai", "juin", "juillet", "aout", "septembre", "octobre", "novembre", "decembre"]
    private static let today = Pattern(#"\b(aujourd'hui|ce (soir|midi|matin)|cet apres-midi|dans la journee|today|tonight)\b"#)
    private static let after = Pattern(#"\bapres-demain\b"#)
    private static let tomorrow = Pattern(#"\b(demain|tomorrow)\b"#)
    /// « dans 4 jours », « d'ici deux semaines ». Des jours ouvrés ne se comptent pas ici.
    private static let ahead = Pattern(#"\b(?:dans|d'ici|sous) (\d{1,3}|une?|deux|trois|quatre|cinq|six|dix|quinze) (jour|semaine|mois)s?\b(?! ouvr)"#)
    private static let counts = ["un": 1, "une": 1, "deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6, "dix": 10, "quinze": 15]
    private static let written = Pattern("\\b(?:(?:\(days.joined(separator: "|"))) )?(1er|\\d{1,2}) (\(months.joined(separator: "|")))\\b")
    /// Il faut l'annoncer : « 24/7 » et « 1/2 » ne sont pas des dates.
    private static let digits = Pattern("\\b(?:le|au|du|avant|pour|ici|\(days.joined(separator: "|"))) (\\d{1,2})/(\\d{1,2})(?:/(\\d{4}|\\d{2}))?(?![\\d/])")
    /// « lundi dernier » est passé. « lundi dernier délai » ne l'est pas.
    private static let weekday = Pattern("\\b(\(days.joined(separator: "|")))\\b(?! derniers?\\b(?! (?:delai|carat)))")
    private static let week = Pattern(#"\b(fin de (la )?semaine|cette semaine)\b"#)
    private static let month = Pattern(#"\bfin du mois\b"#)

    /// `sent` : quand la phrase a été écrite. « Demain » se compte de là, pas d'aujourd'hui.
    public static func find(_ text: String, sent: Date, now: Date = Date(), _ calendar: Calendar = .current) -> Date? {
        spot(flat(text), sent: sent, now: now, calendar)?.day
    }
    static func flat(_ text: String) -> String { text.folded.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{a0}", with: " ").replacingOccurrences(of: "\u{202f}", with: " ") }
    /// Le jour, et les mots qui le disent.
    static func spot(_ flat: String, sent: Date, now: Date, _ calendar: Calendar) -> (day: Date, words: Range<String.Index>)? {
        guard let found = read(flat, calendar.startOfDay(for: sent), calendar), let day = found.0, day >= calendar.startOfDay(for: now) else { return nil }
        return (day, found.1)
    }
    private static func read(_ flat: String, _ start: Date, _ calendar: Calendar) -> (Date?, Range<String.Index>)? {
        func add(_ count: Int) -> Date? { calendar.date(byAdding: .day, value: count, to: start) }
        let now = calendar.component(.weekday, from: start)
        if let found = written.first(flat), let month = months.firstIndex(of: found[2]) { return (near(found[1] == "1er" ? 1 : Int(found[1]) ?? 0, month + 1, nil, start, calendar), found.range) }
        if let found = digits.first(flat), let day = Int(found[1]), let month = Int(found[2]) { return (near(day, month, Int(found[3]).map { $0 < 100 ? 2000 + $0 : $0 }, start, calendar), found.range) }
        if let found = today.first(flat) { return (start, found.range) }
        if let found = after.first(flat) { return (add(2), found.range) }
        if let found = tomorrow.first(flat) { return (add(1), found.range) }
        if let found = ahead.first(flat), let count = counts[found[1]] ?? Int(found[1]), count > 0 { return (found[2] == "mois" ? calendar.date(byAdding: .month, value: count, to: start) : add(found[2] == "semaine" ? count * 7 : count), found.range) }
        // Le prochain à porter ce nom, jamais le jour même.
        if let found = weekday.first(flat), let day = days.firstIndex(of: found[1]) { let gap = (day + 1 - now + 7) % 7; return (add(gap == 0 ? 7 : gap), found.range) }
        // Le vendredi. Écrit le week-end, c'est celui d'après.
        if let found = week.first(flat) { return (add((6 - now + 7) % 7), found.range) }
        if let found = month.first(flat) { return (calendar.dateInterval(of: .month, for: start).flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) }, found.range) }
        return nil
    }
    /// Sans année, la plus proche dans le futur : « le 12 janvier », écrit en décembre.
    private static func near(_ day: Int, _ month: Int, _ year: Int?, _ start: Date, _ calendar: Calendar) -> Date? {
        let this = year ?? calendar.component(.year, from: start)
        for one in year == nil ? [this, this + 1] : [this] {
            let parts = DateComponents(year: one, month: month, day: day)
            guard let date = calendar.date(from: parts), calendar.component(.day, from: date) == day, calendar.component(.month, from: date) == month else { continue }
            if date >= start || year != nil { return date }
        }
        return nil
    }
}
