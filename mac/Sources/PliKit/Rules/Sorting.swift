import Foundation

/// « Faire le tri » : une discussion à la fois, avec un début, une fin, et rien qui s'ajoute en route.
public struct Sorting: Equatable, Sendable {
    public enum Move: Sendable, CaseIterable { case reply, todo, later, archive, trash }
    public struct Step: Equatable, Sendable { public let key: String; public let move: Move }

    /// Ce qu'il y a à traiter, dans l'ordre. Un nouveau message n'y entre pas : le compte ne fait que descendre.
    public internal(set) var queue: [String]
    /// Ce qu'on en a fait, dans l'ordre des gestes : « Annuler » reprend le dernier.
    public internal(set) var steps: [Step] = []
    /// Celles qu'on laisse dans Inbox.
    public internal(set) var passed: Set<String> = []
    /// Celle qu'on regarde. Rien : c'est la fin.
    public internal(set) var at: String?
    /// Le temps passé, sans les pauses : au-delà de deux minutes sur une discussion, on était sans doute ailleurs.
    public private(set) var spent: TimeInterval = 0
    private var since: Date

    static let batch = 25
    private static let pause: TimeInterval = 120

    init(_ keys: [String], now: Date) { (queue, since) = (keys, now) }

    mutating func tick(_ now: Date) {
        spent += min(max(0, now.timeIntervalSince(since)), Self.pause)
        since = now
    }
    public func count(_ move: Move) -> Int { steps.count { $0.move == move } }
    func isDone(_ key: String) -> Bool { steps.contains { $0.key == key } }

    /// « en 6 minutes ».
    public static func duration(_ seconds: TimeInterval) -> String {
        let minutes = Int((seconds / 60).rounded())
        if minutes < 1 { return "moins d’une minute" }
        if minutes < 60 { return plural(minutes, "minute") }
        let rest = minutes % 60
        return plural(minutes / 60, "heure") + (rest == 0 ? "" : " \(rest)")
    }
}
