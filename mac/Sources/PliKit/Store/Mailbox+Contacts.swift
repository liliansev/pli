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

    func openDirectory() {
        refreshDirectory()
        // Une lecture coupée reprend dès qu'on revient ici, ou au retour du réseau.
        if !scan.hasStarted || scan.hasFailed { Task { await readContacts() } }
    }

    /// Mes adresses ont changé : les personnes sont à retrouver, mes envois aussi.
    func restartContacts() async {
        scanRound += 1
        await library.forgetFaces()
        (scan.hasStarted, scan.token, scan.before, scan.isOver) = (false, nil, nil, false)
        acquaintances = []
        for thread in summaries.values { Contacts.meet(thread, mine: mine, known: &acquaintances) }
        fillContacts()
        if isDirectory, !scan.isReading { openDirectory() }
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
                let found = await library.contacts()
                guard !isClosed else { return }
                let known = acquaintances
                acquaintances.formUnion(found.lazy.filter(\.isReal).map(\.address.email))
                if acquaintances != known, !isDirectory { rebuild() }
                let choices = preferences.shelves
                let next = found.filter { contact in
                    guard !mine.contains(contact.address.email) else { return false }
                    return choices[contact.address.email].map { $0 == Shelf.people.rawValue } ?? contact.isReal
                }
                if next != directory { directory = next; arrangeContacts() }
                if !isFillingContacts, directoryStatus != .ready { directoryStatus = .ready }
                // Une rafale de messages ne relit pas le carnet à chaque fois.
                if directoryIsStale { try? await Task.sleep(for: .milliseconds(250)) }
            } while directoryIsStale && !Task.isCancelled
            directoryTask = nil
        }
    }

    func arrangeContacts() {
        let next = Contacts.sorted(Contacts.find(contactText, in: directory), preferences.contactOrder)
        if next != listedContacts { listedContacts = next }
    }
    public var contactOrder: ContactOrder {
        get { preferences.contactOrder }
        set { preferences.contactOrder = newValue; arrangeContacts() }
    }

    /* --- Chez Gmail --- */

    private struct Mark: Codable { var before: Date?; var isOver = false }

    /// Les personnes à qui j'ai écrit, en remontant mes envois. La lecture reprend où elle s'était arrêtée.
    public func readContacts(asked: Bool = false) async {
        guard isConfirmed, !isClosed, !scan.isReading, !scan.isOver else { return }
        (scan.isReading, scan.hasFailed) = (true, false)
        defer { scan.isReading = false }
        let round = scanRound
        if !scan.hasStarted {
            let mark = await library.state(Mark.self, "contacts")
            guard round == scanRound else { return }
            (scan.hasStarted, scan.before, scan.isOver) = (true, mark?.before, mark?.isOver ?? false)
        }
        for _ in 0..<(asked ? 4 : 2) where !scan.isOver && !isClosed {
            do {
                let query = scan.before.map { "before:\(Int($0.timeIntervalSince1970))" }
                let page = try await loader.page(label: "SENT", q: query, page: scan.token, max: 50, asked ? .reading : .background)
                guard !isClosed, round == scanRound else { return }
                (scan.token, scan.isOver) = (page.next, page.next == nil)
                // Gmail range par dernier message : ce qui suit n'est jamais plus récent.
                let reached = page.threads.compactMap { $0.messages.last?.date }.min().map { $0.addingTimeInterval(1) }
                await library.setState(Mark(before: reached ?? scan.before, isOver: scan.isOver), "contacts")
                refreshDirectory()
            } catch {
                if note(error) != nil { scan.hasFailed = true }
                return
            }
        }
    }

    func contactTextChanged() {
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
