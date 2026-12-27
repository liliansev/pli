import Foundation

/// Ce qui m'attend : les rappels revenus, ce qu'on me demande, et ce qu'on ne m'a pas répondu.
public struct Home: Equatable, Sendable {
    public struct Item: Identifiable, Equatable, Sendable {
        public var conversation: Conversation
        /// Le message qui demande quelque chose, et ce qu'il demande.
        public var message: MessageMeta
        public var text: String
        public var reminder: Reminder?
        /// Une question courte, sans rien à lire à côté : deux minutes suffisent.
        public var isQuick = false
        public var id: String { conversation.key }
        /// Ce qu'un rappel posé d'ici emporte : la question, et ce que la discussion a dans Inbox. Pas ses vieux sujets archivés.
        public var threads: [ThreadSummary] {
            let own = conversation.threads.filter { $0.inInbox || $0.id == message.threadId }
            return own.isEmpty ? conversation.threads : own
        }
    }
    public var reminders: [Item] = []
    public var answers: [Item] = []
    public var chases: [Item] = []
    /// Les prochains rappels, qui dorment encore.
    public var planned: [Item] = []
    /// Tout est lu : s'il n'y a rien, c'est qu'il n'y a rien.
    public var isReady = false
    /// Gmail n'a pas répondu : on ne peut rien affirmer.
    public var isCut = false
    /// Dans l'ordre de l'écran, pour passer de l'une à l'autre.
    var keys: [String] { (reminders + answers + chases + planned).map(\.id).unique }
    public var isEmpty: Bool { reminders.isEmpty && answers.isEmpty && chases.isEmpty }
    public init() {}
}

extension Mailbox {
    static let answerKey = ListKey(view: "INBOX", criteria: Criteria { ($0.kind, $0.turn, $0.period) = (.people, .answer, .month) })
    static let chaseKey = ListKey(view: "ALL", criteria: Criteria { ($0.kind, $0.turn, $0.period) = (.people, .waiting, .month) })
    static let homeKeys = [answerKey, chaseKey]
    static let plannedShown = 3
    /// Avant, on laisse aux gens le temps de répondre.
    static let patience: TimeInterval = 3 * 86_400

    /// L'accueil est à l'écran, ou ne l'est plus. Rien ne se calcule tant qu'on ne le regarde pas.
    /// Quand la fenêtre change de forme, le nouvel écran arrive avant que l'ancien ne parte : on les compte.
    public func lookHome(_ on: Bool) {
        homeScreens = max(0, homeScreens + (on ? 1 : -1))
        guard showsHome != (homeScreens > 0) else { return }
        showsHome.toggle()
        guard showsHome else { return }
        rebuild()
        homeTask = Task { await loadHome() }
    }
    func loadHome() async {
        for key in Self.homeKeys where showsHome { await prefill(key) }
        askedFiles = []
        if showsHome { arrangeFiles() }
        // Tant que Google n'a pas confirmé à qui est cette boîte, ce Mac suffit : `start` y revient.
        guard showsHome, isConfirmed, !isClosed, !isLoadingHome else { return }
        isLoadingHome = true
        await withTaskGroup(of: Void.self) { group in
            for key in Self.homeKeys where (lists[key]?.readAt ?? .distantPast).timeIntervalSinceNow < -300 { group.addTask { await self.hunt(key, .background) } }
        }
        // Rien dans les plus récents : un peu plus loin, avant de le dire.
        for key in Self.homeKeys {
            for _ in 0..<2 where rowsAtHome(key) == 0 && lists[key]?.isOpen == true && !isClosed { await hunt(key, more: true, .background) }
        }
        homeFailedAt = Self.homeKeys.allSatisfy(isRead) ? nil : Date()
        // Avant de lire les fichiers : si le réseau revient pendant ce temps, l'accueil se redemande tout de suite.
        isLoadingHome = false
        if !isClosed { rebuild() }
        await readFiles()
    }
    private func rowsAtHome(_ key: ListKey) -> Int { key == Self.answerKey ? home.answers.count : home.chases.count }
    private func isRead(_ key: ListKey) -> Bool { lists[key].map { $0.status != .loading && $0.readAt > .distantPast } ?? false }
    /// Gmail répond de nouveau : ce qu'il n'avait pas pu dire se redemande, sans insister s'il vient de refuser.
    func retryHome() {
        guard showsHome, isConfirmed, !isClosed else { return }
        if !isLoadingHome, !Self.homeKeys.allSatisfy(isRead), (homeFailedAt ?? .distantPast).timeIntervalSinceNow < -60 { homeTask = Task { await loadHome() } }
        if !guessed.isEmpty { readAsks(guessed.sorted()) }
    }

    /// « C'est bon » : ce message n'attend rien. Le suivant pourra revenir ici.
    public func settle(_ item: Home.Item) {
        if let reminder = item.reminder { return finish(reminder) }
        let id = item.message.id
        mark(id, settled: true)
        rebuild()
        show("Retiré de l’accueil") { [weak self] in
            self?.mark(id, settled: false)
            self?.rebuild()
        }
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
        return Question(parts: Ask.passage(Reader.plain(asked), item.text), readers: to + cc, detour: Replying.detour(origin, mine: mine),
                        files: Pieces.sort(Reader.pieces(asked), marks: preferences.pieceMarks, skipsInvitations: preferences.ignoresInvitations).shown.count)
    }
    /// Une réponse déjà préparée dans la discussion, avec un fichier, un autre sujet ou un message choisi : elle se finit là-bas, où tout se voit.
    public func isBegunElsewhere(_ item: Home.Item) -> Bool {
        guard let reply = replies[item.id] else { return false }
        return reply.target != nil || !reply.files.isEmpty || reply.topic != .latest && reply.topic != .thread(item.message.threadId)
    }
    /// Il y a de quoi envoyer.
    public func hasAnswer(_ item: Home.Item) -> Bool { !replyText(item.id).trimmed.isEmpty }
    /// La réponse part dans le sujet de la question, à tous ceux qui la lisaient. L'accueil passe à la suivante.
    public func answer(_ item: Home.Item) async {
        let key = item.id
        guard hasAnswer(item), !isBegunElsewhere(item), let thread = summaries[item.message.threadId], let id = await launch(key, in: thread) else { return }
        let text = isOffline ? "Ta réponse partira au retour du réseau" : "Réponse envoyée à \(item.conversation.title)"
        // Sans délai d'annulation, elle est déjà loin.
        guard preferences.undoSeconds > 0 || isOffline else { return show(text) }
        show(text, seconds: max(4, Double(preferences.undoSeconds))) { [weak self] in
            if self?.recallToReply(id) == false { self?.show("Ta réponse était déjà partie.") } else { self?.givenBack.append(key) }
        }
    }

    /// Ce message et ceux d'avant n'attendent plus rien.
    func mark(_ id: String, settled: Bool) {
        var all = preferences.settled[me.email] ?? [:]
        all[id] = settled ? clock() : nil
        // Au-delà d'un mois, l'accueil n'en parle plus de toute façon.
        preferences.settled[me.email] = all.filter { $0.value > clock().addingTimeInterval(-40 * 86_400) }
    }

    func arrangeHome(_ answers: [Conversation], _ chases: [Conversation], _ wholes: [String: Conversation]) {
        let now = clock(), settled = preferences.settled[me.email] ?? [:]
        // Ma réponse est en route : rien ne m'attend plus dans ce sujet, sauf si l'envoi échoue.
        let leaving = Set(outbox.filter { if case .failed = $0.status { false } else { $0.input.reaction == nil } }.compactMap { $0.input.replyToId.flatMap { bodies[$0]?.threadId } })
        var unread: [String] = []
        /// Les messages écrits depuis que l'autre a parlé pour la dernière fois, du plus récent au plus ancien. L'un d'eux demande-t-il quelque chose ?
        func item(_ row: Conversation, mineLast: Bool) -> Home.Item? {
            let all = (wholes[row.key] ?? row).threads.flatMap(\.messages).filter { isShown($0, in: "ALL") }.sorted { $0.date > $1.date }
            // « C'est bon » vaut pour ce message et ce qui le précède, pas pour la suite.
            let run = all.prefix { mine.wrote($0) == mineLast && settled[$0.id] == nil }.prefix(Ask.reach)
            var light = !mineLast
            for message in run {
                light = light && brisk.contains(message.id)
                guard let text = asks[message.id] else { unread.append(message.id); continue }
                // Mise de côté : elle reviendra en rappel.
                if !text.isEmpty { return asleep.contains(message.threadId) || leaving.contains(message.threadId) ? nil : Home.Item(conversation: row, message: message, text: text, isQuick: light) }
            }
            return nil
        }
        var next = Home()
        let back = Dictionary(grouping: summaries.values.filter { raised.contains($0.id) }) { reminded[$0.id]?.id }
        func row(_ threads: [ThreadSummary]?, _ view: String) -> Conversation? { Conversations.group(threads ?? [], mine: mine, grouping: preferences.grouping, view: view, knows: knows).first }
        next.reminders = reminders.filter(\.landed).compactMap { one in
            guard let row = row(back[one.id], "INBOX") else { return nil }
            // Ce qu'il y avait à faire se dit mieux avec la question qu'avec l'objet.
            let asked = item(row, mineLast: isWaiting(row))
            return Home.Item(conversation: row, message: row.last, text: asked?.text ?? row.subject, reminder: one, isQuick: asked?.isQuick ?? false)
        }.sorted { ($0.reminder?.due ?? now) > ($1.reminder?.due ?? now) }
        let taken = Set(next.reminders.map(\.id))
        next.answers = answers.filter { !taken.contains($0.key) }.compactMap { item($0, mineLast: false) }
        next.chases = chases.filter { !taken.contains($0.key) }.compactMap { item($0, mineLast: true) }.filter { $0.message.date < now.addingTimeInterval(-Self.patience) }
        // La question posée se relit au retour du rappel. D'ici là, l'objet suffit.
        next.planned = pendingReminders.sorted { $0.due < $1.due }.prefix(Self.plannedShown).compactMap { one in
            row(one.threads.compactMap { summaries[$0] }, "ALL").map { Home.Item(conversation: $0, message: $0.last, text: asks[$0.last.id].flatMap { $0.isEmpty ? nil : $0 } ?? $0.subject, reminder: one) }
        }
        next.isReady = unread.isEmpty && Self.homeKeys.allSatisfy(isRead)
        next.isCut = !next.isReady && homeFailedAt != nil
        if next != home { home = next }
        if !unread.isEmpty { readAsks(unread.unique) }
    }

    /// Ce message est lu : ce qu'il demande, et si ça se règle vite.
    func learn(_ message: Message) {
        asks[message.id] = message.reaction == nil ? Ask.find(Reader.plain(message)) ?? "" : ""
        if Quick.fits(message) { brisk.insert(message.id) } else { brisk.remove(message.id) }
        guessed.remove(message.id)
    }
    /// On me demande quelque chose ici, et deux minutes suffisent. Un message pas encore lu ne permet pas de le dire.
    public func isQuick(_ conversation: Conversation) -> Bool {
        let all = conversation.threads.flatMap(\.messages).filter { isShown($0, in: "ALL") }.sorted { $0.date > $1.date }
        for message in all.prefix(while: { !mine.wrote($0) }).prefix(Ask.reach) {
            guard brisk.contains(message.id) || bodies[message.id].map(Quick.fits) == true else { return false }
            if (asks[message.id] ?? bodies[message.id].map { Ask.find(Reader.plain($0)) ?? "" })?.isEmpty == false { return true }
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
