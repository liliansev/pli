import Foundation

/// Le retour d'un e-mail dans Inbox : quand, et à quelle condition. Une tâche datée porte le sien.
public struct Reminder: Codable, Hashable, Sendable, Identifiable {
    /// Celui de sa tâche.
    public var id = UUID()
    public var threads: [String]
    /// Les messages déjà là quand on l'a posé, ou quand il est revenu : tout autre est une nouveauté.
    var known: Set<String>
    var made: Date
    public internal(set) var due: Date
    /// Une relance : elle n'a plus lieu d'être si on m'a répondu.
    public internal(set) var unlessAnswered = false
    /// C'est l'heure : l'e-mail est revenu, et attend qu'on s'en occupe.
    public internal(set) var landed = false
    /// On l'a rouvert depuis son retour.
    var seen = false
    /// Absent des rappels d'une ancienne version : ils cachaient l'e-mail d'Inbox sans l'archiver.
    var stays: Bool?
    /// Revenu, et pas encore rouvert.
    public var isNew: Bool { landed && !seen }
}

/// Les moments qu'on propose d'un geste.
public enum ReminderTime {
    public struct Choice: Hashable, Sendable, Identifiable {
        public var title: String
        public var date: Date
        public var id: String { title }
    }
    public static let hours = [9, 12, 14, 18, 20]

    /// `waits` : j'attends une réponse, on compte donc en jours. Sinon, c'est à moi d'agir : ce soir convient aussi.
    public static func choices(now: Date = Date(), waits: Bool = false, _ calendar: Calendar = .current) -> [Choice] {
        func at(_ days: Int, _ hour: Int) -> Date? { calendar.date(byAdding: .day, value: days, to: now).flatMap { calendar.date(bySettingHour: hour, minute: 0, second: 0, of: $0) } }
        let (hour, weekday) = (calendar.component(.hour, from: now), calendar.component(.weekday, from: now))
        var list: [(String, Date?)] = []
        // En pleine nuit, « demain » serait dans plus de vingt-quatre heures.
        if !waits, hour < 5 { list.append(("Ce matin", at(0, 9))) } else if !waits, hour < 17 { list.append(("Ce soir", at(0, 18))) }
        list.append(("Demain", at(1, 9)))
        if waits { list.append(("Dans 3 jours", at(3, 9))) }
        // Le prochain, jamais aujourd'hui.
        list.append(("Lundi", at((9 - weekday) % 7 == 0 ? 7 : (9 - weekday) % 7, 9)))
        // Deux noms pour le même moment : le premier suffit.
        var taken: Set<Date> = []
        return list.compactMap { title, date in date.flatMap { taken.insert($0).inserted ? Choice(title: title, date: $0) : nil } }.sorted { $0.date < $1.date }
    }
    /// Celui qu'on prend sans choisir : demain, ou dans trois jours s'il faut laisser le temps de répondre.
    public static func usual(now: Date = Date(), waits: Bool = false, _ calendar: Calendar = .current) -> Date? {
        choices(now: now, waits: waits, calendar).first { $0.title == (waits ? "Dans 3 jours" : "Demain") }?.date
    }
    /// Un jour sans heure : le matin, ou ce soir si c'est aujourd'hui. `nil` : il est trop tard pour ce jour-là.
    public static func on(_ day: Date, now: Date = Date(), _ calendar: Calendar = .current) -> Date? {
        calendar.date(bySettingHour: calendar.isDate(day, inSameDayAs: now) ? 18 : 9, minute: 0, second: 0, of: day).flatMap { $0 > now ? $0 : nil }
    }
}

/// Ce qu'un message demande, s'il demande quelque chose.
public enum Ask {
    /// Une demande peut être suivie de quelques messages sans question : « voici le fichier », « bonne journée ».
    static let reach = 5
    private static let request = Pattern(#"\b(re)?(dis|dites|envoie|envoyez|donne|donnez|tiens|tenez|confirme|confirmez|rappelle|rappelez|appelle|appelez|transmets|transmettez|reponds|repondez|fais|faites|explique|expliquez|montre|montrez|previens|prevenez|indique|indiquez|precise|precisez|passe|passez|laisse|laissez)[- ](moi|nous)\b|\b(peux|pourrais|veux|voudrais|sais)[- ]tu\b|\b(pouvez|pourriez|voulez|voudriez|savez|auriez|avez)[- ]vous\b|\b(peut|pourrait)[- ]on\b|\b(est|serait)[- ](il|ce)[- ](encore |toujours |aussi )?(possible|envisageable)\b|\best[- ]ce qu(e\b|')|\b(es|serais|aurais)-tu\b|\b(etes|seriez)-vous\b|\bsavoir si (tu|vous)\b|\bmerci de (bien vouloir|m[e' ]|nous |confirmer|valider|signer|envoyer|repondre|completer|verifier|transmettre|proceder|regler)|\b(j'attends|nous attendons|on attend) (ta|ton|tes|votre|vos)\b|\bil (me|nous) (faut|faudrait|manque)\b|\b(j'ai|j'aurais|nous avons|on a) besoin\b|\bqu'en (penses|pensez|dis|dites)\b|\bn'oublie[zs]? pas\b|\btu me (dis|diras|redis|confirmes)\b|\bvous me (dites|direz|confirmez)\b|\b(let me know|can you|could you|would you|will you|please (send|confirm|review|sign|reply|let|share|check))\b"#)
    /// Une politesse ouvre le message ou le ferme : elle ne demande rien.
    private static let courtesy = Pattern(#"n'hesite|si besoin|si (tu as|vous avez) (des|une|la moindre) question|^(des|une) questions? ?\?|\bcomment (vas|allez|va|ca)\b|\bca va\b|\b(tu vas|vous allez) bien\b|\bquoi de neuf\b|\bhow are you\b"#)

    /// Ce que ce message attend de moi. Vide pour une réaction, et pour une publicité : ses questions servent à vendre, personne n'attend la réponse.
    /// `text` : ce que cette personne a écrit elle-même. `isKnown` : j'écris à cette personne. Elle attend une réponse, même si son message est mis en page.
    static func asked(in message: Message, text: String? = nil, isKnown: () -> Bool = { false }) -> String {
        guard message.reaction == nil, let found = find(text ?? Reader.plain(message)), !Reader.isDesigned(message) || isKnown() else { return "" }
        return found
    }

    /// La dernière demande du message, dans ses mots. `nil` : il n'attend pas de réponse.
    public static func find(_ text: String) -> String? {
        let all = sentences(String(text.prefix(6000)))
        var polite: String?
        for i in all.indices.reversed() {
            let flat = flat(all[i])
            guard demands(flat) else { continue }
            if courtesy.test(flat) { polite = polite ?? all[i]; continue }
            // « Et toi ? » ne se comprend qu'avec ce qui précède.
            return all[i].count < 14 && i > 0 && all[i - 1].count < 90 ? all[i - 1] + " " + all[i] : all[i]
        }
        // « Ça va ? » tout seul attend bien quelque chose.
        return all.count <= 2 && polite?.hasSuffix("?") == true ? polite : nil
    }

    /// Le message autour de sa demande : tout s'il est court, sinon ce qui la précède de près et le début de la suite.
    /// La demande est à part, pour qu'on la voie d'abord.
    public static func passage(_ text: String, _ ask: String, before: Int = 260, after: Int = 140) -> [Excerpt.Part] {
        func tidy(_ text: String) -> String { text.unixLines.lines.map { $0.split(whereSeparator: \.isWhitespace).joined(separator: " ") }.filter { !$0.isEmpty }.joined(separator: "\n") }
        let all = tidy(text), ask = tidy(ask)
        guard !ask.isEmpty, let found = all.range(of: ask, options: .backwards) else { return [Excerpt.Part(text: ask.isEmpty ? all : ask, hit: !ask.isEmpty)] }
        var (head, tail) = (String(all[..<found.lowerBound]), String(all[found.upperBound...]))
        if head.count > before {
            let near = head.suffix(before)
            head = "… " + (near.firstIndex(where: \.isWhitespace).map { String(near[near.index(after: $0)...]) } ?? String(near))
        }
        if tail.count > after {
            let near = tail.prefix(after)
            tail = (near.lastIndex(where: \.isWhitespace).map { String(near[..<$0]) } ?? String(near)) + " …"
        }
        return [Excerpt.Part(text: head, hit: false), Excerpt.Part(text: String(all[found]), hit: true), Excerpt.Part(text: tail, hit: false)].filter { !$0.text.isEmpty }
    }

    /// Combien de phrases demandent quelque chose, politesses à part.
    static func count(_ text: String) -> Int { sentences(text).count { demands(flat($0)) && !courtesy.test(flat($0)) } }
    private static func flat(_ text: String) -> String { text.folded.replacingOccurrences(of: "’", with: "'").replacingOccurrences(of: "\u{a0}", with: " ") }
    private static func demands(_ flat: String) -> Bool {
        flat.last { !$0.isWhitespace && !"»\")".contains($0) } == "?" && flat.contains(where: \.isLetter) || request.test(flat)
    }

    /// Une adresse web ou une abréviation ne coupe pas une phrase : il faut une espace après le point.
    private static func sentences(_ text: String) -> [String] {
        var found: [String] = []
        for line in text.unixLines.lines {
            var now = ""
            var ended = false
            for character in line {
                if ended, character.isWhitespace { found.append(now.trimmed); (now, ended) = ("", false); continue }
                now.append(character)
                if ".!?…".contains(character) { ended = true } else if !"»\")".contains(character) { ended = false }
            }
            found.append(now.trimmed)
        }
        return found.filter { !$0.isEmpty }
    }
}
