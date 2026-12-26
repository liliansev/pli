@preconcurrency import EventKit
import PliKit

/// L'app Rappels d'Apple : mes tâches y ont une copie, dans une liste « Pli ». Rien d'autre n'y est lu ni touché.
@MainActor final class AppleReminders: TodoMirror {
    private static let name = "Pli"
    private let store = EKEventStore()
    private let preferences: Preferences

    init(_ preferences: Preferences, onChange: @escaping @MainActor () -> Void) {
        self.preferences = preferences
        // Vit autant que l'app : rien à défaire.
        NotificationCenter.default.addObserver(forName: .EKEventStoreChanged, object: store, queue: .main) { _ in MainActor.assumeIsolated { onChange() } }
    }

    /// Demande l'accès au Mac, qui ne pose la question qu'une fois, puis trouve ou crée la liste.
    func start() async throws {
        if !isAllowed {
            guard try await store.requestFullAccessToReminders() else { throw MirrorError.noAccess }
            store.reset()
        }
        if list == nil {
            let new = EKCalendar(for: .reminder, eventStore: store)
            new.title = Self.name
            // Là où vont déjà les nouveaux rappels : iCloud, le plus souvent, donc aussi sur l'iPhone.
            guard let source = store.defaultCalendarForNewReminders()?.source ?? store.sources.first(where: { $0.sourceType == .local }) else { throw MirrorError.unreadable }
            new.source = source
            try store.saveCalendar(new, commit: true)
            preferences.todoList = new.calendarIdentifier
        } else { preferences.todoList = list?.calendarIdentifier }
    }
    private var isAllowed: Bool { EKEventStore.authorizationStatus(for: .reminder) == .fullAccess }
    private var list: EKCalendar? {
        let all = store.calendars(for: .reminder).filter(\.allowsContentModifications)
        return all.first { $0.calendarIdentifier == preferences.todoList } ?? all.first { $0.title == Self.name }
    }

    func slips(known: [String]) async throws -> [Slip] {
        guard isAllowed else { throw MirrorError.noAccess }
        guard let list else { throw MirrorError.noList }
        let found: [Slip]? = await withCheckedContinuation { done in
            store.fetchReminders(matching: store.predicateForReminders(in: [list])) { @Sendable found in done.resume(returning: found?.map(Self.slip)) }
        }
        // Sans réponse, surtout ne pas croire que tout a été effacé.
        guard let found else { throw MirrorError.unreadable }
        let here = Set(found.map(\.id))
        return found + known.filter { !here.contains($0) }.compactMap { store.calendarItem(withIdentifier: $0) as? EKReminder }.map(Self.slip)
    }

    func write(_ slip: Slip, note: String) throws -> String {
        let known = slip.id.isEmpty ? nil : store.calendarItem(withIdentifier: slip.id) as? EKReminder
        let item = known ?? EKReminder(eventStore: store)
        if known == nil {
            guard let list else { throw MirrorError.noList }
            (item.calendar, item.notes) = (list, note)
        }
        if item.title != slip.title { item.title = slip.title }
        // Le même jour : l'heure ajoutée dans Rappels reste.
        if Self.day(item.dueDateComponents) != slip.due {
            item.alarms?.filter { $0.absoluteDate != nil }.forEach(item.removeAlarm)
            item.dueDateComponents = slip.due.map { due in
                let calendar = Calendar(identifier: .gregorian)
                var day = calendar.dateComponents([.year, .month, .day], from: due)
                // Tout autre calendrier fait échouer Rappels.
                day.calendar = calendar
                return day
            }
        }
        if item.isCompleted != slip.isDone { item.isCompleted = slip.isDone }
        do { try store.save(item, commit: true) } catch { store.reset(); throw error }
        return item.calendarItemIdentifier
    }
    func erase(_ id: String) throws {
        guard let item = store.calendarItem(withIdentifier: id) as? EKReminder else { return }
        do { try store.remove(item, commit: true) } catch { store.reset(); throw error }
    }

    private nonisolated static func slip(_ item: EKReminder) -> Slip {
        Slip(id: item.calendarItemIdentifier, todo: item.notes.flatMap(TodoLink.find), title: item.title ?? "", due: day(item.dueDateComponents), isDone: item.isCompleted)
    }
    private nonisolated static func day(_ parts: DateComponents?) -> Date? {
        guard let parts, let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: year, month: month, day: day))
    }
}

#if DEBUG
/// Rappels, en mémoire : l'app d'essai ne demande jamais l'accès aux vrais. « rappels » dans le pilote la montre et la change.
@MainActor final class DemoReminders: TodoMirror {
    static let shared = DemoReminders()
    /// Ce que répondrait le Mac : « refuse », ou « perdue » pour une liste effacée.
    var mood = ""
    private(set) var items: [Slip] = []
    private var notes: [String: String] = [:]
    var onChange: @MainActor () -> Void = {}

    func start() throws { if mood == "refuse" { throw MirrorError.noAccess }; if mood == "perdue" { mood = "" } }
    func slips(known: [String]) async throws -> [Slip] {
        if mood == "refuse" { throw MirrorError.noAccess }
        if mood == "perdue" { throw MirrorError.noList }
        return items
    }
    func write(_ slip: Slip, note: String) throws -> String {
        var next = slip
        if slip.id.isEmpty { next.id = UUID().uuidString; notes[next.id] = note }
        if let at = items.firstIndex(where: { $0.id == next.id }) { items[at] = next } else { items.append(next) }
        return next.id
    }
    func erase(_ id: String) { items.removeAll { $0.id == id } }

    func run(_ line: String) -> String {
        let parts = line.split(separator: " ", maxSplits: 1).map(String.init), name = parts.count > 1 ? parts[1] : ""
        let at = items.firstIndex { $0.title.hasPrefix(name) }
        switch parts.first {
        case "coche": if let at { items[at].isDone.toggle() }
        case "efface": if let at { items.remove(at: at) }
        case "humeur": mood = name
        default: break
        }
        if parts.first != nil { onChange() }
        return items.map { "\($0.isDone ? "✓" : "○") \($0.title) · \($0.due.map { $0.formatted(date: .numeric, time: .omitted) } ?? "sans date") · \((notes[$0.id] ?? "").replacingOccurrences(of: "\n", with: " | "))" }.joined(separator: "\n") + (mood.isEmpty ? "" : "\nhumeur \(mood)")
    }
}
#endif
