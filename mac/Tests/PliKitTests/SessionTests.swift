import CryptoKit
import Foundation
import Testing
@testable import PliKit

/// Répond à la place de Google.
private final class FakeGoogle: URLProtocol, @unchecked Sendable {
    nonisolated(unsafe) static var answer: (String) -> (Int, String) = { _ in (200, "{}") }
    nonisolated(unsafe) static var bodies: [String] = []
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        var data = request.httpBody ?? Data()
        if let stream = request.httpBodyStream {
            stream.open()
            var buffer = [UInt8](repeating: 0, count: 4096)
            while stream.hasBytesAvailable { let n = stream.read(&buffer, maxLength: 4096); if n <= 0 { break }; data.append(buffer, count: n) }
        }
        let body = String(decoding: data, as: UTF8.self)
        Self.bodies.append(body)
        let (status, text) = Self.answer(body)
        client?.urlProtocol(self, didReceive: HTTPURLResponse(url: request.url!, statusCode: status, httpVersion: nil, headerFields: nil)!, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data(text.utf8))
        client?.urlProtocolDidFinishLoading(self)
    }
    override func stopLoading() {}
}

@MainActor @Suite(.serialized) struct SessionTests {
    private let client = GoogleClient("123-abc.apps.googleusercontent.com")!

    @Test func signInAddress() throws {
        #expect(GoogleClient("rien") == nil && client.scheme == "com.googleusercontent.apps.123-abc")
        let signIn = SignIn(client: client)
        let items = Dictionary(uniqueKeysWithValues: URLComponents(url: signIn.url, resolvingAgainstBaseURL: false)!.queryItems!.map { ($0.name, $0.value!) })
        #expect(items["code_challenge"] == Data(SHA256.hash(data: Data(signIn.verifier.utf8))).base64url && items["code_challenge_method"] == "S256")
        #expect(items["redirect_uri"] == "com.googleusercontent.apps.123-abc:/oauth2redirect" && (43...128).contains(signIn.verifier.count))
        #expect(try signIn.code(from: URL(string: "\(client.scheme):/oauth2redirect?state=\(signIn.state)&code=4%2Fxyz")!) == "4/xyz")
        #expect(throws: SignInError.self) { try signIn.code(from: URL(string: "\(client.scheme):/oauth2redirect?state=autre&code=x")!) }
        #expect(throws: SignInError.self) { try signIn.code(from: URL(string: "\(client.scheme):/oauth2redirect?state=\(signIn.state)&error=access_denied")!) }
    }

    @Test func tokensLiveInKeychain() async throws {
        let keychain = Keychain(service: "app.pli.mac.essais.\(UUID().uuidString)")
        defer { keychain.erase() }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [FakeGoogle.self]
        let auth = GoogleAuth(client: client, keychain: keychain, session: URLSession(configuration: configuration))
        await #expect(throws: GmailError.signedOut) { try await auth.accessToken(renew: false) }

        let signIn = SignIn(client: client)
        let back = URL(string: "\(client.scheme):/oauth2redirect?state=\(signIn.state)&code=abc")!
        FakeGoogle.answer = { _ in (200, #"{"access_token":"a1","expires_in":3600,"refresh_token":"r1","scope":"openid"}"#) }
        await #expect(throws: SignInError.self) { try await auth.finish(signIn, answer: back) }
        #expect(keychain.read() == nil)
        FakeGoogle.answer = { _ in (200, #"{"access_token":"a1","expires_in":3600,"refresh_token":"r1","scope":"https://mail.google.com/ autre"}"#) }
        try await auth.finish(signIn, answer: back)
        #expect(keychain.read() == "r1" && FakeGoogle.bodies.last!.contains("code_verifier=\(signIn.verifier)"))

        FakeGoogle.bodies = []
        #expect(try await auth.accessToken(renew: false) == "a1" && FakeGoogle.bodies.isEmpty)
        FakeGoogle.answer = { _ in (200, #"{"access_token":"a2","expires_in":3600}"#) }
        async let one = auth.accessToken(renew: true)
        async let two = auth.accessToken(renew: true)
        #expect(try await [one, two] == ["a2", "a2"] && FakeGoogle.bodies.count == 1)

        FakeGoogle.answer = { _ in (400, #"{"error":"invalid_grant"}"#) }
        await #expect(throws: GmailError.signedOut) { try await auth.accessToken(renew: true) }
        _ = await auth.signOut()
        #expect(keychain.read() == nil)
    }

    @Test func demoOpensClosesAndReopens() async throws {
        let defaults = MemoryDefaults()
        let session = Session(client: nil, defaults: defaults)
        await session.start()
        guard case .welcome(false) = session.phase else { Issue.record("accueil attendu"); return }
        await session.startDemo()
        let people = try #require(session.mailbox?.shown.count)
        session.mailbox?.setView("INBOX", .news)
        let news = try #require(session.mailbox?.shown.count)
        #expect(people > 0 && news > 0 && people + news == 13)
        let again = Session(client: nil, defaults: defaults)
        await again.start()
        #expect(again.mailbox != nil)
        await again.signOut()
        guard case .welcome(false) = again.phase else { Issue.record("accueil attendu"); return }
    }

    @Test func firstDemoShowsPrioritiesJustOnce() async throws {
        let defaults = MemoryDefaults()
        let session = Session(client: nil, defaults: defaults)
        await session.startDemo()
        let box = try #require(session.mailbox)
        box.lookHome(true)
        try await quiet(box)
        await box.prepareDemoFiles()
        #expect(box.bodies.values.contains { $0.attachments.contains { $0.name == "Facture-2026-041.pdf" } })
        #expect(box.urgentTodos.count == 2)
        #expect(box.home.chases.count == 1)
        #expect(box.home.chases.first?.message.subject.contains("TVA") == true)
        box.todos = []
        let fresh = Session(client: nil, defaults: defaults)
        await fresh.start()
        #expect(fresh.mailbox?.todos.isEmpty == true)
        #expect(await fresh.signOut())
        await fresh.startDemo()
        #expect(fresh.mailbox?.todos.count == 3)
    }

    @Test func readOnlyNeverWrites() async throws {
        let session = Session(client: nil, defaults: MemoryDefaults(), readsOnly: true)
        await session.startDemo()
        let box = session.mailbox!
        box.split(false)
        let first = box.shown[0]
        box.open(first.key)
        try await Task.sleep(for: .milliseconds(400))
        #expect(box.current?.unread == first.unread && first.unread > 0)
        box.dismiss([first], .archive)
        await box.settle()
        #expect(box.shown.count == 13 && box.notice?.isError == true)
    }

    /// Une pièce jointe ouverte est un vrai fichier : la déconnexion efface leur dossier, et rien d'autre.
    @Test func signOutErasesOpenedFiles() async throws {
        #expect(OpenedFiles.standard.root.path == FileManager.default.temporaryDirectory.appending(path: "Pli").path)
        let place = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)", directoryHint: .isDirectory)
        defer { try? FileManager.default.removeItem(at: place) }
        let session = Session(client: nil, defaults: MemoryDefaults(), opened: OpenedFiles(root: place.appending(path: "Pli")))
        await session.startDemo()
        let box = try #require(session.mailbox)
        var closed: [Bool] = []
        session.onClose = { closed.append($0) }
        let neighbour = place.appending(path: "Voisin/note.txt"), exists = { (url: URL) in FileManager.default.fileExists(atPath: url.path) }
        try FileManager.default.createDirectory(at: neighbour.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("à garder".utf8).write(to: neighbour)

        let file = try #require(try await box.api.messages(box.summaries.values.flatMap(\.messages).map(\.id), priority: .action).flatMap(\.attachments).first)
        let url = try await box.open(file)
        #expect(url.lastPathComponent == file.name && url.path.hasPrefix(place.path + "/Pli/"))
        #expect(try Data(contentsOf: url) == (try await box.content(file)))
        await session.signOut()
        #expect(!exists(url) && !exists(place.appending(path: "Pli")) && exists(neighbour))
        // Partir de soi-même n'est pas perdre l'accès.
        #expect(closed == [false])

        // Un téléchargement qui finit après la déconnexion ne remet rien sur le disque.
        await #expect(throws: CancellationError.self) { try await box.open(file) }
        #expect(!exists(place.appending(path: "Pli")))
    }
}
