import Foundation

/// Ce qu'une notification permet de faire sans ouvrir Pli. Le geste ne porte que sur l'e-mail annoncé.
extension Mailbox {
    /// L'e-mail annoncé attend encore qu'on le lise. Dans le doute, oui : sa notification reste.
    public func isWaiting(announced id: String, in thread: String) -> Bool {
        guard let known = summaries[thread] else { return true }
        return known.messages.contains { $0.id == id && $0.has("INBOX") && $0.has("UNREAD") }
    }

    /// Archive ou marque comme lu l'e-mail annoncé, avec ce qui le précède dans son sujet.
    /// Un message arrivé depuis, que personne n'a vu, reste non lu et garde son sujet dans Inbox.
    public func tidy(announced id: String, in thread: String, archiving: Bool) async {
        if summaries[thread] == nil {
            let started = epoch
            if let read = try? await loader.summaries([thread], .action), !isClosed { receive(read, since: started) }
        }
        guard !isClosed, let known = summaries[thread], let told = known.messages.first(where: { $0.id == id }) else { return }
        let waiting = known.messages.filter { $0.has("INBOX") && $0.has("UNREAD") }
        let isLast = !waiting.contains { $0.date > told.date }
        if archiving, isLast { return archive([known], of: displayName(told.from)) }
        let seen = waiting.filter { $0.date <= told.date }.map(\.id)
        guard !seen.isEmpty else { return }
        change(messages: seen, remove: ["UNREAD"])
        show(archiving ? "Un message plus récent est arrivé : la discussion reste dans Inbox" : "Marqué comme lu") { [weak self] in self?.change(messages: seen, add: ["UNREAD"]) }
    }

    /// La tâche annoncée est toujours à faire, et c'est toujours son heure. Cochée ou reportée ailleurs, sa notification ne vaut plus rien.
    public func isWaiting(todo id: UUID) -> Bool { due(id) != nil }
    private func due(_ id: UUID) -> Todo? { todos.first { $0.id == id && $0.done == nil && ($0.moment ?? .distantPast) <= clock() } }
    /// Coche la tâche annoncée, ou la remet à demain. Faux : il n'y avait plus rien à faire.
    @discardableResult public func tidy(todo id: UUID, isDone: Bool) -> Bool {
        guard let todo = due(id) else { return false }
        if isDone { check(todo) } else if let next = ReminderTime.usual(now: clock()) { replan(todo, next) } else { return false }
        return true
    }
    /// Quand est arrivé le plus récent e-mail d'Inbox que Pli connaît, quelle que soit la liste affichée.
    public var lastArrival: Date? {
        summaries.values.lazy.flatMap(\.messages).filter { $0.has("INBOX") && !$0.has("DRAFT") && !self.mine.wrote($0) }.map(\.date).max()
    }
}
