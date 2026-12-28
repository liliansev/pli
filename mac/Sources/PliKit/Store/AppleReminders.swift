@preconcurrency import EventKit
import Foundation

/// L'app Rappels d'Apple : mes tâches y ont une copie, dans une liste « Pli ». Rien d'autre n'y est lu ni touché.
@MainActor public final class AppleReminders: TodoMirror {
    private static let name = "Pli"
    private let store = EKEventStore()
    private let preferences: Preferences

    public init(_ preferences: Preferences, onChange: @escaping @MainActor () -> Void) {
        self.preferences = preferences
        // Vit autant que l'app : rien à défaire.
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in MainActor.assumeIsolated { onChange() } }
    }

    /// Demande l'accès au système, qui ne pose la question qu'une fois, puis trouve ou crée la liste.
    public func start() async throws {
        if !isAllowed {
            guard try await store.requestFullAccessToReminders() else { throw MirrorError.noAccess }
            store.reset()
        }
        if list == nil {
            let new = EKCalendar(for: .reminder, eventStore: store)
            new.title = Self.name
            // Là où vont déjà les nouveaux rappels : iCloud, le plus souvent, donc aussi sur mes autres appareils.
            guard let source = store.defaultCalendarForNewReminders()?.source ?? store.sources.first(where: { $0.sourceType == .local }) else { throw MirrorError.unreadable }
            new.source = source
            try store.saveCalendar(new, commit: true)
            preferences.todoList = new.calendarIdentifier
        } else { preferences.todoList = list?.calendarIdentifier }
    }
    private var isAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    /// La mienne d'abord. Un autre appareil a pu créer la sienne avant qu'iCloud ne les ait présentées : elle compte aussi.
    private var lists: [EKCalendar] {
        let all = store.calendars(for: .reminder).filter(\.allowsContentModifications), usual = store.defaultCalendarForNewReminders()?.source.sourceIdentifier
        let own = all.filter { $0.calendarIdentifier == preferences.todoList }, named = all.filter { $0.title == Self.name && $0.calendarIdentifier != preferences.todoList }
        return own + named.filter { $0.source.sourceIdentifier == usual } + named.filter { $0.source.sourceIdentifier != usual }
    }
    private var list: EKCalendar? { lists.first }
    /// Va chercher ce que les autres appareils ont changé. `onChange` le dira.
    public func refresh() { if isAllowed { store.refreshSourcesIfNecessary() } }

    public func slips(known: [String]) async throws -> [Slip] {
        guard isAllowed else { throw MirrorError.noAccess }
        let lists = lists
        guard !lists.isEmpty else { throw MirrorError.noList }
        let found: [Slip]? = await withCheckedContinuation { done in
            store.fetchReminders(matching: store.predicateForReminders(in: lists)) { @Sendable found in done.resume(returning: found?.map(Self.slip)) }
        }
        // Sans réponse, surtout ne pas croire que tout a été effacé.
        guard let found else { throw MirrorError.unreadable }
        let here = Set(found.map(\.id))
        return found + known.filter { !here.contains($0) }.compactMap { store.calendarItem(withIdentifier: $0) as? EKReminder }.map(Self.slip)
    }

    public func write(_ slip: Slip, note: String) throws -> String {
        let known = slip.id.isEmpty ? nil : store.calendarItem(withIdentifier: slip.id) as? EKReminder
        let item = known ?? EKReminder(eventStore: store)
        if known == nil {
            guard let list else { throw MirrorError.noList }
            item.calendar = list
        }
        if !note.isEmpty, item.notes != note { item.notes = note }
        if item.title != slip.title { item.title = slip.title }
        // Le même jour et la même heure : ce qui a été réglé dans Rappels reste.
        if Self.day(item.dueDateComponents) != slip.due || known != nil && Self.time(item.dueDateComponents) != slip.time {
            item.alarms?.filter { $0.absoluteDate != nil }.forEach(item.removeAlarm)
            item.dueDateComponents = slip.due.map { due in
                let calendar = Calendar(identifier: .gregorian)
                var day = calendar.dateComponents([.year, .month, .day], from: due)
                // Tout autre calendrier fait échouer Rappels.
                day.calendar = calendar
                if let time = slip.time.flatMap(Int.init) { (day.hour, day.minute) = (time / 100, time % 100) }
                return day
            }
            // Rappels ne sonne à une heure que si on le lui demande.
            if slip.time != nil, let moment = item.dueDateComponents.flatMap(Calendar(identifier: .gregorian).date) { item.addAlarm(EKAlarm(absoluteDate: moment)) }
        }
        if item.isCompleted != slip.isDone { item.isCompleted = slip.isDone }
        do { try store.save(item, commit: true) } catch { store.reset(); throw error }
        return item.calendarItemIdentifier
    }
    public func erase(_ id: String) throws {
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        do { try store.remove(item, commit: true) } catch { store.reset(); throw error }
    }

    private nonisolated static func slip(_ item: EKReminder) -> Slip {
        var slip = Slip(id: item.calendarItemIdentifier, todo: item.notes.flatMap(TodoLink.find), title: item.title ?? "", due: day(item.dueDateComponents), isDone: item.isCompleted, note: item.notes ?? "")
        slip.time = time(item.dueDateComponents)
        slip.common = item.calendarItemExternalIdentifier
        return slip
    }
    private nonisolated static func time(_ parts: DateComponents?) -> String? { parts?.hour.map { String(format: "%02d%02d", $0, parts?.minute ?? 0) } }
    private nonisolated static func day(_ parts: DateComponents?) -> Date? {
        guard let parts, let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))
    }
}
