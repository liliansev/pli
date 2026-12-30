import CoreGraphics
import Foundation

/// Va chercher une image sur le web : chiffré, sans cookie ni trace laissée, et en petite quantité.
struct FaceFetcher: Sendable {
    enum Find: Sendable {
        case found(CGImage)
        /// Rien à prendre. `days` : inutile de redemander avant.
        case nothing(days: Int)
        /// Pas de réseau : la question reste entière.
        case offline
    }

    /// Une redirection ne sort jamais du web public.
    private final class Guide: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest) async -> URLRequest? {
            request.url.map(Logo.isSafe) == true ? request : nil
        }
    }
    /// Quelques sites à la fois : une longue liste ne lance pas cent lectures.
    private actor Gate {
        private var free = 4
        private var line: [CheckedContinuation<Void, Never>] = []
        func enter() async {
            if free > 0 { free -= 1 } else { await withCheckedContinuation { line.append($0) } }
        }
        func leave() { if line.isEmpty { free += 1 } else { line.removeFirst().resume() } }
    }
    private struct Empty: Error {}

    private let session: URLSession
    private let gate = Gate()
    /// Ce qu'une marque annonce dans son nom de domaine, et de quoi dessiner son logo. Remplacés pendant les essais.
    private let announced: @Sendable (String) async -> String?
    private let draw: @Sendable (Data) async -> Data?

    init(_ configuration: URLSessionConfiguration = .ephemeral, announced: @escaping @Sendable (String) async -> String? = DomainText.read, draw: @escaping @Sendable (Data) async -> Data? = Draughtsman.png) {
        (self.announced, self.draw) = (announced, draw)
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8
        configuration.timeoutIntervalForResource = 20
        configuration.httpAdditionalHeaders = ["User-Agent": "Mozilla/5.0 (Macintosh) Pli", "Accept": "text/html,image/png,image/*;q=0.9,*/*;q=0.5", "Accept-Language": "fr,en;q=0.7"]
        session = URLSession(configuration: configuration)
    }

    /// Le début d'une réponse, jamais plus que `limit`. `head` : s'arrête à la fin de l'en-tête d'une page.
    private func read(_ url: URL, limit: Int, head: Bool = false) async throws -> (data: Data, url: URL) {
        let (bytes, response) = try await session.bytes(from: url, delegate: Guide())
        defer { bytes.task.cancel() }
        guard let response = response as? HTTPURLResponse, response.statusCode == 200, response.expectedContentLength <= limit || head else { throw Empty() }
        var data = Data()
        for try await byte in bytes {
            data.append(byte)
            if data.count >= limit { if head { break } else { throw Empty() } }
            if head, byte == UInt8(ascii: ">"), data.suffix(7).elementsEqual("</head>".utf8) { break }
        }
        return (data, response.url ?? url)
    }

    /// Une connexion coupée n'y est pas : un site qui raccroche à chaque fois serait redemandé sans fin.
    private static let away: Set<URLError.Code> = [.notConnectedToInternet, .dataNotAllowed, .internationalRoamingOff, .callIsActive, .cancelled]

    /// Le logo officiel de la marque, le même que dans Gmail. Rien la plupart du temps : il coûte cher à faire certifier.
    private func emblem(_ site: String) async -> CGImage? {
        guard let url = await announced(Emblem.place(site)).flatMap(Emblem.drawing), let (svg, _) = try? await read(url, limit: 400_000), Emblem.isPlain(svg) else { return nil }
        return await draw(svg).flatMap(Portrait.logo)?.image
    }

    /// Le logo que la marque donne elle-même, demandé à elle seule : aucun service entre les deux n'apprend qui m'écrit.
    func logo(_ site: String) async -> Find {
        await gate.enter()
        defer { Task { await gate.leave() } }
        if let emblem = await emblem(site) { return .found(emblem) }
        var answered = false
        for host in [site, "www." + site] {
            guard let home = URL(string: "https://\(host)/"), Logo.isSafe(home) else { continue }
            var page = (html: "", url: home)
            do {
                let (data, url) = try await read(home, limit: 400_000, head: true)
                page = (String(decoding: data, as: UTF8.self), url)
                answered = true
            } catch let error as URLError {
                if Self.away.contains(error.code) { return .offline }
                continue
            } catch { answered = true }
            var spare: Portrait.Drawn?
            for icon in Logo.icons(page.html, at: page.url) {
                do {
                    guard let logo = Portrait.logo(try await read(icon, limit: 1_500_000).data) else { continue }
                    // La première image nette suffit. Une petite attend de savoir s'il y a mieux.
                    if logo.sharpness == 1 { return .found(logo.image) }
                    if logo.sharpness > spare?.sharpness ?? 0 { spare = logo }
                }
                catch let error as URLError where Self.away.contains(error.code) { return .offline }
                catch { continue }
            }
            if let spare { return .found(spare.image) }
            if !page.html.isEmpty { break }
        }
        // Un site qui ne répond pas aujourd'hui répondra peut-être demain.
        return .nothing(days: answered ? 14 : 1)
    }
}
