import Foundation

/// Une tâche telle qu'une autre app la garde.
public struct Slip: Hashable, Sendable {
    /// Son nom là-bas. Vide : elle est à créer.
    public var id: String
    /// La tâche de Pli dont elle est la copie, si elle le dit encore.
    public var todo: UUID?
    public var title: String
    /// Un jour, sans heure.
    public var due: Date?
    public var isDone: Bool
    public init(id: String, todo: UUID?, title: String, due: Date?, isDone: Bool) { (self.id, self.todo, self.title, self.due, self.isDone) = (id, todo, title, due, isDone) }
}

public enum MirrorError: Error { case noAccess, noList, unreadable }

/// L'app où les tâches sont recopiées.
@MainActor public protocol TodoMirror: AnyObject {
    /// Toutes les copies, `known` comprises où qu'on les ait rangées là-bas.
    func slips(known: [String]) async throws -> [Slip]
    /// Écrit une copie, et rend son nom.
    func write(_ slip: Slip, note: String) throws -> String
    func erase(_ id: String) throws
}

/// L'adresse d'une tâche, écrite dans sa copie : un clic y ramène, et elle se reconnaît même si son nom a changé là-bas.
public enum TodoLink {
    private static let shape = Pattern(#"pli://tache/([0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12})(?![0-9a-z-])"#, .caseInsensitive)
    public static func text(_ id: UUID) -> String { "pli://tache/\(id.uuidString)" }
    public static func find(_ text: String) -> UUID? { shape.first(text).flatMap { UUID(uuidString: $0[1]) } }
}

extension Todo {
    /// Ce que les deux côtés doivent dire maintenant. Un champ changé ici l'emporte ; sinon c'est l'autre côté qui a pu changer.
    func matched(with there: Slip) -> Slip {
        var next = Slip(id: there.id, todo: id, title: title, due: due, isDone: done != nil)
        guard let copy else { return next }
        let written = there.title.trimmed
        if title == copy.title, !written.isEmpty { next.title = written }
        if due == copy.due { next.due = there.due }
        if (done != nil) == copy.isDone { next.isDone = there.isDone }
        return next
    }
}
