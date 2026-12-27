import Foundation

/// Pourquoi les photos ne viennent pas.
enum PeopleError: LocalizedError, Equatable {
    /// L'accord ne couvre pas, ou plus, les contacts.
    case refused
    /// Le service n'est pas allumé dans le projet Google de Pli.
    case closed
    case failed(Int)
    var errorDescription: String? {
        switch self {
        case .refused: "Google n’a pas donné l’accès à tes contacts."
        case .closed: "Google n’a pas encore ouvert les photos à Pli."
        case .failed(let status): "Google ne répond pas comme prévu (\(status))."
        }
    }
}

/// Lit les photos de profil dans les contacts Google : ceux du carnet, et les gens à qui on a déjà écrit.
struct PeopleAPI: Sendable {
    static let scopes = ["https://www.googleapis.com/auth/contacts.readonly", "https://www.googleapis.com/auth/contacts.other.readonly"]
    let tokens: any TokenSource
    let session: URLSession

    private struct Person: Decodable {
        struct Mail: Decodable { var value: String? }
        struct Photo: Decodable { var url: String?; var `default`: Bool? }
        var emailAddresses: [Mail]?
        var photos: [Photo]?
    }
    private struct Page: Decodable { var connections: [Person]?; var otherContacts: [Person]?; var nextPageToken: String? }

    /// Une adresse par personne. `me` : ma propre photo, que je ne suis pas forcément dans mon carnet.
    func photos(me: String) async throws -> [String: URL] {
        var found: [String: URL] = [:]
        func keep(_ people: [Person]?) {
            for person in people ?? [] {
                guard let photo = Self.photo(person) else { continue }
                for mail in person.emailAddresses ?? [] {
                    if let email = mail.value?.trimmed.lowercased(), email.contains("@"), found[email] == nil { found[email] = photo }
                }
            }
        }
        // La photo choisie dans le carnet passe avant celle du profil. Une seule des deux listes peut avoir été accordée.
        var (refusal, read): ((any Error)?, Bool) = (nil, false)
        for (path, query) in [
            ("people/me/connections", ["personFields": "emailAddresses,photos"]),
            ("otherContacts", ["readMask": "emailAddresses,photos"]),
        ] {
            do {
                try await pages(path, query, keep)
                read = true
            } catch PeopleError.refused { refusal = PeopleError.refused }
        }
        if let refusal, !read { throw refusal }
        if found[me] == nil, let mine = try? JSONDecoder().decode(Person.self, from: await get("people/me", ["personFields": "photos"])) { found[me] = Self.photo(mine) }
        return found
    }

    private func pages(_ path: String, _ query: [String: String], _ keep: ([Person]?) -> Void) async throws {
        var token: String?
        for _ in 0..<20 {
            var fields = query
            fields["pageSize"] = "1000"
            fields["pageToken"] = token
            let page = try JSONDecoder().decode(Page.self, from: await get(path, fields, profiles: true))
            keep(page.connections)
            keep(page.otherContacts)
            token = page.nextPageToken
            if token?.isEmpty ?? true { return }
        }
    }

    private static func photo(_ person: Person) -> URL? {
        // Sans photo choisie, Google en dessine une avec l'initiale : Pli a déjà les siennes.
        person.photos?.first { $0.default != true && $0.url != nil }?.url.flatMap(sized)
    }
    /// La même photo à la taille d'un avatar. Seuls les serveurs d'images de Google sont acceptés.
    static func sized(_ text: String) -> URL? {
        guard var parts = URLComponents(string: text), parts.scheme == "https", parts.host?.lowercased().hasSuffix(".googleusercontent.com") == true else { return nil }
        parts.query = nil
        parts.fragment = nil
        let path = parts.percentEncodedPath
        let bare = path.lastIndex(of: "=").map { String(path[..<$0]) } ?? path
        guard bare.count > 1 else { return nil }
        parts.percentEncodedPath = bare + "=s\(Portrait.side)-c"
        return parts.url
    }

    private func get(_ path: String, _ query: [String: String], profiles: Bool = false) async throws -> Data {
        var parts = URLComponents(string: "https://people.googleapis.com/v1/\(path)")!
        parts.queryItems = query.sorted { $0.key < $1.key }.map(URLQueryItem.init)
            + (profiles ? ["CONTACT", "PROFILE"].map { URLQueryItem(name: "sources", value: "READ_SOURCE_TYPE_\($0)") } : [])
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacingOccurrences(of: "+", with: "%2B")
        var call = URLRequest(url: parts.url!)
        // Le jeton en cours date peut-être d'avant l'accord : on en redemande un avant de conclure à un refus.
        for renew in [false, true] {
            call.setValue("Bearer \(try await tokens.accessToken(renew: renew))", forHTTPHeaderField: "Authorization")
            let (data, response): (Data, URLResponse)
            do { (data, response) = try await session.data(for: call) }
            catch let error as URLError { throw error.code == .cancelled ? CancellationError() : GmailError.offline }
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return data }
            let reason = String(decoding: data, as: UTF8.self)
            if status == 403, reason.contains("SERVICE_DISABLED") || reason.contains("accessNotConfigured") { throw PeopleError.closed }
            guard status == 401 || status == 403 else { throw PeopleError.failed(status) }
            // Un autre 403, une limite de débit par exemple, ne retire pas l'accord.
            if renew { throw status == 403 && reason.lowercased().contains("insufficient") ? PeopleError.refused : PeopleError.failed(status) }
        }
        throw PeopleError.refused
    }
}
