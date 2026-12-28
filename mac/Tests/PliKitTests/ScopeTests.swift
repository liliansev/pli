import Foundation
import Testing
@testable import PliKit

private actor RecordedMail: GmailTransport {
    let isDemo = true
    let fallbackName = "Camille"
    let demo = DemoServer(latency: 0)
    private(set) var changes: [[String]] = []
    func send(_ request: GmailRequest) async throws -> Data {
        if request.method == .post { changes.append(request.path) }
        return try await demo.send(request)
    }
}

/// Ranger ou supprimer ne touche jamais plus que ce que la liste montrait.
@MainActor @Suite struct ScopeTests {
    enum Act: CaseIterable { case archive, trash, spam, label, read, unread, unarchive }

    /// Tout le courrier de Zoé : un sujet que le filtre montre, trois qu'il ne montre pas.
    private func zoes() async throws -> (box: Mailbox, server: DemoServer) {
        try await mailbox { s, me in
            await s.put("lu", "t-lu", from: zoe, to: me, days: 5, ["INBOX"], file: true)
            await s.put("neuf", "t-neuf", from: zoe, to: me, days: 1, ["INBOX", "UNREAD"], file: true)
            await s.put("sans", "t-sans", from: zoe, to: me, days: 2, ["INBOX", "UNREAD"])
            await s.put("vieux", "t-vieux", from: zoe, to: me, days: 90, ["STARRED", "Label_1"])
        }
    }
    /// Dans mes notes, tout vient de moi : « non lu » y marche quand même. Ailleurs, mon propre message n'est jamais à lire.
    @Test func unreadInMyNotesToo() async throws {
        let transport = Flaky(), me = "camille@atelier-roche.example"
        await transport.demo.put("note", "t-note", from: me, to: me, days: 0.01, ["INBOX"])
        await transport.demo.put("parti", "t-parti", from: me, to: "zoe@neuf.example", days: 0.01, ["INBOX", "SENT"])
        let box = try await open(transport)
        let rows = box.shown.filter { row in row.threads.contains { ["t-note", "t-parti"].contains($0.id) } }
        #expect(rows.count == 2)
        box.markUnread(rows)
        await box.settle()
        let kept = await transport.demo.kept()
        #expect(kept["note"]?.contains("UNREAD") == true && kept["parti"]?.contains("UNREAD") == false)
    }

    private func perform(_ act: Act, _ list: [Conversation], _ box: Mailbox) {
        let threads = list.flatMap(box.scope)
        switch act {
        case .archive: box.dismiss(list, .archive)
        case .trash: box.dismiss(list, .trash)
        case .spam: box.dismiss(list, .spam)
        case .label: box.change(threads: threads, add: ["Label_2"])
        case .read: box.markRead(threads)
        case .unread: box.markUnread(list)
        case .unarchive: box.unarchive(threads)
        }
    }
    /// Ranger ouvre la discussion suivante, qui se marque lue. Ici on ne mesure que le rangement : la fenêtre passe derrière.
    private func quietly(_ box: Mailbox, _ server: DemoServer) async -> [String: Set<String>] {
        await box.settle()
        box.isActive = false
        return await server.kept()
    }
    /// Les sujets dont un message a changé chez Gmail.
    private func touched(_ before: [String: Set<String>], _ server: DemoServer) async -> Set<String> {
        let now = await server.kept()
        return Set(Set(before.keys).union(now.keys).filter { before[$0] != now[$0] })
    }

    /// Depuis la discussion ouverte, une fois lue, avec tout son historique à l'écran.
    @Test(arguments: Act.allCases) func fromTheOpenConversation(_ act: Act) async throws {
        let (box, server) = try await zoes()
        box.filter(Criteria { ($0.unread, $0.files) = (true, true) })
        try await quiet(box)
        #expect(box.shown.map(\.key).contains(Z))
        box.open(Z)
        try await wait("lue, historique compris") { box.current?.unread == 0 && box.current?.threads.count == 4 }
        await box.settle()
        // La ligne reste là, même après une synchro.
        await box.sync()
        try await quiet(box)
        #expect(box.shown.first { $0.key == Z }?.threads.map(\.id) == ["t-neuf"])
        let before = await quietly(box, server)
        let open = try #require(box.current)
        #expect(box.scope(open).map(\.id) == ["t-neuf"])
        perform(act, [open], box)
        await box.settle()
        #expect(await touched(before, server) == (act == .read || act == .unarchive ? [] : ["neuf"]))
        guard act != .label, act != .read, act != .unread, act != .unarchive else { return }
        box.undoLast()
        await box.settle()
        #expect(await touched(before, server).isEmpty)
    }

    /// Depuis la ligne, sans l'ouvrir : menu, balayage, icône au survol. Puis à plusieurs.
    @Test(arguments: Act.allCases) func fromTheRow(_ act: Act) async throws {
        let (box, server) = try await zoes()
        box.filter(Criteria { ($0.unread, $0.files) = (true, true) })
        try await quiet(box)
        let before = await quietly(box, server)
        let row = try #require(box.shown.first { $0.key == Z })
        perform(act, [row], box)
        await box.settle()
        #expect(await touched(before, server) == (act == .unread || act == .unarchive ? [] : ["neuf"]))
    }

    @Test func severalRowsKeepWhatTheyShowed() async throws {
        let (box, server) = try await zoes()
        try await quiet(box)
        let other = try #require(box.shown.first { $0.key != Z })
        box.selection = [Z, other.key]
        #expect(box.selected.count == 2)
        // Un autre sujet arrive pendant qu'on hésite : il n'était pas dans ce qu'on a choisi.
        await server.put("tard", "t-tard", from: zoe, to: "camille@atelier-roche.example", days: 0, ["INBOX", "UNREAD"])
        await box.sync()
        #expect(box.shown.first { $0.key == Z }?.threads.count == 4)
        let before = await quietly(box, server)
        box.dismiss(box.selected, .trash)
        await box.settle()
        let gone = await touched(before, server)
        #expect(gone == Set(["lu", "neuf", "sans"] + other.threads.flatMap(\.messages).map(\.id)))
        #expect(box.shown.first { $0.key == Z }?.threads.map(\.id) == ["t-tard"])
    }

    @Test func selectAllArchivesOnlyTheDisplayedShelfInOneBatch() async throws {
        let server = RecordedMail()
        let api = GmailAPI(transport: server, pace: Pace(unlimited: true))
        let preferences = Preferences(UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!)
        preferences.splitsInbox = true
        let box = Mailbox(me: try await api.me(), api: api, library: Library(url: nil), preferences: preferences)
        defer { box.stop() }
        await box.start()
        let before = await server.demo.kept()
        let rows = box.shown
        #expect(rows.count >= 5 && rows.count < box.conversations.count)
        box.selection = Set(rows.map(\.key))
        box.dismiss(box.selected, .archive)
        #expect(box.shown.isEmpty && box.selection.isEmpty)
        await box.settle()
        let batch = ["messages", "batchModify"]
        #expect(await server.changes == [batch])
        let ids = Set(rows.flatMap(\.threads).flatMap(\.messages).filter { $0.has("INBOX") }.map(\.id))
        #expect(await touched(before, server.demo) == ids)
        box.undoLast()
        await box.settle()
        // Ce qui était dans Inbox, puis ce qui n'était pas lu.
        #expect(await server.changes == [batch, batch, batch])
        #expect(await server.demo.kept() == before)
    }

    @Test func bulkArchiveDoesNotReadTheNextPerson() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        defer { box.stop() }
        let rows = Array(box.shown.prefix(3))
        let next = box.shown[3]
        #expect(next.unread > 0)
        let before = await transport.demo.kept()
        box.selection = Set(rows.map(\.key))
        box.dismiss(box.selected, .archive)
        #expect(box.selection.isEmpty && box.current == nil)
        await Task.yield()
        await box.settle()
        let ids = Set(rows.flatMap(\.threads).flatMap(\.messages).filter { $0.has("INBOX") }.map(\.id))
        #expect(await touched(before, transport.demo) == ids)
        box.undoLast()
        await box.settle()
        #expect(await transport.demo.kept() == before)
    }

    @Test func bulkUnreadKeepsTheOriginalSubjectsOfEveryRow() async throws {
        let (box, server) = try await mailbox { s, me in
            await s.put("un", "t-un", from: "amy@exemple.example", to: me, days: 1, ["INBOX"])
            await s.put("deux", "t-deux", from: zoe, to: me, days: 2, ["INBOX"])
        }
        defer { box.stop() }
        let keys: Set = ["p:amy@exemple.example", Z]
        box.selection = keys
        await server.put("arrivé", "t-tard", from: zoe, to: box.me.email, days: 0, ["INBOX"])
        await box.sync()
        let before = await server.kept()
        #expect(box.shown.first { $0.key == Z }?.threads.count == 2)
        box.toggleRead(box.selected)
        await box.settle()
        #expect(await touched(before, server) == ["un", "deux"])
        #expect(box.selection == keys)
        box.toggleRead(box.selected)
        await box.settle()
        #expect(await server.kept() == before)
        box.undoLast()
        await box.settle()
        #expect(await touched(before, server) == ["un", "deux"])
        box.undoLast()
        await box.settle()
        #expect(await server.kept() == before)
    }

    /// La mémoire connaît quatre sujets. En revenant par une vue, un seul peut être rangé.
    @Test(arguments: [Act.archive, .trash]) func actionsAfterACachedReturn(_ action: Act) async throws {
        let (box, server) = try await zoes()
        box.isActive = false
        box.open(Z)
        try await wait { box.timeline.count == 4 && box.timeline.allSatisfy { $0.message != nil } }
        box.open(try #require(box.shown.first { $0.key != Z }).key)
        box.save(SavedView(name: "À traiter", scope: "INBOX", criteria: Criteria { ($0.unread, $0.files) = (true, true) }))
        try await quiet(box)
        let before = await server.kept()
        box.open(Z)
        #expect(box.timeline.count == 4 && box.timeline.allSatisfy { $0.message != nil })
        let open = try #require(box.current)
        #expect(box.scope(open).map(\.id) == ["t-neuf"])
        perform(action, [open], box)
        await box.settle()
        #expect(await touched(before, server) == ["neuf"])
        box.undoLast()
        await box.settle()
        #expect(await touched(before, server).isEmpty)
        box.stop()
    }

    /// Sans filtre non plus : chaque dossier ne range que ce qu'il montre.
    @Test(arguments: [("STARRED", ["vieux"]), ("ARCHIVE", ["vieux"]), ("Label_1", ["vieux"]), ("INBOX", ["lu", "neuf", "sans"]), ("?", ["neuf"])])
    func everyFolder(_ folder: String, _ expected: [String]) async throws {
        let (box, server) = try await zoes()
        if folder == "?" {
            box.searchText = "from:\(zoe) newer_than:1d has:attachment"
            await server.put("autre", "t-autre", from: zoe, to: "camille@atelier-roche.example", days: 3, ["INBOX"])
            await server.put("lui", "t-neuf", from: zoe, to: "camille@atelier-roche.example", days: 0.5, ["INBOX"], file: true)
            try await wait("trouvé") { box.isSearching && box.status == .ready && !box.shown.isEmpty }
        } else { box.setView(folder); try await quiet(box) }
        box.open(Z)
        // Ouverte sur son vieux sujet, la discussion n'est lue en entier qu'une fois descendue.
        box.reachEnd()
        try await wait("historique") { (box.current?.threads.count ?? 0) >= 4 && box.current?.unread == 0 }
        await box.settle()
        let before = await quietly(box, server)
        box.dismiss(box.selected, .trash)
        await box.settle()
        #expect(await touched(before, server) == Set(expected + (folder == "?" ? ["lui"] : [])))
    }

    @Test func nothingShownNothingTouched() async throws {
        let (box, server) = try await zoes()
        box.setView("STARRED")
        try await quiet(box)
        let lea = "p:lea.marchand@courriel.example"
        #expect(!box.shown.contains { $0.key == lea })
        box.open(lea)
        try await wait("ouverte") { box.current?.threads.isEmpty == false && box.current?.unread == 0 }
        await box.settle()
        let before = await quietly(box, server)
        let open = try #require(box.current)
        #expect(box.scope(open).isEmpty)
        for act in Act.allCases { perform(act, [open], box) }
        await box.settle()
        #expect(await touched(before, server).isEmpty)
    }

    /// Changer de filtre ou de dossier oublie ce qui était choisi avant.
    @Test func filteringForgetsTheSelection() async throws {
        let (box, _) = try await zoes()
        box.open(Z)
        box.filter(Criteria { $0.files = true })
        #expect(box.selection.isEmpty && box.current == nil)
    }

    /// Un seul message du fil est à la corbeille ou en spam : le reste, dans la boîte, ne bouge pas.
    @Test(arguments: ["TRASH", "SPAM"]) func onlyWhatIsInTheBin(_ bin: String) async throws {
        for way in ["restaurer", "effacer", "vider"] {
            let (box, server) = try await mailbox { s, me in
                await s.put("garde", "t", from: zoe, to: me, days: 5, ["Label_1"])
                await s.put("jeté", "t", from: zoe, to: me, days: 4, [bin])
            }
            box.setView(bin)
            try await quiet(box)
            box.open(Z)
            let before = await quietly(box, server)
            let threads = box.scope(try #require(box.current))
            switch way {
            case "restaurer":
                if bin == "TRASH" { box.untrash(threads) } else { box.notSpam(threads) }
                await box.settle()
                #expect(await server.kept()["jeté"] == ["INBOX"])
                #expect(await touched(before, server) == ["jeté"])
                box.undoLast()
                await box.settle()
                #expect(await touched(before, server).isEmpty)
            case "effacer":
                box.destroy(threads)
                await box.settle()
                #expect(await touched(before, server) == ["jeté"])
            default:
                await box.emptyFolder()
                let left = await server.kept()
                #expect(left["garde"] == ["Label_1"] && !left.values.contains { $0.contains(bin) })
                #expect(await touched(before, server).allSatisfy { before[$0]!.contains(bin) })
            }
        }
    }
}
