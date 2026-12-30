import Foundation
import SQLite3
import Testing
@testable import PliKit

private let lea = "p:lea.marchand@courriel.example"

/// Garder les messages d'une période sur le Mac, sans les ouvrir.
@MainActor @Suite struct OfflineTests {
    private func temporary() -> URL { FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)/boite.sqlite") }
    private func done(_ box: Mailbox) async throws { try await wait("téléchargement fini") { box.downloads.state == .done } }

    @Test func everythingRecentOpensWithoutGmail() async throws {
        let transport = Flaky()
        let box = try await open(transport, offline: .year)
        box.isActive = false
        try await done(box)
        #expect(box.downloads.count == box.downloads.total && box.downloads.total > 20)
        #expect(box.bodies.isEmpty, "rien ne s'accumule en mémoire")
        // Gmail ne répond plus : la discussion s'ouvre quand même, avec ses anciens sujets.
        transport.fails = .get
        box.open(lea)
        try await wait { box.timeline.count == 8 && box.timeline.allSatisfy { $0.message != nil } }
        #expect(!box.hasFailedBodies)
        box.stop()
    }

    /// Une image glissée dans un e-mail revient avec lui après une relance, et part avec lui.
    @Test func picturesStayOnThisMac() async throws {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let meta = MessageMeta(id: "m1", threadId: "t1", labelIds: ["INBOX"], date: Date(), from: Address(email: "a@b.fr"), to: [], cc: [], subject: "Logo", snippet: "", bulk: false)
        let first = Library(url: url)
        await first.keep([Message(meta: meta, html: "<img src=cid:logo>")])
        await first.keepPicture(Data([1, 2, 3]), "m1/logo.png/3")
        let again = Library(url: url)
        #expect(await again.picture("m1/logo.png/3") == Data([1, 2, 3]))
        #expect(await again.picture("m1/autre.png/3") == nil)
        await again.trim(before: .distantFuture)
        #expect(await again.picture("m1/logo.png/3") != nil)
        await again.remove(messages: ["m1"], mine: [])
        #expect(await again.picture("m1/logo.png/3") == nil)
    }

    /// Une seule mise à jour de l'écran : les anciens sujets n'arrivent pas après coup.
    @Test func pastTopicsArriveWithTheFirstMessages() async throws {
        let box = try await open(offline: .year)
        box.isActive = false
        try await done(box)
        box.open(lea)
        try await wait { !box.displayTimeline.isEmpty }
        #expect(box.displayTimeline.count == 8)
        box.stop()
    }

    @Test func onlyThePeriodIsKept() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("neuf", "f1", from: zoe, to: me, days: 5, ["INBOX"])
            await server.put("vieux", "f2", from: zoe, to: me, days: 60, ["INBOX"])
            await server.put("suite", "f3", from: zoe, to: me, days: 3, ["INBOX"], headers: ["In-Reply-To": "<debut@t>"])
            await server.put("debut", "f3", from: zoe, to: me, days: 50, ["INBOX"])
            await server.put("poubelle", "f4", from: zoe, to: me, days: 2, ["TRASH"])
        }
        box.keepOffline(.month)
        try await done(box)
        var kept = await box.library.ids(of: .messages)
        #expect(kept.isSuperset(of: ["neuf", "suite", "debut"]) && kept.isDisjoint(with: ["vieux", "poubelle"]))
        box.keepOffline(.quarter)
        try await done(box)
        kept = await box.library.ids(of: .messages)
        #expect(kept.contains("vieux"))
        box.keepOffline(.opened)
        for _ in 0..<200 where !kept.isDisjoint(with: ["neuf", "vieux"]) {
            try await Task.sleep(for: .milliseconds(10))
            kept = await box.library.ids(of: .messages)
        }
        #expect(!kept.contains("neuf") && !kept.contains("vieux"))
        box.stop()
    }

    @Test func aRelaunchOnlyReadsWhatChanged() async throws {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let transport = Flaky()
        let first = try await open(transport, library: Library(url: url), offline: .year)
        first.isActive = false
        try await done(first)
        first.stop()
        // Pendant que Pli est fermé : un message arrive, un autre est effacé ailleurs.
        let me = first.me.email
        await transport.demo.put("nuit", "f-nuit", from: zoe, to: me, days: 0, ["INBOX", "UNREAD"])
        let gone = try #require(first.shown.first { $0.key == lea }?.threads.first)
        _ = try await transport.demo.send(GmailRequest(.delete, "threads", gone.id))

        let library = Library(url: url)
        #expect(await library.trusted().contains(gone.id))
        let api = GmailAPI(transport: transport, pace: Pace(unlimited: true))
        let box = Mailbox(me: try await api.me(), api: api, library: library, preferences: first.preferences)
        box.isActive = false
        await box.restore()
        transport.reads = 0
        await box.start()
        try await done(box)
        #expect(transport.reads < 25, "\(transport.reads) lectures")
        let kept = await library.ids(of: .messages)
        #expect(kept.contains("nuit") && gone.messages.allSatisfy { !kept.contains($0.id) })
        #expect(await !library.trusted().contains(gone.id))
        box.stop()
    }

    @Test func aNewMessageIsReadyBeforeTheClick() async throws {
        let (box, server) = try await mailbox { _, _ in }
        box.isActive = false
        box.keepOffline(.month)
        try await done(box)
        await server.put("frais", "f-frais", from: zoe, to: box.me.email, days: 0, ["INBOX", "UNREAD"])
        await box.sync()
        for _ in 0..<200 where await !box.library.ids(of: .messages).contains("frais") { try await Task.sleep(for: .milliseconds(10)) }
        #expect(await box.library.ids(of: .messages).contains("frais"))
        box.stop()
    }

    @Test func downloadsNeverHoldBackAGesture() async throws {
        let pace = Pace(unlimited: false)
        let now = Date()
        await pace.spend(3600, now: now)
        #expect(await pace.delay(60, .download, now: now) > 0)
        #expect(await pace.delay(120, .action, now: now) == 0)
        #expect(await pace.delay(40, .reading, now: now) == 0)
    }

    /// Une copie de la version précédente est reprise telle quelle, et les gros messages prennent moins de place.
    @Test func anOlderCopyIsKeptAndLongMessagesAreCompressed() async throws {
        let url = temporary()
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let old = message("Avant la mise à jour")
        var db: OpaquePointer?
        #expect(sqlite3_open(url.path(percentEncoded: false), &db) == SQLITE_OK)
        let json = String(decoding: try JSONEncoder().encode(old), as: UTF8.self).replacingOccurrences(of: "'", with: "''")
        for sql in ["CREATE TABLE summaries (id TEXT PRIMARY KEY, json BLOB NOT NULL, at REAL NOT NULL)", "CREATE TABLE messages (id TEXT PRIMARY KEY, json BLOB NOT NULL, at REAL NOT NULL)",
                    "CREATE TABLE state (id TEXT PRIMARY KEY, json BLOB NOT NULL)", "INSERT INTO messages VALUES ('\(old.id)', '\(json)', 1)", "PRAGMA user_version = 1"] {
            #expect(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
        }
        sqlite3_close(db)

        let library = Library(url: url)
        #expect(await library.take(Message.self, from: .messages, [old.id])[old.id] == old)
        var long = message(html: String(repeating: "<table><tr><td style=\"padding:12px\">Bonjour</td></tr></table>", count: 4000))
        long.meta.id = "long"
        let before = await library.weight()
        await library.keep([long])
        #expect(await library.take(Message.self, from: .messages, ["long"])["long"] == long)
        #expect(await library.weight() - before < 60_000)
        #expect(try url.deletingLastPathComponent().resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)
    }
}
