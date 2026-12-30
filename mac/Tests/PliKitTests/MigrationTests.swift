import Foundation
import Testing
@testable import PliKit

/// Même chemin qu’une boîte confirmée, mais aucun accès au réseau, au trousseau ou à une boîte réelle.
struct SampleAccount: GmailTransport {
    let fixture: Flaky
    let isDemo = false
    let fallbackName = "Camille"
    init(_ fixture: Flaky = Flaky()) { self.fixture = fixture }
    func send(_ request: GmailRequest) async throws -> Data {
        guard request.method == .get else {
            Issue.record("Une écriture a été demandée au serveur fictif.")
            throw GmailError.offline
        }
        return try await fixture.send(request)
    }
}

@MainActor @Suite struct MigrationTests {
    private let email = "camille@atelier-roche.example"
    private let key = "p:lea.marchand@courriel.example"
    private let tomorrow = Date().addingTimeInterval(86_400)

    private func legacy() -> MemoryDefaults {
        let defaults = MemoryDefaults()
        defaults.set("google", forKey: "account")
        defaults.set([key: "Je confirme."], forKey: "unsent")
        defaults.set(["lea.marchand@courriel.example": "people"], forKey: "shelves")
        defaults.set(["mon-brouillon": tomorrow], forKey: "followed")
        defaults.set(20, forKey: "undoSeconds")
        defaults.set(Grouping.subject.rawValue, forKey: "grouping")
        defaults.set(false, forKey: "enterSends")
        defaults.set(false, forKey: "splitsInbox")
        defaults.set(false, forKey: "ignoresInvitations")
        defaults.set(["social"], forKey: "extraShelves")
        defaults.set(["lea.marchand@courriel.example"], forKey: "imageSenders")
        defaults.set(["logo": true], forKey: "pieceMarks")
        defaults.set(true, forKey: "notifications")
        return defaults
    }

    private func profile() -> Me { Me(email: email, name: "Camille", historyId: "1", aliases: [email], demo: false) }

    @Test func firstOfflineOpeningKeepsTextAimFileAndDraftEvenAfterExpiry() async throws {
        let defaults = legacy(), db = Library(url: nil), fake = SampleAccount()
        let api = GmailAPI(transport: fake, pace: Pace(unlimited: true))
        let me = try await api.me()
        _ = await db.claim(me.email)
        await db.setState(me, "me")
        let initial = Mailbox(me: me, api: api, library: db, preferences: Preferences(MemoryDefaults()))
        initial.readsOnly = true
        await initial.start()
        let message = try #require(initial.shown.first { $0.key == key }?.last)
        var reply = Reply()
        reply.topic = .thread(message.threadId)
        reply.target = Message(meta: message)
        reply.toAll = false
        reply.files = [LocalFile(name: "plan.txt", mime: "text/plain", data: Data("plan".utf8))]
        initial.setReply(reply, key)
        var original = Outgoing()
        original.text = "Non synchronisé"
        original.draftId = "mon-brouillon"
        let draft = Unsaved(input: original, files: reply.files, draftVersion: "version-1")
        await db.keep(draft)
        await initial.saved()
        initial.stop()
        fake.fixture.fails = .get
        fake.fixture.error = .signedOut
        let first = Session(client: nil, defaults: defaults, readsOnly: true)
        var displayed = 0
        first.onOpen = { box in
            displayed += 1
            #expect(box.replyText(self.key) == "Je confirme.")
            #expect(box.reply(self.key).target?.id == message.id && !box.reply(self.key).toAll)
            #expect(box.reply(self.key).topic == .thread(message.threadId))
            #expect(box.reply(self.key).files.first?.data == Data("plan".utf8))
            #expect(box.unsaved.first?.draftVersion == "version-1" && box.unsaved.first?.id == draft.id)
            #expect(box.preferences.followed["mon-brouillon"] == self.tomorrow)
            #expect(!box.preferences.enterSends && !box.preferences.splitsInbox && !box.preferences.ignoresInvitations)
            #expect(box.preferences.grouping == .subject && box.preferences.undoSeconds == 20)
        }
        await first.open(fake, db)
        #expect(displayed == 1 && first.mailbox == nil)
        #expect(defaults.object(forKey: "unsent") == nil && defaults.object(forKey: "shelves") == nil && defaults.object(forKey: "followed") == nil)
        let again = Session(client: nil, defaults: defaults, readsOnly: true)
        again.onOpen = first.onOpen
        fake.fixture.error = .offline
        await again.open(fake, db)
        let copy = try #require(again.mailbox)
        defer { copy.stop() }
        #expect(!copy.isConfirmed && displayed == 2 && copy.preferences.begun == [key])
        #expect(copy.preferences.shelves["lea.marchand@courriel.example"] == "people" && copy.preferences.extraShelves == [.social])
        #expect(throws: ContinuityFile.Problem.self) { _ = try copy.continuityData() }
        #expect(await db.unsaved().first?.input == original)
        #expect(fake.fixture.writes.isEmpty)
    }

    @Test func reauthorizingAnotherAccountCannotDestroyAnUnsentReply() async throws {
        let defaults = legacy(), db = Library(url: nil), fake = SampleAccount()
        _ = await db.claim(email)
        await db.setState(profile(), "me")
        fake.fixture.says["profile"] = #"{"emailAddress":"autre@exemple.example","historyId":"1"}"#
        let session = Session(client: nil, defaults: defaults, readsOnly: true)
        var shown: [String] = []
        session.onOpen = { shown.append($0.me.email) }
        await session.open(fake, db, showsCopy: false)
        #expect(shown.isEmpty && session.mailbox == nil && session.error != nil)
        #expect(await db.state(String.self, "owner") == email)
        fake.fixture.isCut = true
        await session.open(fake, db)
        #expect(shown.isEmpty)
        fake.fixture.says = [:]
        fake.fixture.isCut = false
        await session.open(fake, db, showsCopy: false)
        defer { session.mailbox?.stop() }
        #expect(shown == [email] && session.mailbox?.replyText(key) == "Je confirme.")
        #expect(session.mailbox?.isConfirmed == true && fake.fixture.writes.isEmpty)
    }

    @Test func anUnverifiedCopyNeverBecomesEvidenceLater() {
        for owner in [nil, "autre@exemple.example"] {
            let defaults = legacy()
            Preferences(defaults).migrateLegacy(profile(), owner: owner, demo: false)
            let after = Preferences(defaults)
            after.migrateLegacy(profile(), owner: email, demo: false)
            after.bind(profile())
            #expect(after.unsent.isEmpty && after.shelves.isEmpty && after.followed.isEmpty)
            #expect(defaults.dictionary(forKey: "unsent")?[key] as? String == "Je confirme.")
        }
    }

    @Test func demoDoesNotClaimOrChangeGooglePreferencesEvenWithTheSameAddress() {
        let defaults = legacy()
        var sample = profile()
        sample.demo = true
        let before = Preferences(defaults)
        defaults.set("demo", forKey: "account")
        before.migrateLegacy(nil, owner: nil, demo: true)
        before.bind(sample)
        #expect(before.unsent.isEmpty && before.undoSeconds == 5 && before.enterSends && before.grouping == .person)
        #expect(before.imageSenders.isEmpty && before.pieceMarks.isEmpty && !before.notifications)
        before.blockImages = false
        before.imageSenders = ["demo@exemple.example"]
        before.signReplies = true
        before.undoSeconds = 10
        before.unsent[key] = "Exemple"
        before.views[email] = SavedView.examples
        before.settled[email] = ["test": tomorrow]
        let prefs = Preferences(defaults)
        prefs.migrateLegacy(profile(), owner: email, demo: false)
        prefs.bind(profile())
        #expect(prefs.unsent[key] == "Je confirme." && prefs.shelves.count == 1 && prefs.followed.count == 1)
        #expect(prefs.views[email] == nil && prefs.settled[email] == nil && prefs.grouping == .subject && prefs.undoSeconds == 20)
        #expect(prefs.blockImages && prefs.notifications && !prefs.signReplies && prefs.pieceMarks == ["logo": true])
        #expect(prefs.imageSenders == ["lea.marchand@courriel.example"])
        #expect(Mailbox.preferenceScope(for: profile()) != Mailbox.preferenceScope(for: sample))
        #expect(!Mailbox.preferenceScope(for: profile()).contains("@"))
        prefs.bind(sample)
        #expect(prefs.unsent[key] == "Exemple" && prefs.views[email]?.count == 3 && prefs.undoSeconds == 10)
        #expect(!prefs.blockImages && prefs.signReplies && !prefs.notifications && prefs.imageSenders == ["demo@exemple.example"])
        prefs.forgetTexts(email)
        prefs.bind(profile())
        #expect(prefs.unsent[key] == "Je confirme." && prefs.undoSeconds == 20)
        var other = profile()
        other.email = "autre@atelier-roche.example"
        prefs.bind(other)
        #expect(prefs.unsent.isEmpty && prefs.shelves.isEmpty && prefs.followed.isEmpty)
        #expect(prefs.undoSeconds == 5 && prefs.extraShelves.isEmpty && prefs.grouping == .person)
        #expect(prefs.imageSenders.isEmpty && prefs.pieceMarks.isEmpty && !prefs.notifications && prefs.blockImages)
    }

    @Test func migrationMergesWithoutResurrectingOrLosingAConflict() {
        let defaults = legacy(), prefix = "pli2.google." + email + "."
        defaults.set([key: "Version plus récente", "autre": "Nouveau"], forKey: prefix + "unsent")
        let prefs = Preferences(defaults)
        prefs.migrateLegacy(profile(), owner: email, demo: false)
        prefs.bind(profile())
        #expect(prefs.unsent == [key: "Version plus récente", "autre": "Nouveau"])
        #expect(defaults.dictionary(forKey: prefix + "legacy.unsent")?[key] as? String == "Je confirme.")
        prefs.forgetTexts(email)
        let after = Preferences(defaults)
        after.migrateLegacy(profile(), owner: email, demo: false)
        after.bind(profile())
        #expect(after.unsent.isEmpty && defaults.object(forKey: prefix + "legacy.unsent") == nil)
    }
}
