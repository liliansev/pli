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

    /// Un brouillon Gmail récrit sans réseau, puis supprimé : son ancienne version ne revient pas à sa place.
    @Test func deletedWithItsOlderVersion() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        await box.loadDrafts()
        let older = try #require(box.drafts.first?.id), count = box.drafts.count
        let window = try #require(await box.compose(draft: older))
        transport.isCut = true
        box.composers[window]?.text = "Tout autre chose"
        await box.composers[window]?.close()
        let row = try #require(box.shownDrafts.first)
        #expect(row.id == older && row.isKept && box.shownDrafts.count == count)

        box.delete([row])
        #expect(box.unsaved.isEmpty && box.shownDrafts.count == count - 1)
        box.runNoticeAction()
        #expect(box.shownDrafts.map(\.id).contains(row.id) && box.unsaved.map(\.input.text) == ["Tout autre chose"] && box.shownDrafts.count == count)

        // Toujours sans réseau : elle attend, sans rien faire réapparaître, puis part.
        box.discardDelay = .milliseconds(20)
        box.delete([row])
        try await Task.sleep(for: .milliseconds(300))
        #expect(box.discarding[older] != nil && !box.shownDrafts.contains { $0.id == older || $0.id == row.id })
        transport.isCut = false
        await box.sync()
        try await wait("suppression") { box.discarding.isEmpty }
        #expect(!box.drafts.contains { $0.id == older } && transport.writes.contains { $0.contains(older) })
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

    /// Google refuse les envois un instant, sans coupure de réseau : tout repart au passage suivant.
    @Test func leavesOnceGoogleAnswers() async throws {
        let transport = Flaky(answerAfter: 600), box = try await open(transport)
        transport.refusesWrites = true
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        box.setReplyText("Bien reçu", lea)
        await box.sendReply(lea)
        try await wait("retenu") { box.outbox.first?.status == .offline }
        await written(box, "À garder").close()
        #expect(!box.isOffline && box.unsaved.count == 1)
        await box.sync()
        try await wait("toujours retenu") { box.outbox.first?.status == .offline }
        transport.refusesWrites = false
        box.storePause.until = .distantPast
        await box.sync()
        try await wait("parti") { box.outbox.isEmpty && box.unsaved.isEmpty }
        #expect(transport.writes.count { $0.hasSuffix("send") } == 1 && transport.writes.count { $0.hasSuffix("drafts") } == 1)
    }
    /// Un brouillon que Gmail refuse n'est pas renvoyé toutes les douze secondes.
    @Test func refusedDraftsWait() async throws {
        let transport = Flaky(), box = try await open(transport)
        (transport.fails, transport.error) = (.post, GmailError(status: 413, message: "Trop lourd."))
        await written(box, "Trop lourd").close()
        await box.sync()
        try await wait("essayé") { box.storing.isEmpty && box.storePause.wait == 120 }
        let until = box.storePause.until
        await box.sync()
        #expect(box.storePause.until == until && until.timeIntervalSinceNow > 50 && box.unsaved.count == 1)
    }

    /// Supprimé sans réseau, puis Pli quitté : le brouillon ne revient pas.
    @Test func deletedOfflineThenClosed() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        await box.loadDrafts()
        let row = try #require(box.drafts.first)
        transport.isCut = true
        box.delete([row])
        await box.flush()
        transport.isCut = false
        let next = await relaunch(box, transport, place)
        #expect(next.discarding[row.id] != nil)
        await next.start()
        await next.loadDrafts()
        #expect(!next.shownDrafts.contains { $0.id == row.id })
        try await wait("suppression") { next.discarding.isEmpty }
        await next.saved()
        #expect(transport.writes.contains { $0.contains(row.id) })
        #expect(await place.library.state([String].self, "discarded") == [])
    }

    /// Ce qu'on corrige pendant « Envoi… » part aussi. Un fichier retiré ne part pas.
    @Test func correctedWhileSending() async throws {
        let transport = Flaky(), box = try await open(transport)
        box.preferences.undoSeconds = 30
        var out = Outgoing()
        (out.to, out.text) = ([Address(email: "zoe@neuf.example")], "Rendez-vous mardi")
        let id = try await box.api.saveDraft(out, files: [LocalFile(name: "plan.pdf", mime: "application/pdf", data: Data("a".utf8))], id: nil)
        let window = try #require(await box.compose(draft: id)), model = try #require(box.composers[window])
        #expect(model.kept.map(\.name) == ["plan.pdf"])
        transport.meanwhile = { request in
            guard request.path.contains("attachments") else { return }
            await MainActor.run { (model.text, model.kept) = ("Rendez-vous jeudi", []) }
        }
        #expect(await model.send())
        #expect(box.outbox.first?.input.text == "Rendez-vous jeudi" && box.outbox.first?.files.isEmpty == true)
    }

    /// Rouvert par « Annuler », il est de nouveau sur le disque même si on n'y touche plus.
    @Test func reopenedIsBackedUp() async throws {
        let place = Place(), box = try await open(library: place.library)
        let model = written(box, "Presque jeté")
        model.backUp()
        model.discard()
        await box.saved()
        #expect(await place.library.unsaved().isEmpty)
        box.runNoticeAction()
        await box.saved()
        #expect(await place.library.unsaved().map(\.input.text) == ["Presque jeté"] && box.composers.count == 1)
    }

    /// Deux Entrée pendant que le message d'origine se lit : une seule réponse. Un fichier ajouté entre-temps part avec elle.
    @Test func enterTwiceSendsOnce() async throws {
        let transport = Flaky(answerAfter: 600), box = try await open(transport)
        box.preferences.undoSeconds = 30
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        let thread = try #require(box.topic(lea))
        box.bodies = [:]
        let file = { (name: String) in LocalFile(name: name, mime: "text/plain", data: Data("a".utf8)) }
        box.addFiles([file("a.txt")], lea)
        async let one = box.launch(lea, in: thread)
        async let two = box.launch(lea, in: thread)
        await Task.yield()
        box.addFiles([file("b.txt")], lea)
        let sent = await [one, two]
        #expect(sent.compactMap(\.self).count == 1 && box.outbox.count == 1 && box.reply(lea).files.isEmpty)
        #expect(box.outbox.first?.files.map(\.name) == ["a.txt", "b.txt"])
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
        try await wait { model.isBusy || model.isDone }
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

    /// Jeté, ou boîte fermée, pendant « Envoi… » : le message ne part pas, et ne se perd pas non plus.
    @Test(arguments: [true, false]) func stoppedWhileSending(_ thrown: Bool) async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        let model = written(box, "Presque parti")
        box.open(lea)
        try await wait { box.timeline.contains { $0.message?.attachments.isEmpty == false } }
        model.kept = Array(box.timeline.compactMap(\.message).flatMap(\.attachments).prefix(1))
        // Pendant que le fichier du brouillon se relit.
        transport.meanwhile = { request in
            guard request.path.contains("attachments") else { return }
            await MainActor.run {
                #expect(model.isBusy)
                if thrown { model.discard() } else { box.park(); box.stop() }
            }
        }
        #expect(await !model.send())
        await box.saved()
        #expect(box.outbox.isEmpty && !transport.writes.contains { $0.hasSuffix("send") })
        #expect(await place.library.unsaved().count == (thrown ? 0 : 1))
    }

    /// Le réseau revient ; pendant que le premier message part, le second est rouvert, complété et refermé : la dernière version gagne, une seule fois.
    @Test func editedWhileCatchingUp() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        transport.isCut = true
        let (first, second) = (written(box, "Premier"), written(box, "Second"))
        await first.close()
        await second.close()
        #expect(box.unsaved.count == 2)
        transport.isCut = false
        box.storeUnsaved()
        let window = try #require(await box.compose(draft: Unsaved.mark + second.id.uuidString))
        let again = try #require(box.composers[window])
        again.text = "Second, complété"
        await again.close()
        try await wait("tous rangés") { box.unsaved.isEmpty && box.storing.isEmpty }
        await box.loadDrafts()
        #expect(box.drafts.filter { $0.message.subject == "Vacances" }.map { String($0.message.snippet.prefix(8)) }.sorted() == ["Premier ", "Second, "])
    }

    /// Quitter pendant l'enregistrement attend sa fin.
    @Test func quittingWaits() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let model = written(box, "Dernière minute")
        var flushed: Task<Void, Never>?
        transport.meanwhile = { request in
            guard request.path == ["drafts"], request.method == .post else { return }
            await MainActor.run {
                #expect(box.hasUnsent && !box.storing.isEmpty)
                flushed = Task { await box.flush(); #expect(box.storing.isEmpty && box.unsaved.isEmpty) }
            }
            try? await Task.sleep(for: .milliseconds(80))
        }
        await model.close()
        try #require(flushed != nil)
        await flushed?.value
    }

    /// Une réponse à l'expéditeur seul le reste quand on la reprend.
    @Test func privateReplyStaysPrivate() async throws {
        let box = try await open()
        box.preferences.undoSeconds = 30
        let group = try #require(box.shown.first { $0.kind == .group })
        box.open(group.key)
        try await wait { box.timeline.last?.message != nil }
        var reply = box.reply(group.key)
        (reply.target, reply.toAll) = (box.timeline.last?.message, false)
        box.setReply(reply, group.key)
        box.setReplyText("Entre nous", group.key)
        await box.sendReply(group.key)
        #expect(box.outbox[0].input.cc.isEmpty)
        box.recallToReply(box.outbox[0].id)
        #expect(!box.reply(group.key).toAll && box.reply(group.key).target?.id == reply.target?.id)
    }

    /// Commencée puis Pli arrêté net : elle garde son destinataire, son objet et ses fichiers.
    @Test func begunReplySurvivesARelaunch() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        let group = try #require(box.shown.first { $0.kind == .group })
        box.open(group.key)
        try await wait { box.timeline.last?.message != nil }
        var reply = box.reply(group.key)
        (reply.target, reply.toAll, reply.files) = (box.timeline.last?.message, false, [LocalFile(name: "a.txt", mime: "text/plain", data: Data("a".utf8))])
        box.setReply(reply, group.key)
        var other = Reply()
        (other.topic, other.subject) = (.new, "Autre chose")
        box.setReply(other, lea)
        await box.saved()

        let next = await relaunch(box, transport, place)
        let back = next.reply(group.key)
        #expect(!back.toAll && back.target?.id == reply.target?.id && back.files.map(\.name) == ["a.txt"])
        #expect(next.reply(lea).topic == .new && next.reply(lea).subject == "Autre chose")
        // Partie, elle ne revient pas.
        next.setReply(Reply(), group.key)
        await next.saved()
        #expect(await relaunch(next, transport, place).reply(group.key).toAll)
    }
}
