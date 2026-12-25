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
    private static let digits = formatter("dd/MM/yyyy")
    private static let day = formatter("EEEE d MMMM")
    private static let dayYear = formatter("d MMMM yyyy")
    private static let complete = formatter("EEEE d MMMM yyyy 'à' HH:mm")
    private static let quote = formatter("EEE d MMM yyyy 'à' HH:mm")
    private static let english = [
        "EEE, MMM d, yyyy h:mm a", "EEE, d MMM yyyy HH:mm", "EEE, d MMM yyyy HH:mm:ss Z", "EEEE, MMMM d, yyyy h:mm a",
        "EEEE, MMMM d, yyyy h:mm:ss a", "EEEE, d MMMM yyyy HH:mm", "EEE, MMM d, yyyy HH:mm", "EEE, d MMM yyyy h:mm a",
    ].map { formatter($0, "en_US_POSIX") }

    private static func daysAgo(_ date: Date, _ now: Date) -> Int {
        let calendar = Calendar.current
        return calendar.dateComponents([.day], from: calendar.startOfDay(for: date), to: calendar.startOfDay(for: now)).day ?? 0
    }
    private static func sameYear(_ a: Date, _ b: Date) -> Bool { Calendar.current.isDate(a, equalTo: b, toGranularity: .year) }

    public static func timeOf(_ date: Date) -> String { time.string(from: date) }

    public static func list(_ date: Date, now: Date = Date()) -> String {
        let days = daysAgo(date, now)
        if days <= 0 { return timeOf(date) }
        if days == 1 { return "hier" }
        if days < 7 { return weekday.string(from: date) }
        return (sameYear(date, now) ? short : digits).string(from: date)
    }

    public static func dayLabel(_ date: Date, now: Date = Date()) -> String {
        let days = daysAgo(date, now)
        if days <= 0 { return "Aujourd'hui" }
        if days == 1 { return "Hier" }
        return (sameYear(date, now) ? day : dayYear).string(from: date)
    }

    public static func full(_ date: Date) -> String { complete.string(from: date) }
    /// « jeu. 4 déc. 2025 à 09:12 », comme dans l'annonce d'une citation.
    static func quoted(_ date: Date) -> String { quote.string(from: date) }

    static func fromEnglish(_ value: String) -> Date? {
        let clean = value.replacingOccurrences(of: " at ", with: " ").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        for formatter in english { if let date = formatter.date(from: clean) { return date } }
        return nil
    }
}
