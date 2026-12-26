import Foundation

/// Mettre une discussion de côté, et la voir revenir. Rien n'est écrit chez Gmail tant qu'elle dort :
/// sur le téléphone, elle n'a pas bougé, et rien ne peut se perdre.
extension Mailbox {
    public internal(set) var reminders: [Reminder] {
        get { preferences.reminders[me.email] ?? [] }
        set { preferences.reminders[me.email] = newValue.isEmpty ? nil : newValue }
    }
    public func reminder(for conversation: Conversation) -> Reminder? { conversation.threads.lazy.compactMap { self.reminded[$0.id] }.first }
    /// Les discussions qui ont un rappel, à venir ou revenu.
    public var reminderCount: Int { Set(reminded.values).count }
    /// Ceux qui dorment encore.
    public var pendingReminders: [Reminder] { reminders.filter { !$0.landed } }

    /// Les sujets qu'un rappel emporte : ceux de la ligne, ou celui du dernier message quand la discussion n'est pas dans la liste.
    /// Si elle a déjà un rappel, c'est lui qu'on change : ses sujets en font toujours partie.
    public func remindable(_ conversation: Conversation) -> [ThreadSummary] {
        let rows = scope(conversation), ids = Set(rows.map(\.id))
        if let one = reminder(for: conversation) {
            let own = one.threads.compactMap { summaries[$0] }
            return ids.isDisjoint(with: one.threads) ? own : rows + own.filter { !ids.contains($0.id) }
        }
        return rows.isEmpty ? conversation.threads.filter { $0.id == conversation.last.threadId } : rows
    }
    /// De quoi l'annoncer : la discussion, avec qui, et à quel sujet.
    public func subject(of reminder: Reminder) -> Conversation? {
        Conversations.group(reminder.threads.compactMap { summaries[$0] }, mine: mine, grouping: preferences.grouping, view: "ALL", knows: knows).first
    }
    /// Le dernier mot est de moi : c'est une réponse que j'attends. Un emoji posé sur un message n'en demande pas.
    public func isWaiting(_ conversation: Conversation) -> Bool {
        let last = conversation.last
        guard conversation.kind != .me, mine.wrote(last) else { return false }
        return !(reactions[last.id] ?? (bodies[last.id]?.reaction != nil))
    }

    /* --- Poser et retirer --- */

    /// `only` : les sujets choisis d'avance, là où la liste affichée n'est pas celle qu'on regarde.
    public func remind(_ list: [Conversation], at due: Date, unlessAnswered: Bool = false, only: [ThreadSummary]? = nil) {
        guard !isElsewhere else { return }
        let made = clock()
        let next = list.compactMap { row -> Reminder? in
            let threads = only ?? remindable(row)
            guard !threads.isEmpty else { return nil }
            let ids = Set(threads.map(\.id))
            // Changer la date d'un rappel qui dort n'est pas repousser une fois de plus.
            let times = reminders.filter { !ids.isDisjoint(with: $0.threads) }.map { $0.postponed + ($0.landed ? 1 : 0) }.max()
            return Reminder(threads: threads.map(\.id), known: Set(threads.flatMap(\.messages).map(\.id)), made: made, due: due, unlessAnswered: unlessAnswered && isWaiting(row), times: times ?? 1)
        }
        guard !next.isEmpty else { return }
        let taken = Set(next.flatMap(\.threads))
        let old = reminders.filter { !taken.isDisjoint(with: $0.threads) }
        // Dans le carnet, la personne reste ouverte : c'est tout l'échange qu'on regarde.
        if !isDirectory { leave(Set(list.map(\.key)), as: .later) }
        reminders = reminders.filter { taken.isDisjoint(with: $0.threads) } + next
        rebuild()
        let when = Dates.moment(due, now: made)
        show(next.count > 1 ? "\(next.count) discussions reviendront \(when)" : "Reviendra \(when)" + (next[0].unlessAnswered ? ", sauf réponse" : "")) { [weak self] in
            self?.swap(next, for: old)
        }
    }
    /// Annule un rappel à venir, ou en termine un qui est revenu.
    public func finish(_ reminder: Reminder) {
        let undo = conclude([reminder])
        show(reminder.landed ? "Rappel terminé" : "Rappel annulé", undo: undo)
    }
    /// Ranger une discussion, c'est en avoir fini avec son rappel. Rend de quoi le remettre.
    func dropReminders(_ threads: [ThreadSummary]) -> () -> Void {
        let ids = Set(threads.map(\.id)), gone = reminders.filter { !ids.isDisjoint(with: $0.threads) }
        return gone.isEmpty ? {} : conclude(gone)
    }
    /// Un rappel revenu puis terminé l'est aussi pour l'accueil : sa question n'y reparaît pas sous un autre titre.
    private func conclude(_ gone: [Reminder]) -> () -> Void {
        let all = wholes()
        let words = gone.filter(\.landed).compactMap { one in
            subject(of: one).flatMap { (all[$0.key] ?? $0).threads.flatMap(\.messages).filter { isShown($0, in: "ALL") }.max { $0.date < $1.date }?.id }
        }
        words.forEach { mark($0, settled: true) }
        swap(gone, for: [])
        return { [weak self] in
            words.forEach { self?.mark($0, settled: false) }
            self?.swap([], for: gone)
        }
    }
    private func swap(_ gone: [Reminder], for back: [Reminder]) {
        let ids = Set(gone.map(\.id)), taken = Set(back.flatMap(\.threads))
        reminders = reminders.filter { !ids.contains($0.id) && taken.isDisjoint(with: $0.threads) } + back
        rebuild()
    }

    /* --- Ce qui change en attendant --- */

    private func fresh(_ reminder: Reminder, in thread: ThreadSummary) -> [MessageMeta] {
        thread.messages.filter { !reminder.known.contains($0.id) && isShown($0, in: "ALL") }
    }
    /// Les sujets qui dorment, et ceux qui sont revenus. Un message reçu entre-temps réveille le sien tout de suite.
    func sleepers() -> (asleep: Set<String>, raised: Set<String>) {
        var (asleep, raised): (Set<String>, Set<String>) = ([], [])
        for one in reminders {
            if one.landed { raised.formUnion(one.threads); continue }
            for id in one.threads where summaries[id].map({ fresh(one, in: $0).contains { !mine.wrote($0) } }) != true { asleep.insert(id) }
        }
        return (asleep, raised)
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
    /// Retire ceux qui n'ont plus lieu d'être : la relance a eu sa réponse, le rappel revenu a été traité.
    func tidyReminders() {
        let all = reminders
        guard !all.isEmpty else { return }
        let left = all.filter { one in
            if !one.landed { return !one.unlessAnswered || !isAnswered(one) }
            let known = one.threads.compactMap { summaries[$0] }
            // Plus rien à cette adresse : supprimée pour de bon, ou pas encore relue.
            if known.isEmpty { return !areRemindersRead }
            // Archivée ou jetée, ici ou sur le téléphone. Ou bien l'échange a repris.
            return (known.contains(where: \.inInbox) || blind[one.id] != nil) && !written(since: one) { _ in true }
        }
        if left != all { reminders = left }
    }
    /// Ouvrir la discussion suffit pour que le Dock cesse de la compter.
    func seeReminder() {
        guard isActive, let current else { return }
        let here = Set(current.threads.map(\.id))
        let all = reminders.map { one in
            var one = one
            if one.landed, !here.isDisjoint(with: one.threads) { one.seen = true }
            return one
        }
        guard all != reminders else { return }
        reminders = all
        rebuild()
    }

    /* --- L'heure est venue --- */

    /// Ramène ce dont c'est l'heure. Une relance vérifie d'abord chez Gmail que personne n'a répondu.
    public func landReminders() async {
        guard !isLanding, !isClosed else { return }
        isLanding = true
        defer { isLanding = false }
        let isSure = await rereadReminders() || (areRemindersRead && isUpToDate)
        for one in reminders where !one.landed && one.due <= clock() {
            guard await isReady(one), !isClosed, reminders.contains(where: { $0.id == one.id }) else { continue }
            let threads = one.threads.compactMap { summaries[$0] }.filter { belongs($0, to: "ALL") }
            // Supprimée pour de bon, jetée ou déjà répondue : plus rien à rappeler.
            guard !threads.isEmpty, !one.unlessAnswered || !isAnswered(one) else { reminders.removeAll { $0.id == one.id }; rebuild(); continue }
            let away = threads.filter { !$0.inInbox }
            if !away.isEmpty {
                // Tant que Google n'a pas confirmé à qui est cette boîte, on n'y écrit pas : ce sera au prochain passage.
                guard isConfirmed else { continue }
                change(threads: away, add: ["INBOX"])
            }
            // Ce changement a pu en retirer un autre : sa place se cherche maintenant, pas avant.
            guard let at = reminders.firstIndex(where: { $0.id == one.id }) else { continue }
            if !isSure { blind[one.id] = one }
            // `made` sert maintenant de repère : ce qui s'écrit après le retour le termine.
            (reminders[at].landed, reminders[at].made, reminders[at].known) = (true, clock(), Set(threads.flatMap(\.messages).map(\.id)))
            rebuild()
        }
    }
    /// Pli était fermé, ou la synchro a perdu le fil : ces sujets ont pu bouger sur le téléphone. Vrai : on vient de les relire.
    private func rereadReminders() async -> Bool {
        guard isConfirmed, !areRemindersRead || !blind.isEmpty else { return false }
        let ids = reminders.flatMap(\.threads).unique, started = epoch
        guard let read = ids.isEmpty ? [] : try? await loader.summaries(ids, .background), !isClosed else { return false }
        areRemindersRead = true
        receive(read, since: started)
        let gone = Set(ids).subtracting(read.map(\.id)).sorted()
        // Revenu sans réseau alors qu'on l'avait archivé ailleurs : il revient de nouveau, pour de bon cette fois.
        reminders = reminders.map { one in
            guard one.landed, let before = blind[one.id], !one.threads.contains(where: { summaries[$0]?.inInbox == true }) else { return one }
            return before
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

    /* --- La liste --- */

    func recallReminders() async {
        let ids = reminders.flatMap(\.threads)
        if !ids.isEmpty { meet(await library.take(ThreadSummary.self, from: .summaries, ids).values) }
    }
    func loadReminders(_ key: ListKey) async {
        await recallReminders()
        let (missing, started) = (reminders.flatMap(\.threads).filter { summaries[$0] == nil }, epoch)
        if !missing.isEmpty, let read = try? await loader.summaries(missing, .reading) { receive(read, since: started) }
        guard !isClosed else { return }
        lists[key, default: Listing()].status = .ready
        lists[key]?.readAt = Date()
        rebuild()
    }
}
