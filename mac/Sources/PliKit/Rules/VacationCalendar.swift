import Foundation

/// Une sélection locale. Fermer le calendrier avec Échap laisse le formulaire intact.
public struct VacationCalendar: Sendable {
    public enum Field: Sendable { case start, end }

    public private(set) var field: Field
    public private(set) var cursor: Date
    public private(set) var month: Date
    public private(set) var start: Date?
    public private(set) var end: Date?
    public let today: Date
    public let calendar: Calendar

    public init(_ draft: VacationDraft, field: Field, now: Date = Date()) {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = draft.calendar.timeZone
        calendar.locale = Locale(identifier: "fr_FR")
        calendar.firstWeekday = 2
        self.calendar = calendar
        self.field = field
        today = calendar.startOfDay(for: now)
        start = draft.hasStart ? calendar.startOfDay(for: draft.start) : nil
        end = draft.hasEnd ? calendar.startOfDay(for: draft.end) : nil
        cursor = Self.initialDay(field, start: start, end: end, today: today)
        month = cursor
    }

    /// Un seul jour à choisir. Sans jour, le mois s'ouvre sur aujourd'hui, rien n'est coché.
    public init(day: Date?, now: Date = Date()) {
        var draft = VacationDraft(Vacation(), now: day ?? now)
        (draft.hasStart, draft.hasEnd, draft.start, draft.end) = (day != nil, day != nil, day ?? now, day ?? now)
        self.init(draft, field: .start, now: now)
    }
    public mutating func pick(_ date: Date) {
        field = .start
        select(date)
        (end, field) = (start, .start)
    }

    private static func initialDay(_ field: Field, start: Date?, end: Date?, today: Date) -> Date {
        switch field {
        case .start: start ?? min(today, end ?? today)
        case .end: end ?? max(today, start ?? today)
        }
    }

    /// Semaines entières, du lundi au dimanche, avec les jours des mois voisins.
    public var weeks: [[Date]] {
        guard let month = calendar.dateInterval(of: .month, for: month),
              let first = calendar.dateInterval(of: .weekOfYear, for: month.start)?.start else { return [] }
        let length = calendar.dateComponents([.day], from: first, to: month.end).day ?? 0
        return (0..<max(5, (length + 6) / 7)).map { week in
            (0..<7).compactMap { day in
                calendar.date(byAdding: .day, value: week * 7 + day, to: first).map(calendar.startOfDay)
            }
        }
    }

    public var inOrder: Bool {
        guard let start, let end else { return true }
        return start <= end
    }

    public var dayCount: Int? {
        guard let start, let end, inOrder else { return nil }
        return calendar.dateComponents([.day], from: start, to: end).day.map { $0 + 1 }
    }

    public mutating func focus(_ field: Field) {
        self.field = field
        cursor = Self.initialDay(field, start: start, end: end, today: today)
        month = cursor
    }

    public mutating func move(days: Int = 0, months: Int = 0) {
        let step = DateComponents(month: months, day: days)
        if let date = calendar.date(byAdding: step, to: months == 0 ? cursor : month) {
            cursor = calendar.startOfDay(for: date)
            month = cursor
        }
    }

    public mutating func goToToday() { cursor = today; month = today }

    public mutating func select(_ date: Date) {
        cursor = calendar.startOfDay(for: date)
        // Un clic sur le 1er janvier visible en bas de décembre ne déplace pas la grille.
        if calendar.isDate(cursor, equalTo: month, toGranularity: .month) || !weeks.joined().contains(cursor) {
            month = cursor
        }
        switch field {
        case .start:
            start = cursor
            // Rester au même mois pour pouvoir choisir le dernier jour dans la foulée.
            field = .end
        case .end: end = cursor
        }
    }

    public mutating func clear(_ field: Field) {
        switch field {
        case .start: start = nil
        case .end: end = nil
        }
    }

    /// Accepter aussi la saisie directe sans laisser le calendrier corriger un 31 février.
    public func typedDay(_ text: String) -> Date? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts.allSatisfy({ $0.allSatisfy(\.isNumber) }),
              (1...2).contains(parts[0].count), (1...2).contains(parts[1].count),
              parts[2].count == 4, let day = Int(parts[0]), let month = Int(parts[1]), let year = Int(parts[2]),
              (1...31).contains(day), (1...12).contains(month), year >= 1 else { return nil }
        let value = DateComponents(year: year, month: month, day: day)
        guard value.isValidDate(in: calendar) else { return nil }
        return calendar.date(from: value).map(calendar.startOfDay)
    }
}

extension VacationDraft {
    public mutating func apply(_ selection: VacationCalendar) {
        guard selection.inOrder else { return }
        (hasStart, hasEnd) = (selection.start != nil, selection.end != nil)
        if let first = selection.start { start = first }
        if let last = selection.end { end = last }
    }
}
