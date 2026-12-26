import Foundation

/// Traiter Inbox jusqu'au bout, une discussion après l'autre. Les gestes sont ceux de tous les jours, et s'annulent pareil.
extension Mailbox {
    /// Ouvre le tri sur ce qu'Inbox montre : les échanges avec des gens, du plus récent au plus ancien.
    public func startSorting() {
        setView(Folder.inbox.rawValue)
        if !criteria.isEmpty { filter(Criteria()) }
        selection = []
        var next = Sorting(nextBatch(leaving: []), now: clock())
        guard let first = next.queue.first else { return }
        next.at = first
        sorting = next
        selection = [first]
        warmNext()
    }
    /// Ce qu'il reste à voir, celle qu'on regarde comprise. Archivée ailleurs entre-temps, une discussion n'est plus à traiter.
    public var sortingRest: [String] {
        guard let sorting else { return [] }
        let here = Set(shown.map(\.key))
        return sorting.queue.filter { here.contains($0) && !sorting.passed.contains($0) && !sorting.isDone($0) }
    }
    /// Une fois au bout : ce qu'Inbox contient encore, sans compter ce qu'on a choisi d'y laisser.
    public var sortingLeft: Int {
        guard let sorting else { return 0 }
        return shown.count { !sorting.passed.contains($0.key) }
    }
    private func nextBatch(leaving: Set<String>) -> [String] {
        let keys = shown.map(\.key).filter { !leaving.contains($0) }
        // Un petit reste ne mérite pas une seconde fournée.
        return !hasMore && keys.count <= Sorting.batch + 5 ? keys : Array(keys.prefix(Sorting.batch))
    }

    /* --- Avancer --- */

    /// Sans y toucher : elle reste dans Inbox.
    public func passSorting() {
        guard let key = sorting?.at else { return }
        sorting?.passed.insert(key)
        advance(from: key)
    }
    /// Revient à la précédente encore dans Inbox, qu'on l'ait passée ou non.
    public func backSorting() {
        guard let now = sorting else { return }
        let here = Set(shown.map(\.key))
        let before = now.at.flatMap { now.queue.firstIndex(of: $0) }.map { now.queue[..<$0] } ?? now.queue[...]
        guard let key = before.last(where: { here.contains($0) && !now.isDone($0) }) else { return }
        go(to: key)
    }
    /// Laissée non lue, donc à revoir.
    public func leaveUnread() {
        guard let row = selected.first else { return }
        passSorting()
        markUnread([row])
    }
    /// Un geste vient de régler cette discussion.
    func sorted(_ key: String, _ move: Sorting.Move) {
        guard sorting?.at == key else { return }
        sorting?.passed.remove(key)
        sorting?.steps.append(.init(key: key, move: move))
        advance(from: key)
    }
    private func advance(from key: String) {
        guard let now = sorting else { return }
        let rest = sortingRest.filter { $0 != key }
        let from = now.queue.firstIndex(of: key) ?? 0
        // La suite d'abord, puis ce qu'une annulation a ramené plus haut.
        go(to: rest.first { (now.queue.firstIndex(of: $0) ?? 0) > from } ?? rest.first)
    }
    private func go(to key: String?) {
        sorting?.tick(clock())
        if let key { sorting?.passed.remove(key) }
        sorting?.at = key
        selection = key.map { [$0] } ?? []
        if key == nil, hasMore { Task { await loadMore() } } else { warmNext() }
    }
    /// La suivante se lit pendant qu'on regarde celle-ci.
    private func warmNext() {
        let rest = sortingRest
        guard let at = sorting?.at, let i = rest.firstIndex(of: at), let next = rest.dropFirst(i + 1).first, let row = shown.first(where: { $0.key == next }) else { return }
        Task { await prepare(row) }
    }

    /// Quitte le tri. La discussion reste ouverte, avec tout le reste autour.
    public func stopSorting() { sorting = nil }
    /// La fournée suivante, ou ce qui est arrivé pendant le tri. `again` : aussi ce qu'on avait laissé.
    public func continueSorting(again: Bool = false) {
        guard let now = sorting else { return }
        let keys = again ? now.queue.filter { key in now.passed.contains(key) && shown.contains { $0.key == key } } : nextBatch(leaving: now.passed)
        guard let first = keys.first else { return }
        var next = now
        next.tick(clock())
        next.passed.subtract(keys)
        // Un message de plus dans une discussion déjà réglée : elle se compte de nouveau à traiter.
        next.steps.removeAll { keys.contains($0.key) }
        next.queue = now.queue.filter { !keys.contains($0) } + keys
        next.at = first
        sorting = next
        selection = [first]
        warmNext()
    }

    /* --- Répondre et annuler --- */

    /// La réponse part, l'e-mail quitte Inbox, la suivante arrive.
    func sortedReply(_ pending: UUID, _ key: String) {
        guard sorting?.at == key, let row = shown.first(where: { $0.key == key }) else { return }
        let threads = scope(row)
        leave([key], as: .reply)
        let unshelve = shelve(threads)
        show(isOffline ? "Ta réponse partira au retour du réseau" : "Réponse envoyée, discussion archivée", seconds: max(6, Double(preferences.undoSeconds))) { [weak self] in
            guard let self else { return }
            let isBack = recallToReply(pending)
            unshelve?()
            if !isBack { show("Ta réponse était déjà partie. La discussion est revenue dans Inbox.") }
        }
    }
    /// Une annulation a pu ramener la dernière discussion réglée : on y revient.
    func sortingUndone() {
        guard let now = sorting, let i = now.steps.lastIndex(where: { step in shown.contains { $0.key == step.key } }) else { return }
        let key = now.steps[i].key
        sorting?.steps.remove(at: i)
        go(to: key)
    }
}
