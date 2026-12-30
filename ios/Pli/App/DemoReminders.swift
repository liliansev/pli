#if DEBUG
import Foundation
import PliKit

/// Rappels, en mémoire : la démo ne demande jamais l'accès aux vrais. « -duMac YES » : le Mac y a déjà noté une tâche.
@MainActor final class DemoReminders: TodoMirror {
    static let shared = DemoReminders()
    var onChange: @MainActor () -> Void = {}
    private var items: [String: Slip] = [:]
    /// « -refuse YES » : ce que répondrait l'iPhone à qui a dit non.
    private var refuses: Bool { UserDefaults.standard.bool(forKey: "refuse") }

    func start() throws {
        if refuses { throw MirrorError.noAccess }
        guard let note = UserDefaults.standard.string(forKey: "duMac"), items.isEmpty else { return }
        let parts = note.components(separatedBy: "|"), day = Calendar.current.date(byAdding: .day, value: 2, to: Calendar.current.startOfDay(for: Date()))
        items["mac"] = Slip(id: "mac", todo: TodoLink.find(note), title: parts[0], due: day, isDone: false, note: parts.dropFirst().joined(separator: "\n"))
    }
    func slips(known: [String]) async throws -> [Slip] {
        if refuses { throw MirrorError.noAccess }
        return Array(items.values)
    }
    func write(_ slip: Slip, note: String) throws -> String {
        var next = slip
        if next.id.isEmpty { next.id = UUID().uuidString }
        if note.isEmpty { next.note = items[next.id]?.note ?? "" } else { next.note = note }
        next.todo = TodoLink.find(next.note)
        items[next.id] = next
        print("rappels :", items.values.map { "\($0.isDone ? "✓" : "○") \($0.title) · \($0.note.replacingOccurrences(of: "\n", with: " | "))" }.sorted().joined(separator: "\n          "))
        return next.id
    }
    func erase(_ id: String) { items[id] = nil; print("rappels : effacé, reste \(items.count)") }
}
#endif
