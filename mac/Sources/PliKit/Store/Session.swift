import Foundation
import Network
import Observation

/// Refuse toute écriture : sert à regarder une vraie boîte sans risquer d'y toucher.
struct ReadOnlyTransport: GmailTransport {
    let inner: any GmailTransport
    var isDemo: Bool { inner.isDemo }
    var fallbackName: String { inner.fallbackName }
    func send(_ request: GmailRequest) async throws -> Data {
        guard request.method == .get else { throw GmailError(status: 403, message: "Lecture seule.") }
        return try await inner.send(request)
    }
}

#if DEBUG
/// La démo sans réseau, pour les essais : « reseau coupe » dans le pilote.
public struct CutTransport: GmailTransport {
    nonisolated(unsafe) public static var isCut = false
    /// Coupé en plein envoi : personne ne sait si Gmail l'a reçu.
    nonisolated(unsafe) public static var dropsSending = false
    let inner: any GmailTransport
    public var isDemo: Bool { inner.isDemo }
    public var fallbackName: String { inner.fallbackName }
    func send(_ request: GmailRequest) async throws -> Data {
        if Self.isCut { throw GmailError.offline }
        if Self.dropsSending, request.method == .post { throw GmailError.cut }
        return try await inner.send(request)
    }
}
#endif

/// Du lancement à la déconnexion : quelle boîte est ouverte, et comment on y est arrivé.
@MainActor @Observable public final class Session {
    public enum Phase {
        case starting
        case welcome(expired: Bool)
        case failed(String)
        case ready(Mailbox)
    }
    /// Ouvre la page de Google et rend l'adresse de retour.
    public typealias Browser = @MainActor (_ page: URL, _ scheme: String) async throws -> URL

    public private(set) var phase = Phase.starting
    public private(set) var isConnecting = false
    public var error: String?
    /// Ce qui attendait encore de partir quand l'accès a expiré : un autre compte l'effacerait.
    public private(set) var leftBehind: String?
    public private(set) var preferences: Preferences
    /// Appelé pour chaque boîte ouverte : l'app y branche ses notifications et ses fenêtres.
    @ObservationIgnored public var onOpen: ((Mailbox) -> Void)?
    /// La boîte se ferme : ses fenêtres n'ont plus lieu d'être. `expired` : Google ne reconnaît plus l'accès, et tout ce qui est gardé ici attend la prochaine connexion.
    @ObservationIgnored public var onClose: ((_ expired: Bool) -> Void)?

    @ObservationIgnored private let client: GoogleClient?
    @ObservationIgnored private let auth: GoogleAuth?
    @ObservationIgnored private var defaults: UserDefaults
    @ObservationIgnored private var presentation: DemoServer?
    @ObservationIgnored private let readsOnly: Bool
    @ObservationIgnored private let opened: OpenedFiles
    public let faces: Faces
    @ObservationIgnored private var pulse: Task<Void, Never>?
    @ObservationIgnored private var network: NWPathMonitor?
    /// Change à chaque boîte ouverte ou fermée : une réponse de Google arrivée après ne rouvre rien.
    @ObservationIgnored private var visit = 0
    /// La visite dont on attend la confirmation : celle d'avant ne doit pas bloquer la suivante.
    @ObservationIgnored private var confirming: Int?
    @ObservationIgnored private var link: (api: GmailAPI, library: Library)?

    private enum Account: String { case demo, google }
    private var account: Account? {
        get { Account(rawValue: defaults.string(forKey: "account") ?? "") }
        set { defaults.set(newValue?.rawValue, forKey: "account") }
    }

    public init(client: GoogleClient? = .bundled, defaults: UserDefaults = .standard, readsOnly: Bool = false, opened: OpenedFiles = .standard, faces: Faces? = nil) {
        (self.client, self.defaults, self.readsOnly, self.opened, self.faces) = (client, defaults, readsOnly, opened, faces ?? .shared)
        auth = client.map { GoogleAuth(client: $0) }
        preferences = Preferences(defaults)
        self.faces.preferences = preferences
    }

    /// L’app de présentation ne possède ni client Google, ni préférences de courrier sur disque.
    public static func forPresentation() -> Session {
        forPresentation(in: URL.temporaryDirectory.appending(path: "Pli-Presentation"))
    }

    static func forPresentation(in directory: URL) -> Session {
        let session = Session(client: nil, defaults: MemoryDefaults(),
                              opened: OpenedFiles(root: directory.appending(path: "Files")),
                              faces: Faces(root: directory.appending(path: "Faces")))
        session.opened.erase()
        session.presentation = DemoServer(presentation: true)
        return session
    }
    public var isPresentation: Bool { presentation != nil }

    /// Une nouvelle boîte et un nouveau serveur isolent les réponses différées de la démonstration précédente.
    public func restartPresentation() async {
        guard isPresentation, mailbox?.me.demo == true else { return }
        let shelves = preferences.firstShelves
        close()
        phase = .starting
        opened.erase()
        defaults = MemoryDefaults()
        preferences = Preferences(defaults)
        preferences.gatherInbox(with: shelves)
        faces.preferences = preferences
        presentation = DemoServer(presentation: true)
        await startDemo()
    }

    public func receiveExample(code: Bool = false) async {
        guard let presentation, let box = mailbox, box.me.demo, box.isConfirmed else { return }
        if code { await presentation.receiveCodeExample() }
        else { await presentation.receiveExample() }
        guard mailbox === box else { return }
        await box.sync()
    }

    public var canConnect: Bool { client != nil }
    public var mailbox: Mailbox? { if case .ready(let box) = phase { box } else { nil } }

    /// Reprend là où on s'était arrêté.
    public func start() async {
        if isPresentation { return await startDemo() }
        switch account {
        case .demo: await startDemo()
        case .google where auth != nil: await openGmail()
        default: phase = .welcome(expired: false)
        }
    }

    public func startDemo() async {
        account = .demo
        if let presentation {
            await open(presentation, Library(url: nil))
            // La relance d’exemple peut se trouver au-delà de la première page.
            if let box = mailbox, box.me.demo {
                let inbox = Mailbox.ListKey(view: Folder.inbox.rawValue)
                while !Task.isCancelled, !box.isClosed, let page = box.lists[inbox], page.isOpen, !page.loadingMore {
                    guard await box.deepen(inbox) else { break }
                }
            }
        } else {
            await openDemo()
        }
        if !readsOnly, let box = mailbox, box.me.demo, !defaults.bool(forKey: "pli2.samplePriorities"), box.isConfirmed {
            if box.todos.isEmpty { box.addSamplePriorities() }
            defaults.set(true, forKey: "pli2.samplePriorities")
        }
    }

    private func openDemo() async {
        #if DEBUG
        // « -latence 0.35 » : une lecture aussi lente que chez Gmail, pour les mesures.
        let latency = defaults.double(forKey: "latence")
        // « -base nom » : une copie sur le disque, dans le dossier temporaire de l'app, pour essayer une fermeture. « -coupe YES » : lancer sans réseau.
        CutTransport.isCut = defaults.bool(forKey: "coupe")
        let place = defaults.string(forKey: "base").map { URL.temporaryDirectory.appending(path: $0) }
        await open(CutTransport(inner: latency > 0 ? DemoServer(latency: latency) : DemoServer()), Library(url: place))
        #else
        await open(DemoServer(), Library(url: nil))
        #endif
    }

    public func connect(_ browser: Browser) async {
        guard let client, let auth, !isConnecting else { return }
        (isConnecting, error) = (true, nil)
        defer { isConnecting = false }
        do {
            let signIn = SignIn(client: client)
            try await auth.finish(signIn, answer: try await browser(signIn.url, client.scheme))
            account = .google
            // Peut-être un autre compte : la copie d'ici ne se montre qu'une fois Google d'accord.
            await openGmail(showsCopy: false)
        } catch is CancellationError {
        } catch { self.error = explain(error) }
    }

    private func openGmail(showsCopy: Bool = true) async {
        guard let auth else { return }
        await open(GoogleTransport(tokens: auth), Library(url: Library.standard), showsCopy: showsCopy)
    }

    func open(_ transport: any GmailTransport, _ library: Library, showsCopy: Bool = true) async {
        phase = .starting
        visit += 1
        let asked = visit
        if !transport.isDemo, !showsCopy { defaults.set(true, forKey: "pli2.verifyAccount") }
        let slow: @Sendable (Bool) -> Void = { [weak self] slow in Task { @MainActor in self?.mailbox?.isSlowed = slow } }
        let api = GmailAPI(transport: readsOnly ? ReadOnlyTransport(inner: transport) : transport, pace: Pace(unlimited: transport.isDemo, onSlow: slow))
        let known = await library.state(Me.self, "me")
        let owner = await library.state(String.self, "owner")
        guard asked == visit else { return }
        preferences.migrateLegacy(known, owner: owner, demo: transport.isDemo)
        // Après une nouvelle autorisation, même un redémarrage hors ligne attend la confirmation.
        if showsCopy, transport.isDemo || !defaults.bool(forKey: "pli2.verifyAccount"),
           let known, known.demo == transport.isDemo, known.email == owner {
            let box = Mailbox(me: known, api: api, library: library, preferences: preferences, opened: opened)
            await box.restore()
            guard asked == visit else { box.stop(); return }
            show(box)
        }
        link = (api, library)
        watchNetwork()
        await confirm()
    }

    /// Demande à Google à qui est cette boîte. Tant qu'il n'a pas répondu, la copie locale se lit, mais rien ne part.
    private func confirm(again: Bool = false) async {
        let asked = visit
        guard let (api, library) = link, confirming != asked else { return }
        confirming = asked
        defer { if confirming == asked { confirming = nil } }
        do {
            // Par la boîte ouverte quand il y en a une : elle sait alors si le réseau est là.
            let me = try await (mailbox?.api ?? api).me()
            guard asked == visit else { return }
            let isSame = mailbox.map { $0.me.email == me.email && $0.mine == Set(me.aliases) } ?? false
            if !isSame, let old = mailbox {
                // Ce qui attendait dans l'ancienne boîte doit être écrit avant de savoir à qui est ce disque.
                old.park()
                old.stop()
                await old.saved()
            }
            guard asked == visit else { return }
            if !me.demo, let owner = await library.state(String.self, "owner"), owner != me.email {
                // claim() efface les cibles et pièces des réponses. Ne jamais séparer
                // les textes de leurs destinataires en remplaçant cette copie.
                let waiting = await library.hasLocalWriting()
                guard asked == visit else { return }
                if waiting || preferences.hasText(for: owner) {
                    defaults.set(true, forKey: "pli2.verifyAccount")
                    close(expired: true)
                    phase = .welcome(expired: true)
                    error = "Des messages attendent encore sur cet appareil. Reconnecte le compte précédent pour les retrouver avant de changer de compte."
                    return
                }
            }
            guard asked == visit else { return }
            if await library.claim(me.email) {
                guard asked == visit else { return }
                opened.erase()
                faces.erase()
                // L’autorisation des IA locales ne vaut que pour la boîte précédente.
                if !me.demo { preferences.closeToAI() }
            }
            await library.setState(me, "me")
            guard asked == visit else { return }
            if !me.demo { defaults.removeObject(forKey: "pli2.verifyAccount") }
            faces.open(me.email, isLive: !me.demo)
            if isSame, let box = mailbox { await box.start(me) }
            else {
                let box = Mailbox(me: me, api: api, library: library, preferences: preferences, opened: opened)
                // Tout ce que ce Mac garde, réponses commencées comprises : seules mes adresses ont pu changer.
                await box.restore()
                if let presentation { await box.preparePresentation(presentation) }
                guard asked == visit else { box.stop(); return }
                show(box)
                await box.start()
            }
        } catch {
            guard asked == visit else { return }
            if (error as? GmailError)?.status == 401 { return expire() }
            // Hors connexion, la liste le dit déjà. Et une même panne ne s'annonce qu'une fois.
            if let box = mailbox { if !again, !box.isOffline { box.showError(error) } } else { phase = .failed(explain(error)) }
        }
    }

    /// Le battement de l'app : relever le courrier, ou retrouver Google si le lancement s'est fait sans réseau.
    func beat() async {
        guard let box = mailbox else { return }
        faces.beat()
        if box.isConfirmed { await box.sync() } else { await confirm(again: true); await mailbox?.landReminders() }
    }

    /// Le réseau revient : ce qui attendait part tout de suite, sans attendre le prochain battement.
    private func watchNetwork() {
        guard network == nil, account == .google else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if case .failed = self.phase { await self.confirm() } else { await self.beat() }
            }
        }
        monitor.start(queue: .global(qos: .utility))
        network = monitor
    }

    private func show(_ box: Mailbox) {
        box.readsOnly = readsOnly
        box.onSignedOut = { [weak self] in self?.expire() }
        // Une boîte d'exemple sans aucun passé ne montrerait rien de l'accueil.
        if box.me.demo, box.journal.week(Date()).isEmpty { box.journal = .sample(Date()) }
        if box.me.demo { (box.flow, box.hasSampleFlow) = (.sample(Date()), true) }
        box.goHome()
        faces.open(box.me.email, isLive: !box.me.demo)
        onOpen?(box)
        phase = .ready(box)
        faces.beat()
        pulse?.cancel()
        pulse = Task { [weak self, weak box] in
            while !Task.isCancelled {
                guard let seconds = box.map({ $0.me.demo ? 3 : $0.isActive ? 12 : 30 }) else { return }
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { await self?.beat() }
            }
        }
    }

    /// Google ne reconnaît plus l'accès : on garde la copie locale, seule la connexion est à refaire.
    private func expire() {
        // Dit deux fois, par la synchro et par la vérification du compte : la seconde ne trouverait plus rien à annoncer.
        guard account == .google, mailbox != nil || link != nil else { return }
        mailbox?.park()
        leftBehind = mailbox?.unsent
        close(expired: true)
        phase = .welcome(expired: true)
    }
    private func close(expired: Bool = false) {
        visit += 1
        link = nil
        network?.cancel()
        network = nil
        pulse?.cancel()
        mailbox?.stop()
        faces.close()
        onClose?(expired)
    }

    /// Faux : Gmail n'a pas pris un message en cours d'écriture, qui serait perdu. `losing` : ceux qu'on accepte de perdre.
    @discardableResult public func signOut(losing: Set<UUID> = []) async -> Bool {
        if isPresentation { await restartPresentation(); return true }
        for model in (mailbox?.composers).map({ Array($0.values) }) ?? [] { await model.close() }
        await mailbox?.flush()
        if let left = mailbox?.unsaved, !losing.isSuperset(of: left.map(\.id)) { return false }
        close()
        let wasGoogle = account == .google
        let known = mailbox?.me.email
        if let scope = mailbox?.preferenceScope {
            defaults.removeObject(forKey: scope + ".handoff")
            defaults.removeObject(forKey: scope + ".quickPhrases")
        }
        if account == .demo { defaults.removeObject(forKey: "pli2.samplePriorities") }
        account = nil
        preferences.forgetTexts(known)
        opened.erase()
        faces.erase()
        phase = .welcome(expired: false)
        if wasGoogle {
            await Library(url: Library.standard).erase()
            if await auth?.signOut() == false {
                error = "Tout est effacé de \(Device.this), mais Google n’a pas répondu. Pour lui retirer l’accès de Pli, va sur myaccount.google.com/permissions."
            }
        }
        return true
    }
}

private extension Library {
    /// Évite de désérialiser des pièces potentiellement très lourdes.
    func hasLocalWriting() -> Bool {
        Self.number(db, """
            SELECT EXISTS(SELECT 1 FROM unsaved)
                OR EXISTS(SELECT 1 FROM outbox)
                OR EXISTS(SELECT 1 FROM state WHERE id = 'replyFiles' AND length(json) > 2)
            """) != 0
    }
}
