import Foundation
import Testing
@testable import PliKit

/// Rien de ce qu'on a écrit ne se perd : ni sans réseau, ni en quittant, ni en annulant un envoi.
@MainActor @Suite struct UnsavedTests {
    private let lea = "p:lea.marchand@courriel.example"
    private func written(_ box: Mailbox, _ text: String, to: String = "zoe@neuf.example") -> ComposeModel {
        let model = box.composers[box.compose(to: [Address(email: to)], subject: "Vacances")]!
        model.text = text
        return model
    }

    /// Fermé sans réseau, puis Pli quitté : le texte revient, et devient un brouillon dès que Gmail répond.
    @Test func closedOffline() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        let before = box.draftCount
        transport.isCut = true
        let model = written(box, "Un long message")
        model.files = [LocalFile(name: "a.txt", mime: "text/plain", data: Data("a".utf8))]
        await model.close()
        #expect(box.unsaved.count == 1 && box.composers.isEmpty && box.draftCount == before + 1)
        #expect(box.shownDrafts.first?.message.snippet == "Un long message" && box.shownDrafts.first?.message.subject == "Vacances")
        #expect(box.notice?.action == "Rouvrir" && box.unsent?.contains("1 brouillon") == true)
        await box.saved()

        transport.isCut = false
        let next = await relaunch(box, transport, place)
        #expect(next.unsaved.count == 1 && next.unsaved[0].files.count == 1)
        await next.start()
        try await wait("brouillon") { next.unsaved.isEmpty && next.drafts.contains { $0.message.subject == "Vacances" } }
        #expect(next.draftCount == before + 1)
        await next.saved()
        #expect(await place.library.unsaved().isEmpty)
    }

    /// Rouvert depuis la liste, il se referme sans se perdre, même si on n'y touche pas, et disparaît si on le jette.
    @Test func reopenedFromTheList() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        transport.isCut = true
        let model = written(box, "À finir")
        model.typedTo = "pas une adresse"
        await model.close()
        let row = try #require(box.shownDrafts.first?.id)
        let id = try #require(await box.compose(draft: row))
        let again = try #require(box.composers[id])
        #expect(box.unsaved.isEmpty && again.text == "À finir" && again.typedTo == "pas une adresse" && again.to.map(\.email) == ["zoe@neuf.example"])
        // Pli s'arrête net pendant qu'elle est ouverte : le disque l'a encore.
        await box.saved()
        #expect(await place.library.unsaved().count == 1)
        await again.close()
        #expect(box.unsaved.map(\.input.text) == ["À finir"])
        let last = try #require(await box.compose(draft: row))
        box.composers[last]?.discard()
        await box.saved()
        #expect(box.unsaved.isEmpty)
        #expect(await place.library.unsaved().isEmpty)
    }

    /// Google retire l'accès pendant qu'on écrit.
    @Test func parkedWhenTheAccountExpires() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        let model = written(box, "Au milieu d'une phrase")
        _ = box.compose()
        box.park()
        box.stop()
        // La fenêtre se ferme après coup, sans rien redemander.
        await model.close()
        await box.saved()
        #expect(model.isDone && box.composers.isEmpty)
        #expect(await place.library.unsaved().map(\.input.text) == ["Au milieu d'une phrase"])
    }

    /// Annuler l'envoi rouvre la fenêtre avec ce qu'elle portait, et laisse la réponse commencée entre-temps.
    @Test func recalledToItsWindow() async throws {
        let box = try await open()
        box.preferences.undoSeconds = 30
        var opened: [UUID] = []
        box.onReopen = { opened.append($0) }
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        let original = try #require(box.timeline.last?.message)
        let model = try #require(box.composers[box.compose(to: [Address(email: "lea.marchand@courriel.example")], forward: original)])
        (model.text, model.bcc) = ("Regarde ça", [Address(email: "cache@neuf.example")])
        #expect(await model.send())
        box.setReplyText("Autre chose", lea)
        #expect(!box.recallToReply(box.outbox[0].id))
        try await wait("fenêtre") { !opened.isEmpty }
        let again = try #require(box.composers[opened[0]])
        #expect(again.forward?.id == original.id && again.bcc.map(\.email) == ["cache@neuf.example"] && again.text == "Regarde ça" && again.below?.who == "Léa Marchand" && again.title == "Transférer")
        #expect(box.replyText(lea) == "Autre chose" && box.outbox.isEmpty && box.unsaved.isEmpty)
    }

    @Test func recalledAfterStartingAnother() async throws {
        let box = try await open()
        box.preferences.undoSeconds = 30
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        box.setReplyText("Premier", lea)
        await box.sendReply(lea)
        box.setReplyText("Second", lea)
        box.addFiles([LocalFile(name: "b.txt", mime: "text/plain", data: Data("b".utf8))], lea)
        #expect(box.recallToReply(box.outbox[0].id))
        #expect(box.replyText(lea) == "Premier\n\nSecond" && box.reply(lea).files.map(\.name) == ["b.txt"])
    }

    /// Fermer pendant « Envoi… » n'annonce ni échec ni brouillon : le message part.
    @Test func closedWhileSending() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.preferences.undoSeconds = 30
        let model = written(box, "Ça part")
        async let sent = model.send()
        await Task.yield()
        await model.close()
        #expect(await sent)
        #expect(model.isDone && box.outbox.map(\.input.text) == ["Ça part"] && box.unsaved.isEmpty)
        #expect(!transport.writes.contains { $0.hasPrefix("drafts") })
    }

    /// Le brouillon a été supprimé ailleurs pendant qu'on le modifiait.
    @Test func draftGoneElsewhere() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let id = try #require(box.drafts.first?.id)
        let window = try #require(await box.compose(draft: id))
        let model = try #require(box.composers[window])
        model.text += " Encore un mot."
        try await box.api.deleteDraft(id)
        await model.close()
        #expect(box.unsaved.isEmpty && box.drafts.contains { $0.id != id && $0.message.snippet.contains("Encore un mot") })
    }
}
