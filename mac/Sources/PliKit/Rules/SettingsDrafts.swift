import Foundation

/// Une signature par adresse d’envoi. L’éditeur ne produit que du texte simple.
public struct SignatureDraft: Identifiable, Sendable {
    public let id: String
    /// Gmail ne laisse une app changer que la signature de l'adresse principale.
    public let canEdit: Bool
    public var text: String
    public private(set) var formatted: Bool
    private var saved: String

    public init(_ sender: SendAs) {
        (id, canEdit) = (sender.sendAsEmail, sender.isPrimary == true)
        let html = sender.signature ?? ""
        saved = Reader.plain(html: html)
        text = saved
        formatted = html.range(of: #"<(img|table|a|b|strong|span|font|i|em|u|style)\b"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    public var changed: Bool { text.trimmed != saved }
    public var html: String { escapeHtml(text.trimmed).replacingOccurrences(of: "\n", with: "<br>") }
    public mutating func reset() { text = saved }
    public mutating func markSaved() {
        saved = text.trimmed
        text = saved
        formatted = false
    }
}

/// Les deux jours affichés sont inclus. La borne de fin envoyée à Gmail est exclusive.
public struct VacationDraft: Sendable {
    public var reply: Vacation
    public var hasStart, hasEnd: Bool
    public var start, end: Date
    let calendar: Calendar
    private var saved: Vacation

    public init(_ vacation: Vacation, now: Date = Date(), calendar: Calendar = .current) {
        self.calendar = calendar
        saved = vacation
        reply = vacation
        let from = Self.date(vacation.startTime)
        let until = Self.date(vacation.endTime)
        hasStart = from != nil
        hasEnd = until != nil
        start = from ?? now
        end = until?.addingTimeInterval(-1) ?? calendar.date(byAdding: .day, value: 7, to: start) ?? start
    }

    private static func date(_ stamp: String?) -> Date? {
        stamp.flatMap(Int64.init).map { Date(timeIntervalSince1970: Double($0) / 1000) }
    }

    public var value: Vacation {
        func stamp(_ day: Date) -> String { String(Int64(calendar.startOfDay(for: day).timeIntervalSince1970 * 1000)) }
        var result = reply
        // Une modification du texte seul laisse intacts les horaires choisis ailleurs.
        if !hasStart { result.startTime = nil }
        else if Self.date(saved.startTime).map({ calendar.isDate($0, inSameDayAs: start) }) != true {
            result.startTime = stamp(start)
        }
        if !hasEnd { result.endTime = nil }
        else if Self.date(saved.endTime).map({ calendar.isDate($0.addingTimeInterval(-1), inSameDayAs: end) }) != true {
            result.endTime = stamp(calendar.date(byAdding: .day, value: 1, to: end) ?? end)
        }
        return result
    }

    public var changed: Bool { value != saved }
    /// Ce que Gmail fait en ce moment, avant tout enregistrement.
    public var isActive: Bool { saved.enableAutoReply }
    public var problem: String? {
        if hasStart && hasEnd && calendar.compare(start, to: end, toGranularity: .day) == .orderedDescending {
            return "Le dernier jour ne peut pas précéder le premier."
        }
        if reply.enableAutoReply && reply.responseSubject.trimmed.isEmpty && reply.responseBodyPlainText.trimmed.isEmpty {
            return "Ajoute un objet ou un message pour activer la réponse."
        }
        return nil
    }

    public mutating func reset() { self = VacationDraft(saved, calendar: calendar) }
    public mutating func markSaved() { saved = value; reply = saved }
}
