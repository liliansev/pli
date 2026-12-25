import Foundation
import Observation

/// Ce qu'on dit à la personne quand Gmail refuse.
public func explain(_ error: any Error) -> String {
    guard let error = error as? GmailError else { return (error as? LocalizedError)?.errorDescription ?? "Une erreur inattendue est survenue." }
    if error == .offline || error == .signedOut { return error.message }
    return switch error.status {
    case 400 where error.message.localizedCaseInsensitiveContains("already exists"): "Cette règle existe déjà dans Gmail."
    case 400: error.message.contains("destinataire") ? error.message : "Gmail a refusé cette demande."
    case 401: GmailError.signedOut.message
    case 403: "Gmail refuse l'accès à cette action."
    case 404: "Cet élément n'existe plus dans Gmail."
    case 409: "Un libellé porte déjà ce nom."
    case 413: "Le message dépasse 25 Mo, la limite de Gmail."
    case 429: "Trop de demandes à Gmail. Réessaie dans une minute."
    default: "Gmail ne répond pas. Réessaie."
    }
}

public enum ListFilter: String, CaseIterable, Identifiable, Sendable {
    case all, unread, people, channels
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .all: "Tout"
        case .unread: "Non lus"
        case .people: "Personnes"
        case .channels: "Notifications"
        }
    }
    func accepts(_ conversation: Conversation, _ shelf: Shelf) -> Bool {
        switch self {
        case .all: true
        case .unread: conversation.unread > 0
        case .people: shelf == .people
        case .channels: shelf == .news
        }
    }
}

public enum LoadStatus: Equatable, Sendable { case loading, ready, failed(String) }

/// Une liste de fils : un dossier, une recherche ou l'historique d'une discussion.
struct Listing {
    var ids: [String] = []
    var next: String?
    var status = LoadStatus.loading
    var loadingMore = false
    var pages = 0
    var readAt = Date.distantPast
    var request = 0
}

/// Message bref en bas de la fenêtre, avec de quoi revenir en arrière.
public struct Notice: Identifiable, Sendable {
    public let id = UUID()
    public var text: String
    public var isError = false
    public var action: String?
}

@MainActor final class UndoStep {
    let title: String
    let notice: UUID
    private var work: (() -> Void)?
    init(_ title: String, _ notice: UUID, _ work: @escaping () -> Void) { (self.title, self.notice, self.work) = (title, notice, work) }
    var isOpen: Bool { work != nil }
    func run() { let next = work; work = nil; next?() }
}

/// La boîte ouverte : tout ce que l'écran affiche, et tout ce qu'on peut y faire.
@MainActor @Observable public final class Mailbox {
    public private(set) var me: Me
    /// Toutes mes adresses, alias compris.
    public let mine: Set<String>
    public let preferences: Preferences
    @ObservationIgnored let api: GmailAPI
    @ObservationIgnored let library: Library
    @ObservationIgnored let loader: Loader

    /* --- Ce que l'écran lit --- */

    public private(set) var view = Folder.inbox.rawValue
    /// La moitié de la boîte affichée, quand elle est séparée en deux.
    public private(set) var shelf = Shelf.people
    /// Discussions non lues de chaque côté de la boîte.
    public private(set) var waiting: [Shelf: Int] = [:]
    /// Il reste dans Gmail des non lus qu'on n'a pas encore vus : le compte des notifications est un minimum.
    public private(set) var waitsForMore = false
    /// Combien de fils la liste a lus, qu'ils soient affichés ou non.
    public private(set) var loaded = 0
    public internal(set) var labels: [MailLabel] = []
    /// Les règles du compte, telles que Gmail les a renvoyées la dernière fois.
    public internal(set) var rules: [FilterRule] = []
    public private(set) var conversations: [Conversation] = []
    /// Les discussions après filtre, dans l'ordre affiché.
    public private(set) var shown: [Conversation] = []
    public private(set) var status = LoadStatus.loading
    public private(set) var hasMore = false
    public private(set) var current: Conversation?
    public private(set) var timeline: [TimelineItem] = []
    public private(set) var isLoadingConversation = false
    public private(set) var conversationError: String?
    public private(set) var hasOlder = false
    public private(set) var loadingOlder = false
    /// Le premier message non lu au moment où on a ouvert la discussion.
    public private(set) var firstUnread: String?
    /// Résultat de recherche ouvert : la discussion se cale sur ce message, pas sur le dernier.
    public private(set) var aim: String?
    /// La recherche en cours, une fois la frappe posée.
    public private(set) var search = ""
    public internal(set) var drafts: [DraftSummary] = []
    public internal(set) var draftsStatus = LoadStatus.loading
    public internal(set) var draftsNext: String?
    public internal(set) var outbox: [Pending] = []
    public internal(set) var notice: Notice?
    /// Gmail demande une pause : mieux vaut le dire que laisser croire à un blocage.
    public internal(set) var isSlowed = false
    public internal(set) var undoTitle: String?
    public var composers: [UUID: ComposeModel] = [:]
    var replies: [String: Reply] = [:]

    public var filter = ListFilter.all { didSet { if filter != oldValue { rebuild() } } }
    public var selection: Set<String> = [] { didSet { if selection != oldValue { selectionChanged(from: oldValue) } } }
    public var openKey: String? { selection.count == 1 ? selection.first : nil }
    public var searchText = "" { didSet { if searchText != oldValue { searchChanged() } } }
    /// La fenêtre est devant : ce qu'on voit est lu.
    public var isActive = true { didSet { if isActive, !oldValue { readOpen(); Task { await sync() } } } }

    /// On regarde sans toucher : ouvrir une discussion ne la marque pas comme lue.
    @ObservationIgnored var readsOnly = false
    /// Un message vient d'arriver : l'app prévient si la personne est ailleurs.
    @ObservationIgnored public var onIncoming: ((MessageMeta, String) -> Void)?
    @ObservationIgnored public var onSignedOut: (() -> Void)?
    /// Une fenêtre d'écriture doit réapparaître.
    @ObservationIgnored public var onReopen: ((UUID) -> Void)?

    /* --- Coulisses --- */

    struct ListKey: Hashable { var view: String; var search: String }
    private var lists: [ListKey: Listing] = [:]
    private var histories: [String: Listing] = [:]
    @ObservationIgnored var summaries: [String: ThreadSummary] = [:]
    public internal(set) var bodies: [String: Message] = [:]
    private var hits: Set<String> = []
    private var failedThreads: Set<String> = []
    private var depth = Mailbox.pageOfThreads
    @ObservationIgnored private var knowsFirstUnread = false
    @ObservationIgnored private var reading: Set<String> = []
    @ObservationIgnored private var bodyTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    @ObservationIgnored private var labelsTask: Task<Void, Never>?
    @ObservationIgnored private var historyId: String
    @ObservationIgnored private var syncing = false
    @ObservationIgnored private var announced: Set<String> = []
    @ObservationIgnored private let startedAt = Date()

    /// Compte les écritures : une lecture commencée avant l'une d'elles ne doit pas défaire ce qu'on vient de faire.
    @ObservationIgnored var epoch = 0
    @ObservationIgnored var touched: [String: Int] = [:]
    @ObservationIgnored var writing: [String: Int] = [:]
    @ObservationIgnored var lastWrite: Task<Void, Never>?
    @ObservationIgnored var undoSteps: [UndoStep] = []
    @ObservationIgnored var noticeTask: Task<Void, Never>?
    @ObservationIgnored var sendTasks: [UUID: Task<Void, Never>] = [:]
    /// Brouillons abandonnés, encore récupérables.
    @ObservationIgnored var discarding: [String: Task<Void, Never>] = [:]
    @ObservationIgnored let files = FileCache()
    /// Ma signature en texte simple, relue après chaque modification.
    @ObservationIgnored var signature: String?

    private static let pageOfThreads = 6

    init(me: Me, api: GmailAPI, library: Library, preferences: Preferences) {
        (self.me, self.api, self.library, self.preferences) = (me, api, library, preferences)
        loader = Loader(api: api, library: library)
        mine = Set(me.aliases)
        historyId = me.historyId
    }

    /* --- Démarrer --- */

    /// Affiche tout de suite ce que ce Mac connaît déjà, sans rien demander à Gmail.
    func restore() async {
        labels = await library.state([MailLabel].self, "labels") ?? []
        guard let saved = await library.state(SavedList.self, "list:\(view)"), !saved.ids.isEmpty else { return }
        let known = await library.take(ThreadSummary.self, from: .summaries, saved.ids)
        summaries.merge(known) { now, _ in now }
        lists[ListKey(view: view, search: "")] = Listing(ids: saved.ids.filter { known[$0] != nil }, next: nil, status: .ready, readAt: .distantPast)
        rebuild()
    }
    private struct SavedList: Codable { var ids: [String] }

    /// Relit la boîte. `me` est relu d'abord : rien ne peut arriver entre le repère de synchro et les listes.
    func start(_ fresh: Me? = nil) async {
        if let fresh { (me, historyId) = (fresh, fresh.historyId) }
        async let list: Void = load(ListKey(view: view, search: ""), replace: true)
        async let names: Void = loadLabels()
        _ = await (list, names)
        if draftCount > 0 { await loadDrafts() }
        await loadUnread()
    }

    /* --- Naviguer --- */

    public var title: String { isSearching ? "Recherche" : splits ? shelf.title : Folder.title(of: view, labels: labels) }
    /// La liste affichée est une moitié de la boîte.
    public var splits: Bool { preferences.splitsInbox && view == Folder.inbox.rawValue && !isSearching }
    public var isElsewhere: Bool { search.isEmpty && Folder.isElsewhere(view) }
    public var isSearching: Bool { !search.isEmpty }

    public func setView(_ next: String, _ side: Shelf = .people) {
        guard next != view || side != shelf || isSearching || !searchText.isEmpty else { return }
        searchTask?.cancel()
        shelf = side
        (view, searchText, search, filter, selection) = (next, "", "", .all, [])
        rebuild()
        refreshIfOld()
    }

    /* --- Personnes et notifications --- */

    public func shelf(of conversation: Conversation) -> Shelf { Shelf.of(conversation, mine: mine, choices: preferences.shelves) }
    private var inbox: [Conversation] {
        Conversations.group(summaries.values.filter { belongs($0, to: "INBOX") }, mine: mine, grouping: preferences.grouping, view: "INBOX")
    }
    /// De quel côté se trouve cette discussion de la boîte.
    public func shelf(of key: String) -> Shelf { inbox.first { $0.key == key }.map(shelf) ?? (key.hasPrefix("c:") ? .news : .people) }

    /// Ouvre une discussion de la boîte, du bon côté.
    public func reveal(_ key: String) {
        setView(Folder.inbox.rawValue, preferences.splitsInbox ? shelf(of: key) : .people)
        open(key)
    }
    public func split(_ on: Bool) {
        guard on != preferences.splitsInbox else { return }
        (preferences.splitsInbox, shelf, filter, selection) = (on, .people, .all, [])
        rebuild()
        if on { Task { await loadUnread() } }
    }
    /// Non lus d'une vue de la barre latérale.
    public func unread(_ view: String, _ side: Shelf = .people) -> Int {
        view == Folder.inbox.rawValue && preferences.splitsInbox ? waiting[side] ?? 0 : labels.first { $0.id == view }?.unread ?? 0
    }
    /// Ce qui mérite la pastille du Dock : les personnes d'abord, quand la boîte est séparée.
    public var alerting: Int { unread(Folder.inbox.rawValue) }
    /// Range un expéditeur de l'autre côté, pour ses messages passés et à venir.
    public func sort(_ conversation: Conversation, _ side: Shelf) {
        let (name, before) = (Shelf.name(conversation), preferences.shelves)
        preferences.shelves[name] = side.rawValue
        if splits { selection.remove(conversation.key) }
        rebuild()
        show("\(conversation.title) ira dans \(side.title)") { [weak self] in
            self?.preferences.shelves[name] = before[name]
            self?.rebuild()
        }
    }

    /// Les non lus plus anciens que la première page : sans eux, le compte de chaque côté serait faux.
    private func loadUnread() async {
        guard preferences.splitsInbox, let total = labels.first(where: { $0.id == "INBOX" })?.unread else { return }
        let known = summaries.values.count { thread in belongs(thread, to: "INBOX") && thread.messages.contains { $0.has("INBOX") && $0.has("UNREAD") } }
        guard total > known else { return waitsForMore = false }
        let started = epoch
        guard let page = try? await loader.page(label: "INBOX", q: "is:unread", page: nil, max: 100, .background) else { return }
        receive(page.threads, since: started)
        waitsForMore = page.next != nil
        rebuild()
    }

    private var listKey: ListKey { ListKey(view: isSearching ? "ALL" : view, search: search) }

    private func refreshIfOld() {
        if view == Folder.draft.rawValue, !isSearching { Task { await loadDrafts() }; return }
        let key = listKey
        guard (lists[key]?.readAt ?? .distantPast).timeIntervalSinceNow < -60 else { return }
        Task { await load(key) }
    }

    /// Relit le dossier affiché.
    public func refresh() async {
        if view == Folder.draft.rawValue, !isSearching { return await loadDrafts() }
        await load(listKey, replace: true)
        await loadLabels()
    }

    private func searchChanged() {
        searchTask?.cancel()
        let text = searchText.trimmed
        if text.isEmpty {
            guard isSearching else { return }
            lists = lists.filter { $0.key.search.isEmpty }
            (search, hits, selection) = ("", [], [])
            rebuild()
            return refreshIfOld()
        }
        guard text != search else { return }
        searchTask = Task {
            try? await Task.sleep(for: .milliseconds(350))
            guard !Task.isCancelled else { return }
            lists = lists.filter { $0.key.search.isEmpty }
            (search, hits, selection) = (text, [], [])
            rebuild()
            async let list: Void = load(ListKey(view: "ALL", search: text))
            async let found = try? api.matches(text)
            let ids = await found ?? []
            await list
            guard search == text else { return }
            hits = Set(ids)
            rebuild()
        }
    }

    private func selectionChanged(from old: Set<String>) {
        let before = old.count == 1 ? old.first : nil
        guard openKey != before else { return }
        (depth, firstUnread, knowsFirstUnread, conversationError, reading) = (Self.pageOfThreads, nil, false, nil, [])
        aim = conversations.first { $0.key == openKey }?.hit?.id
        historyTask?.cancel()
        bodyTasks.values.forEach { $0.cancel() }
        bodyTasks = [:]
        rebuild()
        if let key = openKey { historyTask = Task { await loadHistory(key) } }
    }

    /// Ouvre une discussion, même si elle n'est pas dans la liste.
    public func open(_ key: String) { selection = [key] }
    public func close() { selection = [] }

    /// Passe à la discussion voisine dans la liste.
    public func step(_ offset: Int) {
        let at = openKey.flatMap { key in shown.firstIndex { $0.key == key } }
        let next = at.map { $0 + offset } ?? 0
        if shown.indices.contains(next) { selection = [shown[next].key] }
    }

    /// De qui il s'agit, même avant d'avoir lu le moindre message.
    public var identity: (kind: ConversationKind, title: String, people: [Address])? {
        guard let key = openKey else { return nil }
        if let current { return (current.kind, current.title, current.people) }
        let (kind, people) = Conversations.fromKey(key)
        let known = people.map { person in contacts.first { $0.email == person.email } ?? person }
        return (kind, key.hasPrefix("t:") ? "Discussion" : Conversations.title(kind, known), known)
    }

    /* --- Lire les listes --- */

    private func note(_ error: any Error) -> String? {
        if error is CancellationError { return nil }
        if (error as? GmailError)?.status == 401 { onSignedOut?() }
        return explain(error)
    }

    private func load(_ key: ListKey, more: Bool = false, replace: Bool = false) async {
        var listing = lists[key] ?? Listing()
        if more, listing.next == nil || listing.loadingMore { return }
        listing.request += 1
        listing.loadingMore = more
        if listing.ids.isEmpty, !more { listing.status = .loading }
        lists[key] = listing
        rebuild()
        let request = listing.request
        let query = key.search.isEmpty ? Folder.query(key.view) : (nil, key.search)
        let started = epoch
        do {
            let page = try await loader.page(label: query.label, q: query.q, page: more ? listing.next : nil, max: 25, .reading)
            guard var now = lists[key], now.request == request else { return }
            receive(page.threads, since: started)
            let ids = page.threads.map(\.id)
            // Relire la première page ne referme pas les suivantes : la synchro les a gardées à jour.
            let keepsRest = !more && !replace && now.pages > 1
            now.next = keepsRest ? now.next : page.next
            now.pages = more ? now.pages + 1 : max(1, keepsRest ? now.pages : 1)
            now.ids = more ? (now.ids + ids).unique : keepsRest ? (ids + now.ids).unique : ids
            (now.status, now.loadingMore, now.readAt) = (.ready, false, Date())
            lists[key] = now
            if key.search.isEmpty, !more { await library.setState(SavedList(ids: ids), "list:\(key.view)") }
        } catch {
            guard var now = lists[key], now.request == request else { return }
            now.loadingMore = false
            if let text = note(error) { now.status = now.ids.isEmpty ? .failed(text) : .ready }
            // La suite ne se redemande pas en boucle : elle repart au prochain défilement.
            if more { showError(error) }
            lists[key] = now
        }
        rebuild()
    }

    public func loadMore() async { await load(listKey, more: true) }

    private func loadHistory(_ key: String, more: Bool = false) async {
        if isElsewhere { return }
        var listing = histories[key] ?? Listing()
        if more { guard listing.next != nil, !listing.loadingMore else { return } }
        else if listing.readAt.timeIntervalSinceNow > -60 { return }
        listing.loadingMore = more
        histories[key] = listing
        rebuild()
        let started = epoch
        do {
            if key.hasPrefix("t:") {
                let id = String(key.dropFirst(2))
                if summaries[id] == nil { receive(try await loader.summaries([id], .reading), since: started) }
                listing.ids = [id]
            } else {
                // En passant vite d'une discussion à l'autre, on ne va pas chercher l'historique de chacune.
                if !more, current != nil { try await Task.sleep(for: .milliseconds(250)) }
                let who = current.map { ($0.kind, $0.people) } ?? Conversations.fromKey(key)
                let page = try await loader.page(label: nil, q: Conversations.historyQuery(who.0, who.1), page: more ? listing.next : nil, max: 10, current == nil ? .reading : .background)
                receive(page.threads, since: started)
                listing.ids = ((histories[key]?.ids ?? []) + page.threads.map(\.id)).unique
                listing.next = page.next
            }
            (listing.status, listing.loadingMore, listing.readAt) = (.ready, false, Date())
        } catch {
            listing.loadingMore = false
            if let text = note(error) {
                listing.status = .failed(text)
                if openKey == key { conversationError = text }
            }
        }
        histories[key] = listing
        rebuild()
    }

    public func retryConversation() {
        conversationError = nil
        failedThreads = []
        guard let key = openKey else { return }
        rebuild()
        historyTask = Task { await loadHistory(key) }
    }

    /// Montre les sujets plus anciens : ceux qu'on a déjà d'abord, puis la page suivante chez Gmail.
    public func showOlder() async {
        guard let key = openKey else { return }
        let known = current?.threads.count ?? 0
        let wasShort = known <= depth
        depth += Self.pageOfThreads
        rebuild()
        if wasShort || known < depth { await loadHistory(key, more: true) }
    }

    func loadLabels() async {
        do {
            let fresh = try await api.labels()
            guard writing.isEmpty else { return }
            labels = fresh
            await library.setState(fresh, "labels")
            // Un libellé supprimé ailleurs ramène aux discussions.
            if Folder(rawValue: view) == nil, !fresh.contains(where: { $0.id == view }) { setView(Folder.inbox.rawValue) }
        } catch { if labels.isEmpty { _ = note(error) } }
    }
    /// Les compteurs sont déjà ajustés à l'écran ; Gmail confirme un peu plus tard, une seule fois par rafale.
    func scheduleLabels() {
        labelsTask?.cancel()
        labelsTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { await loadLabels() }
        }
    }

    /* --- Tenir l'état à jour --- */

    /// Pose des résumés frais, sans défaire une action en cours.
    func receive(_ threads: [ThreadSummary], since started: Int) {
        for var thread in threads {
            if let local = summaries[thread.id], (touched[thread.id] ?? 0) > started || (writing[thread.id] ?? 0) > 0 {
                let mineNow = Dictionary(local.messages.map { ($0.id, $0.labelIds) }, uniquingKeysWith: { a, _ in a })
                for i in thread.messages.indices { if let known = mineNow[thread.messages[i].id] { thread.messages[i].labelIds = known } }
            }
            summaries[thread.id] = thread
        }
    }

    /// Range des fils nouveaux ou modifiés dans toutes les listes où ils ont leur place.
    func place(_ threads: [ThreadSummary]) {
        let ids = threads.map(\.id)
        for (key, listing) in lists where key.search.isEmpty && listing.status == .ready {
            let missing = threads.filter { belongs(summaries[$0.id] ?? $0, to: key.view) && !listing.ids.contains($0.id) }.map(\.id)
            if !missing.isEmpty { lists[key]?.ids = missing + listing.ids }
        }
        for thread in threads {
            let key = Conversations.key(of: thread, mine: mine, grouping: preferences.grouping)
            if histories[key] != nil || key == openKey { histories[key, default: Listing()].ids = ((histories[key]?.ids ?? []) + [thread.id]).unique }
        }
        failedThreads.subtract(ids)
        rebuild()
    }

    func forget(_ ids: [String]) {
        let gone = Set(ids)
        ids.forEach { summaries[$0] = nil }
        for key in lists.keys { lists[key]?.ids.removeAll(where: gone.contains) }
        for key in histories.keys { histories[key]?.ids.removeAll(where: gone.contains) }
        rebuild()
    }

    /// Le regroupement a changé : une clé de discussion n'a plus le même sens.
    public func regroup(_ grouping: Grouping) {
        guard grouping != preferences.grouping else { return }
        selection = []
        histories = [:]
        preferences.grouping = grouping
        rebuild()
    }

    /// Recalcule ce que l'écran montre. Tout passe par ici, après chaque changement.
    func rebuild() {
        let listing = lists[listKey] ?? Listing()
        let scope = isSearching ? "ALL" : view
        var groups = Conversations.group(
            listing.ids.compactMap { summaries[$0] }.filter { belongs($0, to: scope, searching: isSearching) },
            mine: mine, grouping: preferences.grouping, view: scope)
        if !hits.isEmpty {
            for i in groups.indices { groups[i].hit = groups[i].threads.flatMap(\.messages).filter { hits.contains($0.id) }.max { $0.date < $1.date } }
        }
        let splits = splits
        let visible = groups.filter { conversation in
            guard splits || filter == .people || filter == .channels else { return filter.accepts(conversation, .people) }
            let side = shelf(of: conversation)
            return (!splits || side == shelf) && filter.accepts(conversation, side)
        }
        if loaded != listing.ids.count { loaded = listing.ids.count }
        if preferences.splitsInbox {
            let counts = inbox.reduce(into: [Shelf: Int]()) { if $1.unread > 0 { $0[shelf(of: $1), default: 0] += 1 } }
            if counts != waiting { waiting = counts }
        }
        if groups != conversations { conversations = groups }
        if visible != shown { shown = visible }
        if status != listing.status { status = listing.status }
        if hasMore != (listing.next != nil) { hasMore = listing.next != nil }
        rebuildConversation(groups)
    }

    private func rebuildConversation(_ groups: [Conversation]) {
        guard let key = openKey else {
            (current, timeline, isLoadingConversation, hasOlder, loadingOlder) = (nil, [], false, false, false)
            return
        }
        let live = groups.first { $0.key == key }
        let scope = isElsewhere ? view : "ALL"
        let history = isElsewhere ? nil : histories[key]
        let grouping: Grouping = key.hasPrefix("t:") ? .subject : .person
        var all: [String: ThreadSummary] = [:]
        for thread in (history?.ids ?? []).compactMap({ summaries[$0] }) where Conversations.key(of: thread, mine: mine, grouping: grouping) == key { all[thread.id] = thread }
        for thread in live?.threads ?? [] { all[thread.id] = thread }
        let ordered = all.values.sorted { ($0.messages.last?.date ?? .distantPast, $0.id) < ($1.messages.last?.date ?? .distantPast, $1.id) }
        var found = Conversations.group(ordered, mine: mine, grouping: grouping, view: scope).first { $0.key == key }
        found?.threads = ordered
        if found != current { current = found }

        // Dans la corbeille ou les spams, une discussion restaurée n'a plus rien à montrer.
        if found == nil, isElsewhere, lists[listKey]?.status == .ready { return selection = [] }

        let aimed = aim.flatMap { id in ordered.firstIndex { $0.messages.contains { $0.id == id } } }
        let threads = Array(ordered.suffix(max(depth, aimed.map { ordered.count - $0 } ?? 0)))
        var items = Timeline.build(threads, bodies: bodies, view: scope, mine: mine)
        for pending in outbox where pending.key == key {
            guard let emoji = pending.input.reaction, let at = items.firstIndex(where: { $0.id == pending.input.replyToId }) else { continue }
            items[at].reactions = Timeline.adding([emoji], to: items[at].reactions)
        }
        if !knowsFirstUnread, !items.isEmpty {
            firstUnread = items.first { $0.meta.has("UNREAD") && !mine.contains($0.meta.from.email) }?.id
            knowsFirstUnread = true
        }
        if items != timeline { timeline = items }
        let waits = !isElsewhere && found == nil && history?.status != .ready && conversationError == nil
        if isLoadingConversation != waits { isLoadingConversation = waits }
        let older = ordered.count > threads.count || history?.next != nil
        if hasOlder != older { hasOlder = older }
        if loadingOlder != (history?.loadingMore ?? false) { loadingOlder = history?.loadingMore ?? false }
        loadBodies(threads)
        readOpen()
    }

    private func loadBodies(_ threads: [ThreadSummary]) {
        for thread in threads.reversed() where bodyTasks[thread.id] == nil && !failedThreads.contains(thread.id) {
            guard thread.messages.contains(where: { bodies[$0.id] == nil && !$0.has("DRAFT") }) else { continue }
            bodyTasks[thread.id] = Task {
                do {
                    let read = try await loader.bodies(thread, .reading)
                    if Task.isCancelled { return }
                    // Un message que Gmail ne rend plus ne doit pas être redemandé sans fin.
                    if !Set(thread.messages.filter { !$0.has("DRAFT") }.map(\.id)).isSubset(of: Set(read.map(\.id)).union(bodies.keys)) { failedThreads.insert(thread.id) }
                    if bodies.count > 600 { let kept = Set(timeline.map(\.id)); bodies = bodies.filter { kept.contains($0.key) } }
                    for message in read { bodies[message.id] = message }
                } catch {
                    if Task.isCancelled || error is CancellationError { return }
                    failedThreads.insert(thread.id)
                    _ = note(error)
                }
                bodyTasks[thread.id] = nil
                rebuild()
            }
        }
    }

    /// Certains messages de la discussion ne se chargent pas.
    public var hasFailedBodies: Bool { !failedThreads.isEmpty && current?.threads.contains { failedThreads.contains($0.id) } == true }

    /// Le contenu d'un message trouvé, pour montrer le passage quand l'aperçu ne suffit pas.
    public func loadFound(_ id: String) async {
        guard bodies[id] == nil, let message = try? await loader.messages([id], .background).first else { return }
        bodies[id] = message
    }

    /// Marque la discussion ouverte comme lue, une seule fois par message pour ne pas insister si Gmail refuse.
    private func readOpen() {
        guard isActive, !readsOnly, !isElsewhere, let current, current.unread > 0 else { return }
        let ids = current.threads.flatMap(\.messages).filter { $0.has("UNREAD") && !reading.contains($0.id) }.map(\.id)
        guard !ids.isEmpty else { return }
        reading.formUnion(ids)
        Task { change(messages: ids, remove: ["UNREAD"]) }
    }

    /* --- Relever le courrier --- */

    /// Demande à Gmail ce qui a changé. À appeler régulièrement tant que l'app est ouverte.
    public func sync() async {
        guard !syncing, writing.isEmpty else { return }
        syncing = true
        defer { syncing = false }
        let started = epoch
        do {
            let result = try await api.sync(since: historyId)
            if result.reset {
                historyId = result.historyId
                histories = [:]
                for key in lists.keys { lists[key]?.readAt = .distantPast }
                await refresh()
                if let key = openKey { await loadHistory(key) }
                return
            }
            let threads = try await loader.summaries(result.changed, .reading)
            // Le repère n'avance qu'une fois les changements lus : un raté se rattrape au passage suivant.
            historyId = result.historyId
            guard !result.changed.isEmpty else { return }
            let before = summaries
            receive(threads, since: started)
            let removed = Set(result.changed).subtracting(threads.map(\.id))
            if !removed.isEmpty { forget(Array(removed)) }
            place(threads)
            // Mes propres actions reviennent par ici : inutile de recompter si rien n'a bougé pour moi.
            if !removed.isEmpty || threads.contains(where: { before[$0.id]?.messages != summaries[$0.id]?.messages }) { scheduleLabels() }
            if !removed.isEmpty || threads.contains(where: { $0.messages.contains { $0.has("DRAFT") } }) { await loadDrafts() }
            announce(threads)
        } catch { _ = note(error) }
    }

    private func announce(_ threads: [ThreadSummary]) {
        for thread in threads {
            for message in thread.messages where message.has("INBOX") && message.has("UNREAD") && message.date >= startedAt {
                // Un message n'est annoncé qu'une fois, même s'il change encore.
                if announced.insert(message.id).inserted {
                    onIncoming?(message, Conversations.key(of: thread, mine: mine, grouping: preferences.grouping))
                }
            }
        }
    }

    /* --- Dire --- */

    func show(_ text: String, isError: Bool = false, seconds: Double = 6, action: String? = nil, undo: (() -> Void)? = nil) {
        let next = Notice(text: text, isError: isError, action: undo == nil ? nil : action ?? "Annuler")
        notice = next
        if let undo {
            undoSteps = undoSteps.filter(\.isOpen).suffix(19) + [UndoStep(text, next.id, undo)]
            undoTitle = text
        }
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            if !Task.isCancelled, notice?.id == next.id { notice = nil }
        }
    }
    func showError(_ error: any Error) { if let text = note(error) { show(text, isError: true) } }
    public func say(_ text: String) { show(text) }

    /// Le bouton du message bref.
    public func runNoticeAction() {
        let step = undoSteps.last { $0.notice == notice?.id }
        notice = nil
        step?.run()
        refreshUndo()
    }
    /// ⌘Z : revient sur la dernière action, même si son message a disparu.
    public func undoLast() {
        guard let step = undoSteps.last(where: \.isOpen) else { return }
        if notice?.id == step.notice { notice = nil }
        step.run()
        refreshUndo()
    }
    func refreshUndo() {
        undoSteps.removeAll { !$0.isOpen }
        undoTitle = undoSteps.last?.title
    }
    func dropUndo(_ notice: UUID?) {
        undoSteps.removeAll { $0.notice == notice }
        refreshUndo()
    }

    /// Attend la fin des écritures en cours.
    public func settle() async { while let task = lastWrite { await task.value; if lastWrite == task { break } } }

    func stop() {
        [historyTask, searchTask, labelsTask, noticeTask].forEach { $0?.cancel() }
        bodyTasks.values.forEach { $0.cancel() }
    }
}
