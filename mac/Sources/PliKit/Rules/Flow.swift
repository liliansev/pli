import Foundation

/// Les mails reçus, et ceux que j'ai traités, mois par mois et semaine par semaine. Gmail compte, ce Mac ne garde que des nombres.
public struct Flow: Codable, Equatable, Sendable {
    public enum Step: String, CaseIterable, Sendable { case months, weeks }

    struct Count: Codable, Equatable, Sendable {
        var received: Int
        /// Encore non lus dans Inbox. Tout le reste est traité : lu, ou rangé.
        var waiting: Int
        var readAt: Date
    }
    /// Un mois ou une semaine, du premier jour inclus au dernier exclu.
    struct Span: Equatable, Sendable {
        var key: String
        var start: Date
        var end: Date
    }
    public struct Point: Equatable, Sendable, Identifiable {
        public var date: Date
        public var received: Int
        public var treated: Int
        /// La période en cours : elle n'est pas finie.
        public var isNow: Bool
        public var id: Date { date }
    }

    var counts: [String: Count] = [:]
    public init() {}

    static let length = 12

    static func spans(_ step: Step, _ now: Date, _ calendar: Calendar = .current) -> [Span] {
        var own = Calendar(identifier: .gregorian)
        own.timeZone = calendar.timeZone
        // Une semaine commence le lundi.
        own.firstWeekday = 2
        let unit: Calendar.Component = step == .months ? .month : .weekOfYear
        guard let current = own.dateInterval(of: unit, for: now)?.start else { return [] }
        return (0..<length).reversed().compactMap { back in
            guard let start = own.date(byAdding: unit, value: -back, to: current), let end = own.date(byAdding: unit, value: 1, to: start) else { return nil }
            return Span(key: "\(step.rawValue) \(Journal.day(start, calendar))", start: start, end: end)
        }
    }

    /// Rien tant que tout n'est pas compté : une courbe à trous mentirait. Les mois d'avant l'adresse ne se montrent pas.
    public func points(_ step: Step, _ now: Date, _ calendar: Calendar = .current) -> [Point] {
        var spans = Self.spans(step, now, calendar)
        // Le premier du mois, celui qui commence n'est pas encore compté : la courbe d'hier reste en place.
        if let last = spans.last, counts[last.key] == nil { spans.removeLast() }
        let known = spans.compactMap { counts[$0.key] }
        guard !spans.isEmpty, known.count == spans.count else { return [] }
        let all = zip(spans, known).map { span, count in Point(date: span.start, received: count.received, treated: max(0, count.received - count.waiting), isNow: span.end > now) }
        return Array(all.drop { $0.received == 0 })
    }
    public func isKnown(_ step: Step, _ now: Date, _ calendar: Calendar = .current) -> Bool { Self.spans(step, now, calendar).allSatisfy { counts[$0.key] != nil } }

    /// Une période finie ne reçoit plus rien.
    func isFinal(_ span: Span) -> Bool { counts[span.key].map { $0.readAt > span.end.addingTimeInterval(3600) } == true }
    /// Le mois en cours bouge sans cesse, un vieux mois seulement quand j'y traite un mail.
    func isStale(_ span: Span, _ now: Date) -> Bool {
        guard let count = counts[span.key] else { return true }
        let age = now.timeIntervalSince(count.readAt)
        return age < 0 || !isFinal(span) && age > 45 || age > (count.waiting > 0 ? 600 : 86_400)
    }
    /// `received` : `nil` quand on le connaissait déjà. Un mail effacé pour de bon a quand même été reçu.
    mutating func learn(_ span: Span, received: Int?, waiting: Int, _ now: Date) {
        let most = max(received ?? 0, counts[span.key]?.received ?? 0)
        counts[span.key] = Count(received: most, waiting: min(waiting, most), readAt: now)
    }
    mutating func forget(before now: Date, _ calendar: Calendar = .current) {
        let live = Set(Step.allCases.flatMap { Self.spans($0, now, calendar).map(\.key) })
        counts = counts.filter { live.contains($0.key) }
    }

    /// Une année ordinaire, pour la boîte de démonstration.
    static func sample(_ now: Date, _ calendar: Calendar = .current) -> Flow {
        var flow = Flow()
        let months = ([412, 388, 455, 431, 402, 476, 358, 241, 489, 534, 561, 498], [38, 30, 41, 35, 26, 44, 21, 12, 40, 31, 18, 9])
        let weeks = ([118, 131, 109, 126, 142, 121, 134, 98, 127, 139, 116, 104], [9, 12, 7, 10, 14, 6, 9, 3, 8, 7, 3, 4])
        for (step, (received, waiting)) in [(Step.months, months), (.weeks, weeks)] {
            for (index, span) in spans(step, now, calendar).enumerated() {
                // La période en cours n'a que sa part.
                let part = min(1, max(0.06, now.timeIntervalSince(span.start) / span.end.timeIntervalSince(span.start)))
                flow.learn(span, received: Int(Double(received[index]) * part), waiting: Int(Double(waiting[index]) * part), now)
            }
        }
        return flow
    }
}
