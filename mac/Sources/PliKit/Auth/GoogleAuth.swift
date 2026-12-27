import CryptoKit
import Foundation

public struct SignInError: LocalizedError, Sendable {
    let message: String
    init(_ message: String) { self.message = message }
    public var errorDescription: String? { message }
}

/// L'identité de l'app chez Google. Ce n'est pas un secret : la sécurité vient de PKCE.
public struct GoogleClient: Sendable {
    public let id: String
    public init?(_ id: String?) {
        guard let id = id?.trimmed, id.hasSuffix(Self.suffix) else { return nil }
        self.id = id
    }
    /// Posé dans l'app par le script d'assemblage.
    public static var bundled: GoogleClient? { GoogleClient(Bundle.main.object(forInfoDictionaryKey: "PliGoogleClientID") as? String) }

    private static let suffix = ".apps.googleusercontent.com"
    /// Google renvoie vers l'app par ce schéma d'adresse, qui lui est réservé.
    public var scheme: String { "com.googleusercontent.apps." + id.dropLast(Self.suffix.count) }
    var redirect: String { "\(scheme):/oauth2redirect" }
}

/// Une connexion en cours : la question posée à Google et de quoi vérifier sa réponse.
struct SignIn: Sendable {
    static let mail = "https://mail.google.com/"
    static let scopes = [mail, "https://www.googleapis.com/auth/gmail.settings.basic"]

    let client: GoogleClient
    /// Demande aussi les contacts, d'où viennent les photos. Google remplace l'accord d'avant : on redemande tout d'un coup.
    var photos = false
    /// Le compte déjà ouvert, que Google propose alors en premier.
    var account: String?
    let verifier = Self.random(48)
    let state = Self.random(18)

    private static func random(_ count: Int) -> String {
        var generator = SystemRandomNumberGenerator()
        return Data((0..<count).map { _ in UInt8.random(in: .min ... .max, using: &generator) }).base64url
    }
    var challenge: String { Data(SHA256.hash(data: Data(verifier.utf8))).base64url }

    var url: URL {
        var parts = URLComponents(string: "https://accounts.google.com/o/oauth2/v2/auth")!
        var items = [
            "client_id": client.id, "redirect_uri": client.redirect, "response_type": "code", "scope": (Self.scopes + (photos ? PeopleAPI.scopes : [])).joined(separator: " "),
            "code_challenge": challenge, "code_challenge_method": "S256", "state": state, "prompt": "consent",
        ]
        items["login_hint"] = account
        parts.queryItems = items.sorted { $0.key < $1.key }.map(URLQueryItem.init)
        return parts.url!
    }
    /// Lit la réponse de Google. `state` écarte toute réponse qui ne vient pas de cette demande.
    func code(from answer: URL) throws -> String {
        let items = URLComponents(url: answer, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ name: String) -> String? { items.first { $0.name == name }?.value }
        guard value("state") == state else { throw SignInError("La réponse de Google n’est pas celle attendue. Recommence la connexion.") }
        if value("error") == "access_denied" { throw SignInError(photos ? "Tu n’as pas autorisé Pli à lire tes contacts." : "Tu n’as pas autorisé Pli à ouvrir ta boîte.") }
        guard let code = value("code") else { throw SignInError("Google n’a pas terminé la connexion. Recommence.") }
        return code
    }
}

/// Garde l'accès à Gmail et renouvelle le jeton de courte durée.
actor GoogleAuth: TokenSource {
    private struct Answer: Decodable { var access_token: String; var expires_in: Double; var refresh_token: String?; var scope: String? }
    private struct Refusal: Decodable { var error: String? }

    private let client: GoogleClient
    private let keychain: Keychain
    private let session: URLSession
    private var access: (token: String, until: Date)?
    private var renewal: Task<String, any Error>?
    /// Compte les déconnexions : un accord obtenu pendant l'une d'elles ne doit rien réécrire.
    private var exits = 0

    init(client: GoogleClient, keychain: Keychain = Keychain(), session: URLSession = URLSession(configuration: .ephemeral)) {
        (self.client, self.keychain, self.session) = (client, keychain, session)
    }

    private func ask(_ path: String, _ fields: [String: String]) async throws -> Data {
        var request = URLRequest(url: URL(string: "https://oauth2.googleapis.com/\(path)")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(fields.map { "\($0.key)=\($0.value.addingPercentEncoding(withAllowedCharacters: Mime.token) ?? "")" }.joined(separator: "&").utf8)
        let (data, response): (Data, URLResponse)
        do { (data, response) = try await session.data(for: request) }
        catch let error as URLError { throw error.code == .cancelled ? CancellationError() : GmailError.offline }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if (200..<300).contains(status) { return data }
        // L'accès a été retiré ou a expiré : il faut se reconnecter.
        if (try? JSONDecoder().decode(Refusal.self, from: data))?.error == "invalid_grant" { throw GmailError.signedOut }
        throw SignInError("Google ne répond pas comme prévu (\(status)). Réessaie.")
    }

    /// Vrai : l'accord couvre aussi les contacts. Avec un compte déjà ouvert, rien ne change tant que la réponse n'est pas la sienne.
    @discardableResult func finish(_ signIn: SignIn, answer: URL) async throws -> Bool {
        let asked = exits
        let data = try await ask("token", [
            "client_id": client.id, "code": try signIn.code(from: answer), "code_verifier": signIn.verifier,
            "grant_type": "authorization_code", "redirect_uri": client.redirect,
        ])
        let answer = try JSONDecoder().decode(Answer.self, from: data)
        // Google laisse décocher chaque autorisation : sans la boîte, rien ne marcherait.
        guard answer.scope?.split(separator: " ").contains(Substring(SignIn.mail)) ?? true, let refresh = answer.refresh_token else {
            throw SignInError("Il manque l’accès à Gmail. Recommence et coche toutes les cases.")
        }
        let photos = !Set(PeopleAPI.scopes).isDisjoint(with: (answer.scope ?? "").split(separator: " ").map(String.init))
        if let account = signIn.account {
            guard photos else { throw SignInError("Il manque l’accès à tes contacts. Recommence et coche toutes les cases.") }
            guard try await owner(answer.access_token) == account else { throw SignInError("Ce n’est pas le compte ouvert dans Pli. Recommence avec \(account).") }
        }
        guard asked == exits else {
            _ = try? await ask("revoke", ["token": refresh])
            throw CancellationError()
        }
        try keychain.write(refresh)
        keep(answer)
        return photos
    }
    /// À qui est ce jeton.
    private func owner(_ token: String) async throws -> String {
        struct Profile: Decodable { var emailAddress: String }
        var request = URLRequest(url: URL(string: "https://gmail.googleapis.com/gmail/v1/users/me/profile")!)
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        let data: Data
        do { data = try await session.data(for: request).0 }
        catch let error as URLError { throw error.code == .cancelled ? CancellationError() : GmailError.offline }
        guard let profile = try? JSONDecoder().decode(Profile.self, from: data) else { throw SignInError("Google n’a pas terminé la connexion. Recommence.") }
        return profile.emailAddress.lowercased()
    }
    private func keep(_ answer: Answer) { access = (answer.access_token, Date().addingTimeInterval(answer.expires_in - 60)) }

    func accessToken(renew: Bool) async throws -> String {
        if !renew, let access, access.until > Date() { return access.token }
        // Dix lectures en même temps ne demandent qu'un seul nouveau jeton.
        if let renewal { return try await renewal.value }
        let task = Task {
            guard let refresh = keychain.read() else { throw GmailError.signedOut }
            let answer = try JSONDecoder().decode(Answer.self, from: try await ask("token", ["client_id": client.id, "refresh_token": refresh, "grant_type": "refresh_token"]))
            keep(answer)
            return answer.access_token
        }
        renewal = task
        defer { renewal = nil }
        return try await task.value
    }

    /// Retire l'accès de ce Mac, et le retire aussi chez Google quand le réseau le permet.
    /// Faux : Google ne l'a pas su.
    func signOut() async -> Bool {
        exits += 1
        let refresh = keychain.read()
        keychain.erase()
        access = nil
        guard let refresh else { return true }
        do { _ = try await ask("revoke", ["token": refresh]); return true } catch { return (error as? GmailError) == .signedOut }
    }
}
