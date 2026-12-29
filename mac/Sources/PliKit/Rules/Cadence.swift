import Foundation

/// Une tâche qui revient : tous les jours, le lundi, le 5 du mois. Cochée, elle repart pour la fois suivante.
public struct Cadence: Codable, Hashable, Sendable {
    public enum Unit: String, Codable, Sendable { case day = "d", workday = "o", week = "w", month = "m", year = "y" }
    public let unit: Unit
    /// Une fois sur combien : 2 pour « toutes les 2 semaines ».
    public let every: Int
    /// Le jour qu'elle vise : 1 (dimanche) à 7, le quantième, ou 1231 pour le 31 décembre. « Le 31 » le reste après un mois de 30 jours.
    let day: Int
    /// 930 pour 9 h 30. Gardée ici : une tâche sans e-mail n'a plus d'heure une fois la sienne passée.
    let time: Int

    /// Ce jour-là, puis toutes les `every` fois.
    public init(_ unit: Unit, every: Int = 1, from date: Date, _ calendar: Calendar = .current) {
        let parts = calendar.dateComponents([.weekday, .day, .month, .hour, .minute], from: date)
        let (month, number) = (parts.month ?? 1, parts.day ?? 1)
        self.init(unit, every: every, day: unit == .week ? parts.weekday ?? 2 : unit == .month ? number : unit == .year ? month * 100 + number : 0, time: (parts.hour ?? 9) * 100 + (parts.minute ?? 0))
    }
    init(_ unit: Unit, every: Int, day: Int, time: Int) { (self.unit, self.every, self.day, self.time) = (unit, min(99, max(1, every)), day, time) }
    /// La même, à une autre heure.
    public func at(_ date: Date, _ calendar: Calendar = .current) -> Cadence {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return Cadence(unit, every: every, day: day, time: (parts.hour ?? 9) * 100 + (parts.minute ?? 0))
    }

    /// Ce jour-là, à son heure.
    public func moment(on day: Date, _ calendar: Calendar = .current) -> Date? { calendar.date(bySettingHour: time / 100, minute: time % 100, second: 0, of: day) }
    /// La fois d'après. Toujours à venir : trois jours manqués ne reviennent pas trois fois.
    func next(after date: Date, now: Date, _ calendar: Calendar = .current) -> Date? {
        // Celle de chaque jour, chaque semaine… se compte aussi bien d'hier : rien à dérouler depuis des mois.
        let yesterday = calendar.date(byAdding: .day, value: -1, to: now) ?? date, start = calendar.startOfDay(for: every == 1 ? max(date, yesterday) : date)
        for step in 1...10_000 {
            guard let day = turn(step, from: start, calendar), let moment = moment(on: day, calendar) else { return nil }
            if moment > now { return moment }
        }
        return nil
    }
    /// La première, à partir de maintenant : aujourd'hui compte, si l'heure n'est pas passée.
    public func first(now: Date, _ calendar: Calendar = .current) -> Date? {
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: now) else { return nil }
        return Cadence(unit, every: 1, day: day, time: time).next(after: yesterday, now: now, calendar)
    }
    /// Le jour de la `step`-ième fois après `start`.
    private func turn(_ step: Int, from start: Date, _ calendar: Calendar) -> Date? {
        func add(_ unit: Calendar.Component, _ count: Int, _ from: Date) -> Date? { calendar.date(byAdding: unit, value: count, to: from) }
        switch unit {
        case .day: return add(.day, step * every, start)
        case .workday:
            var (at, left) = (start, step * every)
            while left > 0 { guard let next = add(.day, 1, at) else { return nil }; at = next; if (2...6).contains(calendar.component(.weekday, from: at)) { left -= 1 } }
            return at
        case .week:
            // Avancée ou reculée cette fois-là, elle retrouve son jour.
            let gap = (day - calendar.component(.weekday, from: start) + 7) % 7
            return add(.day, (gap == 0 ? 7 : gap) + 7 * (step * every - 1), start)
        case .month:
            guard let first = calendar.dateInterval(of: .month, for: start)?.start else { return nil }
            let isAhead = fit(day, in: first, calendar) > calendar.component(.day, from: start)
            return add(.month, step * every - (isAhead ? 1 : 0), first).flatMap { add(.day, fit(day, in: $0, calendar) - 1, $0) }
        case .year:
            guard let first = calendar.date(from: DateComponents(year: calendar.component(.year, from: start), month: day / 100, day: 1)) else { return nil }
            let isAhead = add(.day, fit(day % 100, in: first, calendar) - 1, first).map { $0 > start } == true
            return add(.year, step * every - (isAhead ? 1 : 0), first).flatMap { add(.day, fit(day % 100, in: $0, calendar) - 1, $0) }
        }
    }
    /// Le 31, dans un mois qui n'en a que 30.
    private func fit(_ day: Int, in month: Date, _ calendar: Calendar) -> Int { min(day, calendar.range(of: .day, in: .month, for: month)?.count ?? 28) }

    /* --- La dire --- */

    /// « tous les jeudis », « toutes les 2 semaines, le jeudi », « le 5 de chaque mois ».
    public var name: String {
        let on = unit == .week ? Self.weekdays[(day + 6) % 7] : unit == .month ? Self.ordinal(day) : unit == .year ? "\(Self.ordinal(day % 100)) \(Self.months[max(0, min(11, day / 100 - 1))])" : ""
        switch (unit, every) {
        case (.day, 1): return "tous les jours"
        case (.day, _): return "tous les \(every) jours"
        case (.workday, 1): return "du lundi au vendredi"
        case (.workday, _): return "tous les \(every) jours ouvrés"
        case (.week, 1): return "tous les \(on)s"
        case (.week, _): return "toutes les \(every) semaines, le \(on)"
        case (.month, 1): return "le \(on) de chaque mois"
        case (.month, _): return "tous les \(every) mois, le \(on)"
        case (.year, 1): return "tous les ans, le \(on)"
        case (.year, _): return "tous les \(every) ans, le \(on)"
        }
    }
    private static let weekdays = ["dimanche", "lundi", "mardi", "mercredi", "jeudi", "vendredi", "samedi"]
    private static let months = ["janvier", "février", "mars", "avril", "mai", "juin", "juillet", "août", "septembre", "octobre", "novembre", "décembre"]
    private static func ordinal(_ day: Int) -> String { day == 1 ? "1er" : "\(day)" }
    /// Ce qu'on propose pour une tâche posée ce jour-là. Le week-end n'a pas de « du lundi au vendredi ».
    public static func choices(for date: Date, _ calendar: Calendar = .current) -> [Cadence] {
        let units: [Unit] = calendar.isDateInWeekend(date) ? [.day, .week, .month, .year] : [.day, .workday, .week, .month, .year]
        return units.map { Cadence($0, from: date, calendar) }
    }

    /* --- La lire dans une phrase --- */

    /// Ce que disent les mots : « tous les lundis soir » donne la semaine, le lundi, et le soir.
    struct Words {
        var unit: Unit
        var every = 1
        /// Le jour, s'il est dit : 1 (dimanche) à 7, ou le quantième.
        var day: Int?
        /// « matin », « soir ».
        var part = ""
        var range: Range<String.Index>
    }
    private static let count = "(\\d{1,2}|deux|trois|quatre|cinq|six)", counts = ["deux": 2, "trois": 3, "quatre": 4, "cinq": 5, "six": 6]
    private static let names = "(\(weekdays.joined(separator: "|")))", halves = "(matin|midi|apres-midi|soir)"
    private static let onDay = Pattern("\\b(?:tous les|chaque) \(names)s?(?: \(halves)s?)?\\b")
    private static let onHalf = Pattern("\\b(?:tous les|chaque) \(halves)s?\\b")
    /// « du lundi au vendredi » seul peut dire un séjour : il faut « tous les jours » devant.
    private static let atWork = Pattern(#"\b(?:tous les|chaque) jours? (?:du lundi au vendredi|ouvres?|de (?:la )?semaine)\b"#)
    private static let daily = Pattern(#"\b(?:tous les jours|chaque jour)\b"#)
    /// « le 5 », « le premier ». Suivi d'un mois, c'est une date.
    private static let number = "(1er|premier|\\d{1,2})", lone = "\\b(?! (?:\(months.map(\.folded).joined(separator: "|"))))"
    private static let spaced = Pattern("\\b(?:le \(number) )?tou(?:te)?s les \(count) (jours? ouvres?|jour|semaine|mois|an)s?\\b(?: le \(number)\(lone))?")
    private static let halved = Pattern("\\bune? (jour|semaine|\(weekdays.joined(separator: "|"))) sur deux\\b")
    private static let weekly = Pattern(#"\b(?:toutes les semaines|chaque semaine)\b"#)
    private static let monthly = Pattern("\\b(?:le \(number) (?:de )?)?(?:tous les mois|chaque mois)\\b(?: le \(number)\(lone))?|\\btous les \(number) du mois\\b")
    /// « le premier lundi de chaque mois », « le dernier jour du mois » : Pli ne sait pas les compter, et ne fait pas semblant.
    private static let ranked = Pattern("\\b(?:1er|premier|dernier|deuxieme|troisieme|quatrieme|[2-5]e|[2-5]eme) (?:jour|week-end|\(weekdays.joined(separator: "|")))\\b")
    /// « tous les lundis et jeudis », « tous les jours sauf le dimanche » : une tâche n'a qu'un rythme.
    private static let several = Pattern("\\b(?:tous les|chaque) \(names)s?(?: \(halves)s?)?(?: ?,| et| ou) (?:(?:le|les|tous les|chaque) )?\(names)s?\\b|\\b(?:tous les jours|chaque jour) (?:sauf|du \(names) au \(names))\\b")
    private static let yearly = Pattern(#"\b(?:tous les ans|chaque annee|toutes les annees)\b"#)

    /// `flat` : sans accents ni majuscules.
    static func spot(_ flat: String) -> Words? {
        func weekday(_ name: String) -> Int? { weekdays.firstIndex(of: name).map { $0 + 1 } }
        func number(_ said: String) -> Int? { ["1er", "premier"].contains(said) ? 1 : Int(said) }
        if ranked.test(flat) { return nil }
        if let found = atWork.first(flat) { return Words(unit: .workday, range: found.range) }
        if several.test(flat) { return nil }
        if let found = onDay.first(flat) { return Words(unit: .week, day: weekday(found[1]), part: found[2], range: found.range) }
        if let found = onHalf.first(flat) { return Words(unit: .day, part: found[1], range: found.range) }
        if let found = daily.first(flat) { return Words(unit: .day, range: found.range) }
        if let found = spaced.first(flat), let every = counts[found[2]] ?? Int(found[2]), every > 0 {
            let unit = ["jour": Unit.day, "semaine": .week, "mois": .month, "an": .year][found[3]] ?? .workday, day = number(found[1] + found[4])
            if unit == .month, let day { return (1...31).contains(day) ? Words(unit: .month, every: every, day: day, range: found.range) : nil }
            // Un quantième ne va qu'avec des mois.
            return found[1].isEmpty && found[4].isEmpty ? Words(unit: unit, every: every, range: found.range) : nil
        }
        if let found = halved.first(flat) { return Words(unit: found[1] == "jour" ? .day : .week, every: 2, day: weekday(found[1]), range: found.range) }
        if let found = weekly.first(flat) { return Words(unit: .week, range: found.range) }
        if let found = monthly.first(flat) {
            let day = number(found[1] + found[2] + found[3])
            return day.map { (1...31).contains($0) } == false ? nil : Words(unit: .month, day: day, range: found.range)
        }
        return yearly.first(flat).map { Words(unit: .year, range: $0.range) }
    }

    /* --- La passer à un autre appareil --- */

    /// « w2-5-1830 », à la suite de l'adresse de la tâche.
    var code: String { "\(unit.rawValue)\(every)-\(day)-\(time)" }
    private static let written = Pattern(#"^([dowmy])(\d{1,2})-(\d{1,4})-(\d{1,4})$"#)
    init?(code: String) {
        guard let found = Self.written.first(code), let unit = Unit(rawValue: found[1]), let every = Int(found[2]), every > 0, let day = Int(found[3]), let time = Int(found[4]), time / 100 < 24, time % 100 < 60 else { return nil }
        let isRight = switch unit { case .day, .workday: day == 0; case .week: (1...7).contains(day); case .month: (1...31).contains(day); case .year: (1...12).contains(day / 100) && (1...31).contains(day % 100) }
        guard isRight else { return nil }
        self.init(unit, every: every, day: day, time: time)
    }
}
