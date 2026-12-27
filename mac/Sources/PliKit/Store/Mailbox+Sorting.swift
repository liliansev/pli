import Foundation

/// Traiter Inbox jusqu'au bout, une discussion après l'autre. Les gestes sont ceux de tous les jours, et s'annulent pareil.
extension Mailbox {
    /// Ouvre le tri sur ce qu'Inbox montre : les échanges avec des gens, du plus récent au plus ancien.
    /// `only` : seulement celles-ci. `paced` : chacune a ses deux minutes.
    public func startSorting(only: [String]? = nil, paced: Bool = false) {
        let atHome = isHome
        setView(Folder.inbox.rawValue)
        filter(Criteria())
        selection = []
        let here = Set(shown.map(\.key))
        // Ce qu'on a choisi de garder tout à l'heure ne se repropose pas, sauf s'il n'y a plus que ça.
        let spared = keptToday, kept = Set(shown.filter { isKept($0, spared) }.map(\.key)), fresh = nextBatch(leaving: kept)
        var next = Sorting(only?.filter(here.contains) ?? (fresh.isEmpty ? nextBatch(leaving: []) : fresh), now: clock())
        next.passed = kept.subtracting(next.queue)
        guard let first = next.queue.first else { return atHome ? goHome() : () }
        (next.at, next.isPaced, next.isFromHome) = (first, paced, atHome)
        sorting = next
        selection = [first]
        if paced { startSprint() }
        warmNext()
    }
    /// Cette discussion se traite dans Inbox : on peut la prendre seule, en plein écran.
    public func isSortable(_ conversation: Conversation) -> Bool {
        !isElsewhere && conversation.threads.contains { thread in
            let thread = summaries[thread.id] ?? thread
            return thread.inInbox && !asleep.contains(thread.id) && isAmongPeople(thread)
        }
    }

    /* --- Deux minutes --- */

    /// Donne deux minutes à celle qu'on regarde. Un second appui arrête le compteur ; s'il est fini, il en redonne deux.
    public func sprint() {
        guard let now = sorting, now.at != nil else { return }
        if now.sprint?.isOver == false { dropSprint() } else { startSprint() }
    }
    public func dropSprint() {
        sprintTask?.cancel()
        sorting?.sprint = nil
        sorting?.isPaced = false
    }
    private func startSprint() {
        guard var next = sorting, next.at != nil else { return }
        next.start(clock())
        sorting = next
        sprintTask?.cancel()
        sprintTask = Task {
            try? await Task.sleep(for: .seconds(Sorting.sprint))
            if !Task.isCancelled { lapseSprint() }
        }
    }
    /// Le temps est passé. Rien ne s'arrête et rien ne sonne : la discussion reste là, avec de quoi en décider.
    func lapseSprint() { sorting?.sprint?.isOver = true }
    #if DEBUG
    /// Pour les essais, qui font avancer l'heure.
    public func lapse() { lapseSprint() }
    #endif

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
        keep(key, true)
        advance(from: key)
    }

    /* --- Garder dans Inbox --- */

    /// Ce qu'on a vu aujourd'hui et laissé exprès. Demain, ou dès qu'un message arrive, la question se repose.
    var keptToday: Set<String> { Set((preferences.kept[me.email] ?? [:]).filter { Calendar.current.isDate($0.value, inSameDayAs: clock()) }.keys) }
    func isKept(_ row: Conversation, _ kept: Set<String>) -> Bool {
        let here = row.threads.filter { $0.inInbox && isAmongPeople($0) }
        return !here.isEmpty && here.allSatisfy { $0.messages.last.map { kept.contains($0.id) } == true }
    }
    private func keep(_ key: String, _ on: Bool) {
        guard let row = shown.first(where: { $0.key == key }) else { return }
        var all = (preferences.kept[me.email] ?? [:]).filter { Calendar.current.isDate($0.value, inSameDayAs: clock()) }
        for id in row.threads.filter(\.inInbox).compactMap({ $0.messages.last?.id }) { all[id] = on ? clock() : nil }
        guard all != preferences.kept[me.email] ?? [:] else { return }
        preferences.kept[me.email] = all
        rebuild()
    }

    /* --- Revenir en arrière --- */

    /// Revient à la précédente encore dans Inbox, qu'on l'ait passée ou non.
    public func backSorting() {
        guard let now = sorting else { return }
        let here = Set(shown.map(\.key))
        let before = now.at.flatMap { now.queue.firstIndex(of: $0) }.map { now.queue[..<$0] } ?? now.queue[...]
        guard let key = before.last(where: { here.contains($0) && !now.isDone($0) }) else { return }
        go(to: key)
    }
    /// Ce qui l'avait fait passer est annulé : elle se présente de nouveau.
    func unpassSorting(_ key: String) { if sorting?.passed.contains(key) == true { go(to: key) } }
    /// Laissée non lue, donc à revoir.
    public func leaveUnread() {
        guard let row = selected.first else { return }
        passSorting()
        keep(row.key, false)
        markUnread([row])
    }
    /// Un geste vient de régler cette discussion.
    func sorted(_ key: String, _ move: Sorting.Move) {
        guard sorting?.at == key else { return }
        sorting?.passed.remove(key)
        sorting?.close(key, move, clock())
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
        if let key, sorting?.passed.remove(key) != nil { keep(key, false) }
        sorting?.at = key
        sprintTask?.cancel()
        sorting?.sprint = nil
        selection = key.map { [$0] } ?? []
        if sorting?.isPaced == true { startSprint() }
        noteSitting()
        if key == nil, hasMore { Task { await loadMore() } } else { warmNext() }
    }
    /// La suivante se lit pendant qu'on regarde celle-ci.
    private func warmNext() {
        let rest = sortingRest
        guard let at = sorting?.at, let i = rest.firstIndex(of: at), let next = rest.dropFirst(i + 1).first, let row = shown.first(where: { $0.key == next }) else { return }
        Task { await prepare(row) }
    }

    /// Quitte le tri. Au bout, ou parti de l'accueil, on y revient ; sinon la discussion reste ouverte dans Inbox.
    public func stopSorting() {
        guard let now = sorting else { return }
        sorting = nil
        if now.at == nil || now.isFromHome { goHome() }
    }
    /// Quitté de n'importe quelle façon : on le garde de côté, une annulation peut encore corriger mes records.
    func sortingChanged(from old: Sorting?) {
        guard sorting == nil, let old else { return }
        sprintTask?.cancel()
        lastSorting = old
    }
    /// Tout est réglé, et Gmail n'a rien de plus ancien à montrer.
    public var isSortingClear: Bool {
        guard let sorting, sorting.at == nil, status == .ready, isReadThrough, !moreFailed else { return false }
        return sortingLeft == 0 && !shown.contains { sorting.passed.contains($0.key) }
    }
    /// La fournée suivante, ou ce qui est arrivé pendant le tri. `again` : aussi ce qu'on avait laissé.
    public func continueSorting(again: Bool = false) {
        guard let now = sorting else { return }
        let keys = again ? shown.map(\.key).filter(now.passed.contains) : nextBatch(leaving: now.passed)
        guard let first = keys.first else { return }
        var next = now
        next.tick(clock())
        // La fournée suivante mêle tout : le compteur redevient un choix.
        (next.sprint, next.isPaced) = (nil, false)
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
    /// Annule, puis regarde si la dernière discussion réglée est revenue. Pendant le tri, on y retourne ;
    /// après, elle ne compte simplement plus comme réglée.
    func undoing(_ work: () -> Void) {
        let before = inboxKeys
        work()
        let back = inboxKeys.subtracting(before)
        guard var now = sorting ?? lastSorting, let i = now.steps.lastIndex(where: { back.contains($0.key) }) else { return }
        let key = now.steps.remove(at: i).key
        if sorting == nil { lastSorting = now; note(now) } else { sorting = now; go(to: key) }
    }
    /// Les discussions d'Inbox. Hors du tri, un autre dossier est peut-être à l'écran.
    private var inboxKeys: Set<String> {
        if sorting != nil { return Set(shown.map(\.key)) }
        guard lastSorting != nil else { return [] }
        let threads = summaries.values.filter { $0.inInbox && !asleep.contains($0.id) && isAmongPeople($0) }
        return Set(Conversations.group(Array(threads), mine: mine, grouping: preferences.grouping, view: Folder.inbox.rawValue, knows: knows).map(\.key))
    }
}
