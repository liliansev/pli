import EventKitUI
import PliKit
import SwiftUI

/// L'écran « Nouvel événement » de Calendrier, déjà rempli. C'est l'iPhone qui l'affiche : Pli ne demande aucun accès, et ne voit rien du calendrier.
struct EventEditor: UIViewControllerRepresentable {
    var invitation: Invitation
    /// Vrai si le rendez-vous a été ajouté.
    var done: @MainActor (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done) }
    func makeUIViewController(context: Context) -> EKEventEditViewController {
        let store = EKEventStore(), event = EKEvent(eventStore: store), editor = EKEventEditViewController()
        (event.title, event.location, event.notes) = (invitation.title, invitation.place?.replacingOccurrences(of: "\n", with: ", "), invitation.notes)
        (event.startDate, event.endDate, event.isAllDay) = (invitation.start, invitation.end, invitation.isAllDay)
        // Une série garde son heure là où elle a été donnée, même quand l'heure change ici.
        if invitation.rhythm != nil, let zone = invitation.zone { event.timeZone = zone }
        event.url = invitation.link.flatMap(URL.init(string:))
        if let rule = invitation.rhythm.flatMap(Self.rule) { event.addRecurrenceRule(rule) }
        (editor.eventStore, editor.event, editor.editViewDelegate) = (store, event, context.coordinator)
        return editor
    }
    func updateUIViewController(_ editor: EKEventEditViewController, context: Context) {}

    private static func rule(_ rhythm: Invitation.Rhythm) -> EKRecurrenceRule? {
        let unit: EKRecurrenceFrequency = switch rhythm.unit { case .day: .daily; case .week: .weekly; case .month: .monthly; case .year: .yearly }
        let days = rhythm.days.compactMap { day in EKWeekday(rawValue: day.weekday).map { EKRecurrenceDayOfWeek(dayOfTheWeek: $0, weekNumber: rhythm.unit == .week ? 0 : day.rank) } }
        let end = rhythm.count.map(EKRecurrenceEnd.init(occurrenceCount:)) ?? rhythm.until.map(EKRecurrenceEnd.init(end:))
        return EKRecurrenceRule(recurrenceWith: unit, interval: rhythm.every, daysOfTheWeek: days.isEmpty ? nil : days, daysOfTheMonth: nil, monthsOfTheYear: nil, weeksOfTheYear: nil, daysOfTheYear: nil, setPositions: nil, end: end)
    }

    @MainActor final class Coordinator: NSObject, @MainActor EKEventEditViewDelegate {
        private let done: @MainActor (Bool) -> Void
        init(_ done: @escaping @MainActor (Bool) -> Void) { self.done = done }
        func eventEditViewController(_ controller: EKEventEditViewController, didCompleteWith action: EKEventEditViewAction) { done(action == .saved) }
    }
}
