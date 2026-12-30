import Foundation

/// Gmail accorde 6 000 unités par minute et par personne, et chaque lecture en coûte.
/// On compte ce qu'on dépense pour attendre un peu de soi-même plutôt que de se faire refuser.
public actor Pace {
    /// Plus le geste presse, plus il peut approcher de la limite. Le téléchargement d'avance passe après tout le reste.
    public enum Priority: Int, Sendable { case download = 3600, background = 4000, reading = 5200, action = 5800 }

    private static let window: TimeInterval = 60
    private var spent: [(at: Date, units: Int)] = []
    private var pausedUntil = Date.distantPast
    private var waiting = 0
    private var previews: [Date] = []
    private let unlimited: Bool
    private let onSlow: @Sendable (Bool) -> Void

    /// `onSlow` : la suite se fait vraiment attendre, l'écran doit le dire au lieu de sembler bloqué.
    init(unlimited: Bool, onSlow: @escaping @Sendable (Bool) -> Void = { _ in }) {
        (self.unlimited, self.onSlow) = (unlimited, onSlow)
    }

    /// Gmail a refusé malgré tout (autre onglet, autre app) : on souffle avant de reprendre.
    func coolDown(_ attempt: Int, now: Date = Date()) {
        pausedUntil = max(pausedUntil, now.addingTimeInterval(min(5 * pow(2, Double(attempt)), 30)))
    }

    /// Temps à patienter avant de pouvoir dépenser ces unités.
    func delay(_ units: Int, _ priority: Priority, now: Date = Date()) -> TimeInterval {
        spent.removeAll { $0.at <= now.addingTimeInterval(-Self.window) }
        var total = spent.reduce(units) { $0 + $1.units }
        var ready = now
        for past in spent {
            if total <= priority.rawValue { break }
            total -= past.units
            ready = past.at.addingTimeInterval(Self.window)
        }
        return max(ready, pausedUntil).timeIntervalSince(now)
    }
    func spend(_ units: Int, now: Date = Date()) { spent.append((now, units)) }

    /// Le survol n'entre jamais dans la file d'attente et laisse de la marge aux vues.
    func reservePreview(_ units: Int, now: Date = Date()) -> Bool {
        previews.removeAll { $0 <= now.addingTimeInterval(-Self.window) }
        guard !Task.isCancelled, waiting == 0, previews.count < 5,
              delay(units, .background, now: now) <= 0 else { return false }
        previews.append(now)
        spend(units, now: now)
        return true
    }

    func reserve(_ units: Int, _ priority: Priority) async throws {
        try Task.checkCancellation()
        if unlimited { return }
        var left = delay(units, priority)
        if left > 0, priority == .download {
            // Personne n'attend ces messages : ni avis de lenteur, ni place dans la file.
            while left > 0 {
                try await Task.sleep(for: .seconds(min(left + 0.05, 5)))
                left = delay(units, priority)
            }
        } else if left > 0 {
            waiting += 1
            if left > 1.5 { onSlow(true) }
            defer { waiting -= 1; if waiting == 0 { onSlow(false) } }
            while left > 0 {
                try await Task.sleep(for: .seconds(min(left + 0.05, 2)))
                left = delay(units, priority)
            }
        }
        spend(units)
    }
}
