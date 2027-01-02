import Foundation

/// Ce qui m'attend : ce qu'on me demande, et ce qu'on ne m'a pas répondu.
public struct Home: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public var conversation: Conversation
        /// Le message qui demande quelque chose, et ce qu'il demande.
        public var message: MessageMeta
        public var text: String
        /// Une question courte, sans rien à lire à côté : deux minutes suffisent.
        public var isQuick = false
        /// La relance qui l'amène ici : ce message est suivi, et personne n'y a répondu.
        public var todo: Todo?
        public var id: String { conversation.key }
        /// Ce qu'une tâche notée d'ici emporte : la question, et ce que la discussion a dans Inbox. Pas ses vieux sujets archivés.
        public var threads: [ThreadSummary] {
            let own = conversation.threads.filter { $0.inInbox || $0.id == message.threadId }
            return own.isEmpty ? conversation.threads : own
        }
    }
    public var answers: [Item] = []
    public var chases: [Item] = []
    /// Tout est lu : s'il n'y a rien, c'est qu'il n'y a rien.
    public var isReady = false
    /// Gmail n'a pas répondu : on ne peut rien affirmer.
    public var isCut = false
    /// Dans l'ordre de l'écran, pour passer de l'une à l'autre.
    var keys: [String] { (answers + chases).map(\.id).unique }
    public var isEmpty: Bool { answers.isEmpty && chases.isEmpty }
    public init() {}
}

extension Mailbox {
    static let answerKey = ListKey(view: "INBOX", criteria: Criteria { ($0.kind, $0.turn, $0.period) = (.people, .answer, .month) })

    /// L'accueil est à l'écran, ou ne l'est plus. Rien ne se calcule tant qu'on ne le regarde pas.
    /// Quand la fenêtre change de forme, le nouvel écran arrive avant que l'ancien ne parte : on les compte.
    public func lookHome(_ on: Bool) {
        homeScreens = max(0, homeScreens + (on ? 1 : -1))
        guard showsHome != (homeScreens > 0) else { return }
        showsHome.toggle()
        guard showsHome else { return }
        rebuild()
        homeTask = Task { await loadHome() }
        Task { await countFlow() }
    }
    func loadHome() async {
        let key = Self.answerKey
        await prefill(key)
        // Tant que Google n'a pas confirmé à qui est cette boîte, ce Mac suffit : `start` y revient.
        guard showsHome, isConfirmed, !isClosed, !isLoadingHome else { return }
        isLoadingHome = true
        if (lists[key]?.readAt ?? .distantPast).timeIntervalSinceNow < -300 { await hunt(key, .background) }
        // Rien dans les plus récents : un peu plus loin, avant de le dire.
        for _ in 0..<2 where home.answers.isEmpty && lists[key]?.isOpen == true && !isClosed { await hunt(key, more: true, .background) }
        homeFailedAt = isHomeRead ? nil : Date()
        isLoadingHome = false
        if !isClosed { rebuild() }
    }
    private var isHomeRead: Bool { lists[Self.answerKey].map { $0.status != .loading && $0.readAt > .distantPast } ?? false }
    /// Gmail répond de nouveau : ce qu'il n'avait pas pu dire se redemande, sans insister s'il vient de refuser.
    func retryHome() {
        guard showsHome, isConfirmed, !isClosed else { return }
        if !isLoadingHome, !isHomeRead, (homeFailedAt ?? .distantPast).timeIntervalSinceNow < -60 { homeTask = Task { await loadHome() } }
        if !guessed.isEmpty { readAsks(guessed.sorted()) }
    }

    /// « C'est bon » : ce message n'attend rien. Le suivant pourra revenir ici. Une relance, elle, est faite.
    public func settle(_ item: Home.Item) {
        if let todo = item.todo { return settle(todo) }
        let id = item.message.id
        mark(id, settled: true)
        rebuild()
        show("Retiré de l’accueil") { [weak self] in
            self?.mark(id, settled: false)
            self?.rebuild()
        }
    }
    /// Son e-mail est encore dans Inbox.
    public func isInInbox(_ item: Home.Item) -> Bool { summaries[item.message.threadId]?.inInbox == true }
    /// Range l'e-mail qui attend, lui seul : c'est tout ce que l'accueil montre de la discussion. Il n'attend alors plus rien.
    /// Archiver ce qui a déjà quitté Inbox revient à le retirer d'ici.
    public func dismiss(_ item: Home.Item, _ how: Dismissal) {
        guard let thread = summaries[item.message.threadId], how != .archive || thread.inInbox else { return settle(item) }
        let id = item.message.id, name = item.conversation.title
        switch how {
        case .trash: trash([thread], of: name)
        case .spam: spam([thread], of: name)
        case .archive:
            let ends = ending(with: [thread]).count
            guard let back = shelve([thread]) else { return settle(item) }
            // Archivée, une question dont la discussion a un autre sujet dans Inbox attendrait encore.
            mark(id, settled: true)
            rebuild()
            show("Archivé" + of(name) + checked(ends)) { [weak self] in
                self?.mark(id, settled: false)
                back()
                self?.rebuild()
            }
        }
    }
    public func toggleRead(_ item: Home.Item) {
        let threads = item.threads.compactMap { summaries[$0.id] }
        if threads.contains(where: \.isUnread) { markRead(threads) } else { markUnread(item) }
    }
    /// Son dernier e-mail redevient non lu.
    public func markUnread(_ item: Home.Item) {
        let last = item.threads.compactMap { summaries[$0.id] }.flatMap(\.messages).filter { !mine.wrote($0) && isShown($0, in: "ALL") }.max { $0.date < $1.date }
        guard let last, !last.has("UNREAD") else { return }
        change(messages: [last.id], add: ["UNREAD"])
        show("Marqué comme non lu") { [weak self] in self?.change(messages: [last.id], remove: ["UNREAD"]) }
    }
    /* --- Répondre d'ici --- */

    /// De quoi répondre sans ouvrir la discussion.
    public struct Question: Equatable, Sendable {
        /// Le message, autour de ce qu'il demande.
        public var parts: [Excerpt.Part]
        /// Qui lira la réponse.
        public var readers: [Address]
        /// L'expéditeur demande qu'on lui réponde ailleurs : autant le voir avant d'écrire.
        public var detour: [Address]
        /// Les fichiers joints à la question, sans les images de signature.
        public var files = 0
    }
    public func question(_ item: Home.Item) async -> Question? {
        let last = summaries[item.message.threadId]?.messages.last { !$0.has("DRAFT") } ?? item.message
        let missing = [item.message.id, last.id].unique.filter { bodies[$0] == nil }
        if !missing.isEmpty {
            var read = try? await loader.messages(missing, .action)
            if read == nil { read = Array(await library.take(Message.self, from: .messages, missing).values) }
            guard !isClosed else { return nil }
            read?.forEach { bodies[$0.id] = $0 }
        }
        guard let asked = bodies[item.message.id] else { return nil }
        let origin = bodies[last.id] ?? asked, (to, cc) = Replying.recipients(origin, mine: mine)
        return Question(parts: Ask.passage(own(asked), item.text), readers: to + cc, detour: Replying.detour(origin, mine: mine),
                        files: Pieces.sort(Reader.pieces(asked), marks: preferences.pieceMarks, skipsInvitations: preferences.ignoresInvitations).shown.count)
    }
    /// Une réponse déjà préparée dans la discussion, avec un suivi, un fichier, un autre sujet ou un message choisi : elle se finit là-bas, où tout se voit.
    public func isBegunElsewhere(_ item: Home.Item) -> Bool {
        guard let reply = replies[item.id] else { return false }
        return reply.headers != nil || reply.target != nil || reply.follow != nil || !reply.files.isEmpty || reply.topic != .latest && reply.topic != .thread(item.message.threadId)
    }
    /// Il y a de quoi envoyer.
    public func hasAnswer(_ item: Home.Item) -> Bool { !replyText(item.id).trimmed.isEmpty }
    /// Son e-mail est encore dans Inbox : envoyer peut l'en sortir. Lui seul : c'est tout ce que l'accueil montre de la discussion.
    public func canArchive(answering item: Home.Item) -> Bool { summaries[item.message.threadId].map { isSettled(byReplyingTo: [$0]) } == true }
    /// Et ça cocherait sa relance : elle est faite dès qu'on écrit.
    public func endsTodo(answering item: Home.Item) -> Bool { summaries[item.message.threadId].map { !ending(with: [$0]).isEmpty } == true }
    /// Et d'où partirait la réponse.
    public func sender(answering item: Home.Item) -> String? { sender(of: summaries[item.message.threadId]) }
    /// La réponse part dans le sujet de la question, à tous ceux qui la lisaient. L'accueil passe à la suivante.
    public func answer(_ item: Home.Item, archiving: Bool = false) async {
        let key = item.id, archives = archiving && canArchive(answering: item)
        guard hasAnswer(item), !isBegunElsewhere(item), let thread = summaries[item.message.threadId], let id = await launch(key, in: thread) else { return }
        let ends = archives ? ending(with: [thread]).count : 0, back = archives ? shelve([thread], with: id) : nil
        let text = (isOffline ? "Ta réponse partira au retour du réseau" : "Réponse envoyée à \(item.conversation.title)" + (back == nil ? "" : ", e-mail archivé")) + checked(ends)
        // Sans délai d'annulation, elle est déjà loin.
        guard preferences.undoSeconds > 0 || isOffline || back != nil else { return show(text) }
        show(text, seconds: max(4, Double(preferences.undoSeconds))) { [weak self] in
            guard let self else { return }
            if recallToReply(id) { givenBack.append(key) } else { tooLate(id, back, "Ta réponse était déjà partie.", "L’e-mail est revenu dans Inbox.") }
        }
    }

    /// Ce message et ceux d'avant n'attendent plus rien.
    func mark(_ id: String, settled: Bool) {
        var all = preferences.settled[me.email] ?? [:]
        all[id] = settled ? clock() : nil
        // Au-delà d'un mois, l'accueil n'en parle plus de toute façon.
        preferences.settled[me.email] = all.filter { $0.value > clock().addingTimeInterval(-40 * 86_400) }
    }

    func arrangeHome(_ answers: [Conversation], _ wholes: [String: Conversation]) {
        let settled = preferences.settled[me.email] ?? [:]
        // Ma réponse est en route : rien ne m'attend plus dans ce sujet, sauf si l'envoi échoue.
        let leaving = Set(outbox.compactMap(answeredThread))
        var unread: [String] = []
        /// Les messages reçus depuis que j'ai parlé pour la dernière fois, du plus récent au plus ancien. L'un d'eux demande-t-il quelque chose ?
        func item(_ row: Conversation) -> Home.Item? {
            let all = latestFirst(wholes[row.key] ?? row)
            // « C'est bon » vaut pour ce message et ce qui le précède, pas pour la suite.
            let run = all.prefix { !mine.wrote($0) && settled[$0.id] == nil }.prefix(Ask.reach)
            var light = true
            for message in run {
                light = light && brisk.contains(message.id)
                guard let text = asks[message.id] else { unread.append(message.id); continue }
                if !text.isEmpty { return leaving.contains(message.threadId) ? nil : Home.Item(conversation: row, message: message, text: text, isQuick: light) }
            }
            return nil
        }
        /// Un message que j'ai suivi exprès, son jour venu, sans réponse. On n'en devine aucun : écrire à quelqu'un n'est pas toujours en attendre un mot.
        func chase(_ todo: Todo) -> Home.Item? {
            guard !leaving.contains(todo.thread), let row = subject(of: todo), let mail = summaries[todo.thread]?.messages.last(where: { $0.id == todo.message || mine.wrote($0) }) else { return nil }
            // Ce que j'y demandais, une fois lu. Sinon, son début.
            if asks[mail.id] == nil { unread.append(mail.id) }
            let ask = asks[mail.id] ?? ""
            return Home.Item(conversation: row, message: mail, text: ask.isEmpty ? mail.snippet : ask, todo: todo)
        }
        var next = Home(), seen: Set<String> = []
        next.answers = answers.compactMap(item)
        next.chases = lined { $0.reminder.map { $0.unlessAnswered && $0.landed } == true }.compactMap(chase).filter { seen.insert($0.id).inserted }
        next.isReady = unread.isEmpty && isHomeRead
        next.isCut = !next.isReady && homeFailedAt != nil
        if next != home { home = next }
        if !unread.isEmpty { readAsks(unread.unique) }
    }

    /// Ce message est lu : ce qu'il demande, et si ça se règle vite.
    func learn(_ message: Message) {
        asks[message.id] = asked(in: message)
        if Quick.fits(message) { brisk.insert(message.id) } else { brisk.remove(message.id) }
        guessed.remove(message.id)
    }
    /// Tout ce qui se lit dans cette discussion, du plus récent au plus ancien.
    func latestFirst(_ conversation: Conversation) -> [MessageMeta] {
        conversation.threads.flatMap(\.messages).filter { isShown($0, in: "ALL") }.sorted { $0.date > $1.date }
    }
    /// On me demande quelque chose ici, et deux minutes suffisent. Un message pas encore lu ne permet pas de le dire.
    public func isQuick(_ conversation: Conversation) -> Bool {
        let all = latestFirst(conversation)
        for message in all.prefix(while: { !mine.wrote($0) }).prefix(Ask.reach) {
            guard brisk.contains(message.id) || bodies[message.id].map(Quick.fits) == true else { return false }
            if (asks[message.id] ?? bodies[message.id].map(asked))?.isEmpty == false { return true }
        }
        return false
    }

    /// Lit ces messages, sur ce Mac d'abord, pour savoir ce qu'ils demandent.
    private func readAsks(_ ids: [String]) {
        guard askTask == nil else { return }
        askTask = Task {
            let batch = Array(ids.prefix(40))
            var read = try? await loader.messages(batch, .background)
            let isCut = read == nil
            if isCut { read = Array(await library.take(Message.self, from: .messages, batch).values) }
            read?.forEach(learn)
            // Gmail ne répond pas : l'extrait suffit pour l'instant, et le message se relira.
            let left = Set(batch).subtracting(read?.map(\.id) ?? [])
            if isCut { guessed.formUnion(left) } else { guessed.subtract(left) }
            if !left.isEmpty { for message in summaries.values.flatMap(\.messages) where left.contains(message.id) { asks[message.id] = Ask.find(message.snippet) ?? "" } }
            for id in batch where asks[id] == nil { asks[id] = "" }
            askTask = nil
            if !isClosed { rebuild() }
        }
    }
}
