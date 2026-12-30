import Foundation
import Testing
@testable import PliKit

private let P = "p:p0@exemple.example", day: TimeInterval = 86_400

/// « Envoyer et suivre » : le message part, et ne revient que si personne n'y répond.
@MainActor @Suite struct FollowTests {
    /// Quelqu'un attend une réponse, sa discussion est ouverte. Personne ne répond tout seul.
    private func one(_ transport: Flaky = Flaky(answerAfter: 600), delay: Int = 30, library: Library = Library(url: nil)) async throws -> (box: Mailbox, server: DemoServer) {
        await transport.demo.put("m0", "t0", from: "p0@exemple.example", to: "camille@atelier-roche.example", days: 0.01, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu relire ?")
        let box = try await open(transport, library: library)
        box.preferences.undoSeconds = delay
        try await quiet(box)
        box.open(P)
        try await wait("ouverte") { box.bodies["m0"] != nil }
        return (box, transport.demo)
    }
    private func write(_ box: Mailbox, _ text: String, for date: Date) {
        var reply = box.reply(P)
        reply.follow = date
        box.setReply(reply, P)
        box.setReplyText(text, P)
    }
    private func send(_ box: Mailbox, _ text: String, for date: Date, archiving: Bool = true) async throws {
        write(box, text, for: date)
        await box.sendReply(P, archiving: archiving)
        box.sendNow(try #require(box.outbox.last?.id))
        try await wait("envoyé") { box.outbox.isEmpty }
        await box.settle()
    }

    /// Tant qu'il n'est pas parti, il n'y a rien à suivre : annuler ne laisse pas de tâche, et rend le choix avec le texte.
    @Test func startsOnceSent() async throws {
        let (box, server) = try await one(), due = Date().addingTimeInterval(day)
        write(box, "Tu me confirmes la date ?", for: due)
        await box.sendReply(P, archiving: true)
        #expect(box.notice?.text == "Envoyé et archivé, relance demain sauf réponse" && box.todos.isEmpty && box.reply(P).follow == nil)
        box.undoLast()
        #expect(box.outbox.isEmpty && box.todos.isEmpty && box.reply(P).follow == due && box.replyText(P) == "Tu me confirmes la date ?")

        await box.sendReply(P, archiving: true)
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("suivi") { !box.todos.isEmpty }
        await box.settle()
        // Le message envoyé revient de Gmail un instant après la tâche.
        try await wait("relu") { box.summaries["t0"]?.messages.count == 2 }
        let todo = try #require(box.openTodos.first), sent = try #require(box.summaries["t0"]?.messages.last)
        #expect(box.openTodos.count == 1 && todo.title == "Relancer p0 : S-t0" && todo.moment == due && todo.message == sent.id && todo.thread == "t0")
        #expect(todo.reminder?.unlessAnswered == true && todo.reminder?.landed == false && box.laterTodos.map(\.id) == [todo.id])
        #expect(await server.kept()["m0"]?.contains("INBOX") == false)
        // Un envoi ordinaire ne suit rien.
        box.open(P)
        try await wait("ouverte") { box.current != nil }
        box.setReplyText("Au fait, merci.", P)
        await box.sendReply(P)
        box.sendNow(try #require(box.outbox.last?.id))
        try await wait("envoyé") { box.outbox.isEmpty }
        #expect(box.openTodos.count == 1)
    }

    /// On m'a répondu : la relance est faite, toute seule.
    @Test func endsWithAnAnswer() async throws {
        let (box, server) = try await one()
        try await send(box, "Tu me confirmes la date ?", for: Date().addingTimeInterval(3 * day))
        #expect(box.openTodos.count == 1)
        await server.put("m9", "t0", from: "p0@exemple.example", to: box.me.email, days: -0.001, ["INBOX", "UNREAD"], "Oui, jeudi.")
        await box.sync()
        try await wait("réponse vue") { box.openTodos.isEmpty }
        box.lookHome(true)
        try await wait("accueil") { box.home.isReady }
        #expect(box.doneTodos.count == 1 && box.home.chases.isEmpty)
    }

    /// Le jour venu, sans réponse : elle passe dans « À relancer », une seule fois, et « C'est fait » la termine.
    @Test func comesBackInSilence() async throws {
        let (box, server) = try await one()
        try await send(box, "Voici le plan. Tu me confirmes la date ?", for: Date().addingTimeInterval(3 * day))
        box.lookHome(true)
        try await wait("accueil") { box.home.isReady }
        #expect(box.home.chases.isEmpty && box.urgentTodos.count == 1)
        box.clock = { Date().addingTimeInterval(3.1 * day) }
        await box.landReminders()
        try await wait("à relancer") { box.home.chases.first?.text == "Tu me confirmes la date ?" }
        let item = try #require(box.home.chases.first)
        #expect(box.home.chases.count == 1 && item.id == P && box.mine.wrote(item.message) && item.todo?.id == box.openTodos.first?.id)
        // Déjà dite plus haut, l'accueil ne la répète pas dans « À faire ». La liste, elle, la garde.
        #expect(box.urgentTodos.isEmpty && box.dueTodos.count == 1)
        await box.settle()
        #expect(await server.kept()["m0"]?.contains("INBOX") == true)
        box.settle(item)
        #expect(box.home.chases.isEmpty && box.openTodos.isEmpty)
        box.undoLast()
        #expect(box.home.chases.count == 1 && box.openTodos.count == 1)
        // Relancer, c'est aussi en finir avec celle-ci.
        box.open(P)
        try await wait("ouverte") { box.current != nil }
        box.setReplyText("Je me permets de te relancer.", P)
        await box.sendReply(P, archiving: true)
        #expect(box.home.chases.isEmpty && box.openTodos.isEmpty)
    }

    /// Deux messages suivis dans le même sujet n'attendent qu'une réponse. Une tâche ordinaire, elle, ne change pas.
    @Test func waitsOncePerSubject() async throws {
        let (box, _) = try await one()
        let own = try box.plan(box.current, at: Date().addingTimeInterval(5 * day), archives: false)
        try await send(box, "Tu me confirmes la date ?", for: Date().addingTimeInterval(day), archiving: false)
        let first = try #require(box.openTodos.first { $0.id != own.id }), later = Date().addingTimeInterval(4 * day)
        try await send(box, "Et le lieu ?", for: later, archiving: false)
        let now = try #require(box.openTodos.first { $0.id != own.id })
        #expect(box.openTodos.count == 2 && now.id == first.id && now.moment == later && now.message != first.message && now.message == box.summaries["t0"]?.messages.last?.id && !box.isAnswered(now))
        #expect(box.openTodos.first { $0.id == own.id }?.moment == own.moment)
    }

    /// Parti longtemps après, au retour du réseau : on laisse quand même le temps de répondre.
    @Test func leavesTimeAfterADelay() async throws {
        let transport = Flaky(answerAfter: 600), (box, _) = try await one(transport, delay: 0)
        transport.isCut = true
        box.linkChanged(false)
        write(box, "Tu me confirmes la date ?", for: Date().addingTimeInterval(day))
        await box.sendReply(P, archiving: true)
        try await wait("en attente") { box.outbox.first?.status == .offline }
        #expect(box.todos.isEmpty)
        let late = Date().addingTimeInterval(2 * day)
        box.clock = { late }
        transport.isCut = false
        box.linkChanged(true)
        try await wait("partie") { !box.todos.isEmpty }
        #expect(box.openTodos.first?.moment == ReminderTime.usual(now: late, waits: true))
    }

    /// Le choix survit à un arrêt, avant l'envoi comme pendant le délai d'annulation.
    @Test func survivesAStop() async throws {
        let (transport, place) = (Flaky(answerAfter: 600), Place()), due = Date().addingTimeInterval(2 * day)
        let (box, _) = try await one(transport, library: place.library)
        write(box, "Tu me confirmes la date ?", for: due)
        await box.saved()
        let next = await relaunch(box, transport, place)
        await next.start()
        #expect(next.reply(P).follow == due)
        next.open(P)
        try await wait("ouverte") { next.current != nil && next.bodies["m0"] != nil }
        await next.sendReply(P)
        await next.saved()
        #expect(next.outbox.count == 1)
        let last = await relaunch(next, transport, place)
        await last.start()
        try await wait("suivi") { !last.todos.isEmpty }
        #expect(last.openTodos.map(\.moment) == [due] && transport.writes.filter { $0.hasSuffix("send") }.count == 1)
    }

    /// Parti, puis plus rien ne répond : sa relance existe déjà, avec son sujet.
    @Test func startsBeforeAnythingElse() async throws {
        let transport = Flaky(answerAfter: 600), (box, _) = try await one(transport), due = Date().addingTimeInterval(day)
        transport.meanwhile = { [weak transport] in if $0.path.last == "send" { transport?.isCut = true } }
        write(box, "Tu me confirmes la date ?", for: due)
        await box.sendReply(P)
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("parti") { box.outbox.isEmpty }
        #expect(box.openTodos.map(\.title) == ["Relancer p0 : S-t0"] && box.openTodos.first?.moment == due && box.openTodos.first?.reminder?.threads == ["t0"])
    }

    /// Un message déjà là avant le mien n'y répond pas, même si je ne l'avais pas encore vu.
    @Test func onlyWhatComesAfterAnswers() async throws {
        let (box, server) = try await one()
        await server.put("m1", "t0", from: "p0@exemple.example", to: box.me.email, days: 0.001, ["INBOX", "UNREAD"], "Au fait, bonne année.")
        try await send(box, "Tu me confirmes la date ?", for: Date().addingTimeInterval(day))
        await box.sync()
        await box.settle()
        #expect(box.summaries["t0"]?.messages.contains { $0.id == "m1" } == true && box.openTodos.count == 1)
    }

    /// Refermé en brouillon, il garde sa cloche. Envoyé, il n'en reste rien.
    @Test func aDraftKeepsIt() async throws {
        let (box, _) = try await one(), due = Date().addingTimeInterval(2 * day)
        let model = try #require(box.composers[box.compose(to: [Address(name: "Zoé Neuf", email: "zoe@neuf.example")], subject: "Devis")])
        (model.text, model.follow) = ("Tu peux me l’envoyer ?", due)
        await model.close()
        let id = try #require(box.drafts.first { $0.message.subject == "Devis" }?.id)
        let window = try #require(await box.compose(draft: id)), again = try #require(box.composers[window])
        #expect(again.follow == due)
        // Changer d'avis sans rien récrire compte aussi.
        again.follow = nil
        await again.close()
        let third = try #require(await box.compose(draft: id)), last = try #require(box.composers[third])
        #expect(last.follow == nil)
        last.follow = due
        #expect(await last.send())
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("suivi") { box.outbox.isEmpty && !box.todos.isEmpty }
        #expect(box.openTodos.first?.moment == due && box.preferences.followed.isEmpty)
    }

    /// Le jour choisi est passé avant l'envoi : l'avis et la relance disent le même, à venir.
    @Test func neverAnnouncesAPastDay() async throws {
        let (box, _) = try await one()
        write(box, "Tu me confirmes la date ?", for: Date().addingTimeInterval(-2 * day))
        await box.sendReply(P, archiving: true)
        let due = try #require(ReminderTime.usual(now: Date(), waits: true)), said = Dates.dueDay(due)
        #expect(box.outbox.first?.follow == due && box.notice?.text.contains(said) == true)
    }

    /// De moi à moi, personne ne répondrait : rien n'est suivi.
    @Test func neverFollowsMyself() async throws {
        let (box, _) = try await one()
        let model = try #require(box.composers[box.compose(to: [Address(name: box.me.name, email: box.me.email)], subject: "Note", text: "À relire")])
        #expect(!model.canFollow)
        model.follow = Date().addingTimeInterval(day)
        #expect(await model.send())
        #expect(box.outbox.first?.follow == nil)
        model.to = []
        #expect(model.canFollow)
    }

    /// Sans réseau, changer seulement la cloche d'un brouillon gardé ici compte aussi.
    @Test func aKeptDraftRemembersItsBell() async throws {
        let transport = Flaky(answerAfter: 600), (box, _) = try await one(transport)
        transport.isCut = true
        box.linkChanged(false)
        let model = try #require(box.composers[box.compose(to: [Address(name: "Zoé Neuf", email: "zoe@neuf.example")], subject: "Devis")])
        (model.text, model.follow) = ("Tu peux me l’envoyer ?", Date().addingTimeInterval(2 * day))
        await model.close()
        #expect(box.unsaved.map { $0.follow != nil } == [true])
        let id = try #require(box.shownDrafts.first { $0.message.subject == "Devis" }).id
        let window = try #require(await box.compose(draft: id)), again = try #require(box.composers[window])
        #expect(again.follow != nil && again.isSaved)
        again.follow = nil
        #expect(!again.isSaved)
        await again.close()
        #expect(box.unsaved.map { $0.follow != nil } == [false])
        let same = try #require(box.shownDrafts.first { $0.message.subject == "Devis" }).id
        let next = try #require(await box.compose(draft: same)), last = try #require(box.composers[next])
        #expect(last.follow == nil && last.text == "Tu peux me l’envoyer ?")
    }

    /// Un message écrit dans sa fenêtre se suit aussi, et la rouvrir garde le choix.
    @Test func fromItsWindow() async throws {
        let (box, _) = try await one(), due = Date().addingTimeInterval(day)
        var windows: [UUID] = []
        box.onReopen = { windows.append($0) }
        let model = try #require(box.composers[box.compose(to: [Address(name: "Zoé Neuf", email: "zoe@neuf.example")], subject: "Devis", text: "Tu peux me l’envoyer ?")])
        model.follow = due
        #expect(await model.send())
        #expect(box.todos.isEmpty && box.outbox.first?.follow == due)
        box.recallToReply(try #require(box.outbox.first?.id))
        try await wait("fenêtre") { !windows.isEmpty }
        let again = try #require(box.composers[windows[0]])
        #expect(again.follow == due && again.text == "Tu peux me l’envoyer ?")
        #expect(await again.send())
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("suivi") { !box.todos.isEmpty }
        #expect(box.openTodos.map(\.title) == ["Relancer Zoé Neuf : Devis"] && box.openTodos.first?.moment == due)
    }
}
