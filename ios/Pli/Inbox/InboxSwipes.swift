import Foundation
import Observation

/// Les gestes de l'iPhone restent propres à la boîte ouverte. Démo Pli les garde en mémoire.
@MainActor @Observable final class InboxSwipes {
    enum Action: String, CaseIterable {
        case archive, todo, read, trash

        var title: String {
            switch self {
            case .archive: "Archiver"
            case .todo: "À faire"
            case .read: "Lu ou non lu"
            case .trash: "Corbeille"
            }
        }
    }

    private let key: String?
    var right: Action { didSet { save() } }
    var left: Action { didSet { save() } }

    init(scope: String? = nil) {
        let key = scope.map { $0 + ".inboxSwipes" }
        self.key = key
        let saved = key.flatMap { UserDefaults.standard.dictionary(forKey: $0) as? [String: String] }
        right = saved?["right"].flatMap(Action.init(rawValue:)) ?? .archive
        left = saved?["left"].flatMap(Action.init(rawValue:)) ?? .todo
    }

    func reset() { (right, left) = (.archive, .todo) }

    private func save() {
        guard let key else { return }
        if right == .archive && left == .todo { UserDefaults.standard.removeObject(forKey: key) }
        else { UserDefaults.standard.set(["right": right.rawValue, "left": left.rawValue], forKey: key) }
    }

    /// Sur un geste court, les deux autres actions restent accessibles sans doublon.
    private var remaining: [Action] { [.read, .archive, .todo, .trash].filter { $0 != right && $0 != left } }
    var rightExtra: Action? { remaining.first }
    var leftExtra: Action? { remaining.last }
}
