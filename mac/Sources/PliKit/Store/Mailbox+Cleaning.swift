import Foundation

/// Vider Inbox sans tout lire : les envois automatiques par expéditeur, et ce qui dort depuis longtemps.
extension Mailbox {
    /* --- Newsletters et notifications --- */

    /// Un écran les montre, ou ne les montre plus. Rien ne se compte tant que personne ne regarde.
    public func lookClutter(_ on: Bool) {
        showsClutter = max(0, showsClutter + (on ? 1 : -1))
        if on { rebuild() }
    }
    /// Va lire plus loin dans Inbox. Rend vrai s'il en reste.
    public func deepenInbox() async -> Bool {
        await deepen(ListKey(view: Folder.inbox.rawValue))
    }
    /// `rows` : Inbox entière. Les favoris et ce qu'on a noté à faire ne sont pas du bruit, quel que soit l'expéditeur.
    func sweep(_ rows: [Conversation], more: Bool) -> Clutter {
        let busy = Set(planned.keys)
        var sides: [Shelf: [Conversation]] = [:]
        for row in rows {
            let kept = row.threads.filter { $0.inInbox && !busy.contains($0.id) && !$0.messages.contains { $0.has("STARRED") } }
            for (side, threads) in Dictionary(grouping: kept, by: shelf(of:)) where side != .people {
                // Le même expéditeur peut envoyer une facture et une publicité : chacune dans sa partie.
                if let part = threads.count == row.threads.count ? row : regrouped(threads) { sides[side, default: []].append(part) }
            }
        }
        var next = Clutter()
        next.groups = [.newsletters, .promotions, .social, .news].compactMap { side in sides[side].map { .init(shelf: side, rows: $0) } }
        next.more = more
        return next
    }
    /// Archive ce qui est choisi, et rien d'autre de ces expéditeurs.
    public func clear(_ rows: [Conversation]) { archive(rows.flatMap(\.threads).compactMap { summaries[$0.id] }) }

    /// Comment ne plus rien recevoir de cet expéditeur. `nil` : ses derniers envois ne proposent rien. Gmail n'a pas répondu : une erreur, on peut réessayer.
    public func unsubscribing(from row: Conversation) async throws -> Unsubscribe? {
        // Le dernier envoi suffit presque toujours. Une confirmation de commande au milieu des publicités n'a pas de lien.
        let recent = row.threads.flatMap(\.messages).filter { !mine.wrote($0) }.sorted { $0.date > $1.date }.prefix(3).map(\.id)
        var trouble: (any Error)?
        for id in recent {
            do { if let found = try await loader.messages([id], .action).first?.unsubscribe { return found } } catch { trouble = error }
        }
        if let trouble { throw trouble }
        return nil
    }

    /* --- Repartir à neuf --- */

    /// Compte ce qui partirait, et trouve ce qui doit rester. Ne change rien.
    public func measure(_ age: FreshStart.Age) async throws -> FreshStart {
        // Ce qu'on vient de ranger ici doit être chez Gmail avant qu'on lui demande ce qui reste.
        if !deeds.isEmpty { push() }
        await settle()
        let edge = Int(clock().addingTimeInterval(-Double(age.rawValue) * 86_400).timeIntervalSince1970)
        async let old = api.index("in:inbox before:\(edge)", priority: .reading)
        async let unseen = api.index("in:inbox is:unread before:\(edge)", priority: .reading)
        async let lately = api.index("in:inbox after:\(edge)", priority: .reading)
        async let sent = api.index("in:sent after:\(edge)", priority: .reading)
        // L'étoile compte sur n'importe quel message du sujet, même ma réponse, même archivé.
        async let stars = api.index("is:starred", priority: .reading)
        // Un sujet où l'on vient d'écrire est vivant, même si son dernier message reçu est ancien.
        let alive = Set(try await (lately + sent).map(\.thread)), starred = Set(try await stars.map(\.thread))
        let candidates = try await old.filter { !alive.contains($0.thread) }
        let topics = Set(candidates.map(\.thread))
        let kept = topics.intersection(starred), held = topics.intersection(planned.keys).subtracting(kept)
        let (asking, unread) = try await questions(before: edge)
        let waiting = asking.intersection(topics).subtracting(kept).subtracting(held)
        let unsure = unread.intersection(topics).subtracting(kept).subtracting(held)
        let staying = kept.union(held).union(waiting).union(unsure)
        var plan = FreshStart(age: age)
        plan.messages = candidates.filter { !staying.contains($0.thread) }.map(\.id)
        plan.unseen = Array(Set(plan.messages).intersection(try await unseen.map(\.id)))
        plan.topics = topics.subtracting(staying).count
        (plan.starred, plan.planned, plan.questions, plan.unread) = (kept.count, held.count, waiting.count, unsure.count)
        return plan
    }

    /// Les sujets où quelqu'un m'a demandé quelque chose sans que je réponde. `unread` : ceux qu'on n'a pas pu lire.
    private func questions(before edge: Int) async throws -> (asking: Set<String>, unread: Set<String>) {
        let start = edge - Int(FreshStart.memory)
        let base = "in:inbox before:\(edge) after:\(start) -from:me", sides = ["promotions", "social", "updates", "forums"].map { "category:\($0)" }
        let sorted = "\(base) {\(sides.joined(separator: " "))}"
        // Gmail range parfois quelqu'un parmi les envois automatiques : une adresse personnelle, quelqu'un que j'ai remis à sa place, un sujet où j'ai déjà écrit.
        let people = personalDomains.sorted() + preferences.shelves.filter { $0.value == Shelf.people.rawValue && isEmail($0.key) }.map(\.key).sorted()
        async let plain = refs(base + sides.map { " -\($0)" }.joined()), hidden = refs("\(sorted) {\(people.map { "from:\($0)" }.joined(separator: " "))}")
        async let automatic = api.index(sorted, priority: .reading), sent = api.index("in:sent after:\(start - 365 * 86_400)", priority: .reading)
        var (list, unread) = try await plain
        let more = try await hidden, talks = Set(try await sent.map(\.thread)).intersection(try await automatic.map(\.thread)).subtracting(more.list.map(\.id)).sorted()
        list += more.list + talks.prefix(FreshStart.most).map { ThreadRef(id: $0) }
        unread.formUnion(more.rest + talks.dropFirst(FreshStart.most))
        unread.subtract(list.map(\.id))
        let settled = preferences.settled[me.email] ?? [:]
        var runs: [String: [MessageMeta]] = [:]
        for thread in try await loader.read(list, .reading) {
            let messages = thread.messages.filter { isShown($0, in: "ALL") }
            let who = Conversations.identify(messages, mine: mine)
            guard who.kind != .me, who.kind != .channel, Shelf.of(messages, who: who, mine: mine, choices: preferences.shelves) == .people else { continue }
            let run = messages.reversed().prefix { !mine.wrote($0) && settled[$0.id] == nil }.prefix(Ask.reach)
            if !run.isEmpty { runs[thread.id] = Array(run) }
        }
        // L'extrait suffit souvent, et ne coûte rien.
        var asking = Set(runs.filter { $0.value.contains { Ask.find($0.snippet) != nil } }.keys)
        let left = runs.filter { !asking.contains($0.key) }
        let ids = left.values.joined().map(\.id).filter { asks[$0] == nil || guessed.contains($0) }
        let read = Dictionary(try await loader.messages(ids, .reading).map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        read.values.forEach(learn)
        for (thread, run) in left {
            if run.contains(where: { asks[$0.id]?.isEmpty == false }) { asking.insert(thread) }
            else if run.contains(where: { asks[$0.id] == nil }) { unread.insert(thread) }
        }
        return (asking, unread)
    }

    /// `rest` : la liste s'arrête là, pas Inbox. Dans le doute, la suite reste.
    private func refs(_ query: String) async throws -> (list: [ThreadRef], rest: Set<String>) {
        let page = try await api.threads(q: query, max: FreshStart.most, priority: .reading)
        guard page.next != nil else { return (page.threads, []) }
        return (page.threads, Set(try await api.index(query, priority: .reading).map(\.thread)).subtracting(page.threads.map(\.id)))
    }

    /// Tout part dans Archives. S'annule sur le moment, et encore pendant quatre semaines.
    public func start(_ plan: FreshStart) {
        guard !plan.messages.isEmpty, !isClosed else { return }
        (sorting, selection) = (nil, [])
        change(messages: plan.messages, remove: plan.unseen.isEmpty ? ["INBOX"] : ["INBOX", "UNREAD"])
        // Deux fois de suite : la première reste rattrapable avec la seconde.
        let before = freshRecord
        let record = FreshRecord(messages: ((before?.messages ?? []) + plan.messages).unique, unseen: ((before?.unseen ?? []) + plan.unseen).unique, topics: (before?.topics ?? 0) + plan.topics, at: clock())
        remember(record)
        show(plan.topics == 1 ? "1 sujet archivé" : "\(plan.topics) sujets archivés", seconds: 12) { [weak self] in
            self?.putBack(plan.messages, unseen: plan.unseen)
            self?.remember(before)
        }
        reloadInbox()
    }
    /// Inbox a pu se relire entre-temps, sans eux : ceux qu'on connaît y retournent tout de suite, Gmail complète ensuite.
    private func putBack(_ ids: [String], unseen: [String]) {
        change(messages: ids, add: ["INBOX"])
        if !unseen.isEmpty { change(messages: unseen, add: ["UNREAD"]) }
        let back = Set(ids)
        reloadInbox()
        place(summaries.values.filter { $0.messages.contains { back.contains($0.id) } })
    }
    /// Les pages suivantes d'Inbox ne sont plus les mêmes : sans les redemander, elle semblerait encore pleine.
    private func reloadInbox() {
        // Une lecture partie avant ce geste ne dit plus la vérité.
        drop(reading: ListKey(view: Folder.inbox.rawValue))
        Task {
            await settle()
            if deeds.isEmpty, !isOffline, !isClosed { await reload(ListKey(view: Folder.inbox.rawValue)) }
        }
    }
    private func remember(_ record: FreshRecord?) {
        freshRecord = record
        save { await $0.setState(record, "fresh") }
    }
    /// Relit ce qu'on pourrait encore remettre.
    public func recallFresh() async {
        guard freshRecord == nil, let known = await library.state(FreshRecord?.self, "fresh") ?? nil, freshRecord == nil else { return }
        if clock().timeIntervalSince(known.at) < FreshRecord.life { freshRecord = known } else { remember(nil) }
    }
    /// Remet tout dans Inbox, sauf ce qu'on a jeté depuis.
    public func restoreFresh() async {
        guard let record = freshRecord else { return }
        do {
            if !deeds.isEmpty { push() }
            await settle()
            var gone: Set<String> = []
            for folder in ["trash", "spam"] { gone.formUnion(try await api.index("in:\(folder)", priority: .action).map(\.id)) }
            guard freshRecord == record, !isClosed else { return }
            let ids = record.messages.filter { !gone.contains($0) }, unseen = (record.unseen ?? []).filter { !gone.contains($0) }
            putBack(ids, unseen: unseen)
            remember(nil)
            show(record.topics == 1 ? "1 sujet remis dans Inbox" : "\(record.topics) sujets remis dans Inbox") { [weak self] in
                self?.change(messages: ids, remove: ["INBOX"])
                // Un ménage d'une ancienne version laissait le reste non lu : il le redevient aussi.
                if !unseen.isEmpty { self?.change(messages: unseen, remove: ["UNREAD"]) }
                self?.remember(record)
                self?.reloadInbox()
            }
        } catch { showError(error) }
    }
}
