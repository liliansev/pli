import Foundation

/// Ce que j'ai réglé, comparé à moi seul. Rien que des nombres et des dates : ni noms, ni sujets, et rien ne quitte ce Mac.
public struct Journal: Codable, Equatable, Sendable {
    /// Un passage dans « Faire le tri ».
    public struct Sitting: Codable, Equatable, Sendable, Identifiable {
        public var id: UUID
        public var date: Date
        public var count: Int
        /// Celles réglées en moins de deux minutes.
        public var quick: Int
        public var seconds: TimeInterval
        /// Inbox était vide à la fin.
        public var isClear: Bool
        /// Une Inbox vidée pour de bon, pas deux messages.
        public var isShareable: Bool { isClear && count >= Journal.least }
    }
    public enum Feat: Equatable, Sendable { case fastest, biggest }
    public struct Week: Equatable, Sendable {
        public var replies = 0
        public var treated = 0
        public var quick = 0
        public var isEmpty: Bool { replies == 0 && treated == 0 }
    }

    /// Une journée de la semaine en cours.
    public struct Day: Equatable, Sendable, Identifiable {
        public var date: Date
        public var replies = 0
        public var treated = 0
        public var id: Date { date }
    }
    /// Ce que cette semaine a de plus que la précédente, arrêtée au même jour.
    public struct Gain: Equatable, Sendable {
        public var count: Int
        public var isReplies: Bool
        public var text: String { (isReplies ? plural(count, "réponse") : plural(count, "discussion réglée", "discussions réglées")) + " de plus que la semaine dernière" }
    }

    var sittings: [Sitting] = []
    /// Les réponses parties de Pli, jour par jour : « 2026-12-26 ».
    var replies: [String: Int] = [:]
    public var isEmpty: Bool { sittings.isEmpty && replies.isEmpty }
    public init() {}

    /// Vider une Inbox de deux messages n'est pas un exploit.
    static let least = 5

    /* --- Noter --- */

    mutating func note(_ sitting: Sitting) {
        sittings.removeAll { $0.id == sitting.id }
        if sitting.count > 0 { sittings.append(sitting) }
        let old = sitting.date.addingTimeInterval(-400 * 86_400), best = Set([fastest, biggest].compactMap { $0?.id })
        if sittings.contains(where: { $0.date < old && !best.contains($0.id) }) { sittings.removeAll { $0.date < old && !best.contains($0.id) } }
    }
    mutating func noteReply(_ now: Date, _ calendar: Calendar = .current) {
        replies[Self.day(now, calendar), default: 0] += 1
        let old = Self.day(now.addingTimeInterval(-400 * 86_400), calendar)
        // L'ordre des lettres est celui des jours.
        replies = replies.filter { $0.key >= old }
    }

    /* --- Lire --- */

    /// Inbox vidée le plus vite.
    public var fastest: Sitting? { sittings.filter(\.isShareable).min { ($0.seconds, $0.date) < ($1.seconds, $1.date) } }
    /// Le plus de discussions réglées d'une traite.
    public var biggest: Sitting? { sittings.filter { $0.count >= Self.least }.min { (-$0.count, $0.seconds) < (-$1.count, $1.seconds) } }
    /// Le temps que je mets par discussion, sur mes derniers tris. Rien tant qu'il n'y en a pas assez pour le dire.
    var pace: TimeInterval? {
        let last = sittings.sorted { $0.date > $1.date }.prefix(12), count = last.reduce(0) { $0 + $1.count }
        return count < Self.least ? nil : last.reduce(0) { $0 + $1.seconds } / Double(count)
    }
    public func sitting(_ id: UUID) -> Sitting? { sittings.last { $0.id == id } }
    /// Ce passage bat-il un record ? Le tout premier ne bat rien.
    public func feat(_ id: UUID) -> Feat? {
        guard let one = sittings.first(where: { $0.id == id }), one.count >= Self.least else { return nil }
        var before = self
        before.sittings.removeAll { $0.id == id }
        if one.isClear, let best = before.fastest, one.seconds < best.seconds { return .fastest }
        if let best = before.biggest, one.count > best.count { return .biggest }
        return nil
    }

    /// Cette semaine, ou une d'avant, arrêtée au même jour : un lundi ne se compare pas à une semaine entière.
    public func week(_ now: Date, ago: Int = 0, _ calendar: Calendar = .current) -> Week {
        guard let end = calendar.date(byAdding: .day, value: -7 * ago, to: now) else { return Week() }
        let start = Self.monday(end, calendar), (first, last) = (Self.day(start, calendar), Self.day(end, calendar))
        let mine = sittings.filter { (first...last).contains(Self.day($0.date, calendar)) }
        return Week(replies: replies.reduce(0) { (first...last).contains($1.key) ? $0 + $1.value : $0 }, treated: mine.reduce(0) { $0 + $1.count }, quick: mine.reduce(0) { $0 + $1.quick })
    }
    /// Du lundi au dimanche, y compris les jours à venir.
    public func days(_ now: Date, _ calendar: Calendar = .current) -> [Day] {
        let own = Self.gregorian(calendar), monday = Self.monday(now, calendar)
        let treated = Dictionary(sittings.map { (Self.day($0.date, calendar), $0.count) }, uniquingKeysWith: +)
        return (0..<7).compactMap { own.date(byAdding: .day, value: $0, to: monday) }.map { date in
            let name = Self.day(date, calendar)
            return Day(date: date, replies: replies[name] ?? 0, treated: treated[name] ?? 0)
        }
    }
    /// Seulement si c'est mieux. Sinon, on n'en dit rien.
    public func gain(_ now: Date, _ calendar: Calendar = .current) -> Gain? {
        let (now, before) = (week(now, calendar), week(now, ago: 1, calendar))
        if before.replies > 0, now.replies > before.replies { return Gain(count: now.replies - before.replies, isReplies: true) }
        if before.treated > 0, now.treated > before.treated { return Gain(count: now.treated - before.treated, isReplies: false) }
        return nil
    }
    /// La semaine où j'ai le plus répondu, et son lundi. Celle en cours compte aussi.
    public func bestWeek(_ calendar: Calendar = .current) -> (monday: Date, replies: Int)? {
        let weeks = Dictionary(grouping: replies.compactMap { day, count in Self.date(day, calendar).map { (Self.monday($0, calendar), count) } }, by: \.0)
        return weeks.map { (monday: $0.key, replies: $0.value.reduce(0) { $0 + $1.1 }) }.max { ($0.replies, $1.monday) < ($1.replies, $0.monday) }
    }

    /// Deux semaines ordinaires, pour la boîte de démonstration.
    static func sample(_ now: Date, _ calendar: Calendar = .current) -> Journal {
        var journal = Journal()
        let own = gregorian(calendar), monday = monday(now, calendar)
        let before = ([3, 5, 4, 6, 4, 0, 1], [11, 0, 14, 8, 9, 0, 0]), current = ([4, 6, 3, 7, 5, 1, 2], [14, 9, 0, 17, 11, 0, 6])
        for (offset, (replies, treated)) in [(-7, before), (0, current)] {
            for day in 0..<7 {
                guard let morning = own.date(byAdding: .day, value: offset + day, to: monday).flatMap({ own.date(bySettingHour: 9, minute: 10, second: 0, of: $0) }), Self.day(morning, calendar) <= Self.day(now, calendar) else { continue }
                if replies[day] > 0 { journal.replies[Self.day(morning, calendar)] = replies[day] }
                journal.note(Sitting(id: UUID(), date: min(morning, now), count: treated[day], quick: treated[day] * 2 / 3, seconds: Double(treated[day]) * (day % 2 == 0 ? 24 : 31), isClear: day % 3 == 0))
            }
        }
        return journal
    }

    /* --- Les jours --- */

    private static func gregorian(_ calendar: Calendar) -> Calendar { var own = Calendar(identifier: .gregorian); own.timeZone = calendar.timeZone; return own }
    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let parts = gregorian(calendar).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }
    private static func date(_ day: String, _ calendar: Calendar) -> Date? {
        let parts = day.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 ? gregorian(calendar).date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12)) : nil
    }
    private static func monday(_ date: Date, _ calendar: Calendar) -> Date {
        let own = gregorian(calendar), start = own.startOfDay(for: date)
        return own.date(byAdding: .day, value: -((own.component(.weekday, from: start) + 5) % 7), to: start) ?? start
    }
}
