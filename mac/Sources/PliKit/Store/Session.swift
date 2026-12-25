import Foundation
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
    public let preferences: Preferences
    /// Appelé pour chaque boîte ouverte : l'app y branche ses notifications et ses fenêtres.
    @ObservationIgnored public var onOpen: ((Mailbox) -> Void)?
    /// La boîte se ferme : ses fenêtres n'ont plus lieu d'être.
    @ObservationIgnored public var onClose: (() -> Void)?

    @ObservationIgnored private let client: GoogleClient?
    @ObservationIgnored private let auth: GoogleAuth?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let readsOnly: Bool
    @ObservationIgnored private let opened: OpenedFiles
    @ObservationIgnored private var pulse: Task<Void, Never>?

    private enum Account: String { case demo, google }
    private var account: Account? {
        get { Account(rawValue: defaults.string(forKey: "account") ?? "") }
        set { defaults.set(newValue?.rawValue, forKey: "account") }
    }

    public init(client: GoogleClient? = .bundled, defaults: UserDefaults = .standard, readsOnly: Bool = false, opened: OpenedFiles = .standard) {
        (self.client, self.defaults, self.readsOnly, self.opened) = (client, defaults, readsOnly, opened)
        auth = client.map { GoogleAuth(client: $0) }
        preferences = Preferences(defaults)
    }

    public var canConnect: Bool { client != nil }
    public var mailbox: Mailbox? { if case .ready(let box) = phase { box } else { nil } }

    /// Reprend là où on s'était arrêté.
    public func start() async {
        switch account {
        case .demo: await startDemo()
        case .google where auth != nil: await openGmail()
        default: phase = .welcome(expired: false)
        }
    }

    public func startDemo() async {
        account = .demo
        #if DEBUG
        // « -latence 0.35 » : une lecture aussi lente que chez Gmail, pour les mesures.
        let latency = defaults.double(forKey: "latence")
        await open(latency > 0 ? DemoServer(latency: latency) : DemoServer(), Library(url: nil))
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
            await openGmail()
        } catch is CancellationError {
        } catch { self.error = explain(error) }
    }

    private func openGmail() async {
        guard let auth else { return }
        await open(GoogleTransport(tokens: auth), Library(url: Library.standard))
    }

    private func open(_ transport: any GmailTransport, _ library: Library) async {
        phase = .starting
        let slow: @Sendable (Bool) -> Void = { [weak self] slow in Task { @MainActor in self?.mailbox?.isSlowed = slow } }
        let api = GmailAPI(transport: readsOnly ? ReadOnlyTransport(inner: transport) : transport, pace: Pace(unlimited: transport.isDemo, onSlow: slow))
        // La dernière boîte ouverte s'affiche tout de suite, même sans réseau.
        if let known = await library.state(Me.self, "me") {
            let box = Mailbox(me: known, api: api, library: library, preferences: preferences, opened: opened)
            await box.restore()
            show(box)
        }
        do {
            let me = try await api.me()
            if await library.claim(me.email) { opened.erase() }
            await library.setState(me, "me")
            if let box = mailbox, box.me.email == me.email, box.mine == Set(me.aliases) { await box.start(me) }
            else {
                mailbox?.stop()
                let box = Mailbox(me: me, api: api, library: library, preferences: preferences, opened: opened)
                show(box)
                await box.start()
            }
        } catch {
            if (error as? GmailError)?.status == 401 { return expire() }
            if let box = mailbox { box.showError(error) } else { phase = .failed(explain(error)) }
        }
    }

    private func show(_ box: Mailbox) {
        box.readsOnly = readsOnly
        box.onSignedOut = { [weak self] in self?.expire() }
        onOpen?(box)
        phase = .ready(box)
        pulse?.cancel()
        pulse = Task { [weak box] in
            while !Task.isCancelled {
                guard let seconds = box.map({ $0.me.demo ? 3 : $0.isActive ? 12 : 30 }) else { return }
                try? await Task.sleep(for: .seconds(seconds))
                if !Task.isCancelled { await box?.sync() }
            }
        }
    }

    /// Google ne reconnaît plus l'accès : on garde la copie locale, seule la connexion est à refaire.
    private func expire() {
        guard account == .google else { return }
        close()
        phase = .welcome(expired: true)
    }
    private func close() {
        pulse?.cancel()
        mailbox?.stop()
        onClose?()
    }

    public func signOut() async {
        await mailbox?.flush()
        close()
        let wasGoogle = account == .google
        let known = mailbox?.me.email
        account = nil
        preferences.forgetTexts(known)
        opened.erase()
        phase = .welcome(expired: false)
        if wasGoogle {
            await Library(url: Library.standard).erase()
            await auth?.signOut()
        }
    }
}
