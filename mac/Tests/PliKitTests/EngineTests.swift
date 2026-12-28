import Foundation
import Testing
@testable import PliKit

/// Des cas rares trouvés en relisant le moteur, et qui trompaient l'app.
@MainActor @Suite struct EngineTests {
    /// Cinquante e-mails lus au téléphone pendant que le Mac dormait : le compteur retombe à zéro.
    @Test func countAfterALongSleep() async throws {
        let (box, server) = try await mailbox { s, me in
            for i in 0..<50 { await s.put("m\(i)", "t\(i)", from: "p\(i)@neuf.example", to: me, days: 0.1 + Double(i) / 50, ["INBOX", "UNREAD"]) }
        }
        box.split(true)
        await box.loadMore(asked: true)
        await box.loadMore(asked: true)
        try await quiet(box)
        #expect(box.unread("INBOX") >= 50)
        for thread in Set(await server.messages.filter { $0.labelIds?.contains("UNREAD") == true }.map(\.threadId)) {
            _ = try await server.send(GmailRequest(.post, "threads", thread, "modify").with(["addLabelIds": [], "removeLabelIds": ["UNREAD"]]))
        }
        await box.sync()
        try await quiet(box)
        #expect(box.unread("INBOX") == 0 && box.alerting == 0)
    }

    /// Un fil effacé au téléphone ne retient pas les autres.
    @Test func oneGoneDoesNotHoldTheRest() async throws {
        let (box, server) = try await mailbox { s, me in for i in 0..<3 { await s.put("m\(i)", "t\(i)", from: "p\(i)@neuf.example", to: me, days: 0.1, ["INBOX"]) } }
        _ = server
        try await box.api.move(.trash, ["t0", "inconnu", "t1"])
        try await box.api.modify(threads: ["inconnu", "t2"], add: ["STARRED"], remove: [])
        let kept = await server.kept()
        #expect(kept["m0"]?.contains("TRASH") == true && kept["m1"]?.contains("TRASH") == true && kept["m2"]?.contains("STARRED") == true)
    }

    /// « + » sépare les personnes d'un groupe, et fait aussi partie de certaines adresses.
    @Test(arguments: [("p:jean+pro@x.fr", ["jean+pro@x.fr"]), ("c:info+fr@x.fr", ["info+fr@x.fr"]), ("g:a@x.fr+jean+pro@x.fr+z@y.fr", ["a@x.fr", "jean+pro@x.fr", "z@y.fr"]), ("self", [])])
    func plusInAddresses(_ key: String, _ emails: [String]) { #expect(Conversations.fromKey(key).people.map(\.email) == emails) }

    @Test(arguments: [
        ("root@host.fr (Cron Daemon)", ["Cron Daemon <root@host.fr>"]), ("Équipe: a@b.fr, c@d.fr;", ["<a@b.fr>", "<c@d.fr>"]), ("Jean (Acme) <jean@acme.fr>", ["Jean (Acme) <jean@acme.fr>"]),
        ("undisclosed-recipients:;", []), (#""Doe, Jane" <jane@x.fr>, bob@y.fr"#, ["Doe, Jane <jane@x.fr>", "<bob@y.fr>"]),
    ]) func oddAddresses(_ header: String, _ expected: [String]) { #expect(Parse.addresses(header).map { "\($0.name.isEmpty ? "" : $0.name + " ")<\($0.email)>" } == expected) }

    @Test func composedEmojisSurvive() {
        #expect(Mime.clean("Réunion 👩‍💻\r\nBcc: x@y.fr") == "Réunion 👩‍💻  Bcc: x@y.fr")
        let words = Mime.word("Réunion 👩‍💻").components(separatedBy: "\r\n ").map { Data(base64Encoded: String($0.dropFirst(10).dropLast(2))) ?? Data() }
        #expect(String(decoding: words.reduce(Data(), +), as: UTF8.self) == "Réunion 👩‍💻")
    }

    /// L'annulation d'un brouillon supprimé s'éteint seule, sans emporter celle de l'action suivante.
    @Test func undoOfTheNextAction() async throws {
        let box = try await open()
        let draft = try #require(box.drafts.first?.id)
        box.discardDraft(draft) {}
        let first = box.notice?.id
        box.dismiss([box.shown[0]], .archive)
        #expect(box.undoTitle != nil && box.notice?.id != first)
        box.dropUndo(first)
        #expect(box.undoTitle?.contains("rchiv") == true)
    }

    /// Supprimé depuis la liste, un brouillon s'en va tout de suite, et revient à sa place si on change d'avis.
    @Test func draftsLeaveAndComeBack() async throws {
        let box = try await open()
        let before = box.shownDrafts.map(\.id), draft = try #require(box.shownDrafts.first)
        box.delete([draft])
        #expect(!box.shownDrafts.contains { $0.id == draft.id } && box.notice?.text == "Brouillon supprimé")
        box.runNoticeAction()
        #expect(box.shownDrafts.map(\.id) == before)
        // Sa fenêtre est ouverte : on ne le retire pas sous les doigts.
        let window = try #require(await box.compose(draft: draft.id))
        box.delete([draft])
        #expect(box.notice?.text.contains("ouvert") == true && box.composers[window] != nil)
    }

    /// Bloquées au départ, et un choix déjà fait reste.
    @Test func imagesAreBlockedAtFirst() {
        let defaults = UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!
        defaults.set(false, forKey: "blockImages")
        #expect(Preferences(defaults).blockImages)
        Preferences(defaults).blockImages = false
        #expect(!Preferences(defaults).blockImages)
    }

    /// Un autre compte arrive sur ce Mac : ce que le premier tapait ne s'y retrouve pas.
    @Test func textsStayWithTheirAccount() async throws {
        let defaults = UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!
        let preferences = Preferences(defaults)
        (preferences.unsent, preferences.imageSenders) = (["p:a@b.fr": "secret"], ["a@b.fr"])
        preferences.forgetTexts(nil)
        #expect(preferences.unsent.isEmpty && preferences.imageSenders.isEmpty)
    }

    /// Les discussions où un texte est commencé, tenues à jour à l'écriture, à l'effacement et au lancement.
    @Test func begunTextsAreKnown() {
        let defaults = UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!
        let preferences = Preferences(defaults)
        preferences.unsent["p:a@b.fr"] = "B"
        preferences.unsent["p:a@b.fr"] = "Bonjour"
        preferences.unsent["p:c@d.fr"] = "Oui"
        #expect(preferences.begun == ["p:a@b.fr", "p:c@d.fr"] && Preferences(defaults).begun == preferences.begun)
        preferences.unsent["p:c@d.fr"] = nil
        #expect(preferences.begun == ["p:a@b.fr"])
        preferences.forgetTexts(nil)
        #expect(preferences.begun.isEmpty)
    }
}
