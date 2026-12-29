import Foundation

/// Les réglages que lit aussi le petit programme lancé par l'IA : il partage ceux de l'app.
public enum AIKeys {
    public static let opens = "opensToAI", prepares = "letsAIPrepare"
    /// La variable où l'IA garde son code.
    public static let code = "PLI_CODE"
}

/// La dernière IA venue lire ou préparer.
public struct AIVisit: Codable, Hashable, Sendable {
    public var name: String
    public var date: Date
    /// Chaque IA se présente à sa façon : « claude-code », « codex-mcp-client ».
    static func name(_ client: String) -> String {
        let known = [("claude-code", "Claude Code"), ("claude", "Claude"), ("codex", "Codex"), ("chatgpt", "ChatGPT"), ("openai", "ChatGPT"), ("cursor", "Cursor"), ("gemini", "Gemini"), ("mistral", "Mistral"), ("visual studio code", "VS Code")]
        let plain = client.lowercased()
        return known.first { plain.hasPrefix($0.0) }?.1 ?? (client.trimmed.isEmpty ? "Une IA" : Brief.oneLine(client, 40))
    }
}

/// Une demande passée à l'app par le petit programme que l'IA a lancé.
public struct AIRequest: Codable, Sendable {
    var code: String, client: String, tool: String, arguments: JSON
    public init(code: String, client: String, tool: String, arguments: JSON) { (self.code, self.client, self.tool, self.arguments) = (code, client, tool, arguments) }
}

extension Session {
    /// Ce que l'app répond à une IA. L'interrupteur et le code d'abord : rien d'autre ne se dit avant.
    public func serve(_ request: AIRequest) async -> AIAnswer {
        guard preferences.opensToAI else { return .closed }
        guard !preferences.aiCode.isEmpty, request.code == preferences.aiCode else { return .no("Ce code n’est plus le bon. La personne doit rebrancher son IA depuis Pli, Réglages, Général, « Mon IA ».") }
        // Pli s'ouvre peut-être tout juste.
        for _ in 0..<150 { if mailbox != nil { break }; if case .welcome = phase { break }; try? await Task.sleep(for: .milliseconds(100)) }
        guard let box = mailbox else { return .no("Aucune boîte n’est ouverte dans Pli : la personne doit d’abord s’y connecter.") }
        let found = await box.serve(request.tool, request.arguments, writes: preferences.letsAIPrepare)
        // Coupé pendant la lecture : la réponse ne sort plus.
        guard preferences.opensToAI, mailbox === box else { return .closed }
        preferences.aiVisit = AIVisit(name: AIVisit.name(request.client), date: Date())
        return found
    }
}
extension AIAnswer {
    public static let closed = no("Pli n’est pas ouvert aux IA. La personne peut l’autoriser dans Pli, Réglages, Général, « Mon IA ».")
}

#if os(macOS)
/// Le passage entre l'app et le programme lancé par l'IA : une prise dans le dossier de l'app, que ni le réseau ni un autre compte du Mac ne voient.
///
/// Une connexion par demande : une ligne arrive, une ligne repart.
public final class AIDoor: Sendable {
    public typealias Answer = @Sendable (AIRequest) async -> AIAnswer
    private let socket: Int32
    private let source: any DispatchSourceRead
    private let path: String

    /// Dans son bac à sable, l'app a son dossier à elle. Le nom d'une prise ne peut pas dépasser 103 lettres : au plus près de la racine.
    public static var standard: String {
        let home = ProcessInfo.processInfo.environment["APP_SANDBOX_CONTAINER_ID"] == nil ? URL.temporaryDirectory.appending(path: "pli-\(getuid())-\(Bundle.main.bundleIdentifier ?? "")") : URL.libraryDirectory.appending(path: "ia")
        return home.path(percentEncoded: false) + ".sock"
    }

    /// `nil` : la prise n'a pas pu s'ouvrir.
    public init?(_ path: String = AIDoor.standard, _ answer: @escaping Answer) {
        guard let place = Self.address(path) else { return nil }
        let socket = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard socket >= 0 else { return nil }
        // Une app arrêtée d'un coup laisse la sienne derrière elle.
        unlink(path)
        guard Self.with(place, { bind(socket, $0, $1) }) == 0, chmod(path, 0o600) == 0, listen(socket, 16) == 0 else { close(socket); return nil }
        let source = DispatchSource.makeReadSource(fileDescriptor: socket, queue: .global(qos: .userInitiated))
        source.setEventHandler {
            let one = accept(socket, nil, nil)
            guard one >= 0 else { return }
            var (user, group) = (uid_t.max, gid_t.max)
            guard getpeereid(one, &user, &group) == 0, user == getuid() else { close(one); return }
            Self.tune(one, seconds: 10)
            // La lecture attend : elle n'occupe pas la file des autres.
            Thread.detachNewThread {
                guard let line = Self.line(one), let request = try? JSONDecoder().decode(AIRequest.self, from: line) else { close(one); return }
                Task {
                    let data = (try? JSONEncoder().encode(await answer(request))) ?? Data()
                    // Écrire attend l'autre, parfois longtemps : pas sur la file que partage toute l'app.
                    Thread.detachNewThread { Self.send(data, one); close(one) }
                }
            }
        }
        source.setCancelHandler { close(socket) }
        source.resume()
        (self.socket, self.source, self.path) = (socket, source, path)
    }
    public func shut() { unlink(path); source.cancel() }

    /// Du côté du petit programme. `nil` : personne n'écoute, Pli est fermé.
    public static func ask(_ request: AIRequest, _ path: String = AIDoor.standard) -> AIAnswer? {
        guard let place = address(path), let data = try? JSONEncoder().encode(request) else { return nil }
        let one = Darwin.socket(AF_UNIX, SOCK_STREAM, 0)
        guard one >= 0 else { return nil }
        defer { close(one) }
        guard with(place, { connect(one, $0, $1) }) == 0 else { return nil }
        // Une longue discussion peut demander du temps à Gmail.
        tune(one, seconds: 120)
        send(data, one)
        guard let line = line(one), let found = try? JSONDecoder().decode(AIAnswer.self, from: line) else { return .no("Pli n’a pas répondu. Réessaie dans un instant.") }
        return found
    }

    /* --- Le tuyau --- */

    private static let most = 8 * 1024 * 1024
    private static func address(_ path: String) -> sockaddr_un? {
        var place = sockaddr_un()
        guard path.utf8.count < MemoryLayout.size(ofValue: place.sun_path) else { return nil }
        place.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &place.sun_path) { $0.copyBytes(from: path.utf8) }
        return place
    }
    private static func with(_ place: sockaddr_un, _ work: (UnsafePointer<sockaddr>, socklen_t) -> Int32) -> Int32 {
        withUnsafePointer(to: place) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { work($0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    }
    private static func tune(_ one: Int32, seconds: Int) {
        var (wait, on) = (timeval(tv_sec: seconds, tv_usec: 0), Int32(1))
        setsockopt(one, SOL_SOCKET, SO_RCVTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(one, SOL_SOCKET, SO_SNDTIMEO, &wait, socklen_t(MemoryLayout<timeval>.size))
        // L'autre est parti : on l'apprend par une erreur, pas par un arrêt de l'app.
        setsockopt(one, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }
    private static func line(_ one: Int32) -> Data? {
        var (found, piece) = (Data(), [UInt8](repeating: 0, count: 65_536))
        while found.count < most {
            let count = read(one, &piece, piece.count)
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return nil }
            if let end = piece[..<count].firstIndex(of: 10) { return found + piece[..<end] }
            found.append(contentsOf: piece[..<count])
        }
        return nil
    }
    private static func send(_ data: Data, _ one: Int32) {
        let all = [UInt8](data + [10])
        var at = 0
        while at < all.count {
            let count = all[at...].withUnsafeBytes { write(one, $0.baseAddress, $0.count) }
            if count < 0, errno == EINTR { continue }
            guard count > 0 else { return }
            at += count
        }
    }
}
#endif
