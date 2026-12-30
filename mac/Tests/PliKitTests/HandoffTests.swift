import Foundation
import Testing
@testable import PliKit

@MainActor @Suite struct HandoffTests {
    private func device(_ server: SampleAccount = SampleAccount(), defaults: MemoryDefaults = MemoryDefaults(), confirmed: Bool = true) async throws -> Mailbox {
        let api = GmailAPI(transport: server, pace: Pace(unlimited: true))
        let preferences = Preferences(defaults)
        preferences.gatherInbox(with: [])
        preferences.offline = .opened
        let box = Mailbox(me: try await api.me(), api: api, library: Library(url: nil), preferences: preferences)
        box.readsOnly = true
        await box.restore()
        if confirmed { await box.start() }
        return box
    }

    @Test func handoffIncludesOnlyCompatiblePreferencesAndRecognizableDecisions() async throws {
        let a = SampleAccount(), b = SampleAccount()
        let source = try await device(a), target = try await device(b)
        defer { source.stop(); target.stop() }
        let row = try #require(source.shown.first { $0.kind == .person })
        let first = SavedView.examples[0]
        source.views = [
            first, SavedView(name: "Qui", criteria: Criteria { $0.who = "confidentiel@exemple.example" }),
            SavedView(name: "Texte privé", criteria: Criteria { $0.words = "secret" }),
            SavedView(name: "correspondant@exemple.example", criteria: first.criteria),
            SavedView(name: "Dossier privé", scope: "Label_1", criteria: first.criteria)
        ]
        source.sort(row, .promotions)
        source.separate(.promotions, true)
        source.preferences.shelves["inconnu@exemple.example"] = "social"
        source.preferences.undoSeconds = 20
        source.contactOrder = .name
        source.preferences.ignoresInvitations = false
        source.preferences.opensToAI = true
        source.preferences.blockImages = false
        source.preferences.enterSends = false
        source.preferences.notifications = true
        source.setReplyText("Mon texte en cours", row.key)
        source.preferences.followed["brouillon-secret"] = Date()
        source.mark(row.last.id, settled: true)
        source.preferences.settled["autre@exemple.example"] = ["autre": Date()]
        source.preferences.kept[source.me.email] = [row.last.id: Date()]
        target.setReplyText("Sur ce téléphone", row.key)
        let drafts = target.drafts.map(\.id)
        try await Task.sleep(for: .milliseconds(350))
        let reads = (a.fixture.reads, b.fixture.reads)
        let data = try source.continuityData()
        let text = String(decoding: data, as: UTF8.self)
        let file = try JSONDecoder().decode(ContinuityFile.self, from: data)
        #expect(file.kind == ContinuityFile.handoff && file.replies.isEmpty && file.omitted == 0)
        #expect(file.shelves.count == 1 && file.kept.count == 1 && file.settled.count == 1 && file.views.count == 1)
        #expect(try source.continuityData() == data)
        for word in ["@", "Dossier privé", "Texte privé", "secret", "Mon texte en cours", "notifications", "aiCode", "enterSends", row.last.snippet, row.last.subject] where !word.isEmpty {
            #expect(!text.contains(word))
        }
        _ = try target.resumeContinuity(data)
        _ = try target.resumeContinuity(data)
        try await Task.sleep(for: .milliseconds(100))
        #expect(a.fixture.reads == reads.0 && b.fixture.reads == reads.1)
        #expect(a.fixture.writes.isEmpty && b.fixture.writes.isEmpty)
        #expect(target.views == [first] && target.preferences.shelves == [Shelf.name(row): "promotions"])
        #expect(target.preferences.settled[target.me.email]?[row.last.id] != nil)
        #expect(target.preferences.kept[target.me.email]?[row.last.id] != nil)
        #expect(target.drafts.map(\.id) == drafts && target.replyText(row.key) == "Sur ce téléphone")
        #expect(target.preferences.followed.isEmpty && target.preferences.blockImages && target.preferences.enterSends)
        #expect(!target.preferences.notifications && !target.preferences.opensToAI)
        #expect(target.preferences.undoSeconds == 20 && target.contactOrder == .name && target.preferences.extraShelves == [.promotions])
        #expect(!target.preferences.ignoresInvitations)
    }

    @Test func confirmedAccountRequiredAndDemoNeverCrosses() async throws {
        let source = try await device(), target = try await device(), pending = try await device(confirmed: false)
        let fake = SampleAccount()
        fake.fixture.says["profile"] = #"{"emailAddress":"autre@exemple.example","historyId":"1"}"#
        let other = try await device(fake), demo = try await open()
        defer { for box in [source, target, pending, other, demo] { box.stop() } }
        let data = try source.continuityData(), demoData = try demo.continuityData()
        #expect(throws: ContinuityFile.Problem.wrongAccount) { _ = try other.resumeContinuity(data) }
        #expect(throws: ContinuityFile.Problem.pending) { _ = try pending.continuityData() }
        #expect(throws: ContinuityFile.Problem.pending) { _ = try pending.resumeContinuity(data) }
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try demo.resumeContinuity(data) }
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try target.resumeContinuity(demoData) }
        #expect(throws: ContinuityFile.Problem.tooLarge) { _ = try target.resumeContinuity(Data(count: 65537)) }
        let original = try JSONDecoder().decode(ContinuityFile.self, from: data)
        var file = original
        file.shelves["une@adresse.example"] = .init(date: file.date, value: "news")
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try target.resumeContinuity(JSONEncoder().encode(file)) }
        file = original
        file.replies[String(repeating: "a", count: 43)] = .init(date: file.date, value: .init(text: "Réponse"))
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try target.resumeContinuity(JSONEncoder().encode(file)) }
        file = original
        let unsafe = SavedView(name: "Recherche", criteria: Criteria { $0.who = "une@adresse.example" })
        file.views[unsafe.id] = .init(date: file.date, value: unsafe)
        file.order = [unsafe.id]
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try target.resumeContinuity(JSONEncoder().encode(file)) }
        #expect(target.preferences.continuity == nil && target.views.isEmpty && target.preferences.unsent.isEmpty)
        target.preferences.bind(other.me)
        #expect(throws: ContinuityFile.Problem.pending) { _ = try target.resumeContinuity(data) }
        source.stop()
        #expect(throws: ContinuityFile.Problem.pending) { _ = try source.continuityData() }
    }

    @Test func localChangesWinEvenAfterAnAutomaticOfferAndOldStatesStayOld() async throws {
        let a = try await device(), b = try await device()
        defer { a.stop(); b.stop() }
        let row = try #require(a.shown.first { $0.kind == .person })
        let name = Shelf.name(row)
        a.preferences.undoSeconds = 20
        a.views = [SavedView.examples[0]]
        a.preferences.shelves[name] = "news"
        a.mark(row.last.id, settled: true)
        let first = try a.continuityData()
        _ = try b.resumeContinuity(first)
        #expect(b.preferences.shelves[name] == "news")
        b.preferences.undoSeconds = 10
        b.preferences.shelves[name] = "social"
        b.views[0].name = "Modifié ici"
        _ = try b.continuityData()
        a.preferences.shelves[name] = nil
        a.views = []
        a.preferences.undoSeconds = 30
        a.mark(row.last.id, settled: false)
        let second = try a.continuityData()
        _ = try b.resumeContinuity(second)
        _ = try b.resumeContinuity(first)
        #expect(b.preferences.undoSeconds == 10 && b.preferences.shelves[name] == "social")
        #expect(b.views.first?.name == "Modifié ici" && b.preferences.settled[b.me.email]?[row.last.id] == nil)
    }

    @Test func resumeSortIsExplicitAndSurvivesRelaunch() async throws {
        let defaults = MemoryDefaults()
        let a = try await device(), b = try await device(defaults: defaults)
        defer { a.stop(); b.stop() }
        a.startSorting()
        a.passSorting()
        a.passSorting()
        let before = try #require(a.sorting)
        let data = try a.continuityData()
        let note = try b.resumeContinuity(data)
        #expect(note.contains("Faire le tri") && b.sorting == nil && b.openKey == nil)
        b.stop()
        let again = try await device(defaults: defaults)
        defer { again.stop() }
        again.startSorting()
        #expect(again.openKey == before.at && again.sorting?.place == before.place && again.keptToday == a.keptToday)
        #expect(throws: ContinuityFile.Problem.busy) { _ = try again.resumeContinuity(data) }
        again.stopSorting()
        again.close()
        again.open(try #require(again.shown.first?.key))
        #expect(throws: ContinuityFile.Problem.reading) { _ = try again.resumeContinuity(data) }
    }

    @Test func boundedEvenWithThousandsOfDecisionsAndViews() async throws {
        let box = try await device()
        defer { box.stop() }
        let now = Date()
        let all = Dictionary(uniqueKeysWithValues: (1...3_000).map { ("message-\($0)", now.addingTimeInterval(-Double($0))) })
        box.preferences.settled[box.me.email] = all
        box.preferences.kept[box.me.email] = all
        box.preferences.shelves = Dictionary(uniqueKeysWithValues: (1...3_000).map { ("personne\($0)@exemple.example", "social") })
        box.views = (1...400).map { SavedView(name: "Ma vue \($0)", criteria: Criteria { $0.unread = true }) }
        let data = try box.continuityData()
        let packet = try JSONDecoder().decode(ContinuityFile.self, from: data)
        #expect(packet.views.count == 16 && packet.shelves.isEmpty)
        #expect(packet.settled.count == 64 && packet.kept.count == 64 && data.count <= 60 * 1024)
        #expect(!String(decoding: data, as: UTF8.self).contains("message-"))
        #expect(try box.continuityData() == data)
    }
}
