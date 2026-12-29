import Foundation
import Testing
@testable import PliKit

private func key(_ i: Int) -> String { "p:p\(i)@exemple.example" }
private func has(_ server: DemoServer, _ id: String, _ label: String) async -> Bool { await server.kept()[id]?.contains(label) == true }

/// « Envoyer et archiver » : la réponse part, la discussion quitte Inbox, et rien de tout ça n'est sans retour.
@MainActor @Suite struct SendAndArchiveTests {
    /// Trois personnes attendent une réponse, devant tout ce que la démo contient déjà. La première est ouverte.
    private func three(_ transport: Flaky = Flaky(), delay: Int = 30) async throws -> (Mailbox, DemoServer) {
        for i in 0..<3 { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: "camille@atelier-roche.example", days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        let box = try await open(transport)
        box.preferences.undoSeconds = delay
        try await quiet(box)
        box.open(key(0))
        try await wait("ouverte") { box.bodies["m0"] != nil }
        return (box, transport.demo)
    }

    @Test func leavesInboxAndComesBack() async throws {
        let (box, server) = try await three()
        #expect(box.canArchive(replying: key(0)))
        // L'autre bouton : elle part, et la discussion ne bouge pas.
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0))
        #expect(box.openKey == key(0) && box.outbox.count == 1 && box.shown.contains { $0.key == key(0) })
        box.recallToReply(box.outbox[0].id)

        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(1) && box.outbox.count == 1 && !box.shown.contains { $0.key == key(0) })
        #expect(box.notice?.text == "Réponse envoyée, discussion archivée" && box.replyText(key(0)).isEmpty)
        await box.settle()
        #expect(await !has(server, "m0", "INBOX"))
        // « Annuler » rend la réponse et la discussion, et y ramène : son texte n'attend pas dans un coin.
        box.undoLast()
        #expect(box.openKey == key(0) && box.outbox.isEmpty && box.replyText(key(0)) == "Je regarde." && box.shown.contains { $0.key == key(0) })
        await box.settle()
        #expect(await has(server, "m0", "INBOX"))
        #expect(box.canArchive(replying: key(0)))
    }

    /// Trop tard pour la réponse : la discussion revient quand même, sans nous arracher à la suivante.
    @Test func undoneTooLate() async throws {
        let (box, _) = try await three(delay: 0)
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: true)
        try await wait("envoyée") { box.outbox.isEmpty }
        box.undoLast()
        #expect(box.openKey == key(1) && box.shown.contains { $0.key == key(0) } && box.notice?.text == "Ta réponse était déjà partie. La discussion est revenue dans Inbox.")
    }

    /// Sous un libellé, la discussion montre aussi les sujets qui ne le portent pas : celui auquel on répond quitte Inbox quand même.
    @Test func alwaysTheOneItAnswers() async throws {
        let transport = Flaky(), mine = "camille@atelier-roche.example"
        await transport.demo.put("m0", "t0", from: "p0@exemple.example", to: mine, days: -0.01, ["Label_1"], "Le devis")
        await transport.demo.put("m9", "t9", from: "p0@exemple.example", to: mine, days: -0.02, ["INBOX"], "Le planning")
        let box = try await open(transport)
        box.preferences.undoSeconds = 30
        try await quiet(box)
        box.setView("Label_1")
        try await wait("libellé") { box.shown.contains { $0.key == key(0) } }
        box.open(key(0))
        try await wait("ouverte") { box.bodies["m9"] != nil && box.current?.threads.count == 2 }
        box.setReplyText("Bien reçu.", key(0))
        #expect(box.topic(key(0))?.id == "t9" && box.current.map(box.scope)?.map(\.id) == ["t0"])
        #expect(box.canArchive(replying: key(0)))
        await box.sendReply(key(0), archiving: true)
        await box.settle()
        #expect(await !has(transport.demo, "m9", "INBOX"))
        box.undoLast()
        await box.settle()
        #expect(await has(transport.demo, "m9", "INBOX"))
        #expect(await !has(transport.demo, "m0", "INBOX"))
    }

    /// Un nouveau sujet ne répond à rien, et une discussion déjà rangée n'a plus rien à ranger.
    @Test func onlyWhatItAnswers() async throws {
        let (box, _) = try await three()
        var reply = box.reply(key(0))
        (reply.topic, reply.subject) = (.new, "Autre chose")
        box.setReply(reply, key(0))
        box.setReplyText("Au fait…", key(0))
        #expect(!box.canArchive(replying: key(0)))
        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(0) && box.outbox.count == 1 && box.shown.contains { $0.key == key(0) })

        box.dismiss([try #require(box.current)], .archive)
        box.setView("ALL")
        try await quiet(box)
        box.open(key(0))
        try await wait("ouverte") { box.current != nil }
        #expect(!box.canArchive(replying: key(0)))
        box.setReplyText("Encore moi", key(0))
        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(0) && box.outbox.count == 2)
    }

    /// Une tâche notée reste dans À faire. Revenue pour ça, elle attend qu'on la coche : la réponse n'archive pas. Une relance, elle, est faite.
    @Test func neverChecksATaskInSecret() async throws {
        let (box, _) = try await three()
        let todo = try box.plan(box.current, at: Date().addingTimeInterval(3 * 86_400), archives: false)
        box.setReplyText("Bientôt.", key(0))
        #expect(box.canArchive(replying: key(0)))
        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(1) && box.openTodos.map(\.id) == [todo.id] && box.notice?.text == "Réponse envoyée, discussion archivée")
        box.undoLast()

        func back(_ chase: Bool) { box.edit(todo.id) { $0.reminder = Reminder(id: todo.id, threads: ["t0"], known: ["m0"], made: box.clock(), due: box.clock(), unlessAnswered: chase, landed: true) } }
        back(false)
        #expect(box.openKey == key(0) && !box.canArchive(replying: key(0)))
        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(0) && box.openTodos.count == 1 && box.shown.contains { $0.key == key(0) })
        box.recallToReply(try #require(box.outbox.first?.id))

        back(true)
        #expect(box.canArchive(replying: key(0)))
        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(1) && box.openTodos.isEmpty && box.notice?.text == "Réponse envoyée, discussion archivée, tâche faite")
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos.map(\.id) == [todo.id])
    }

    /// Un envoi raté dans une discussion rangée passerait inaperçu : elle revient, avec sa tâche. Pendant le tri aussi.
    @Test(arguments: [false, true]) func aFailureBringsItBack(_ sorts: Bool) async throws {
        let transport = Flaky(), (box, server) = try await three(transport)
        let todo = try box.plan(box.current, at: Date().addingTimeInterval(86_400), unlessAnswered: true, archives: false)
        box.edit(todo.id) { $0.reminder = Reminder(id: todo.id, threads: ["t0"], known: ["m0"], made: box.clock(), due: box.clock(), unlessAnswered: true, landed: true) }
        if sorts { box.startSorting() }
        #expect(box.openKey == key(0))
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: !sorts)
        await box.settle()
        #expect(box.openKey == key(1) && box.openTodos.isEmpty)
        #expect(await !has(server, "m0", "INBOX"))
        transport.failsSending = true
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("échec") { box.outbox.first?.status == .failed(GmailError.cut.message) }
        #expect(box.shown.contains { $0.key == key(0) } && box.openTodos.map(\.id) == [todo.id] && box.openKey == key(1))
        // Coupé en route, il est peut-être arrivé : ne pas affirmer le contraire.
        #expect(box.outbox.first?.isDoubtful == true)
        #expect(box.notice?.text == "Un message n’est peut-être pas parti. La discussion est revenue dans Inbox." && box.notice?.action == "Voir")
        await box.settle()
        #expect(await has(server, "m0", "INBOX"))
        // ⌘Z ensuite : la réponse revient dans son champ, une seule fois.
        box.undoLast()
        #expect(box.outbox.isEmpty && box.replyText(key(0)) == "Je regarde." && box.openKey == key(0))
    }

    @Test func worksWithoutNetwork() async throws {
        let transport = Flaky(), (box, server) = try await three(transport, delay: 0)
        transport.isCut = true
        box.linkChanged(false)
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: true)
        #expect(box.openKey == key(1) && !box.shown.contains { $0.key == key(0) } && box.notice?.text.hasPrefix("Ta réponse partira au retour du réseau") == true)
        try await wait("en attente") { box.outbox.first?.status == .offline }
        #expect(!box.shown.contains { $0.key == key(0) })
        transport.isCut = false
        box.linkChanged(true)
        try await wait("partie") { box.outbox.isEmpty }
        await box.settle()
        #expect(await !has(server, "m0", "INBOX"))
        #expect(transport.writes.filter { $0.hasSuffix("send") }.count == 1)
    }

    /// L'accueil ne montre qu'un e-mail de la personne : lui seul s'en va.
    @Test func homePutsAwayOnlyTheQuestion() async throws {
        let (box, server) = try await mailbox { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 1, ["INBOX", "UNREAD", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?")
            await s.put("z2", "TY", from: zoe, to: me, days: 2, ["INBOX", "CATEGORY_PERSONAL"], "Les photos du chantier.")
        }
        try await quiet(box)
        box.lookHome(true)
        try await wait("accueil") { box.home.isReady }
        box.preferences.undoSeconds = 30
        let item = try #require(box.home.answers.first { $0.message.id == "z1" })
        #expect(box.canArchive(answering: item))
        box.setReplyText("Le voici.", item.id)
        await box.answer(item, archiving: true)
        #expect(box.notice?.text.hasSuffix(", e-mail archivé") == true && !box.home.answers.contains { $0.message.id == "z1" })
        await box.settle()
        #expect(await !has(server, "z1", "INBOX"))
        #expect(await !has(server, "z1", "UNREAD"))
        #expect(await has(server, "z2", "INBOX"))
        box.undoLast()
        await box.settle()
        #expect(await has(server, "z1", "UNREAD"))
        #expect(box.outbox.isEmpty && box.home.answers.contains { $0.message.id == "z1" } && box.replyText(item.id) == "Le voici." && box.givenBack == [item.id])
        #expect(await has(server, "z1", "INBOX"))
        // L'autre touche laisse l'e-mail à sa place.
        await box.answer(item)
        #expect(box.notice?.text.contains("archivé") == false)
        await box.settle()
        #expect(await has(server, "z1", "INBOX"))
        // Sans délai, la réponse est loin, mais l'e-mail peut encore revenir.
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("envoyée") { box.outbox.isEmpty }
    }

    /// Transmettre un e-mail, ou finir un brouillon qui lui répond, peut aussi l'archiver.
    @Test func fromItsWindow() async throws {
        let (box, server) = try await three()
        var windows: [UUID] = []
        box.onReopen = { windows.append($0) }
        let id = box.compose(to: [Address(email: "zoe@neuf.example")], forward: try #require(box.bodies["m0"]))
        let model = try #require(box.composers[id])
        #expect(model.answered?.id == "t0")
        model.text = "Pour toi"
        #expect(await model.send(archiving: true))
        #expect(box.openKey == key(1) && box.notice?.text == "Message envoyé, e-mail archivé" && box.outbox.count == 1)
        await box.settle()
        #expect(await !has(server, "m0", "INBOX"))
        box.undoLast()
        await box.settle()
        #expect(await has(server, "m0", "INBOX"))
        #expect(windows == [id] && box.outbox.isEmpty && model.text == "Pour toi" && model.answered?.id == "t0")
        // Envoyer seulement : l'e-mail reste, et on voit le message partir.
        #expect(await model.send())
        #expect(box.openKey == "p:zoe@neuf.example" && box.shown.contains { $0.key == key(0) })
        // Un message qui ne répond à rien n'archive rien.
        #expect(box.composers[box.compose(to: [Address(email: "zoe@neuf.example")])]?.answered == nil)
    }

    /// Reprise depuis sa bulle, et non par « Annuler » : la discussion revient aussi, et « Annuler » ne raconte pas qu'elle est partie.
    @Test func takenBackFromItsBubble() async throws {
        let (box, server) = try await three()
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: true)
        await box.settle()
        box.recallToReply(try #require(box.outbox.first?.id))
        #expect(box.replyText(key(0)) == "Je regarde." && box.shown.contains { $0.key == key(0) })
        box.undoLast()
        #expect(box.notice?.text == "Ton message est déjà revenu dans son champ." && box.replyText(key(0)) == "Je regarde.")
        await box.settle()
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Pli se ferme avant que le message parte, puis Gmail le refuse : le rangement s'annule quand même. Une seule fois : rangée à la main ensuite, elle le reste.
    @Test func aFailureAfterARestartToo() async throws {
        let (transport, place) = (Flaky(), Place())
        for i in 0..<2 { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: "camille@atelier-roche.example", days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        let box = try await open(transport, library: place.library)
        box.preferences.undoSeconds = 30
        try await quiet(box)
        box.open(key(0))
        try await wait("ouverte") { box.bodies["m0"] != nil }
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: true)
        await box.settle()
        await box.saved()
        #expect(await !has(transport.demo, "m0", "INBOX"))

        let next = await relaunch(box, transport, place)
        #expect(next.outbox.first?.tidied?.messages == ["m0"])
        transport.failsSending = true
        await next.start()
        try await wait("échec") { next.outbox.first?.status == .failed(GmailError.cut.message) }
        await next.settle()
        #expect(next.shown.contains { $0.key == key(0) } && next.outbox.first?.tidied == nil)
        #expect(await has(transport.demo, "m0", "INBOX"))
        next.archive(next.shown.filter { $0.key == key(0) }.flatMap(\.threads))
        await next.settle()
        await next.saved()
        let last = await relaunch(next, transport, place)
        await last.start()
        await last.settle()
        #expect(last.outbox.count == 1 && !last.shown.contains { $0.key == key(0) })
        #expect(await !has(transport.demo, "m0", "INBOX"))
    }

    /// Pendant le tri, transmettre un e-mail ne le range pas : c'est le tri qui décide de lui.
    @Test func forwardingWhileSortingArchivesNothing() async throws {
        let (box, _) = try await three()
        box.startSorting()
        let model = try #require(box.composers[box.compose(to: [Address(email: "zoe@neuf.example")], forward: try #require(box.bodies["m0"]))])
        #expect(model.answered == nil)
        box.stopSorting()
        #expect(model.answered?.id == "t0")
    }

    /// Un brouillon de Gmail qui répond à un e-mail d'Inbox peut le ranger en partant, et « Annuler » le remet.
    @Test func finishesADraftThatAnswers() async throws {
        let (box, server) = try await three()
        var out = Outgoing()
        (out.to, out.subject, out.text, out.replyToId) = ([Address(email: "p0@exemple.example")], "Re: S-t0", "Je regarde", "m0")
        let id = try await box.api.saveDraft(out, files: [], id: nil)
        await box.loadDrafts()
        let row = try #require(box.drafts.first { $0.id == id })
        #expect(row.message.threadId == "t0")
        let opened = try #require(await box.compose(draft: row.id)), model = try #require(box.composers[opened])
        #expect(model.answered?.id == "t0")
        #expect(await model.send(archiving: true))
        await box.settle()
        #expect(await !has(server, "m0", "INBOX"))
        box.undoLast()
        await box.settle()
        #expect(await has(server, "m0", "INBOX"))
    }

    /// « Annuler » arrive en plein envoi, puis l'envoi échoue : la discussion est déjà revenue. Rangée à la main, elle ne revient pas une seconde fois, même après un redémarrage.
    @Test func comesBackOnlyOnce() async throws {
        let (transport, place) = (Flaky(), Place())
        for i in 0..<2 { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: "camille@atelier-roche.example", days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        let box = try await open(transport, library: place.library)
        box.preferences.undoSeconds = 30
        try await quiet(box)
        box.open(key(0))
        try await wait("ouverte") { box.bodies["m0"] != nil }
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: true)
        await box.settle()
        let id = try #require(box.outbox.first?.id)
        transport.failsSending = true
        box.sendNow(id)
        #expect(box.outbox.first?.status == .sending)
        box.undoLast()
        #expect(box.notice?.text.hasSuffix("La discussion est revenue dans Inbox.") == true && box.shown.contains { $0.key == key(0) })
        try await wait("échec") { if case .failed = box.outbox.first?.status { true } else { false } }
        await box.settle()
        box.archive(box.shown.filter { $0.key == key(0) }.flatMap(\.threads))
        await box.settle()
        await box.saved()
        let next = await relaunch(box, transport, place)
        #expect(next.outbox.count == 1 && next.outbox.first?.tidied == nil)
        await next.start()
        await next.settle()
        #expect(!next.shown.contains { $0.key == key(0) })
        #expect(await !has(transport.demo, "m0", "INBOX"))
    }

    /// L'envoi échoue, la discussion revient, « Réessayer » réussit et elle est rangée à la main : ⌘Z sur l'ancien envoi ne la ressort pas.
    @Test func undoAfterARetryPutsNothingBack() async throws {
        let transport = Flaky()
        for i in 0..<2 { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: "camille@atelier-roche.example", days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        let box = try await open(transport)
        box.preferences.undoSeconds = 30
        try await quiet(box)
        box.open(key(0))
        try await wait("ouverte") { box.bodies["m0"] != nil }
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0), archiving: true)
        await box.settle()
        let id = try #require(box.outbox.first?.id), tidied = try #require(box.outbox.first?.tidied)
        transport.failsSending = true
        box.sendNow(id)
        try await wait("échec") { if case .failed = box.outbox.first?.status { true } else { false } }
        await box.settle()
        box.sendNow(id)
        try await wait("parti") { box.outbox.isEmpty }
        box.archive(box.shown.filter { $0.key == key(0) }.flatMap(\.threads))
        await box.settle()
        box.tooLate(id, tidied, "Ta réponse était déjà partie.", "La discussion est revenue dans Inbox.")
        await box.settle()
        #expect(box.notice?.text == "Ta réponse était déjà partie." && !box.shown.contains { $0.key == key(0) })
        #expect(await !has(transport.demo, "m0", "INBOX"))
    }
}
