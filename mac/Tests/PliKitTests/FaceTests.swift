import CoreGraphics
import Foundation
import Testing
@testable import PliKit

/// Joue Google et les sites, une réponse par adresse.
private final class FakeWeb: URLProtocol, @unchecked Sendable {
    struct Reply { var status = 200; var data = Data(); var move: String?; var error: URLError.Code? }
    nonisolated(unsafe) static var answer: (URLRequest) -> Reply = { _ in Reply(status: 404) }
    nonisolated(unsafe) private static var addresses: [String] = []
    static var asked: [String] { lock.withLock { addresses } }
    private static let lock = NSLock()
    static var configuration: URLSessionConfiguration {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeWeb.self]
        return configuration
    }
    static func reset(_ answer: @escaping (URLRequest) -> Reply) { lock.withLock { (addresses, Self.answer) = ([], answer) } }

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        let reply = Self.lock.withLock { Self.addresses.append(request.url!.absoluteString); return Self.answer(request) }
        if let error = reply.error { client?.urlProtocol(self, didFailWithError: URLError(error)); return }
        let response = HTTPURLResponse(url: request.url!, statusCode: reply.status, httpVersion: nil, headerFields: reply.move.map { ["Location": $0] })!
        if let move = reply.move { client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: URL(string: move)!), redirectResponse: response) }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: reply.data)
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

/// Une image unie, avec un vide autour si on le demande.
private func picture(_ width: Int, _ height: Int, _ color: (CGFloat, CGFloat, CGFloat) = (0.8, 0.1, 0.1), inset: CGFloat = 0) -> Data {
    let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
    context.fill(CGRect(x: 0, y: 0, width: width, height: height).insetBy(dx: inset, dy: inset))
    return Portrait.file(context.makeImage()!)!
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

    @Test func readsWhatABrandAnnounces() {
        let ok = "v=BIMI1;l=https://a.fr/logo.svg;a=https://a.fr/logo.pem"
        #expect(Emblem.place("a.fr") == "default._bimi.a.fr" && Emblem.drawing(ok)?.absoluteString == "https://a.fr/logo.svg")
        #expect(Emblem.drawing(" V = bimi1 ; a=https://a.fr/l.pem; avp=brand; L=https://a.fr/l.svg?x=1&y=2 ; ")?.query() == "x=1&y=2")
        for text in ["", "v=BIMI1; l=; a=;", "v=BIMI1; l=https://a.fr/l.svg", "v=spf1 -all", "v=BIMI1;l=http://a.fr/l.svg;a=https://a.fr/l.pem", "v=BIMI1;l=https://192.168.0.1/l.svg;a=https://a.fr/l.pem"] { #expect(Emblem.drawing(text) == nil, "\(text)") }
        #expect(DomainText.join(Data([3] + "v=B".utf8 + [2] + "IM".utf8)) == "v=BIM" && DomainText.join(Data()) == "" && DomainText.join(Data([200] + "coupé".utf8)) == "coupé")
    }
    /// Certains envois codent leur texte deux fois.
    @Test func readsTwiceCodedSnippets() {
        #expect(Parse.snippet("Expédié : &amp;quot;Kit&amp;quot; &amp;amp; L&amp;#39;autre") == "Expédié : \"Kit\" & L'autre")
        #expect(Parse.snippet("Un &quot;mot&quot; &amp; 2 &lt; 3, c&#39;est dit") == "Un \"mot\" & 2 < 3, c'est dit")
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
    }
    /// L'avatar est rond : rien de dessiné ne doit tomber dans les coins qu'il coupe.
    @Test func keepsLogosInsideTheCircle() throws {
        /// Une croix d'un coin à l'autre, sur fond blanc plein ou sur du vide.
        func cross(_ width: Int, _ height: Int, hasBack: Bool, inset: CGFloat) throws -> Data {
            let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let box = CGRect(x: 0, y: 0, width: width, height: height), part = box.insetBy(dx: inset, dy: inset)
            if hasBack { context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1); context.fill(box) }
            context.setStrokeColor(red: 0.8, green: 0.1, blue: 0.1, alpha: 1)
            context.setLineWidth(14)
            context.move(to: part.origin); context.addLine(to: CGPoint(x: part.maxX, y: part.maxY))
            context.move(to: CGPoint(x: part.minX, y: part.maxY)); context.addLine(to: CGPoint(x: part.maxX, y: part.minY))
            context.strokePath()
            let image = try #require(context.makeImage())
            return try #require(Portrait.file(image))
        }
        for (width, height, hasBack, inset) in [(180, 180, true, 12), (180, 180, false, 12), (240, 180, true, 20), (180, 180, true, 50)] as [(Int, Int, Bool, CGFloat)] {
            let given = try cross(width, height, hasBack: hasBack, inset: inset)
            let logo = try #require(Portrait.logo(given)).image, half = Double(Portrait.side) / 2
            let far = stride(from: 0, to: Portrait.side, by: 4).flatMap { x in stride(from: 0, to: Portrait.side, by: 4).map { (x, $0) } }
                .filter { dot(logo, $0.0, $0.1)[1] < 128 }.map { hypot(Double($0.0) + 0.5 - half, Double($0.1) + 0.5 - half) / half }.max()
            let reach = try #require(far)
            #expect(reach < 0.98 && reach > 0.5, "\(width) × \(height), fond \(hasBack), marge \(inset) : \(reach)")
        }
    }
}

@MainActor @Suite(.serialized) struct FaceTests {
    private let root = URL.temporaryDirectory.appending(path: "pli-visages-\(UUID().uuidString)")
    /// Aucun nom de domaine n'est demandé pour de vrai. `record` : ce que la marque y annonce.
    private func fetcher(_ record: String? = nil) -> FaceFetcher { FaceFetcher(FakeWeb.configuration, announced: { $0 == "default._bimi.marque.fr" ? record : nil }, draw: { _ in picture(144, 144, (0, 0, 1)) }) }
    private func faces() -> (Faces, Preferences) {
        let faces = Faces(root: root, fetcher: fetcher())
        let preferences = Preferences(MemoryDefaults())
        faces.preferences = preferences
        return (faces, preferences)
    }
    private func wait(_ done: () -> Bool) async { for _ in 0..<200 where !done() { try? await Task.sleep(for: .milliseconds(10)) } }
    private let shop = Address(name: "Marque", email: "contact@marque.fr")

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
        first.open("moi@gmail.com", isLive: false)
        #expect(first.image(shop, isService: false) == nil)
        try await Task.sleep(for: .milliseconds(50))
        #expect(FakeWeb.asked.isEmpty)
        first.open("moi@gmail.com", isLive: true)
        await wait { first.image(shop, isService: false) != nil }
        #expect(first.image(shop, isService: false) != nil && FakeWeb.asked == ["https://marque.fr/", "https://marque.fr/logo.png"])
        preferences.showsLogos = false
        #expect(first.image(shop, isService: false) == nil)

        // Au lancement suivant, l'image est là dès le premier regard, sans rien redemander.
        let (second, _) = faces()
        second.open("moi@gmail.com", isLive: true)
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
            guard case .found(let image) = await fetcher().logo("marque.fr") else { Issue.record("aucun logo"); continue }
            #expect(near(dot(image, 72, 72), color))
        }
    }

    /// Le logo officiel passe avant l'icône du site. Sans certificat, ou s'il ne se lit pas, l'icône reste.
    @Test func prefersTheOfficialEmblem() async throws {
        let certified = "v=BIMI1; l=https://cdn.marque.fr/logo.svg; a=https://cdn.marque.fr/logo.pem"
        for (record, svg, color) in [
            (certified, "<svg xmlns='http://www.w3.org/2000/svg'/>", [0, 0, 255, 255]),
            ("v=BIMI1; l=https://cdn.marque.fr/logo.svg; a=;", "<svg/>", [204, 26, 26, 255]),
            (certified, "<!DOCTYPE svg [<!ENTITY a 'aaaa'>]><svg>&a;</svg>", [204, 26, 26, 255]),
            (certified, "", [204, 26, 26, 255]),
        ] {
            FakeWeb.reset { request in
                switch request.url!.absoluteString {
                case "https://cdn.marque.fr/logo.svg": svg.isEmpty ? .init(status: 404) : .init(data: Data(svg.utf8))
                case "https://marque.fr/apple-touch-icon.png": .init(data: picture(180, 180))
                default: .init(status: 404)
                }
            }
            guard case .found(let image) = await fetcher(record).logo("marque.fr") else { Issue.record("aucun logo"); continue }
            #expect(near(dot(image, 72, 72), color), "\(record) \(svg)")
        }
    }
    /// Une image trouvée avant les logos officiels reste montrée, puis se redemande une fois.
    @Test func asksAgainAfterAnUpdate() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        FakeWeb.reset { $0.url!.path == "/apple-touch-icon.png" ? .init(data: picture(180, 180)) : .init(status: 404) }
        let (first, _) = faces()
        first.open("moi@gmail.com", isLive: true)
        await wait { first.image(shop, isService: false) != nil }
        let count = FakeWeb.asked.count, notes = root.appending(path: "notes.json")
        try Data(#"{"misses":{"vide.fr":900000000}}"#.utf8).write(to: notes)
        let (second, _) = faces()
        // Déjà à l'écran quand la boîte s'ouvre.
        #expect(second.image(shop, isService: false) != nil)
        second.open("moi@gmail.com", isLive: true)
        #expect(second.image(shop, isService: false) != nil)
        await wait { FakeWeb.asked.count > count }
        let kept = String(decoding: try Data(contentsOf: notes), as: UTF8.self)
        #expect(FakeWeb.asked.count > count && !kept.contains("vide.fr"))
    }

    @Test func remembersWhatIsMissing() async throws {
        defer { try? FileManager.default.removeItem(at: root) }
        FakeWeb.reset { _ in .init(status: 404) }
        let (first, _) = faces()
        first.open("moi@gmail.com", isLive: true)
        #expect(first.image(shop, isService: false) == nil)
        let notes = root.appending(path: "notes.json")
        await wait { (try? String(contentsOf: notes, encoding: .utf8))?.contains("marque.fr") == true }
        let count = FakeWeb.asked.count
        #expect(count > 0)
        let (second, _) = faces()
        second.open("moi@gmail.com", isLive: true)
        _ = second.image(shop, isService: false)
        try await Task.sleep(for: .milliseconds(80))
        #expect(FakeWeb.asked.count == count)

        // Un site qui raccroche est laissé tranquille jusqu'à demain.
        FakeWeb.reset { _ in .init(error: .networkConnectionLost) }
        #expect({ if case .nothing(days: 1) = $0 { true } else { false } }(await fetcher().logo("autre.fr")))
        // Sans réseau, rien n'est conclu : la question se repose au retour du réseau.
        FakeWeb.reset { _ in .init(error: .notConnectedToInternet) }
        #expect({ if case .offline = $0 { true } else { false } }(await fetcher().logo("autre.fr")))
    }

    @Test func staysOnThePublicWeb() async {
        FakeWeb.reset { request in
            request.url!.host()!.hasSuffix("marque.fr") ? .init(status: 302, move: "https://192.168.1.1/") : .init(data: picture(180, 180))
        }
        #expect({ if case .nothing = $0 { true } else { false } }(await fetcher().logo("marque.fr")))
        #expect(!FakeWeb.asked.contains { $0.contains("192.168") })
    }

    @Test func keepsWhatGoogleGrants() async throws {
        let client = GoogleClient("123-abc.apps.googleusercontent.com")!
        let keychain = Keychain(service: "app.pli.mac.essais.\(UUID().uuidString)")
        defer { keychain.erase() }
        try keychain.write("avant")
        let auth = GoogleAuth(client: client, keychain: keychain, session: URLSession(configuration: FakeWeb.configuration))
        let signIn = SignIn(client: client)
        // La boîte et ses réglages, rien d'autre : ni contacts, ni agenda.
        let items = Dictionary(uniqueKeysWithValues: URLComponents(url: signIn.url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        #expect(items["scope"] == "https://mail.google.com/ https://www.googleapis.com/auth/gmail.settings.basic")
        let back = URL(string: "\(client.scheme):/oauth2redirect?state=\(signIn.state)&code=abc")!
        func grant(_ scope: String, _ refresh: String) -> FakeWeb.Reply { .init(data: Data(#"{"access_token":"a","expires_in":3600,"refresh_token":"\#(refresh)","scope":"\#(scope)"}"#.utf8)) }
        // La case de la boîte décochée : rien ne change.
        FakeWeb.reset { _ in grant("https://www.googleapis.com/auth/gmail.settings.basic", "apres") }
        await #expect(throws: SignInError.self) { try await auth.finish(signIn, answer: back) }
        #expect(keychain.read() == "avant")
        FakeWeb.reset { _ in grant(SignIn.scopes.joined(separator: " "), "apres") }
        try await auth.finish(signIn, answer: back)
        #expect(keychain.read() == "apres")

        // Une déconnexion pendant que Google répond : l'accord n'est pas gardé, et Google le reprend.
        let hold = DispatchSemaphore(value: 0)
        FakeWeb.reset { request in
            if request.url!.path.contains("token") { hold.wait() }
            return grant(SignIn.scopes.joined(separator: " "), "tard")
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
