import Foundation

/// Une demande à Gmail, que la vraie boîte et la démo comprennent de la même façon.
struct GmailRequest: Sendable {
    enum Method: String, Sendable { case get = "GET", post = "POST", put = "PUT", patch = "PATCH", delete = "DELETE" }

    /// Un e-mail complet à transmettre.
    struct Envelope: Sendable {
        enum Kind: Sendable { case message, draft, sendDraft(String) }
        var raw: Data
        var threadId: String?
        var kind: Kind

        /// La forme attendue par Gmail ; sans `raw` quand l'e-mail voyage à côté.
        func json(inline: Bool) throws -> Data {
            struct Inner: Encodable { var raw: String?; var threadId: String? }
            struct Draft: Encodable { var id: String?; var message: Inner }
            let inner = Inner(raw: inline ? raw.base64url : nil, threadId: threadId)
            switch kind {
            case .message: return try JSONEncoder().encode(inner)
            case .draft: return try JSONEncoder().encode(Draft(id: nil, message: inner))
            case .sendDraft(let id): return try JSONEncoder().encode(Draft(id: id, message: inner))
            }
        }
    }

    var method: Method = .get
    /// Morceaux du chemin, sans encodage : « threads », identifiant, « modify ».
    var path: [String]
    var query: [(String, String)] = []
    var body: Data?
    var envelope: Envelope?

    init(_ method: Method = .get, _ path: String..., query: [(String, String?)] = []) {
        (self.method, self.path) = (method, path)
        self.query = query.compactMap { name, value in value.map { (name, $0) } }
    }
    func with(_ body: some Encodable) throws -> GmailRequest {
        var next = self
        next.body = try JSONEncoder().encode(body)
        return next
    }
    func with(_ envelope: Envelope) -> GmailRequest {
        var next = self
        next.envelope = envelope
        return next
    }
    func first(_ name: String) -> String? { query.first { $0.0 == name }?.1 }
}

protocol GmailTransport: Sendable {
    var isDemo: Bool { get }
    var fallbackName: String { get }
    func send(_ request: GmailRequest) async throws -> Data
}

/// Donne un jeton d'accès valable, en le renouvelant au besoin.
public protocol TokenSource: Sendable {
    func accessToken(renew: Bool) async throws -> String
}

/// Dit si quelque chose a déjà quitté le Mac.
private final class Trace: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    private let lock = NSLock()
    private var task: URLSessionTask?
    var hasSent: Bool { lock.withLock { (task?.countOfBytesSent ?? 0) > 0 } }
    func urlSession(_ session: URLSession, didCreateTask task: URLSessionTask) { lock.withLock { self.task = task } }
}

/// Parle directement à Gmail depuis le Mac : aucun serveur de Pli entre les deux.
struct GoogleTransport: GmailTransport {
    let tokens: any TokenSource
    var session = URLSession(configuration: {
        // Les messages ne passent pas par le cache du système : la copie locale de Pli est la seule.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        return configuration
    }())
    let isDemo = false
    let fallbackName = ""

    private static let host = "https://gmail.googleapis.com"
    private static let inlineLimit = 3_000_000
    /// Avec ces erreurs, rien n'a quitté le Mac.
    private static let unsent: Set<URLError.Code> = [
        .notConnectedToInternet, .cannotFindHost, .cannotConnectToHost, .dnsLookupFailed, .dataNotAllowed, .internationalRoamingOff, .callIsActive, .secureConnectionFailed,
    ]

    func urlRequest(_ request: GmailRequest) throws -> URLRequest {
        var type = "application/json"
        var payload = request.body
        var upload = false
        if let envelope = request.envelope {
            if envelope.raw.count > Self.inlineLimit {
                // Au-delà de quelques Mo, Gmail attend l'e-mail à côté de sa description.
                upload = true
                let boundary = "pli_\(UUID().uuidString)"
                type = "multipart/related; boundary=\(boundary)"
                var data = Data("--\(boundary)\r\nContent-Type: application/json; charset=UTF-8\r\n\r\n".utf8)
                data.append(try envelope.json(inline: false))
                data.append(Data("\r\n--\(boundary)\r\nContent-Type: message/rfc822\r\n\r\n".utf8))
                data.append(envelope.raw)
                data.append(Data("\r\n--\(boundary)--".utf8))
                payload = data
            } else { payload = try envelope.json(inline: true) }
        }
        var parts = URLComponents(string: Self.host)!
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/@+;"))
        parts.percentEncodedPath = (upload ? "/upload" : "") + "/gmail/v1/users/me/"
            + request.path.map { $0.addingPercentEncoding(withAllowedCharacters: allowed) ?? $0 }.joined(separator: "/")
        let query = request.query + (upload ? [("uploadType", "multipart")] : [])
        if !query.isEmpty {
            // URLComponents laisse passer « + », que Google lirait comme une espace.
            parts.percentEncodedQuery = query.map { "\($0.0)=\($0.1.addingPercentEncoding(withAllowedCharacters: Mime.token) ?? "")" }.joined(separator: "&")
        }
        var out = URLRequest(url: parts.url!)
        out.httpMethod = request.method.rawValue
        out.httpBody = payload
        if payload != nil { out.setValue(type, forHTTPHeaderField: "Content-Type") }
        return out
    }

    func send(_ request: GmailRequest) async throws -> Data {
        var call = try urlRequest(request)
        var renewed = false
        var attempt = 0
        while true {
            call.setValue("Bearer \(try await tokens.accessToken(renew: false))", forHTTPHeaderField: "Authorization")
            let (data, response): (Data, URLResponse)
            let trace = Trace()
            do { (data, response) = try await session.data(for: call, delegate: trace) }
            catch let error as URLError {
                if error.code == .cancelled { throw CancellationError() }
                // Seul un envoi craint d'être fait deux fois.
                throw request.envelope == nil || (Self.unsent.contains(error.code) && !trace.hasSent) ? GmailError.offline : GmailError.cut
            }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return data }
            if status == 401 {
                if renewed { throw GmailError.signedOut }
                renewed = true
                _ = try await tokens.accessToken(renew: true)
                continue
            }
            let (reason, message) = Self.explain(data)
            let limited = status == 429 || (status == 403 && reason.lowercased().contains("ratelimit"))
            // Un envoi n'est rejoué que sur une limite de débit : là, Gmail n'a rien traité.
            let retryable = limited || (status >= 500 && request.method == .get)
            if retryable, attempt < (limited ? 1 : 3) {
                try await Task.sleep(for: .milliseconds(300 * (1 << attempt) + Int.random(in: 0..<200)))
                attempt += 1
                continue
            }
            throw GmailError(status: limited ? 429 : status, message: message.isEmpty ? "Gmail a répondu \(status)." : message)
        }
    }

    private static func explain(_ data: Data) -> (reason: String, message: String) {
        struct Failure: Decodable {
            struct Detail: Decodable { var reason: String? }
            struct Body: Decodable { var message: String?; var errors: [Detail]? }
            var error: Body
        }
        let failure = try? JSONDecoder().decode(Failure.self, from: data)
        return (failure?.error.errors?.first?.reason ?? "", failure?.error.message ?? "")
    }
}
