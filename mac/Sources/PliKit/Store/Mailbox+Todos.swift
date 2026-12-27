import Foundation

/// Ce que mes e-mails me demandent de faire. La liste vit sur ce Mac : dans Gmail, le message est archivé, ou rien ne change.
extension Mailbox {
    public internal(set) var todos: [Todo] {
        get { preferences.todos[me.email] ?? [] }
        set { preferences.todos[me.email] = newValue.isEmpty ? nil : newValue; matchSoon() }
    }
    /// Ce qui reste, dans l'ordre où s'y mettre : ce qui presse, puis ce qui n'a pas de date, du plus récent au plus ancien.
    public var openTodos: [Todo] {
        todos.filter { $0.done == nil }.sorted {
            ($0.due ?? .distantFuture, -$0.made.timeIntervalSince1970, $0.id.uuidString) < ($1.due ?? .distantFuture, -$1.made.timeIntervalSince1970, $1.id.uuidString)
        }
    }
    public var doneTodos: [Todo] { todos.filter { $0.done != nil }.sorted { $0.done! > $1.done! } }
    /// Celles d'une discussion, encore à faire.
    public func todos(of conversation: Conversation) -> [Todo] {
        let ids = Set(conversation.threads.map(\.id))
        return openTodos.filter { ids.contains($0.thread) }
    }
    public func isLate(_ todo: Todo) -> Bool { todo.done == nil && todo.due.map { $0 < Calendar.current.startOfDay(for: clock()) } == true }
    /// J'ai écrit dans ce sujet depuis : c'est peut-être fait.
    public func isAnswered(_ todo: Todo) -> Bool { answeredTodos.contains(todo.id) }
    func hasReply(_ todo: Todo) -> Bool {
        todo.done == nil && summaries[todo.thread]?.messages.contains { $0.date > (todo.heard ?? todo.made) && mine.wrote($0) && isShown($0, in: "ALL") } == true
    }

    /* --- Proposer --- */

    /// De quoi remplir la carte : ce que le message demande, avant quand, et ce qui quittera Inbox.
    public struct TodoDraft: Sendable {
        public var title: String
        public var due: Date?
        public var message: MessageMeta
        public var who: String
        public var threads: [ThreadSummary]
        /// Jugé sur l'extrait : le message n'est pas encore sur ce Mac.
        public var isGuess: Bool
    }
    /// `message` : celui qu'on a montré du doigt. Sinon la dernière demande depuis que j'ai parlé.
    /// `only` : les sujets visés, quand ce n'est pas la liste affichée qui les dit.
    public func draftTodo(_ conversation: Conversation, message: MessageMeta? = nil, only: [ThreadSummary]? = nil) -> TodoDraft {
        let picked = message ?? wanted(in: conversation)
        let threads = message == nil ? only ?? remindable(conversation) : conversation.threads.filter { $0.id == picked.threadId }
        let (said, isGuess) = said(in: picked)
        let isPerson = conversation.kind == .person && !conversation.isService
        let name = mine.wrote(picked) ? conversation.title : isPerson || conversation.kind == .group ? firstName(picked.from) : displayName(picked.from)
        return TodoDraft(title: TodoTitle.suggest(said, who: name, subject: stripSubjectPrefix(picked.subject)), due: said.flatMap { Due.find($0, sent: picked.date, now: clock()) },
                         message: picked, who: conversation.title, threads: threads, isGuess: isGuess)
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
        return TodoDraft(title: todo.title, due: todo.due, message: message, who: todo.who, threads: [thread], isGuess: false)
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
        let known = asks[message.id].flatMap { guessed.contains(message.id) ? nil : $0 } ?? bodies[message.id].map(ask)
        let text = mine.wrote(message) ? nil : known ?? Ask.find(message.snippet)
        return (text?.isEmpty == false ? text : nil, known == nil)
    }
    private func ask(_ message: Message) -> String { message.reaction == nil ? Ask.find(Reader.plain(message)) ?? "" : "" }
    private func wanted(in conversation: Conversation) -> MessageMeta {
        let all = conversation.threads.flatMap(\.messages).filter { isShown($0, in: "ALL") }.sorted { $0.date > $1.date }
        let run = all.prefix { !mine.wrote($0) }.prefix(Ask.reach)
        return run.first { asks[$0.id].map { !$0.isEmpty } ?? bodies[$0.id].map { !ask($0).isEmpty } ?? (Ask.find($0.snippet) != nil) } ?? run.first ?? conversation.last
    }

    /* --- Ajouter --- */

    /// La demande devient une tâche, et l'e-mail quitte Inbox, ou y reste (`archives`). « Annuler » défait le tout. Déjà notée, elle est seulement mise à jour.
    @discardableResult public func addTodo(_ draft: TodoDraft, title: String, due: Date?, archives: Bool = true) -> Todo? {
        let text = title.trimmed
        guard !text.isEmpty, !isElsewhere else { return nil }
        let known = todos.first { $0.message == draft.message.id && $0.done == nil }
        var todo = known ?? Todo(title: text, due: nil, message: draft.message.id, thread: draft.message.threadId, who: draft.who, made: clock())
        (todo.title, todo.due) = (text, due.map { Calendar.current.startOfDay(for: $0) })
        todos = todos.filter { $0.id != todo.id } + [todo]
        let here = draft.threads.compactMap { summaries[$0.id] }.filter(\.inInbox), threads = archives ? here : []
        // Dans le carnet et la liste « À faire », la discussion reste ouverte : c'est elle qu'on regarde.
        var passed: String?
        if !isDirectory, !isTodoList, let row = shown.first(where: { row in selection.contains(row.key) && here.contains { thread in row.threads.contains { $0.id == thread.id } } }),
           Set(scope(row).map(\.id)).isSubset(of: here.map(\.id)) {
            // Pendant le tri, la laisser dans Inbox, c'est aussi l'avoir vue : la suivante arrive.
            if archives { leave([row.key], as: .todo) } else if sorting?.at == row.key { passed = row.key; passSorting() }
        }
        // L'accueil ne redemande pas ce qui est déjà noté.
        let wasSettled = preferences.settled[me.email]?[draft.message.id] != nil
        mark(draft.message.id, settled: true)
        let unshelve = shelve(threads)
        rebuild()
        // Rouverte et refermée telle quelle : rien à annoncer.
        if known == todo, unshelve == nil, passed == nil { return todo }
        show((known == nil ? "Ajouté à ta liste" : "Tâche enregistrée") + (threads.isEmpty ? "" : ", e-mail archivé")) { [weak self] in
            guard let self else { return }
            // Sa copie a pu naître ou changer entre-temps : on repart de ce qu'elle dit maintenant.
            let now = todos.first { $0.id == todo.id }
            if known == nil, let now { tear(now) }
            todos = todos.filter { $0.id != todo.id } + (known.map { var back = $0; back.copy = now?.copy; return [back] } ?? [])
            if !wasSettled { mark(draft.message.id, settled: false) }
            unshelve?()
            rebuild()
            if let passed { unpassSorting(passed) }
        }
        return todo
    }

    /* --- Cocher, changer, retirer --- */

    public func check(_ todo: Todo, _ on: Bool = true) {
        guard edit(todo.id, { $0.done = on ? self.clock() : nil }) else { return }
        guard on else { return }
        show("C’est fait") { [weak self] in self?.edit(todo.id) { $0.done = nil } }
    }
    /// « Pas encore » : la réponse est partie, la tâche reste.
    public func keep(_ todo: Todo) { edit(todo.id) { $0.heard = self.clock() } }
    public func change(_ todo: Todo, title: String, due: Date?) {
        let text = title.trimmed
        edit(todo.id) {
            if !text.isEmpty { $0.title = text }
            $0.due = due.map { Calendar.current.startOfDay(for: $0) }
        }
    }
    public func remove(_ todo: Todo) {
        guard let at = todos.firstIndex(where: { $0.id == todo.id }) else { return }
        let gone = todos[at]
        tear(gone)
        todos.remove(at: at)
        rebuild()
        show("Tâche retirée") { [weak self] in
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
        if isTodoList { pickedTodo = todo.id }
        todoTask?.cancel()
        todoTask = Task {
            guard let key = await place(of: todo.thread), !Task.isCancelled, !isTodoList || pickedTodo == todo.id else { return }
            guard aim(key, todo.thread, todo.message) else { return }
            // La réponse part dans ce sujet, sauf si on en a déjà commencé une.
            if replies[key] == nil, replyText(key).isEmpty, topic(key)?.id != todo.thread { replies[key, default: Reply()].topic = .thread(todo.thread) }
        }
    }
    /// La même chose pour un fichier de l'accueil : la discussion s'ouvre au message qui le porte.
    public func open(_ piece: Piece) {
        todoTask?.cancel()
        todoTask = Task {
            guard let key = await place(of: piece.thread), !Task.isCancelled else { return }
            _ = aim(key, piece.thread, piece.file.messageId)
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
        let (missing, started) = (todos.map(\.thread).unique.filter { summaries[$0] == nil }, epoch)
        if !missing.isEmpty, let read = try? await loader.summaries(missing, .reading) { receive(read, since: started) }
        guard !isClosed else { return }
        lists[key, default: Listing()].status = .ready
        lists[key]?.readAt = Date()
        rebuild()
    }

    func recallTodos() async {
        let ids = todos.map(\.thread).unique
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
}
