import Foundation

/// Où en est la lecture du carnet chez Gmail.
public struct ContactScan: Equatable, Sendable {
    /// Gmail lit la suite de mes envois.
    public internal(set) var isReading = false
    /// Tous mes envois sont lus : chaque personne à qui j'ai écrit est dans le carnet.
    public internal(set) var isOver = false
    public internal(set) var hasFailed = false
    /// Gmail cherche le nom tapé dans toute la boîte.
    public internal(set) var isSeeking = false

    var hasStarted = false
    var token: String?
    /// La reprise d'une lecture commencée une autre fois.
    var before: Date?
}

/// Où en est la recherche des non lus de mes contacts chez Gmail.
public struct UnreadScan: Equatable, Sendable {
    public internal(set) var isReading = false
    public internal(set) var hasFailed = false
    /// Les personnes déjà vérifiées, et depuis quand. La synchro prend la suite, mais une vérification ne vaut pas toute la journée.
    var checked: Set<String> = []
    var since = Date.distantPast
}

/// Le carnet : une personne, et tous nos échanges.
extension Mailbox {
    /// On regarde le carnet, pas un dossier.
    public var isDirectory: Bool { view == Folder.contacts.rawValue && !isSearching }

    /// Ouvre le carnet sur une personne.
    public func meet(_ person: Address) {
        setView(Folder.contacts.rawValue)
        open(Conversations.key(for: [person]))
    }

    /// Dans le carnet : qui d'autre participe à cet échange.
    public func others(in thread: ThreadSummary) -> [Address] {
        guard let openKey, isDirectory else { return [] }
        return Conversations.identify(thread.messages, mine: mine).people.filter { "p:\($0.email)" != openKey }
    }

    /// Qui d'autre que cette personne participe à cet échange.
    public func others(than contact: Contact, in thread: ThreadSummary) -> [Address] {
        Conversations.identify(thread.messages, mine: mine).people.filter { $0.email != contact.address.email }
    }

    func openDirectory() {
        // Rien de lu d'avance : on attend la réponse avant de dire qu'il n'y a personne.
        if directory.isEmpty { directoryStatus = .loading }
        refreshDirectory()
        // Une lecture coupée reprend dès qu'on revient ici, ou au retour du réseau.
        if !scan.hasStarted || scan.hasFailed { Task { await readContacts() } }
        checkUnread()
    }

    /// Mes adresses ont changé : les personnes sont à retrouver, mes envois aussi.
    func restartContacts() async {
        let wasReading = scan.isReading
        scanRound += 1
        await library.forgetFaces()
        // La lecture en cours s'arrêtera d'elle-même : elle n'est plus du bon tour.
        (scan.hasStarted, scan.token, scan.before, scan.isOver, scan.isReading) = (false, nil, nil, false, false)
        unreadScan.checked = []
        acquaintances = []
        for thread in summaries.values { Contacts.meet(thread, mine: mine, known: &acquaintances) }
        fillContacts()
        if isDirectory { openDirectory() } else if wasReading { Task { await readContacts(quietly: true) } }
    }

    /// Quelqu'un, pas un service : je l'ai rangé dans Inbox, ou on s'est déjà écrit.
    public func knows(_ email: String) -> Bool {
        preferences.shelves[email] == Shelf.people.rawValue || (acquaintances.contains(email) && !Contacts.isDesk(email))
    }
    func recallAcquaintances() async { acquaintances.formUnion(await library.acquaintances()) }

    /// Relit le carnet sur ce Mac. Les demandes rapprochées n'en font qu'une.
    func refreshDirectory() {
        guard !isClosed else { return }
        guard directoryTask == nil else { return directoryIsStale = true }
        directoryTask = Task {
            repeat {
                directoryIsStale = false
                let found = await library.contacts(), archives = await library.unreadArchives()
                guard !isClosed else { return }
                let forgotten = !archives.isSubset(of: returning)
                if forgotten != hasUnreadArchives { hasUnreadArchives = forgotten }
                let known = acquaintances
                acquaintances.formUnion(found.lazy.filter(\.isReal).map(\.address.email))
                if acquaintances != known, !isDirectory { rebuild() }
                let choices = preferences.shelves
                let next = found.filter { contact in
                    guard !mine.contains(contact.address.email) else { return false }
                    return choices[contact.address.email].map { $0 == Shelf.people.rawValue } ?? contact.isReal
                }
                if next != directory {
                    directory = next
                    arrangeContacts()
                    // Une personne trouvée entre-temps se vérifie à son tour.
                    if !unreadScan.hasFailed { checkUnread() }
                }
                if !isFillingContacts, !directoryIsStale, directoryStatus != .ready { directoryStatus = .ready }
                // Une rafale de messages ne relit pas le carnet à chaque fois.
                if directoryIsStale { try? await Task.sleep(for: .milliseconds(250)) }
            } while directoryIsStale && !Task.isCancelled
            directoryTask = nil
        }
    }

    public static let pageOfContacts = 20
    /// Les contacts à l'écran. La personne ouverte s'y ajoute à sa place, même plus loin dans le carnet.
    public var shownContacts: [Contact] {
        let page = listedContacts.prefix(contactLimit)
        guard page.count < listedContacts.count, let key = openKey, let open = listedContacts[page.count...].first(where: { $0.id == key }) else { return Array(page) }
        return page + [open]
    }
    /// Ceux que la liste ne montre pas encore.
    public var hiddenContacts: Int { max(0, listedContacts.count - contactLimit) }
    public func showMoreContacts() { if hiddenContacts > 0 { contactLimit += Self.pageOfContacts } }
    public func showAllContacts() { contactLimit = .max }

    func arrangeContacts() {
        // La personne ouverte reste là, même une fois lue : sa ligne ne s'en va pas sous la souris.
        let list = asksUnread ? directory.filter { $0.unread > 0 || $0.id == openKey } : directory
        let next = Contacts.sorted(Contacts.find(contactText, in: list), preferences.contactOrder)
        if next != listedContacts { listedContacts = next }
    }
    /// Seulement les personnes dont un e-mail attend d'être lu, ou de nouveau tout le carnet.
    public func askUnread(_ on: Bool) {
        guard on != asksUnread else { return }
        // Comme dans Inbox : ce qui était ouvert n'est pas forcément dans la nouvelle liste.
        if on { selection = [] }
        (asksUnread, contactLimit) = (on, Self.pageOfContacts)
        arrangeContacts()
        checkUnread()
    }
    /// Combien de contacts ont un e-mail non lu. La personne ouverte n'y compte plus dès qu'on l'a lue.
    public var unreadContacts: Int { directory.count { $0.unread > 0 } }
    public var contactOrder: ContactOrder {
        get { preferences.contactOrder }
        set {
            guard newValue != preferences.contactOrder else { return }
            preferences.contactOrder = newValue
            contactLimit = Self.pageOfContacts
            arrangeContacts()
        }
    }

    /* --- Chez Gmail --- */

    private struct Mark: Codable { var before: Date?; var isOver = false }

    /// Une lecture commencée se termine toute seule, même si on ne rouvre pas le carnet.
    func resumeContacts() async {
        guard !scan.hasStarted || scan.hasFailed, let mark = await library.state(Mark.self, "contacts"), !mark.isOver else { return }
        await readContacts(quietly: true)
    }

    /// Les personnes à qui j'ai écrit, en remontant mes envois. La lecture reprend où elle s'était arrêtée.
    /// Le début vient tout de suite, la suite passe après tout le reste. `quietly` : personne n'attend, même le début.
    public func readContacts(asked: Bool = false, quietly: Bool = false) async {
        guard isConfirmed, !isClosed, !scan.isReading, !scan.isOver else { return }
        (scan.isReading, scan.hasFailed) = (true, false)
        let round = scanRound
        defer { if round == scanRound { scan.isReading = false } }
        if !scan.hasStarted {
            let mark = await library.state(Mark.self, "contacts")
            guard round == scanRound else { return }
            (scan.hasStarted, scan.before, scan.isOver) = (true, mark?.before, mark?.isOver ?? false)
        }
        for step in 0... {
            guard !scan.isOver, !isClosed else { return }
            let priority: Pace.Priority = quietly || step >= (asked ? 4 : 2) ? .download : asked ? .reading : .background
            // Un partage de connexion se paie souvent au volume : la suite attendra qu'on la demande.
            if priority == .download, downloads.isMetered { return }
            do {
                let query = scan.before.map { "before:\(Int($0.timeIntervalSince1970))" }
                let page = try await loader.page(label: "SENT", q: query, page: scan.token, max: 50, priority)
                guard !isClosed, round == scanRound else { return }
                (scan.token, scan.isOver) = (page.next, page.next == nil)
                // Gmail range par dernier message : ce qui suit n'est jamais plus récent.
                let reached = page.threads.compactMap { $0.messages.last?.date }.min().map { $0.addingTimeInterval(1) }
                await library.setState(Mark(before: reached ?? scan.before, isOver: scan.isOver), "contacts")
                refreshDirectory()
            } catch {
                if round == scanRound, note(error) != nil { scan.hasFailed = true }
                return
            }
        }
    }

    /// Demande à Gmail les non lus de mes contacts : ce Mac ne connaît pas tous les anciens, et certains ont pu être lus ailleurs.
    /// Du dernier échange au plus ancien, par paquets d'adresses : la liste se complète en avançant.
    public func checkUnread() {
        guard asksUnread, isDirectory, isConfirmed, !isClosed, !isOffline, unreadTask == nil else { return }
        if unreadScan.since.timeIntervalSinceNow < -600 { (unreadScan.checked, unreadScan.since) = ([], Date()) }
        guard directory.contains(where: { !unreadScan.checked.contains($0.address.email) }) else { return unreadScan.hasFailed = false }
        (unreadScan.isReading, unreadScan.hasFailed) = (true, false)
        unreadTask = Task {
            while asksUnread, isDirectory, !Task.isCancelled, !isClosed {
                let left = directory.filter { !unreadScan.checked.contains($0.address.email) }
                let batch = Contacts.sorted(left, .recent).prefix(40).map(\.address.email)
                if batch.isEmpty { break }
                do {
                    try await checkUnread(batch, unreadScan.checked.isEmpty ? .reading : .background)
                    unreadScan.checked.formUnion(batch)
                } catch {
                    if note(error) != nil { unreadScan.hasFailed = true }
                    break
                }
            }
            // La liste dit déjà ce qu'on vient d'apprendre quand la lecture s'annonce finie.
            await directoryTask?.value
            (unreadScan.isReading, unreadTask) = (false, nil)
        }
    }
    private struct Unanswered: Error {}
    /// Assez pour savoir qui a écrit. Au-delà, le compte d'une même personne s'arrête là.
    private static let mostUnread = 100
    private func checkUnread(_ people: [String], _ priority: Pace.Priority) async throws {
        let there = try await api.index("is:unread {\(people.map { "from:\($0)" }.joined(separator: " "))}", priority: priority)
        // Ce qu'on vient de lire ou de marquer ici, Gmail ne le sait peut-être pas encore.
        let here = await library.unread(), waiting = Set(deeds.flatMap(\.messages))
        let known = Set(here.map(\.id)), real = Set(there.map(\.id)), asked = Set(people)
        let missing = there.filter { !known.contains($0.id) && !waiting.contains($0.id) }.map(\.thread).unique
        // Une seule personne peut en avoir des milliers : à part, elle ne cache pas les autres.
        if missing.count > Self.mostUnread, people.count > 1 {
            let half = people.count / 2
            try await checkUnread(Array(people[..<half]), priority)
            return try await checkUnread(Array(people[half...]), priority)
        }
        let stale = here.filter { asked.contains($0.sender) && !real.contains($0.id) && !waiting.contains($0.id) }.map(\.thread)
        let threads = (missing.prefix(Self.mostUnread) + stale).unique
        guard !threads.isEmpty else { return }
        guard await verify(threads) else { throw Unanswered() }
    }

    func contactTextChanged() {
        contactLimit = Self.pageOfContacts
        arrangeContacts()
        contactTask?.cancel()
        scan.isSeeking = false
        let text = String(contactText.filter { !"\"(){}:".contains($0) }).trimmed
        guard isDirectory, text.count > 2, isConfirmed, !isOffline else { return }
        scan.isSeeking = true
        contactTask = Task {
            try? await Task.sleep(for: .milliseconds(450))
            guard !Task.isCancelled, !isClosed else { return }
            // Ce qui revient rejoint la copie de ce Mac, donc le carnet.
            _ = try? await loader.page(label: nil, q: "{from:\"\(text)\" to:\"\(text)\"}", page: nil, max: 20, .reading)
            guard !Task.isCancelled, !isClosed else { return }
            refreshDirectory()
            await directoryTask?.value
            if !Task.isCancelled { scan.isSeeking = false }
        }
    }
}
