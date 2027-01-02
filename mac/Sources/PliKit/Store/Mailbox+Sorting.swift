import Foundation

/// Traiter Inbox jusqu'au bout, une discussion après l'autre. Les gestes sont ceux de tous les jours, et s'annulent pareil.
extension Mailbox {
    /// Ouvre le tri sur ce qu'Inbox montre : les échanges avec des gens, du plus récent au plus ancien.
    public func startSorting() {
        let atHome = isHome
        setView(Folder.inbox.rawValue)
        filter(Criteria())
        selection = []
        // Ce qu'on a choisi de garder tout à l'heure, ou déjà noté dans À faire, ne se repropose pas, sauf s'il n'y a plus que ça.
        let all = shown.map(\.key), kept = spared(in: shown), fresh = all.filter { !kept.contains($0) }
        var next = Sorting(some(fresh.isEmpty ? all : fresh, of: Sorting.batch), now: clock())
        next.passed = kept.subtracting(next.queue)
        next.at = next.queue.first
        resumeSorting(&next, kept: kept)
        // Rien ici, mais Gmail en a peut-être plus loin.
        guard !next.queue.isEmpty || canSeek else { return atHome ? goHome() : () }
        next.isFromHome = atHome
        sorting = next
        selection = next.at.map { [$0] } ?? []
        warmNext()
        seek()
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
    /// Les premières, dans la limite de `room`. Un petit reste ne mérite pas une pause.
    private func some(_ keys: [String], of room: Int) -> [String] { !hasMore && keys.count <= room + 5 ? keys : Array(keys.prefix(max(0, room))) }

    /* --- Ce que Gmail a de plus ancien --- */

    private var canSeek: Bool { hasMore && !moreFailed && !isOffline }
    /// Inbox se charge par pages, où les newsletters prennent souvent toute la place. On lit la suite pendant que la personne trie :
    /// la file se remplit d'avance, au lieu de reprendre une discussion à la fois.
    private func seek() {
        guard let id = sorting?.id, seekTask == nil, canSeek || needsProof else { return }
        seekTask = Task {
            // Huit pages sans personne : on ne cherche pas sans fin. Une page déjà en route ne compte pas, on l'attend.
            var (pages, waits) = (0, 0)
            while pages < 8, waits < 60, !Task.isCancelled, canSeek, let now = sorting, now.id == id, now.at == nil ? now.end == .looking : now.queue.count < now.goal {
                let before = loaded
                await loadMore()
                if loaded == before { waits += 1; try? await Task.sleep(for: .milliseconds(150)) } else { pages += 1 }
                if sorting?.id == id { fill() }
            }
            if !Task.isCancelled, needsProof {
                await prove()
                if sorting?.id == id { fill() }
            }
            guard !Task.isCancelled else { return }
            seekTask = nil
            guard sorting?.id == id, sorting?.at == nil, sorting?.end == .looking else { return }
            if canSeek || needsProof { sorting?.end = .unsure } else { settleSorting() }
        }
    }
    private var pagesRead: Int { lists[ListKey(view: Folder.inbox.rawValue)]?.pages ?? 0 }
    private var needsProof: Bool { isReadThrough && !isOffline && pagesRead > (sorting?.proven ?? 0) }
    /// Gmail ne promet rien sur ses pages quand on archive entre deux : une discussion a pu passer au travers.
    /// Avant de dire que tout est trié, on compare avec la liste complète d'Inbox, qui ne donne que des numéros.
    private func prove() async {
        let (key, pages, started) = (ListKey(view: Folder.inbox.rawValue), pagesRead, epoch)
        do {
            let all = try await api.index("in:inbox", priority: .background).map(\.thread).unique
            let known = Set(lists[key]?.ids ?? []), missed = all.filter { !known.contains($0) }
            // Ce que ce Mac connaît déjà est au moins aussi frais : un archivage n'est peut-être pas encore parti.
            let read = try await loader.summaries(missed.filter { summaries[$0] == nil }, .background)
            guard !Task.isCancelled, !isClosed else { return }
            receive(read, since: started)
            place(missed.compactMap { summaries[$0] })
            sorting?.proven = pages
        } catch { _ = note(error) }
    }
    /// D'autres vont peut-être encore rejoindre la file : la dernière ne l'est pas forcément.
    public var isFilling: Bool { sorting.map { (hasMore || needsProof) && $0.queue.count < $0.goal } ?? false }
    /// Celles qu'on vient de trouver rejoignent la file. Au bout, on enchaîne.
    private func fill() {
        guard let now = sorting else { return }
        if now.at == nil { return settleSorting() }
        let known = Set(now.queue), kept = spared(in: shown), more = some(shown.map(\.key).filter { !known.contains($0) && !now.passed.contains($0) && !kept.contains($0) }, of: now.goal - now.queue.count)
        guard !more.isEmpty else { return }
        sorting?.queue += more
        warmNext()
    }

    /* --- Au bout --- */

    /// Enchaîne, souffle, ou finit. `key` : celle qu'on quitte à l'instant, pas encore sortie de la liste.
    func settleSorting(besides key: String? = nil) {
        guard let now = sorting, now.at == nil, now.end == .looking, !goOn(besides: key) else { return }
        if status == .ready, isReadThrough, !moreFailed, pagesRead <= now.proven { sorting?.end = .clear }
        else if isOffline || moreFailed { sorting?.end = .unsure }
        else if case .failed = status { sorting?.end = .unsure }
        else { seek() }
    }
    /// S'il en reste, les suivantes entrent dans la file. Faux : il n'y a plus rien ici.
    private func goOn(besides key: String?) -> Bool {
        guard var next = sorting else { return false }
        // Déjà réglée et de nouveau là : quelqu'un y a répondu entre-temps.
        let left = shown.map(\.key).filter { $0 != key && !next.passed.contains($0) && (!next.queue.contains($0) || next.isDone($0)) }
        guard !left.isEmpty else { return false }
        let keys = some(left, of: next.goal - next.queue.count)
        guard let first = keys.first else { sorting?.end = .pause; return true }
        next.tick(clock())
        next.steps.removeAll { keys.contains($0.key) }
        next.queue = next.queue.filter { !keys.contains($0) } + keys
        next.at = first
        sorting = next
        selection = [first]
        warmNext()
        return true
    }

    /* --- Avancer --- */

    /// Sans y toucher : elle reste dans Inbox. Si j'y ai répondu et que sa tâche demandait « c'est fait ? », c'est « pas encore ».
    public func passSorting() {
        guard let key = sorting?.at else { return }
        sortingTodos.filter(isAnswered).forEach(keep)
        sorting?.passed.insert(key)
        keep(key, true)
        advance(from: key)
    }

    /* --- Déjà dans mes tâches --- */

    /// Les tâches de ce qu'on trie, si leur e-mail est encore là.
    public var sortingTodos: [Todo] {
        guard let at = sorting?.at, let row = current, row.key == at else { return [] }
        return waiting(in: row)
    }
    /// Celle dont on s'occupe maintenant. Répondre suffit souvent : on propose d'abord de cocher celle-là.
    public var sortingTodo: Todo? { let all = sortingTodos; return all.first(where: isAnswered) ?? all.first }
    /// Celles dont l'e-mail est dans Inbox. Une autre, née d'un sujet déjà rangé, n'y change rien.
    private func waiting(in row: Conversation) -> [Todo] {
        let here = inboxed(row)
        return todos(of: row).filter { !here.isDisjoint(with: held(by: $0)) }
    }
    private func inboxed(_ row: Conversation) -> Set<String> { Set(scope(row).filter(\.inInbox).map(\.id)) }
    private func held(by todo: Todo) -> Set<String> { Set(todo.origin + (todo.reminder?.threads ?? [])) }

    /// « C'est fait ». Pendant le tri, la discussion est réglée avec sa tâche : elle s'archive et la suivante arrive.
    /// S'il reste autre chose à y voir, la tâche se coche et on y reste.
    public func finish(_ todo: Todo) { sorting == nil ? check(todo) : settle(todo) }
    /// La tâche s'en va, et son e-mail quitte Inbox avec elle. `removing` : elle n'a plus lieu d'être, on l'efface au lieu de la cocher.
    public func settle(_ todo: Todo, removing: Bool = false) {
        // Déjà cochée à l'instant, au clavier et à la souris : une fois suffit.
        guard todos.contains(where: { $0.id == todo.id && $0.done == nil }) else { return }
        let threads = leaving(with: todo), isWhole = closes(todo)
        guard !threads.isEmpty else { return removing ? remove(todo) : check(todo) }
        if isWhole, let row = current { leave([row.key]) }
        let back = removing ? erase(todo) : end([todo]), unshelve = shelve(threads)
        rebuild()
        show((removing ? "Tâche supprimée, " : "C’est fait, ") + (isWhole ? "discussion archivée" : "e-mail archivé")) { unshelve?(); back() }
    }
    /// Ce qui quitte Inbox avec elle : la discussion ouverte, si plus rien n'y attend. De loin (l'Accueil, « À faire », une autre ligne), son seul e-mail.
    public func leaving(with todo: Todo) -> [ThreadSummary] {
        guard !isElsewhere else { return [] }
        if !isDirectory, !isTodoList, let row = current, todos(of: row).contains(where: { $0.id == todo.id }) { return closes(todo) ? scope(row) : [] }
        let own = held(by: todo)
        return openTodos.contains { $0.id != todo.id && !held(by: $0).isDisjoint(with: own) } ? [] : own.compactMap { summaries[$0] }.filter(\.inInbox)
    }
    /// Son e-mail est sous les yeux et dans Inbox, et plus rien n'attend ici sans elle : ni une autre tâche, ni un autre sujet.
    public func closes(_ todo: Todo) -> Bool {
        guard !isElsewhere, !isDirectory, !isTodoList, let row = current, waiting(in: row).map(\.id) == [todo.id] else { return false }
        return inboxed(row).isSubset(of: held(by: todo))
    }
    /// Répondre ne règle pas tout : une tâche attend qu'on la coche. Une relance revenue, elle, est faite dès qu'on écrit.
    public var staysAfterReply: Bool { sortingTodos.contains { $0.reminder.map { $0.landed && $0.unlessAnswered } != true } }

    /* --- Garder dans Inbox --- */

    /// Ce qu'on a vu aujourd'hui et laissé exprès. Demain, ou dès qu'un message arrive, la question se repose.
    var keptToday: Set<String> { Set((preferences.kept[me.email] ?? [:]).filter { Calendar.current.isDate($0.value, inSameDayAs: clock()) }.keys) }
    /// Celles que le tri laisse en paix : gardées exprès aujourd'hui, ou déjà dans À faire.
    func spared(in rows: [Conversation]) -> Set<String> {
        let kept = keptToday, noted = noted
        guard !kept.isEmpty || !noted.isEmpty else { return [] }
        return Set(rows.filter { row in
            let here = row.threads.filter { $0.inInbox && isAmongPeople($0) }
            return !here.isEmpty && here.allSatisfy { thread in
                if heard(in: thread).map(kept.contains) == true { return true }
                // Un message arrivé depuis pose une nouvelle question.
                return noted[thread.id].map { since in !thread.messages.contains { $0.date > since && !mine.wrote($0) } } == true
            }
        }.map(\.key))
    }
    /// Les sujets d'une tâche qui n'est pas encore à faire, et depuis quand elle est notée, ou reportée. Son jour venu, l'e-mail se repropose avec elle.
    private var noted: [String: Date] {
        todos.filter { $0.done == nil && ($0.moment == nil || isLater($0)) }.reduce(into: [:]) { out, todo in for thread in held(by: todo) { out[thread] = max(out[thread] ?? .distantPast, todo.made, todo.heard ?? .distantPast) } }
    }
    /// Le dernier message reçu. Y répondre n'en fait pas une discussion nouvelle.
    private func heard(in thread: ThreadSummary) -> String? { (thread.messages.last { !mine.wrote($0) } ?? thread.messages.last)?.id }
    private func keep(_ key: String, _ on: Bool) {
        guard let row = shown.first(where: { $0.key == key }) else { return }
        var all = (preferences.kept[me.email] ?? [:]).filter { Calendar.current.isDate($0.value, inSameDayAs: clock()) }
        for id in row.threads.filter(\.inInbox).compactMap(heard) { all[id] = on ? clock() : nil }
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
    /// Elle n'est plus réglée : ma réponse n'est pas partie. On y retourne.
    func unsettle(_ key: String) {
        guard sorting?.isDone(key) == true, shown.contains(where: { $0.key == key }) else { return }
        sorting?.steps.removeAll { $0.key == key }
        go(to: key)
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
        go(to: rest.first { (now.queue.firstIndex(of: $0) ?? 0) > from } ?? rest.first, from: key)
    }
    private func go(to key: String?, from last: String? = nil) {
        sorting?.tick(clock())
        if let key, sorting?.passed.remove(key) != nil { keep(key, false) }
        sorting?.at = key
        sprintTask?.cancel()
        sorting?.sprint = nil
        selection = key.map { [$0] } ?? []
        if key == nil {
            sorting?.end = .looking
            settleSorting(besides: last)
        } else { warmNext() }
        noteSitting()
    }
    /// La suivante se lit pendant qu'on regarde celle-ci.
    private func warmNext() {
        guard let row = nextToSort else { return }
        Task { await prepare(row) }
    }
    var nextToSort: Conversation? {
        let rest = sortingRest
        guard let at = sorting?.at, let i = rest.firstIndex(of: at), let next = rest.dropFirst(i + 1).first else { return nil }
        return shown.first { $0.key == next }
    }

    /// Quitte le tri. Au bout, ou parti de l'accueil, on y revient ; sinon la discussion reste ouverte dans Inbox.
    public func stopSorting() {
        guard let now = sorting else { return }
        sorting = nil
        if now.at == nil || now.isFromHome { goHome() }
    }
    /// Quitté de n'importe quelle façon : on le garde de côté, une annulation peut encore corriger ma semaine.
    func sortingChanged(from old: Sorting?) {
        if let sorting, sorting.id != old?.id || sorting.at != old?.at || sorting.queue != old?.queue {
            rememberPosition(sorting, starting: sorting.id != old?.id)
        }
        guard sorting == nil, let old else { return }
        sprintTask?.cancel()
        seekTask?.cancel()
        seekTask = nil
        lastSorting = old
    }

    /// Le tri importé attend une action explicite. On ne déplace ni n’ouvre rien à l’import.
    /// Les échanges qui ne sont plus là sortent de la file. Un nouveau message attend son tour.
    private func resumeSorting(_ next: inout Sorting, kept: Set<String>) {
        guard preferences.belongs(to: me), !isClosed, me.demo || isConfirmed,
              let history = preferences.continuity, history.resume,
              let date = history.sortDate, Calendar.current.isDate(date, inSameDayAs: clock()),
              let mark = history.sorting, mark.grouping == preferences.grouping,
              let at = mark.queue.firstIndex(of: mark.at) else { return }
        let account = me.demo ? "" : preferenceScope
        let rows = Dictionary(shown.map { (SortingBookmark.token($0, account: account), $0.key) }, uniquingKeysWith: { first, _ in first })
        let passed = Set(mark.passed.compactMap { rows[$0] }).union(kept)
        let queue = mark.queue.compactMap { rows[$0] }
        let rest = (mark.queue[at...] + mark.queue[..<at]).compactMap { rows[$0] }.filter { !passed.contains($0) }
        let fresh = next.queue.filter { !queue.contains($0) && !passed.contains($0) }
        guard let first = rest.first ?? fresh.first else { return }
        next.queue = queue + fresh
        next.goal = max(next.goal, next.queue.count)
        next.passed = passed
        next.at = first
    }

    private func rememberPosition(_ now: Sorting, starting: Bool) {
        guard me.demo || isConfirmed, !isClosed, preferences.belongs(to: me) else { return }
        if starting { sortingTokens = [:] }
        let account = me.demo ? "" : preferenceScope
        let start = me.demo ? 0 : max(0, now.place - 24)
        let queue = now.queue.dropFirst(start).prefix(me.demo ? now.queue.count : 64)
        let wanted = Set(queue)
        for row in shown where wanted.contains(row.key) && sortingTokens[row.key] == nil {
            sortingTokens[row.key] = SortingBookmark.token(row, account: account)
        }
        var history = preferences.continuity ?? ContinuityHistory()
        history.resume = false
        history.sortDate = clock()
        if let key = now.at, let token = sortingTokens[key] {
            let passed = now.passed.union(now.steps.map(\.key)).subtracting([key])
            history.sorting = SortingBookmark(grouping: preferences.grouping,
                                               queue: queue.compactMap { sortingTokens[$0] },
                                               passed: queue.filter(passed.contains).compactMap { sortingTokens[$0] }, at: token)
        } else { history.sorting = nil }
        preferences.continuity = history
    }
    /// Tout est vu, et Gmail n'a rien de plus ancien à montrer.
    public var isSortingClear: Bool { sorting.map { $0.at == nil && $0.end == .clear } ?? false }
    /// Après une pause : les vingt-cinq suivantes. Ou un peu plus loin, si on n'avait pas tout lu.
    public func continueSorting() {
        guard let now = sorting, now.at == nil else { return }
        sorting?.goal = now.queue.count + Sorting.batch
        sorting?.end = .looking
        guard moreFailed else { return settleSorting() }
        Task {
            await loadMore(asked: true)
            if sorting?.id == now.id { settleSorting() }
        }
    }

    /* --- Répondre et annuler --- */

    /// La réponse part, l'e-mail quitte Inbox, la suivante arrive. Avec une tâche, on y reste : elle demande si c'est fait.
    func sortedReply(_ pending: UUID, _ key: String) {
        guard sorting?.at == key, let row = shown.first(where: { $0.key == key }) else { return }
        guard !staysAfterReply else { return remember("Réponse envoyée") { [weak self] in self?.takeBack(pending, key) } }
        tidy(scope(row), after: pending, key, as: .reply)
    }
    /// ⌘Z après une réponse restée à l'écran : elle revient dans son champ, et on y revient aussi.
    private func takeBack(_ pending: UUID, _ key: String) {
        guard recallToReply(pending) else { return show("Ta réponse était déjà partie.") }
        unpassSorting(key)
        if openKey != key { show("Ta réponse n’est pas partie. Elle t’attend dans la discussion.") }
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
