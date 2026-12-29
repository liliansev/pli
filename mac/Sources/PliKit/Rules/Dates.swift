import Foundation

/// Dates écrites comme on les dit en français.
public enum Dates {
    private static func formatter(_ format: String, _ locale: String = "fr_FR") -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: locale)
        formatter.dateFormat = format
        return formatter
    }
    private static let time = formatter("HH:mm")
    private static let weekday = formatter("EEEE")
    private static let short = formatter("d MMM")
    private static let shortMonth = formatter("LLL")
    private static let plainDay = formatter("d MMMM")
    private static let digits = formatter("dd/MM/yyyy")
    private static let day = formatter("EEEE d MMMM")
    private static let dayYear = formatter("d MMMM yyyy")
    private static let monthName = formatter("LLLL")
    private static let monthYear = formatter("LLLL yyyy")
    private static let weekdayYear = formatter("EEEE d MMMM yyyy")
    private static let shortDay = formatter("EEE")
    private static let complete = formatter("EEEE d MMMM yyyy 'à' HH:mm")
    private static let quote = formatter("EEE d MMM yyyy 'à' HH:mm")
    private static let english = [
        "EEE, MMM d, yyyy h:mm a", "EEE, d MMM yyyy HH:mm", "EEE, d MMM yyyy HH:mm:ss Z", "EEEE, MMMM d, yyyy h:mm a",
        "EEEE, MMMM d, yyyy h:mm:ss a", "EEEE, d MMMM yyyy HH:mm", "EEE, MMM d, yyyy HH:mm", "EEE, d MMM yyyy h:mm a",
    ].map { formatter($0, "en_US_POSIX") }

    /// Le premier du mois se dit « 1er » : aucun format ne le sait.
    private static func say(_ formatter: DateFormatter, _ date: Date) -> String {
        let text = formatter.string(from: date)
        return text.hasPrefix("1 ") ? "1er" + text.dropFirst() : text.replacingOccurrences(of: " 1 ", with: " 1er ")
    }
    private static func daysAgo(_ date: Date, _ now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
    private static func sameYear(_ a: Date, _ b: Date) -> Bool { Calendar.current.isDate(a, equalTo: b, toGranularity: .year) }

    /// « Dimanche 27 décembre ».
    public static func today(_ now: Date = Date()) -> String { let name = say(day, now); return name.prefix(1).uppercased() + name.dropFirst() }
    public static func weekdayName(_ date: Date) -> String { weekday.string(from: date) }
    /// « 31 décembre », « 1er janvier ».
    public static func plainDay(_ date: Date) -> String { say(plainDay, date) }
    /// « jeudi 31 décembre », « vendredi 1er janvier ».
    public static func fullDay(_ date: Date) -> String { "\(weekday.string(from: date)) \(plainDay(date))" }

    public static func timeOf(_ date: Date) -> String { time.string(from: date) }

    public static func list(_ date: Date, now: Date = Date()) -> String {
        let days = daysAgo(date, now)
        if days <= 0 { return timeOf(date) }
        if days == 1 { return "hier" }
        if days < 7 { return weekday.string(from: date) }
        return say(sameYear(date, now) ? short : digits, date)
    }

    public static func dayLabel(_ date: Date, now: Date = Date()) -> String {
        let days = daysAgo(date, now)
        if days <= 0 { return "Aujourd’hui" }
        if days == 1 { return "Hier" }
        return say(sameYear(date, now) ? day : dayYear, date)
    }

    /// « Décembre », ou « Décembre 2025 » quand ce n'est plus cette année.
    public static func month(_ date: Date, now: Date = Date()) -> String {
        let name = (sameYear(date, now) ? monthName : monthYear).string(from: date)
        return name.prefix(1).uppercased() + name.dropFirst()
    }

    /// Sous une courbe : « déc. », « 21 déc. ».
    public static func tick(_ date: Date, isMonth: Bool) -> String { say(isMonth ? shortMonth : short, date) }
    /// « Cette semaine », « Semaine du 14 décembre ».
    public static func week(_ monday: Date, now: Date = Date()) -> String {
        switch daysAgo(monday, now) {
        case ..<7: "Cette semaine"
        case ..<14: "La semaine dernière"
        default: "Semaine du \(plainDay(monday))"
        }
    }

    /// Un moment à venir ou qui vient de passer : « demain à 09:00 », « lundi à 09:00 », « jeudi 14 janvier à 09:00 ».
    public static func moment(_ date: Date, now: Date = Date()) -> String {
        let days = -daysAgo(date, now)
        let name = switch days {
        case -1: "hier"
        case 0: "aujourd’hui"
        case 1: "demain"
        case 2...6: weekday.string(from: date)
        // En décembre, « 4 janvier » suffit : l'année ne sert que si elle est loin.
        default: say(days < 300 ? day : weekdayYear, date)
        }
        return "\(name) à \(timeOf(date))"
    }
    /// La même chose en court, pour une colonne : « 18:00 », « demain 09:00 », « lun. 09:00 », « 14 janv. 09:00 ».
    public static func brief(_ date: Date, now: Date = Date()) -> String {
        let days = -daysAgo(date, now)
        let name = days == 0 ? "" : days == 1 ? "demain " : days == -1 ? "hier " : say((2...6).contains(days) ? shortDay : short, date) + " "
        return name + timeOf(date)
    }
    /// Un jour sans heure : « aujourd’hui », « demain », « jeudi », « hier », « 14 janv. ».
    public static func dueDay(_ date: Date, now: Date = Date()) -> String {
        let days = -daysAgo(date, now)
        return switch days {
        case 0: "aujourd’hui"
        case 1: "demain"
        case -1: "hier"
        case 2...6: weekday.string(from: date)
        default: say(sameYear(date, now) || abs(days) < 300 ? short : digits, date)
        }
    }
    /// Depuis combien de jours : « 3 jours », « 2 semaines ».
    public static func span(_ date: Date, now: Date = Date()) -> String {
        let days = max(1, daysAgo(date, now))
        return days == 1 ? "1 jour" : days < 14 ? "\(days) jours" : "\(days / 7) semaines"
    }

    public static func full(_ date: Date) -> String { say(complete, date) }
    /// « lundi 28 décembre 2026 » : une date qui se comprend hors de Pli.
    static func whole(_ date: Date) -> String { say(weekdayYear, date) }
    /// « jeu. 4 déc. 2025 à 09:12 », comme dans l'annonce d'une citation.
    static func quoted(_ date: Date) -> String { quote.string(from: date) }

    static func fromEnglish(_ value: String) -> Date? {
        let clean = value.replacingOccurrences(of: " at ", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for formatter in english { if let date = formatter.date(from: clean) { return date } }
        return nil
    }
}
