#if DEBUG
import Foundation
import PliKit

/// Rappels, en mémoire : l'app d'essai ne demande jamais l'accès aux vrais. « rappels » dans le pilote la montre et la change.
@MainActor final class DemoReminders: TodoMirror {
    static let shared = DemoReminders()
    /// Ce que répondrait le Mac : « refuse », ou « perdue » pour une liste effacée.
    var mood = ""
    private(set) var items: [Slip] = []
    var onChange: @MainActor () -> Void = {}

    func start() throws { if mood == "refuse" { throw MirrorError.noAccess }; if mood == "perdue" { mood = "" } }
    func slips(known: [String]) async throws -> [Slip] {
        if mood == "refuse" { throw MirrorError.noAccess }
        if mood == "perdue" { throw MirrorError.noList }
        return items
    }
    func write(_ slip: Slip, note: String) throws -> String {
        var next = slip
        if slip.id.isEmpty { next.id = UUID().uuidString }
        next.note = note.isEmpty ? items.first { $0.id == next.id }?.note ?? "" : note
        next.todo = TodoLink.find(next.note)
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
        // Datée d'après-demain, sans heure.
        case "date": if let at { (items[at].due, items[at].time) = (Calendar.current.startOfDay(for: Date().addingTimeInterval(2 * 86_400)), nil) }
        // « ajoute Titre|note » : ce qu'un autre appareil vient d'y écrire.
        case "ajoute": let new = name.components(separatedBy: "|"); _ = try? write(Slip(id: "", todo: nil, title: new[0], due: nil, isDone: false), note: new.dropFirst().joined(separator: "\n"))
        default: break
        }
        if parts.first != nil { onChange() }
        return items.map { "\($0.isDone ? "✓" : "○") \($0.title) · \($0.due.map { $0.formatted(date: .numeric, time: .omitted) } ?? "sans date") · \($0.note.replacingOccurrences(of: "\n", with: " | "))" }.joined(separator: "\n") + (mood.isEmpty ? "" : "\nhumeur \(mood)")
    }
}
#endif
