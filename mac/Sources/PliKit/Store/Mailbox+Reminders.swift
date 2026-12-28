import Foundation

/// Faire revenir un e-mail le jour où il faut s'en occuper. La date est celle de sa tâche, et reste sur ce Mac.
extension Mailbox {
    /// Les retours prévus ou arrivés, pour ce qui reste à faire.
    var reminders: [Reminder] { todos.filter { $0.done == nil }.compactMap(\.reminder) }
    /// Les tâches dont l'e-mail n'est pas encore revenu.
    public var pendingTodos: [Todo] { todos.filter { $0.done == nil && $0.reminder?.landed == false } }
    /// La discussion d'une tâche, si elle est sur ce Mac.
    public func subject(of todo: Todo) -> Conversation? { subject(of: todo.reminder?.threads ?? [todo.thread]) }
    private func subject(of threads: [String]) -> Conversation? {
        Conversations.group(threads.compactMap { summaries[$0] }, mine: mine, grouping: preferences.grouping, view: "ALL", knows: knows).first
    }
    /// Le dernier mot est de moi : c'est une réponse que j'attends. Un emoji posé sur un message n'en demande pas.
    public func isWaiting(_ conversation: Conversation) -> Bool {
        let last = conversation.last
        guard conversation.kind != .me, mine.wrote(last) else { return false }
        return !(reactions[last.id] ?? (bodies[last.id]?.reaction != nil))
    }

    /* --- Ranger --- */

    /// Les tâches qui s'achèvent si on range ces sujets : leur e-mail était revenu, et n'a plus rien dans Inbox.
    /// Avant son retour, le ranger ne change rien : il reviendra.
    func ending(with threads: [ThreadSummary]) -> [Todo] {
        let ids = Set(threads.map(\.id))
        return todos.filter { todo in
            guard todo.done == nil, let one = todo.reminder, one.landed, !ids.isDisjoint(with: one.threads) else { return false }
            return one.threads.allSatisfy { ids.contains($0) || summaries[$0]?.inInbox != true }
        }
    }
    /// Archiver cette discussion cocherait une tâche : son e-mail est revenu pour elle, et elle attend encore.
    public func endsTodo(_ conversation: Conversation) -> Bool { !ending(with: scope(conversation).filter(\.inInbox)).isEmpty }
    /// Les coche sans rien annoncer. Rend de quoi les rouvrir telles qu'elles étaient.
    func end(_ gone: [Todo]) -> () -> Void {
        guard !gone.isEmpty else { return {} }
        let (ids, now) = (Set(gone.map(\.id)), clock())
        todos = todos.map { one in var one = one; if ids.contains(one.id) { one.done = now }; return one }
        return { [weak self] in ids.forEach { self?.edit($0) { $0.done = nil } } }
    }

    /* --- Ce qui change en attendant --- */

    private func fresh(_ reminder: Reminder, in thread: ThreadSummary) -> [MessageMeta] {
        // Posé pour une tâche venue d'ailleurs, il ne dit pas ce qui était déjà là : seule la suite compte.
        thread.messages.filter { !reminder.known.contains($0.id) && (!reminder.known.isEmpty || $0.date > reminder.made) && isShown($0, in: "ALL") }
    }
    /// Les sujets revenus, et quand. Ceux qui dorment viennent d'une ancienne version : un message reçu entre-temps les réveille.
    func sleepers() -> (asleep: Set<String>, raised: [String: Date]) {
        var (asleep, raised): (Set<String>, [String: Date]) = ([], [:])
        for one in reminders {
            if one.landed { one.threads.forEach { raised[$0] = max(raised[$0] ?? .distantPast, one.due) }; continue }
            guard one.stays != true else { continue }
            for id in one.threads where summaries[id].map({ fresh(one, in: $0).contains { !mine.wrote($0) } }) != true { asleep.insert(id) }
        }
        return (asleep.subtracting(raised.keys), raised)
    }
    /// Quelqu'un m'a répondu, dans ce sujet ou dans un autre. Un message d'absence n'est pas une réponse.
    private func isAnswered(_ reminder: Reminder) -> Bool {
        written(since: reminder) { !self.mine.wrote($0) && !$0.bulk }
    }
    private func written(since reminder: Reminder, _ test: (MessageMeta) -> Bool) -> Bool {
        let own = reminder.threads.compactMap { summaries[$0] }
        if own.contains(where: { fresh(reminder, in: $0).contains(where: test) }) { return true }
        guard let first = own.first else { return false }
        let key = Conversations.key(of: first, mine: mine, grouping: preferences.grouping)
        return summaries.values.contains { thread in
            guard let last = thread.messages.last, last.date > reminder.made, !reminder.threads.contains(thread.id) else { return false }
            return thread.messages.contains { $0.date > reminder.made && isShown($0, in: "ALL") && test($0) } && Conversations.key(of: thread, mine: mine, grouping: preferences.grouping) == key
        }
    }
    /// Ce que la boîte dit de mes tâches : la réponse est arrivée, l'e-mail revenu a été rangé, une date vient d'une autre app.
    func tidyReminders() {
        adoptReminders()
        let now = clock()
        var next = todos
        for i in next.indices where next[i].done == nil {
            guard let one = next[i].reminder else {
                // Datée ailleurs, ou par une ancienne version : son e-mail revient aussi.
                if let day = next[i].due, day > now, let at = ReminderTime.on(day, now: now) {
                    next[i].reminder = Reminder(id: next[i].id, threads: [next[i].thread], known: [], made: now, due: at, stays: true)
                }
                continue
            }
            guard one.landed else {
                if one.unlessAnswered, isAnswered(one) { next[i].done = now }
                continue
            }
            let known = one.threads.compactMap { summaries[$0] }
            // Plus rien à cette adresse : supprimé pour de bon, ou pas encore relu.
            if known.isEmpty { if areRemindersRead { next[i].done = now }; continue }
            let isHere = known.contains(where: \.inInbox) || blind[one.id] != nil, resumed = written(since: one) { _ in true }
            // Rangé ici ou sur le téléphone, ou relance partie : c'est fait. L'échange a repris : l'e-mail n'a plus à rester en haut, mais la tâche attend toujours.
            // Partagée, elle a pu être reportée sur l'autre appareil : Gmail le montre avant Rappels, qui dira seul si elle est faite.
            if !isHere, next[i].copy?.isShared == true { next[i].reminder = nil } else if !isHere || resumed && one.unlessAnswered { next[i].done = now } else if resumed { next[i].reminder = nil }
        }
        if next != todos { todos = next }
    }
    /// Une ancienne version gardait les rappels à part. Chacun devient une tâche dès que son e-mail est connu.
    private func adoptReminders() {
        guard let old = preferences.reminders[me.email] else { return }
        var (left, next): ([Reminder], [Todo]) = ([], todos)
        for one in old {
            guard let row = subject(of: one.threads) else {
                // Introuvable même chez Gmail : il n'y a plus rien à ramener.
                if !areRemindersRead { left.append(one) }
                continue
            }
            let draft = draftTodo(row)
            var todo = next.first { $0.message == draft.message.id && $0.done == nil && $0.reminder == nil }
                ?? Todo(id: one.id, title: draft.title, message: draft.message.id, thread: draft.message.threadId, who: draft.who, made: one.made)
            todo.due = Calendar.current.startOfDay(for: one.due)
            todo.reminder = one
            todo.reminder?.id = todo.id
            next = next.filter { $0.id != todo.id } + [todo]
            mark(todo.message, settled: true)
        }
        preferences.reminders[me.email] = left.isEmpty ? nil : left
        if next != todos { todos = next }
    }
    /// Ouvrir la discussion suffit pour que le Dock cesse de la compter.
    func seeReminder() {
        guard isActive, let current else { return }
        let here = Set(current.threads.map(\.id))
        let all = todos.map { todo in
            var todo = todo
            if let one = todo.reminder, one.landed, !here.isDisjoint(with: one.threads) { todo.reminder?.seen = true }
            return todo
        }
        guard all != todos else { return }
        todos = all
        rebuild()
    }

    /* --- L'heure est venue --- */

    /// Ramène ce dont c'est l'heure. Une relance vérifie d'abord chez Gmail que personne n'a répondu.
    public func landReminders() async {
        turnDay()
        guard !isLanding, !isClosed else { return }
        isLanding = true
        defer { isLanding = false }
        let isSure = await rereadReminders() || (areRemindersRead && isUpToDate)
        for todo in pendingTodos {
            func isPending(_ one: Reminder) -> Bool { !isClosed && pendingTodos.contains { $0.id == todo.id && $0.reminder == one } }
            guard let one = todo.reminder, one.due <= clock(), await isReady(one), isPending(one) else { continue }
            let threads = one.threads.compactMap { summaries[$0] }.filter { belongs($0, to: "ALL") }
            // Jeté ou supprimé pour de bon : il n'y a rien à ramener, mais la tâche reste.
            guard !threads.isEmpty else { edit(todo.id) { $0.reminder = nil }; continue }
            let away = threads.filter { !$0.inInbox }
            if !away.isEmpty {
                // Tant que Google n'a pas confirmé à qui est cette boîte, on n'y écrit pas : ce sera au prochain passage.
                guard isConfirmed else { continue }
                change(threads: away, add: ["INBOX"])
            }
            // Ce changement a pu en achever une autre, ou celle-ci.
            guard isPending(one) else { continue }
            if !isSure { blind[one.id] = one }
            // `made` sert maintenant de repère : ce qui s'écrit après le retour le termine.
            var back = one
            (back.landed, back.made, back.known) = (true, clock(), Set(threads.flatMap(\.messages).map(\.id)))
            edit(todo.id) { $0.reminder = back }
        }
    }
    /// Pli était fermé, ou la synchro a perdu le fil : ces sujets ont pu bouger sur le téléphone. Vrai : on vient de les relire.
    private func rereadReminders() async -> Bool {
        guard isConfirmed, !areRemindersRead || !blind.isEmpty else { return false }
        let ids = (reminders + (preferences.reminders[me.email] ?? [])).flatMap(\.threads).unique, started = epoch
        guard let read = ids.isEmpty ? [] : try? await loader.summaries(ids, .background), !isClosed else { return false }
        areRemindersRead = true
        receive(read, since: started)
        let gone = Set(ids).subtracting(read.map(\.id)).sorted()
        // Revenu sans réseau alors qu'on l'avait archivé ailleurs : il revient de nouveau, pour de bon cette fois.
        todos = todos.map { todo in
            guard let one = todo.reminder, one.landed, let before = blind[one.id], !one.threads.contains(where: { summaries[$0]?.inInbox == true }) else { return todo }
            var todo = todo
            todo.reminder = before
            return todo
        }
        blind = [:]
        if !gone.isEmpty { forget(gone); await library.remove(threads: gone) }
        rebuild()
        return true
    }
    /// Faux : Gmail ne répond pas, on réessaiera.
    private func isReady(_ one: Reminder) async -> Bool {
        var missing = one.threads.filter { summaries[$0] == nil }
        if !missing.isEmpty {
            meet(await library.take(ThreadSummary.self, from: .summaries, missing).values)
            missing = one.threads.filter { summaries[$0] == nil }
        }
        // Une relance ne revient que sur une certitude : ses sujets sont relus, puis tout ce que cette personne a pu écrire ailleurs.
        guard !missing.isEmpty || one.unlessAnswered else { return true }
        if one.unlessAnswered { guard isUpToDate else { return await pull() ? await isReady(one) : false } }
        let started = epoch
        do {
            receive(try await loader.summaries(one.unlessAnswered ? one.threads : missing, .background), since: started)
            if one.unlessAnswered, let first = one.threads.lazy.compactMap({ self.summaries[$0] }).first {
                try await check([Conversations.key(of: first, mine: mine, grouping: preferences.grouping)], Criteria { $0.turn = .waiting }, .background)
            }
            return true
        } catch { return false }
    }
}
