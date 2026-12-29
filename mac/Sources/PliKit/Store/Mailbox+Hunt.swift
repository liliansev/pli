import Foundation

/// Lire une liste filtrée, et ne montrer « À répondre », « En attente » ou « Plus de… » qu'après avoir vérifié.
extension Mailbox {
    private static let page = 50

    func hunt(_ key: ListKey, more: Bool = false, _ priority: Pace.Priority) async {
        var listing = lists[key] ?? Listing()
        if more, !listing.isOpen || listing.loadingMore { return }
        listing.request += 1
        (listing.loadingMore, listing.moreFailed) = (more, false)
        if listing.ids.isEmpty, !more { listing.status = .loading }
        lists[key] = listing
        rebuild()
        let (request, started, before) = (listing.request, epoch, Set(listing.ids))
        let hunt = (more ? listing.hunt : nil) ?? Hunt(key.criteria.plan(in: key.view, labels, search: key.search, skipsInvitations: preferences.ignoresInvitations), api)
        // Relire la liste garde ce qu'on avait déjà fait défiler : ce qui est connu ne coûte rien.
        let size = more ? Self.page : min(max(Self.page, listing.ids.count - listing.here.count), 200)
        var refs: [ThreadRef] = []
        do {
            refs = try await hunt.next(size, priority)
            let read = try await loader.read(refs, priority)
            receive(read, since: started)
            var ids = refs.map(\.id)
            let keys = Set(read.map { Conversations.key(of: $0, mine: mine, grouping: preferences.grouping) })
            try await check(keys, key.criteria, priority)
            if hunt.plan.sent != nil, !hunt.plan.groups.isEmpty || !hunt.plan.minus.isEmpty {
                let waiting = wholes().values.filter { keys.contains($0.key) && judge($0, key.criteria) && isSure($0, key.criteria) }
                let found = try await loader.read(try await hunt.threads(with: waiting.compactMap(\.people.first).unique, priority), priority)
                receive(found, since: started)
                ids = found.map(\.id)
            }
            guard var now = lists[key], now.request == request else { return }
            // Ce qui est arrivé pendant la lecture compte aussi.
            now.ids = ((more ? now.ids : now.ids.filter { !before.contains($0) }) + ids + now.here).unique
            (now.hunt, now.status, now.loadingMore, now.readAt) = (hunt, .ready, false, Date())
            now.pages = more ? now.pages + 1 : 1
            now.steps += 1
            let doubts = more ? [] : now.doubtful.subtracting(ids).sorted()
            if !more { now.doubtful = [] }
            lists[key] = now
            if !doubts.isEmpty { Task { await verify(doubts) } }
        } catch {
            hunt.giveBack(refs)
            failed(key, request, more, error)
        }
        rebuild()
    }

    /* --- Qui a écrit en dernier --- */

    /// Chaque discussion avec tous ses fils connus : ma réponse a pu partir dans un autre sujet.
    func wholes() -> [String: Conversation] {
        Dictionary(Conversations.group(Array(summaries.values), mine: mine, grouping: preferences.grouping, view: "ALL").map { ($0.key, $0) }, uniquingKeysWith: { a, _ in a })
    }

    /// Ce qu'on en sait pour l'instant. `isSure` dit si on peut l'affirmer.
    func judge(_ whole: Conversation, _ c: Criteria, isNews: Bool = false) -> Bool {
        if let period = c.period, period.isOld || c.turn == .waiting, !period.holds(whole.last.date) { return false }
        guard let turn = c.turn else { return true }
        // On ne répond ni à une newsletter ni à soi-même, et une réaction clôt l'échange.
        if whole.kind == .me || whole.kind == .channel || isNews || reactions[whole.last.id] == true { return false }
        return mine.wrote(whole.last) == (turn == .waiting)
    }

    private func since(_ whole: Conversation, _ c: Criteria) -> Date { c.turn == nil ? c.period?.cutoff ?? .distantPast : whole.last.date }
    /// Rien n'a pu m'échapper depuis ce dernier message.
    private func isRead(_ whole: Conversation, _ c: Criteria) -> Bool {
        // Rangée par sujet, une discussion est un seul fil, lu en entier. Depuis l'ouverture de l'app, la synchro voit tout.
        preferences.grouping == .subject || (completeSince[whole.key] ?? syncedSince) <= since(whole, c)
    }
    private func isOdd(_ whole: Conversation, _ c: Criteria) -> Bool { c.turn != nil && whole.last.mayBeReaction && reactions[whole.last.id] == nil }
    func isSure(_ whole: Conversation, _ c: Criteria) -> Bool { isRead(whole, c) && !isOdd(whole, c) }

    /// Demande à Gmail ce que ces personnes et moi nous sommes écrit depuis le dernier message connu. Une demande suffit souvent pour vingt personnes.
    func check(_ keys: Set<String>, _ c: Criteria, _ priority: Pace.Priority) async throws {
        guard c.judgesAll, !keys.isEmpty else { return }
        for _ in 0..<12 {
            let todo = wholes().values.filter { keys.contains($0.key) && judge($0, c) && !isSure($0, c) }.sorted { $0.last.date > $1.last.date }
            if todo.isEmpty { return }
            let late = todo.filter { !isRead($0, c) }
            try await withThrowingTaskGroup(of: Void.self) { group in
                for start in stride(from: 0, to: late.count, by: Conversations.crowd) {
                    let batch = Array(late[start..<min(start + Conversations.crowd, late.count)])
                    group.addTask { try await self.ask(batch, c, priority) }
                }
                try await group.waitForAll()
            }
            let odd = todo.filter { isRead($0, c) && isOdd($0, c) }.map(\.last.id)
            for message in try await loader.messages(odd, priority) { reactions[message.id] = message.reaction != nil }
            // Un message que Gmail ne rend plus n'est pas une réaction.
            for id in odd where reactions[id] == nil { reactions[id] = false }
        }
    }
    private func ask(_ batch: [Conversation], _ c: Criteria, _ priority: Pace.Priority) async throws {
        let from = batch.map { since($0, c) }.min() ?? .distantPast
        let people = batch.map { $0.people.first ?? Address(email: me.email) }
        let (api, after, started) = (api, "after:\(Int(from.timeIntervalSince1970))", epoch)
        let isNew = { (ref: ThreadRef) in ref.historyId == nil || self.summaries[ref.id]?.historyId != ref.historyId }
        let list = try await api.threads(q: "\(Conversations.query(with: people.unique)) \(after)", max: 500, priority: priority)
        var unknown = list.threads.filter(isNew), complete = Set(people)
        if unknown.count > 10 || list.next != nil {
            // Des correspondances actives : le dernier fil de chacun suffit presque toujours à trancher,
            // et une liste coûte quatre fois moins qu'un fil. On ne redemande ensuite que pour ceux dont on doute encore.
            let each = try await pool(people.unique, 6) { ($0, try await api.threads(q: "\(Conversations.query(with: [$0])) \(after)", max: 100, priority: priority)) }
            let few = max(1, 20 / each.count)
            unknown = each.flatMap { $0.1.threads.filter(isNew).prefix(few) }.unique
            complete = Set(each.filter { $0.1.next == nil && $0.1.threads.count(where: isNew) <= few }.map(\.0))
        }
        receive(try await loader.read(unknown, priority), since: started)
        for (one, person) in zip(batch, people) where complete.contains(person) { completeSince[one.key] = min(completeSince[one.key] ?? .distantFuture, from) }
    }

    /// Une arrivée peut changer qui doit répondre : on lève les doutes sans attendre la prochaine lecture.
    func recheck(_ threads: [ThreadSummary]) {
        guard criteria.turn != nil || showsHome || views.contains(where: { $0.criteria.turn != nil }) else { return }
        let keys = Set(threads.map { Conversations.key(of: $0, mine: mine, grouping: preferences.grouping) })
        Task {
            for turn in Criteria.Turn.allCases { try? await check(keys, Criteria { $0.turn = turn }, .background) }
            rebuild()
        }
    }
}
