import Foundation

/// Les groupes de la liste « À faire », dans l'ordre de l'écran.
public enum TodoGroup: CaseIterable, Sendable {
    case late, today, undated, later
    public var title: String { switch self { case .late: "En retard"; case .today: "Aujourd’hui"; case .undated: "Sans date"; case .later: "Plus tard" } }
}

/// Ce que mes e-mails me demandent de faire. La liste vit sur ce Mac : dans Gmail, le message est archivé, ou rien ne change.
extension Mailbox {
    public internal(set) var todos: [Todo] {
        get { preferences.todos[me.email] ?? [] }
        set { preferences.todos[me.email] = newValue.isEmpty ? nil : newValue; matchSoon() }
    }
    /// Ce qui se fait maintenant : ce qui presse, puis ce qui n'a pas de date, du plus récent au plus ancien.
    public var dueTodos: [Todo] { lined { !isLater($0) } }
    /// À partir de demain.
    public var laterTodos: [Todo] { lined(isLater) }
    /// Les sujets sortis d'Inbox pour y revenir un autre jour. Ils gardent leur « non lu ».
    var returning: Set<String> { Set(pendingTodos.compactMap(\.reminder).flatMap(\.threads)) }
    public var openTodos: [Todo] { dueTodos + laterTodos }
    /// La liste, jour par jour. Un groupe vide ne se montre pas.
    public var todoGroups: [(when: TodoGroup, todos: [Todo])] {
        let all = Dictionary(grouping: openTodos, by: group)
        return TodoGroup.allCases.compactMap { when in all[when].map { (when, $0) } }
    }
    func group(_ todo: Todo) -> TodoGroup { isLater(todo) ? .later : todo.moment == nil ? .undated : isLate(todo) ? .late : .today }
    /// Les échéances les plus proches, en retard d'abord. Ce qui n'a pas de date complète. L'accueil montre à part les messages sans réponse.
    public var urgentTodos: [Todo] { let chased = Set(home.chases.compactMap(\.todo?.id)); return Array(lined { !chased.contains($0.id) }.prefix(3)) }
    func lined(_ test: (Todo) -> Bool) -> [Todo] {
        todos.filter { $0.done == nil && test($0) }.sorted {
            ($0.moment ?? .distantFuture, -$0.made.timeIntervalSince1970, $0.id.uuidString) < ($1.moment ?? .distantFuture, -$1.made.timeIntervalSince1970, $1.id.uuidString)
        }
    }
    /// Ce qui se fait ce soir est déjà à faire : « plus tard » commence demain.
    public func isLater(_ todo: Todo) -> Bool { todo.done == nil && todo.moment.map { $0 > now && !Calendar.current.isDate($0, inSameDayAs: now) } == true }
    public var doneTodos: [Todo] { todos.filter { $0.done != nil }.sorted { $0.done! > $1.done! } }
    /// Celles d'une discussion, encore à faire.
    public func todos(of conversation: Conversation) -> [Todo] {
        let ids = Set(conversation.threads.map(\.id))
        return openTodos.filter { ids.contains($0.thread) || $0.reminder.map { !ids.isDisjoint(with: $0.threads) } == true }
    }
    /// La plus pressée d'entre elles, pour la ligne d'une liste.
    public func todo(of conversation: Conversation) -> Todo? { conversation.threads.lazy.compactMap { self.planned[$0.id] }.first }
    public func isLate(_ todo: Todo) -> Bool { todo.done == nil && todo.moment.map { $0 < Calendar.current.startOfDay(for: now) } == true }
    /// J'ai écrit dans ce sujet depuis : c'est peut-être fait.
    public func isAnswered(_ todo: Todo) -> Bool { answeredTodos.contains(todo.id) }
    func hasReply(_ todo: Todo) -> Bool {
        guard todo.done == nil, !todo.isFree else { return false }
        let since = todo.heard ?? todo.made
        // Dès l'envoi, sans attendre que Gmail l'ait pris.
        return summaries[todo.thread]?.messages.contains { $0.date > since && mine.wrote($0) && isShown($0, in: "ALL") } == true
            || outbox.contains { $0.createdAt > since && answeredThread($0) == todo.thread }
    }

    /* --- Proposer --- */

    /// De quoi remplir la carte : ce que le message demande, avant quand, et ce qui quittera Inbox.
    public struct TodoDraft: Sendable {
        public var title: String
        /// Le moment où l'e-mail reviendrait.
        public var due: Date?
        public var message: MessageMeta
        public var who: String
        public var threads: [ThreadSummary]
        /// Le dernier mot est de moi : c'est leur réponse que j'attends.
        public var waits: Bool
        /// Jugé sur l'extrait : le message n'est pas encore sur ce Mac.
        public var isGuess: Bool
    }
    /// `message` : celui qu'on a montré du doigt. Sinon la dernière demande depuis que j'ai parlé.
    /// `only` : les sujets visés, quand ce n'est pas la liste affichée qui les dit.
    public func draftTodo(_ conversation: Conversation, message: MessageMeta? = nil, only: [ThreadSummary]? = nil) -> TodoDraft {
        let picked = message ?? wanted(in: conversation), rows = scope(conversation)
        // Montré du doigt, ou hors de la liste : un seul sujet.
        let threads = message == nil && !(only ?? rows).isEmpty ? only ?? rows : conversation.threads.filter { $0.id == picked.threadId }
        let (said, isGuess) = said(in: picked)
        let isPerson = conversation.kind == .person && !conversation.isService, waits = mine.wrote(picked) && isWaiting(conversation)
        let from = mine.wrote(picked) ? conversation.people.first ?? picked.from : picked.from
        let name = conversation.kind == .group && mine.wrote(picked) ? conversation.title : isPerson || conversation.kind == .group ? firstName(from) : displayName(from)
        let subject = stripSubjectPrefix(picked.subject)
        return TodoDraft(title: waits ? TodoTitle.chase(conversation.title, subject: subject) : TodoTitle.suggest(said, who: name, subject: subject),
                         due: said.flatMap { Due.find($0, sent: picked.date, now: clock()) }.flatMap { ReminderTime.on($0, now: clock()) },
                         message: picked, who: conversation.title, threads: threads, waits: waits, isGuess: isGuess)
    }
    /// Le même, une fois le message lu. `nil` : Gmail ne répond pas, ou il n'y a rien de mieux à dire.
    public func rereadTodo(_ draft: TodoDraft, _ conversation: Conversation, only: [ThreadSummary]? = nil) async -> TodoDraft? {
        guard draft.isGuess, let message = try? await loader.messages([draft.message.id], .action).first, !isClosed else { return nil }
        learn(message)
        var next = draftTodo(conversation, message: draft.message, only: only)
        next.threads = draft.threads
        return next
    }
    /// Une tâche déjà notée, avec son e-mail et l'endroit où il se trouve. `nil` : il n'est plus sur ce Mac.
    public func savedTodo(_ todo: Todo) -> TodoDraft? {
        guard let thread = summaries[todo.thread], let message = thread.messages.first(where: { $0.id == todo.message }) else { return nil }
        let threads = todo.reminder?.threads.compactMap { summaries[$0] } ?? []
        return TodoDraft(title: todo.title, due: todo.moment, message: message, who: todo.who, threads: threads.isEmpty ? [thread] : threads,
                         waits: todo.reminder?.unlessAnswered == true || mine.wrote(message) && subject(of: todo).map(isWaiting) == true, isGuess: false)
    }
    /// L'e-mail est arrivé chez moi, et n'est plus dans Inbox.
    public func isArchived(_ draft: TodoDraft) -> Bool {
        let messages = draft.threads.flatMap(\.messages)
        return !messages.isEmpty && !mine.wrote(draft.message) && !messages.contains { $0.has("INBOX") || $0.has("TRASH") || $0.has("SPAM") }
    }
    /// Ce qu'on me demande dans cette discussion, si on me demande quelque chose.
    public func question(in conversation: Conversation) -> String? { said(in: wanted(in: conversation)).text }
    /// Ma propre phrase demande quelque chose aux autres : elle ne dit pas ce que j'ai à faire.
    private func said(in message: MessageMeta) -> (text: String?, isGuess: Bool) {
        let known = asks[message.id].flatMap { guessed.contains(message.id) ? nil : $0 } ?? bodies[message.id].map(asked)
        let text = mine.wrote(message) ? nil : known ?? Ask.find(message.snippet)
        return (text?.isEmpty == false ? text : nil, known == nil)
    }
    /// Les échanges déjà chargés suffisent à savoir si j'écris à cette personne : celui-ci en fait partie.
    func asked(in message: Message) -> String {
        Ask.asked(in: message, text: own(message)) { summaries.values.contains { $0.messages.contains { mine.wrote($0) && ($0.to + $0.cc).contains { $0.email == message.from.email } } } }
    }
    /// Ce que cette personne a écrit elle-même : ma phrase, recopiée sous sa réponse, n'est pas une demande qu'elle me fait.
    func own(_ message: Message) -> String {
        Reader.own(Reader.plain(message), before: before(message.meta))
    }
    /// Le début des messages des autres, juste avant celui-ci : de quoi reconnaître une copie que rien ne marque.
    private func before(_ message: MessageMeta) -> [String] {
        let before = summaries[message.threadId]?.messages.filter { $0.id != message.id && $0.date < message.date && $0.from.email != message.from.email } ?? []
        return before.suffix(6).map(\.snippet)
    }
    private func wanted(in conversation: Conversation) -> MessageMeta {
        let all = conversation.threads.flatMap(\.messages).filter { isShown($0, in: "ALL") }.sorted { $0.date > $1.date }
        let run = all.prefix { !mine.wrote($0) }.prefix(Ask.reach)
        return run.first { asks[$0.id].map { !$0.isEmpty } ?? bodies[$0.id].map { !asked(in: $0).isEmpty } ?? (Ask.find($0.snippet) != nil) } ?? run.first ?? conversation.last
    }

    /* --- Ajouter --- */

    @discardableResult public func addTodo(_ draft: TodoDraft, title: String, due: Date?, unlessAnswered: Bool = false, archives: Bool = true) -> Todo? {
        addTodos([draft], title: title, due: due, unlessAnswered: unlessAnswered, archives: archives).first
    }
    /// Chaque demande devient une tâche, et son e-mail quitte Inbox, ou y reste (`archives`). Une date à venir l'y ramènera. « Annuler » défait le tout.
    /// Déjà notée, elle est seulement mise à jour. Sans `title`, chacune garde celui que Pli propose.
    @discardableResult public func addTodos(_ drafts: [TodoDraft], title: String? = nil, due: Date?, unlessAnswered: Bool = false, archives: Bool = true) -> [Todo] {
        guard !isElsewhere else { return [] }
        let now = clock(), old = todos
        var (next, threads, news): ([Todo], [String], Int) = ([], [], 0)
        for draft in drafts {
            let known = old.first { $0.message == draft.message.id && $0.done == nil }
            let text = (title ?? known?.title ?? draft.title).trimmed
            guard !text.isEmpty else { continue }
            if known == nil { news += 1 }
            var todo = known ?? Todo(title: text, message: draft.message.id, thread: draft.message.threadId, who: draft.who, made: now)
            // Ce qu'elle devait ramener revient toujours avec elle.
            let own = (draft.threads.map(\.id) + (known?.reminder?.threads ?? [])).unique
            todo.title = text
            // Plusieurs d'un coup, sans date : celles qui en ont une la gardent.
            if title != nil || due != nil || known == nil { todo.plan(due, own.compactMap { summaries[$0] }, unlessAnswered: unlessAnswered && draft.waits, now: now) }
            // Un autre jour : ce n'est donc pas fini, même si j'ai répondu.
            if let known, todo.moment != known.moment { todo.heard = now }
            // Revenu, et rangé d'ici sans autre date : la tâche reste, son e-mail n'a plus à revenir. Sinon, l'archiver la cocherait.
            if archives, todo.reminder?.landed == true { todo.reminder = nil }
            next.append(todo)
            threads += own
        }
        guard !next.isEmpty else { return [] }
        let ids = Set(next.map(\.id)), before = old.filter { ids.contains($0.id) }
        todos = old.filter { !ids.contains($0.id) } + next
        let here = threads.unique.compactMap { summaries[$0] }.filter(\.inInbox), goes = Set(here.map(\.id))
        // Dans le carnet et la liste « À faire », la discussion reste ouverte : c'est elle qu'on regarde.
        var passed: String?
        if !isDirectory, !isTodoList {
            let rows = shown.filter { row in selection.contains(row.key) && row.threads.contains { goes.contains($0.id) } && Set(scope(row).map(\.id)).isSubset(of: goes) }
            // Pendant le tri, la laisser dans Inbox, c'est aussi l'avoir vue : la suivante arrive. Un titre corrigé n'y suffit pas.
            let isPlanned = next.contains { one in !before.contains { $0.id == one.id && $0.moment == one.moment } }
            if archives { if !rows.isEmpty { leave(Set(rows.map(\.key)), as: .todo) } } else if isPlanned, let at = sorting?.at, rows.contains(where: { $0.key == at }) { passed = at; passSorting() }
        }
        // L'accueil ne redemande pas ce qui est déjà noté.
        let marked = next.map(\.message).filter { preferences.settled[me.email]?[$0] == nil }
        marked.forEach { mark($0, settled: true) }
        let unshelve = archives ? shelve(here) : nil
        rebuild()
        // Rouverte et refermée telle quelle : rien à annoncer.
        if before == next, unshelve == nil, passed == nil { return next }
        show(told(next, news: news, archived: unshelve != nil)) { [weak self] in
            guard let self else { return }
            // Une copie a pu naître ou changer entre-temps : on repart de ce qu'elle dit maintenant.
            let now = todos.filter { ids.contains($0.id) }
            now.filter { one in !before.contains { $0.id == one.id } }.forEach(tear)
            todos = todos.filter { !ids.contains($0.id) } + before.map { one in var back = one; back.copy = now.first { $0.id == one.id }?.copy; return back }
            marked.forEach { mark($0, settled: false) }
            unshelve?()
            rebuild()
            if let passed { unpassSorting(passed) }
        }
        return next
    }
    /// Une tâche que j'écris moi-même, sans e-mail. Une date à venir l'annonce à cette heure-là.
    /// `known` : elle est déjà dans la liste, on la corrige. `nil` : rien d'écrit, ou elle n'est plus à faire.
    /// `repeats` : sa cadence, ou `.some(nil)` pour l'arrêter. Absent, elle garde la sienne. Sans date, il n'y en a plus.
    @discardableResult public func writeTodo(_ known: Todo? = nil, title: String, due: Date?, repeats: Cadence?? = nil) -> Todo? {
        let text = title.trimmed, before = known.flatMap { one in todos.first { $0.id == one.id && $0.done == nil && $0.isFree } }
        guard !text.isEmpty, known == nil || before != nil else { return nil }
        var todo = before ?? Todo(title: text, message: "", thread: "", who: "", made: clock())
        todo.title = text
        todo.plan(due, now: clock())
        todo.repeats = due == nil ? nil : repeats ?? todo.repeats
        guard todo != before else { return todo }
        todos = todos.filter { $0.id != todo.id } + [todo]
        rebuild()
        show(told([todo], news: before == nil ? 1 : 0, archived: false)) { [weak self] in
            guard let self, let now = todos.first(where: { $0.id == todo.id }) else { return }
            if before == nil { tear(now) }
            // Sa copie a pu naître ou changer entre-temps.
            todos = todos.filter { $0.id != todo.id } + [before].compactMap { one in var back = one; back?.copy = now.copy; return back }
            rebuild()
        }
        return todo
    }
    private func told(_ list: [Todo], news: Int, archived: Bool) -> String {
        let one = list[0].reminder.flatMap { $0.landed ? nil : $0 }.map { Dates.moment($0.due, now: clock()) + ($0.unlessAnswered ? ", sauf réponse" : "") }
        guard list.count == 1 else {
            let what = one.map { "à faire \($0)" }
            return archived ? "\(list.count) discussions archivées, \(what ?? "ajoutées à ta liste")" : what.map { "\(list.count) discussions \($0)" } ?? "\(list.count) tâches dans ta liste"
        }
        let what = one.map { "à faire \($0)" } ?? (news > 0 ? "ajouté à ta liste" : "tâche enregistrée")
        return archived ? "Archivé, \(what)" : what.prefix(1).uppercased() + what.dropFirst()
    }

    /* --- Cocher, changer, retirer --- */

    /// Les sujets que ramène cette tâche, tels qu'on les connaît.
    func held(_ todo: Todo) -> [ThreadSummary] { (todo.reminder?.threads ?? todo.origin).compactMap { summaries[$0] } }
    public func check(_ todo: Todo, _ on: Bool = true) {
        if on, turn(todo) { return }
        guard edit(todo.id, { $0.set(done: on ? self.clock() : nil, self.held(todo), now: self.clock()) }), on else { return }
        show("C’est fait") { [weak self] in self?.edit(todo.id) { $0.done = nil } }
    }
    /// « Pas encore » : la réponse est partie, la tâche reste.
    public func keep(_ todo: Todo) { edit(todo.id) { $0.heard = self.clock() } }
    /// Dit pendant que la réponse partait : son arrivée ne repose pas la question.
    func stillOpen(_ thread: String, since start: Date, until end: Date) {
        for todo in todos where todo.thread == thread { if let heard = todo.heard, heard >= start, heard < end { edit(todo.id) { $0.heard = end } } }
    }
    /// Quand son e-mail n'est plus sur ce Mac : `addTodo` fait le reste du temps.
    public func change(_ todo: Todo, title: String, due: Date?, unlessAnswered: Bool = false) {
        let text = title.trimmed
        edit(todo.id) {
            if !text.isEmpty { $0.title = text }
            let old = $0.moment
            $0.plan(due, unlessAnswered: unlessAnswered, now: self.clock())
            if $0.moment != old { $0.heard = self.clock() }
        }
    }
    /// Un autre jour pour une tâche déjà notée : son e-mail quitte Inbox s'il y est, et revient ce jour-là.
    public func replan(_ todo: Todo, _ moment: Date) {
        // Cochée ou renommée dans Rappels pendant que la carte était ouverte : c'est elle qui fait foi.
        guard let todo = todos.first(where: { $0.id == todo.id && $0.done == nil }) else { return }
        if todo.isFree { writeTodo(todo, title: todo.title, due: moment); return }
        guard !isElsewhere, let draft = savedTodo(todo) else { return change(todo, title: todo.title, due: moment, unlessAnswered: todo.reminder?.unlessAnswered == true) }
        addTodo(draft, title: todo.title, due: moment, unlessAnswered: todo.reminder?.unlessAnswered ?? draft.waits)
    }
    public func remove(_ todo: Todo) {
        guard todos.contains(where: { $0.id == todo.id }) else { return }
        let back = erase(todo)
        rebuild()
        show("Tâche supprimée", undo: back)
    }
    /// L'efface sans rien annoncer. Rend de quoi la remettre à sa place.
    func erase(_ todo: Todo) -> () -> Void {
        guard let at = todos.firstIndex(where: { $0.id == todo.id }) else { return {} }
        let gone = todos[at]
        tear(gone)
        todos.remove(at: at)
        return { [weak self] in
            guard let self, !todos.contains(where: { $0.id == gone.id }) else { return }
            todos.insert(untorn(gone), at: min(at, todos.count))
            rebuild()
        }
    }
    @discardableResult func edit(_ id: UUID, _ change: (inout Todo) -> Void) -> Bool {
        guard let at = todos.firstIndex(where: { $0.id == id }) else { return false }
        var next = todos[at]
        change(&next)
        guard next != todos[at] else { return false }
        todos[at] = next
        rebuild()
        return true
    }
    /// Les tâches faites restent un mois, le temps d'y revenir.
    func tidyTodos() {
        let old = clock().addingTimeInterval(-30 * 86_400)
        if todos.contains(where: { $0.done.map { $0 < old } == true }) { todos.removeAll { $0.done.map { $0 < old } == true } }
    }

    /* --- Y revenir --- */

    public var isTodoList: Bool { view == Folder.todos.rawValue && !isSearching }

    /// Ouvre la discussion au message qui la demande, même archivé, même déjà ouverte ailleurs.
    public func open(_ todo: Todo) {
        todoTask?.cancel()
        // Aucun e-mail à montrer : la discussion d'une autre tâche ne doit pas rester à côté.
        if todo.isFree, isTodoList { close() }
        if isTodoList { pickedTodo = todo.id }
        guard !todo.isFree else { return }
        todoTask = Task {
            guard let key = await place(of: todo.thread), !Task.isCancelled, !isTodoList || pickedTodo == todo.id else { return }
            guard aim(key, todo.thread, todo.message) else { return }
            // La réponse part dans ce sujet, sauf si on en a déjà commencé une.
            if replies[key] == nil, replyText(key).isEmpty, topic(key)?.id != todo.thread { replies[key, default: Reply()].topic = .thread(todo.thread) }
        }
    }
    /// Faux si la discussion était déjà ouverte : il n'y avait qu'à s'y déplacer.
    private func aim(_ key: String, _ thread: String, _ message: String) -> Bool {
        if openKey == key { onGo?(thread, message); return false }
        turn(to: thread)
        foresee(thread, in: key)
        wished = message
        open(key)
        wished = nil
        return true
    }
    func stepTodo(_ offset: Int) {
        let all = openTodos + doneTodos
        let next = pickedTodo.flatMap { id in all.firstIndex { $0.id == id } }.map { $0 + offset } ?? 0
        if all.indices.contains(next) { open(all[next]) }
    }
    func loadTodos(_ key: ListKey) async {
        await recallTodos()
        let (missing, started) = (todos.flatMap(\.origin).unique.filter { summaries[$0] == nil }, epoch)
        if !missing.isEmpty, let read = try? await loader.summaries(missing, .reading) { receive(read, since: started) }
        guard !isClosed else { return }
        lists[key, default: Listing()].status = .ready
        lists[key]?.readAt = Date()
        rebuild()
    }

    func recallTodos() async {
        let ids = (todos.flatMap { $0.origin + ($0.reminder?.threads ?? []) } + (preferences.reminders[me.email] ?? []).flatMap(\.threads)).unique
        if !ids.isEmpty { meet(await library.take(ThreadSummary.self, from: .summaries, ids).values) }
        tidyTodos()
    }
    /// La discussion où se trouve son message. `nil` : il n'existe plus, ou Gmail ne répond pas.
    public func place(of thread: String) async -> String? {
        if summaries[thread] == nil { meet(await library.take(ThreadSummary.self, from: .summaries, [thread]).values) }
        if summaries[thread] == nil {
            let started = epoch
            do { receive(try await loader.summaries([thread], .action), since: started) } catch { showError(error); return nil }
        }
        guard !isClosed else { return nil }
        guard let thread = summaries[thread], belongs(thread, to: "ALL") else {
            show("Cet e-mail n’est plus dans ta boîte.", isError: true)
            return nil
        }
        return Conversations.key(of: thread, mine: mine, grouping: preferences.grouping)
    }

    /// La tâche et son échange, prêts à coller dans une IA. `nil` : l'e-mail n'existe plus ou Gmail ne répond pas, et c'est dit.
    public func brief(_ todo: Todo) async -> Brief? {
        if todo.isFree { return Brief.write(todo.title, due: todo.moment, now: clock()) }
        guard await place(of: todo.thread) != nil, let thread = summaries[todo.thread] else { return nil }
        let all = thread.messages.filter { isShown($0, in: "ALL") }.sorted { $0.date < $1.date }
        let recent = all.suffix(Brief.mostMessages), metas = all.filter { $0.id == todo.message && !recent.contains($0) } + recent
        var read = metas.compactMap { bodies[$0.id] }
        let missing = metas.map(\.id).filter { id in !read.contains { $0.id == id } }
        if !missing.isEmpty {
            do { read += try await loader.messages(missing, .action) } catch { showError(error); return nil }
        }
        guard !isClosed else { return nil }
        let texts = Dictionary(read.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let (mine, marks, now) = (mine, preferences.pieceMarks, clock()), waits = todo.reminder?.unlessAnswered == true && metas.last.map(mine.wrote) == true
        let before = Dictionary(metas.map { ($0.id, before($0)) }, uniquingKeysWith: { a, _ in a })
        // Lire de longs messages mis en page ne doit pas figer l'écran.
        return await Task.detached(priority: .userInitiated) {
            let messages = metas.compactMap { texts[$0.id] }
            let files = Dictionary(grouping: Pieces.sort(messages.flatMap(Reader.pieces), marks: marks, skipsInvitations: true).shown, by: \.file.messageId)
            let lines = messages.map { message in
                Brief.Line(who: mine.wrote(message.meta) ? "Moi" : Brief.name(displayName(message.from)), date: message.date,
                           text: message.reaction.map { "(a réagi avec \($0))" } ?? Reader.told(message, before: before[message.id] ?? []), files: files[message.id]?.map(\.file.name) ?? [])
            }
            return Brief.write(todo.title, due: todo.moment, subject: stripSubjectPrefix(messages.last?.subject ?? ""), waits: waits, lines,
                               asked: messages.firstIndex { $0.id == todo.message }, skipped: all.count - messages.count, now: now)
        }.value
    }
}
