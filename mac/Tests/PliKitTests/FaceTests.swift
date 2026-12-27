import CoreGraphics
import Foundation
import Testing
@testable import PliKit

/// Joue Google et les sites, une réponse par adresse.
private final class FakeWeb: URLProtocol, @unchecked Sendable {
    struct Reply { var status = 200; var data = Data(); var move: String?; var error: URLError.Code? }
    nonisolated(unsafe) static var answer: (URLRequest) -> Reply = { _ in Reply(status: 404) }
    nonisolated(unsafe) static var asked: [String] = []
    private static let lock = NSLock()
    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeWeb.self]
        return configuration
    }
    static func reset(_ answer: @escaping (URLRequest) -> Reply) { lock.withLock { (asked, Self.answer) = ([], answer) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let reply = Self.lock.withLock { Self.asked.append(request.url!.absoluteString); return Self.answer(request) }
        if let error = reply.error { client?.urlProtocol(self, didFailWithError: URLError(error)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.move.map { ["Location": $0] })!
        if let move = reply.move { client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: move)!), redirectResponse: response) }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

private struct FakeTokens: TokenSource {
    func accessToken(renew: Bool) async throws -> String { renew ? "neuf" : "ancien" }
}

/// Une image unie, avec un vide autour si on le demande.
private func picture(_ width: Int, _ height: Int, _ color: (CGFloat, CGFloat, CGFloat) = (0.8, 0.1, 0.1), inset: CGFloat = 0) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: inset, dy: inset))
    return Portrait.file(context.makeImage()!, isLogo: true)!
}
/// La couleur d'un point, de 0 à 255.
private func dot(_ image: CGImage, _ x: Int, _ y: Int) -> [Int] {
    var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
    bytes.withUnsafeMutableBytes { space in
        let context = CGContext(data: space.baseAddress, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
    }
    return (0..<4).map { Int(bytes[(y * image.width + x) * 4 + $0]) }
}
private func near(_ one: [Int], _ other: [Int]) -> Bool { zip(one, other).allSatisfy { abs($0 - $1) < 12 } }

struct LogoTests {
    private func firm(_ name: String, _ email: String, isService: Bool = false) -> String? { Logo.firm(Address(name: name, email: email), isService: isService) }

    @Test func companiesHaveASite() {
        #expect(firm("Nuage", "team@info.nuage-hebergeur.com") == "nuage-hebergeur.com")
        #expect(firm("Zeltner Online GmbH", "envoi-auto@zeltner.com") == "zeltner.com")
        #expect(firm("Banquise", "banquise@banquise.com") == "banquise.com" && firm("Radis+ commandes web", "web@radis-plus.fr") == "radis-plus.fr")
        #expect(firm("Boutique", "contact@shop.marque.co.uk") == "marque.co.uk")
        #expect(firm("Quelqu’un", "a.b@journal.fr", isService: true) == "journal.fr" && firm("Quelqu’un", "a.b@journal.fr") == nil)
    }
    @Test func peopleStayPeople() {
        #expect(firm("Zoé Lambda", "zoe@zoe.fr") == nil && firm("Basile Exemple", "ecrire@basileexemple.com") == nil)
        #expect(firm("Ada Martin", "ada.martin@martin-conseil.fr") == nil && firm("Ada", "ada@entreprise.fr") == nil)
        // Une messagerie grand public n'est l'entreprise de personne, même pour un envoi automatique.
        for email in ["contact@gmail.com", "info@outlook.fr", "team@yahoo.co.uk", "sav@orange.fr", "hello@me.com", "a@privaterelay.appleid.com"] { #expect(firm("X", email, isService: true) == nil, "\(email)") }
    }
    @Test func neverLeavesThePublicWeb() {
        for email in ["contact@localhost", "contact@nas.local", "contact@192.168.1.1", "contact@[::1]", "contact@box.home", "contact@x.example", "contact", "contact@", "contact@a..fr", "contact@é.fr", "contact@a_b.fr"] { #expect(firm("X", email, isService: true) == nil, "\(email)") }
        for text in ["http://a.fr/", "https://192.168.0.1/", "https://moi:secret@a.fr/", "https://a.fr:8443/", "https://nas.local/i.png", "file:///etc/hosts", "https://[::1]/"] { #expect(!Logo.isSafe(URL(string: text)!), "\(text)") }
        #expect(Logo.isSafe(URL(string: "https://www.a.fr/i.png")!) && Logo.isSafe(URL(string: "https://a.fr:443/")!))
    }
    @Test func picksTheSharpestIcon() {
        let page = URL(string: "https://www.a.fr/fr/")!
        let html = #"""
        <head><LINK REL="shortcut icon" href="/petit.ico" sizes="16x16"><link rel=icon type="image/svg+xml" href="/dessin.svg">
        <link rel="icon" href="moyen.png?v=1&amp;w=2" sizes="96x96 192x192"><link rel='mask-icon' href='/masque.svg'><link rel="apple-touch-icon" sizes="57x57" href="/57.png">
        <link href="https://cdn.a-static.net/180.png" sizes="180x180" rel="apple-touch-icon-precomposed"><link rel="apple-touch-icon" href="http://a.fr/clair.png"><link rel="stylesheet" href="/a.css"></head>
        """#
        #expect(Logo.icons(html, at: page).map(\.absoluteString) == [
            "https://cdn.a-static.net/180.png", "https://www.a.fr/fr/moyen.png?v=1&w=2", "https://www.a.fr/57.png", "https://www.a.fr/apple-touch-icon.png", "https://www.a.fr/favicon.ico",
        ])
        #expect(Logo.icons("", at: page).count == 2)
        // Une page faite pour bloquer l'app se lit aussi vite qu'une autre.
        let start = ContinuousClock.now
        for trap in [String(repeating: "<link ", count: 66_000), String(repeating: "<link rel ", count: 40_000), "<link " + String(repeating: "rel  ", count: 80_000)] { #expect(Logo.icons(trap, at: page).count == 2) }
        #expect(ContinuousClock.now - start < .seconds(3))
    }

    @Test func framesLogos() throws {
        // Son propre fond : il remplit tout, jusqu'aux coins arrondis qu'on lui rend.
        let full = try #require(Portrait.logo(picture(180, 180))).image
        #expect(full.width == Portrait.side && full.height == Portrait.side && near(dot(full, 1, 1), [204, 26, 26, 255]))
        // Découpé sur du vide : un fond blanc et une marge.
        let cut = try #require(Portrait.logo(picture(180, 180, inset: 40))).image
        #expect(near(dot(cut, 2, 2), [255, 255, 255, 255]) && near(dot(cut, 72, 72), [204, 26, 26, 255]))
        // Dessiné en blanc, il lui faut un fond foncé.
        let pale = try #require(Portrait.logo(picture(180, 180, (1, 1, 1), inset: 40))).image
        #expect(dot(pale, 2, 2)[0] < 60 && near(dot(pale, 72, 72), [255, 255, 255, 255]))
        // Une petite icône n'est pas agrandie jusqu'au flou : elle se pose au milieu.
        let small = try #require(Portrait.logo(picture(32, 32))).image
        #expect(near(dot(small, 20, 20), [255, 255, 255, 255]) && near(dot(small, 72, 72), [204, 26, 26, 255]))
        #expect(Portrait.logo(picture(16, 16)) == nil && Portrait.logo(picture(400, 90)) == nil && Portrait.logo(picture(180, 180, inset: 90)) == nil)
        #expect(Portrait.logo(Data("<svg/>".utf8)) == nil && Portrait.logo(Data()) == nil)
        let photo = try #require(Portrait.photo(picture(300, 200)))
        #expect(photo.width == Portrait.side && near(dot(photo, 0, 0), [204, 26, 26, 255]))
    }
}

@MainActor @Suite(.serialized) struct FaceTests {
    private let root = URL.temporaryDirectory.appending(path: "pli-visages-\(UUID().uuidString)")
    private func faces() -> (Faces, Preferences) {
        let faces = Faces(root: root, web: FakeWeb.configuration)
        let preferences = Preferences(UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!)
        faces.preferences = preferences
        return (faces, preferences)
    }
    private static let refusal = FakeWeb.Reply(status: 403, data: Data(#"{"error":{"message":"Request had insufficient authentication scopes.","status":"PERMISSION_DENIED"}}"#.utf8))
    private func wait(_ done: () -> Bool) async { for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) } }
    private let shop = Address(name: "Marque", email: "contact@marque.fr")

    @Test func sizesPhotos() {
        #expect(PeopleAPI.sized("https://lh3.googleusercontent.com/a-/ABC=s100")?.absoluteString == "https://lh3.googleusercontent.com/a-/ABC=s144-c")
        #expect(PeopleAPI.sized("https://lh3.googleusercontent.com/contacts/ABC?sz=50")?.absoluteString == "https://lh3.googleusercontent.com/contacts/ABC=s144-c")
        for text in ["http://lh3.googleusercontent.com/a", "https://exemple.fr/a.png", "https://googleusercontent.com.pirate.fr/a", "", "https://lh3.googleusercontent.com/"] { #expect(PeopleAPI.sized(text) == nil, "\(text)") }
    }

    @Test func readsBothLists() async throws {
        FakeWeb.reset { request in
            let url = request.url!.absoluteString
            // Le premier jeton date d'avant l'accord.
            guard request.value(forHTTPHeaderField: "Authorization") == "Bearer neuf" else { return .init(status: 403, data: Data(#"{"error":{"status":"PERMISSION_DENIED"}}"#.utf8)) }
            if url.contains("connections"), !url.contains("pageToken") {
                return .init(data: Data(#"{"connections":[{"emailAddresses":[{"value":"Ada@A.fr"},{"value":"ada@b.fr"}],"photos":[{"url":"https://lh3.googleusercontent.com/ada=s100"}]},{"emailAddresses":[{"value":"sans@a.fr"}],"photos":[{"url":"https://lh3.googleusercontent.com/x=s100","default":true}]}],"nextPageToken":"p+2"}"#.utf8))
            }
            if url.contains("connections") { return .init(data: Data(#"{"connections":[{"photos":[]}]}"#.utf8)) }
            if url.contains("otherContacts") { return .init(data: Data(#"{"otherContacts":[{"emailAddresses":[{"value":"ada@a.fr"},{"value":"leo@a.fr"}],"photos":[{"url":"https://lh3.googleusercontent.com/leo=s100"}]}]}"#.utf8)) }
            return .init(data: Data(#"{"photos":[{"url":"https://lh3.googleusercontent.com/moi=s100"}]}"#.utf8))
        }
        let photos = try await PeopleAPI(tokens: FakeTokens(), session: URLSession(configuration: FakeWeb.configuration)).photos(me: "moi@gmail.com")
        #expect(photos.mapValues { $0.lastPathComponent } == ["ada@a.fr": "ada=s144-c", "ada@b.fr": "ada=s144-c", "leo@a.fr": "leo=s144-c", "moi@gmail.com": "moi=s144-c"])
        #expect(FakeWeb.asked.contains { $0.contains("pageToken=p%2B2") } && FakeWeb.asked.contains { $0.contains("sources=READ_SOURCE_TYPE_CONTACT&sources=READ_SOURCE_TYPE_PROFILE") })

        // Une seule des deux listes accordée suffit ; aucune, c'est un refus.
        FakeWeb.reset { $0.url!.path.contains("otherContacts") ? .init(data: Data("{}".utf8)) : Self.refusal }
        let api = PeopleAPI(tokens: FakeTokens(), session: URLSession(configuration: FakeWeb.configuration))
        #expect(try await api.photos(me: "moi@gmail.com").isEmpty)
        FakeWeb.reset { _ in Self.refusal }
        await #expect(throws: PeopleError.refused) { try await api.photos(me: "moi@gmail.com") }
        FakeWeb.reset { _ in .init(status: 403, data: Data(#"{"error":{"details":[{"reason":"SERVICE_DISABLED"}]}}"#.utf8)) }
        await #expect(throws: PeopleError.closed) { try await api.photos(me: "moi@gmail.com") }
    }

    @Test func fetchesALogoOnce() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        FakeWeb.reset { request in
            switch request.url!.absoluteString {
            case "https://marque.fr/": .init(data: Data(#"<head><link rel="apple-touch-icon" href="/logo.png"></head>"#.utf8))
            case "https://marque.fr/logo.png": .init(data: picture(180, 180))
            default: .init(status: 404)
            }
        }
        let (first, preferences) = faces()
        // Fermée ou dans la démo, l'app ne demande rien au réseau.
        first.open("moi@gmail.com", tokens: nil)
        #expect(first.image(shop, isService: false) == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(FakeWeb.asked.isEmpty)
        first.open("moi@gmail.com", tokens: FakeTokens())
        await wait { first.image(shop, isService: false) != nil }
        #expect(first.image(shop, isService: false) != nil && FakeWeb.asked == ["https://marque.fr/", "https://marque.fr/logo.png"])
        preferences.showsLogos = false
        #expect(first.image(shop, isService: false) == nil)

        // Au lancement suivant, l'image est là dès le premier regard, sans rien redemander.
        let (second, _) = faces()
        second.open("moi@gmail.com", tokens: FakeTokens())
        #expect(second.image(shop, isService: false) != nil && FakeWeb.asked.count == 2)
        #expect(!(try FileManager.default.contentsOfDirectory(atPath: root.path)).contains { $0.contains("marque") })
        second.erase()
        #expect(second.image(shop, isService: false) == nil && !FileManager.default.fileExists(atPath: root.path))
    }

    /// La page n'annonce qu'une petite icône, mais le site en a une grande à l'endroit habituel.
    @Test func prefersASharpLogo() async throws {
        func reply(big: Bool) {
            FakeWeb.reset { request in
                switch request.url!.path {
                case "/", "": .init(data: Data(#"<head><link rel="icon" sizes="32x32" href="/32.png"></head>"#.utf8))
                case "/32.png": .init(data: picture(32, 32, (0, 0, 1)))
                case "/apple-touch-icon.png": big ? .init(data: picture(180, 180, (0, 1, 0))) : .init(status: 404)
                default: .init(status: 404)
                }
            }
        }
        for (big, color) in [(true, [0, 255, 0, 255]), (false, [0, 0, 255, 255])] {
            reply(big: big)
            guard case .found(let image) = await FaceFetcher(FakeWeb.configuration).logo("marque.fr") else { Issue.record("aucun logo"); continue }
            #expect(near(dot(image, 72, 72), color))
        }
    }

    @Test func remembersWhatIsMissing() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        FakeWeb.reset { _ in .init(status: 404) }
        let (first, _) = faces()
        first.open("moi@gmail.com", tokens: FakeTokens())
        #expect(first.image(shop, isService: false) == nil)
        let notes = root.appending(path: "notes.json")
        await wait { FileManager.default.fileExists(atPath: notes.path) }
        let count = FakeWeb.asked.count
        #expect(count > 0)
        let (second, _) = faces()
        second.open("moi@gmail.com", tokens: FakeTokens())
        _ = second.image(shop, isService: false)
        try await Task.sleep(for: .milliseconds(80))
        #expect(FakeWeb.asked.count == count)

        // Un site qui raccroche est laissé tranquille jusqu'à demain.
        FakeWeb.reset { _ in .init(error: .networkConnectionLost) }
        #expect({ if case .nothing(days: 1) = $0 { true } else { false } }(await FaceFetcher(FakeWeb.configuration).logo("autre.fr")))
        // Sans réseau, rien n'est conclu : la question se repose au retour du réseau.
        FakeWeb.reset { _ in .init(error: .notConnectedToInternet) }
        #expect({ if case .offline = $0 { true } else { false } }(await FaceFetcher(FakeWeb.configuration).logo("autre.fr")))
    }

    @Test func staysOnThePublicWeb() async {
        FakeWeb.reset { request in
            request.url!.host()!.hasSuffix("marque.fr") ? .init(status: 302, move: "https://192.168.1.1/") : .init(data: picture(180, 180))
        }
        #expect({ if case .nothing = $0 { true } else { false } }(await FaceFetcher(FakeWeb.configuration).logo("marque.fr")))
        #expect(!FakeWeb.asked.contains { $0.contains("192.168") })
    }

    @Test func showsAndForgetsPhotos() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        nonisolated(unsafe) var version = "un"
        FakeWeb.reset { request in
            let url = request.url!
            if url.host() == "people.googleapis.com" {
                return url.path.contains("connections") ? .init(data: Data(#"{"connections":[{"emailAddresses":[{"value":"ada@a.fr"}],"photos":[{"url":"https://lh3.googleusercontent.com/\#(version)=s100"}]}]}"#.utf8)) : .init(data: Data("{}".utf8))
            }
            return .init(data: picture(144, 144, version == "un" ? (0, 0, 1) : (0, 1, 0)))
        }
        let ada = Address(name: "Ada", email: "Ada@a.fr")
        let (faces, preferences) = faces()
        faces.open("moi@gmail.com", tokens: FakeTokens())
        await faces.readContacts()
        // Sans l'accord, le carnet n'est même pas demandé.
        #expect(faces.reading == .idle && FakeWeb.asked.isEmpty && faces.image(ada, isService: false) == nil)
        preferences.allowsPhotos = true
        await faces.readContacts()
        #expect(faces.reading == .ready(1))
        await wait { faces.image(ada, isService: false) != nil }
        #expect(near(dot(try #require(faces.image(ada, isService: false)), 9, 9), [0, 0, 255, 255]))
        preferences.showsPhotos = false
        #expect(faces.image(ada, isService: false) == nil)
        preferences.showsPhotos = true
        // La personne change de photo.
        version = "deux"
        await faces.readContacts()
        await wait { faces.image(ada, isService: false) != nil }
        #expect(near(dot(try #require(faces.image(ada, isService: false)), 9, 9), [0, 255, 0, 255]))
        // Une limite de débit passe ; l'accord retiré chez Google se voit, et les réglages le proposent à nouveau.
        FakeWeb.reset { _ in .init(status: 403, data: Data(#"{"error":{"message":"Quota exceeded"}}"#.utf8)) }
        await faces.readContacts()
        #expect(preferences.allowsPhotos && faces.image(ada, isService: false) != nil)
        FakeWeb.reset { _ in Self.refusal }
        await faces.readContacts()
        #expect(!preferences.allowsPhotos && faces.image(ada, isService: false) == nil)
    }

    @Test func keepsTheSameAccount() async throws {
        let client = GoogleClient("123-abc.apps.googleusercontent.com")!
        let keychain = Keychain(service: "app.pli.mac.essais.\(UUID().uuidString)")
        defer { keychain.erase() }
        try keychain.write("avant")
        let auth = GoogleAuth(client: client, keychain: keychain, session: URLSession(configuration: FakeWeb.configuration))
        let signIn = SignIn(client: client, photos: true, account: "moi@gmail.com")
        let items = Dictionary(uniqueKeysWithValues: URLComponents(url: signIn.url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        #expect(items["login_hint"] == "moi@gmail.com" && Set(items["scope"]!.split(separator: " ").map(String.init)) == Set(SignIn.scopes + PeopleAPI.scopes))
        #expect(SignIn(client: client).url.absoluteString.contains("contacts") == false)
        let back = URL(string: "\(client.scheme):/oauth2redirect?state=\(signIn.state)&code=abc")!
        func reply(scope: String, owner: String) {
            FakeWeb.reset { $0.url!.host() == "gmail.googleapis.com" ? .init(data: Data(#"{"emailAddress":"\#(owner)"}"#.utf8)) : .init(data: Data(#"{"access_token":"a","expires_in":3600,"refresh_token":"apres","scope":"\#(scope)"}"#.utf8)) }
        }
        let all = (SignIn.scopes + PeopleAPI.scopes).joined(separator: " ")
        reply(scope: all, owner: "autre@gmail.com")
        await #expect(throws: SignInError.self) { try await auth.finish(signIn, answer: back) }
        reply(scope: SignIn.scopes.joined(separator: " "), owner: "moi@gmail.com")
        await #expect(throws: SignInError.self) { try await auth.finish(signIn, answer: back) }
        #expect(keychain.read() == "avant")
        reply(scope: all, owner: "Moi@gmail.com")
        #expect(try await auth.finish(signIn, answer: back) && keychain.read() == "apres")

        // Une déconnexion pendant que Google répond : l'accord n'est pas gardé, et Google le reprend.
        let hold = DispatchSemaphore(value: 0)
        FakeWeb.reset { request in
            if request.url!.host() == "gmail.googleapis.com" { hold.wait(); return .init(data: Data(#"{"emailAddress":"moi@gmail.com"}"#.utf8)) }
            return .init(data: Data(#"{"access_token":"a","expires_in":3600,"refresh_token":"tard","scope":"\#(all)"}"#.utf8))
        }
        let late = Task { try await auth.finish(signIn, answer: back) }
        try await Task.sleep(for: .milliseconds(150))
        let out = Task { await auth.signOut() }
        try await Task.sleep(for: .milliseconds(150))
        hold.signal()
        await #expect(throws: CancellationError.self) { try await late.value }
        _ = await out.value
        #expect(keychain.read() == nil && FakeWeb.asked.filter { $0.contains("revoke") }.count == 2)
    }
}
