import Foundation

extension Todo {
    /// Faite pour cette fois : elle repart pour la suivante. Rend celle qui rejoint les tâches faites. `nil` : elle ne se répète pas.
    mutating func turn(now: Date) -> Todo? {
        guard isFree, done == nil, let next = repeats?.next(after: moment ?? now, now: now) else { return nil }
        var past = self
        (past.id, past.copy, past.reminder, past.repeats, past.done) = (UUID(), nil, nil, nil, now)
        plan(next, now: now)
        return past
    }
}

extension Mailbox {
    /// Cochée, une tâche qui se répète reste dans la liste, à sa prochaine date.
    func turn(_ todo: Todo) -> Bool {
        guard let before = todos.first(where: { $0.id == todo.id }) else { return false }
        var next = before
        guard let past = next.turn(now: clock()), let moment = next.moment else { return false }
        todos = todos.map { $0.id == next.id ? next : $0 } + [past]
        rebuild()
        show("Fait. Prochaine fois \(Dates.moment(moment, now: clock()))") { [weak self] in
            self?.todos.removeAll { $0.id == past.id }
            // Sa copie dans Rappels a pu changer entre-temps.
            self?.edit(before.id) { one in let copy = one.copy; one = before; one.copy = copy }
            self?.rebuild()
        }
        return true
    }
}
