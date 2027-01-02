import Foundation
import Testing
@testable import PliKit

private extension Journal { func sitting(_ id: UUID) -> Sitting? { sittings.first { $0.id == id } } }

private func has(_ server: DemoServer, _ id: String, _ label: String) async -> Bool { await server.kept()[id]?.contains(label) == true }
private extension Mailbox { var isAtEnd: Bool { sorting != nil && sorting?.at == nil } }
private func key(_ i: Int) -> String { "p:p\(i)@exemple.example" }

@MainActor @Suite struct SortingTests {
    /// Trois messages frais devant tout ce que la démo contient déjà.
    private func three(answerAfter: Double = 0.05) async throws -> (Mailbox, DemoServer) {
        let (box, server) = try await mailbox(answerAfter: answerAfter) { server, me in
            for i in 0..<3 { await server.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        }
        try await quiet(box)
        #expect(box.shown.prefix(3).map(\.key) == [key(0), key(1), key(2)])
        return (box, server)
    }

    @Test func previewUsesOnlyTheNextMailWithoutOpeningIt() async throws {
        let (box, server) = try await mailbox { server, me in
            for i in 0..<3 {
                await server.put("sort-mail-\(i)", "t-\(i)", from: "p\(i)@exemple.example", to: me,
                                 days: -0.02 + Double(i) * 0.001, ["INBOX", "UNREAD"],
                                 html: "<body style='padding:20px'><table><tr><td>La lettre</td></tr></table></body>",
                                 headers: ["List-Id": "<journal.exemple.example>", "List-Unsubscribe": "<mailto:stop@exemple.example>"])
            }
        }
        defer { box.stop() }
        try await quiet(box)
        #expect(await box.nextSortingMail() == nil)
        box.startSorting()
        let row = try #require(box.nextToSort)
        await box.prepare(row)
        let next = try #require(await box.nextSortingMail())
        #expect(next.id == "sort-mail-1")
        #expect(box.openKey != row.key && box.timeline.allSatisfy { $0.id != next.id })
        #expect(await has(server, next.id, "UNREAD"))
        box.passSorting()
        #expect(box.openKey == row.key)
        #expect(box.nextToSort?.last.id == "sort-mail-2")
        box.stopSorting()
        #expect(await box.nextSortingMail() == nil)
    }

    @Test func goesDownOneByOne() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = try #require(box.sorting).queue.count
        #expect(box.openKey == key(0) && box.sortingRest.count == total && total == box.shown.count)
        box.dismiss(box.selected, .archive)
        #expect(box.openKey == key(1) && box.sortingRest.count == total - 1)
        try box.plan(box.selected.first, at: Date().addingTimeInterval(86_400))
        #expect(box.openKey == key(2) && box.sortingRest.count == total - 2)
        box.addTodo(box.draftTodo(try #require(box.selected.first)), title: "Relire", due: nil)
        try await quiet(box)
        #expect(box.sortingRest.count == total - 3)
        let sorting = try #require(box.sorting)
        #expect(sorting.steps.map(\.move) == [.archive, .todo, .todo] && sorting.at == box.openKey)
        #expect(await !has(server, "m0", "INBOX"))
        #expect(await !has(server, "m2", "INBOX"))
    }

    /// Notée à faire sans être archivée : vue, laissée dans Inbox, et la suivante arrive. « Annuler » y ramène.
    @Test func aTaskCanStayInTheInbox() async throws {
        let (box, server) = try await three()
        let all = box.toSort.count
        box.startSorting()
        box.addTodo(box.draftTodo(try #require(box.selected.first)), title: "Relire", due: nil, archives: false)
        #expect(box.openKey == key(1) && box.openTodos.count == 1)
        #expect(box.sorting?.steps.isEmpty == true && box.sorting?.passed == [key(0)] && box.toSort.count == all - 1)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos.isEmpty && box.sorting?.passed.isEmpty == true && box.toSort.count == all)
    }

    /// Laissées exprès, elles ne se comptent plus à trier aujourd'hui. Un nouveau message, ou le lendemain, et la question se repose.
    @Test func keptOnPurpose() async throws {
        let (box, server) = try await three()
        let all = box.toSort.count
        box.startSorting()
        box.passSorting()
        #expect(box.toSort.count == all - 1)
        // Revenir dessus, c'est l'avoir de nouveau à traiter.
        box.backSorting()
        #expect(box.openKey == key(0) && box.toSort.count == all)
        box.passSorting()
        // Laissée non lue : à revoir, donc encore à trier.
        box.leaveUnread()
        #expect(box.openKey == key(2) && box.toSort.count == all - 1)
        box.stopSorting()
        box.startSorting()
        #expect(box.sorting?.queue.contains(key(0)) == false && box.openKey == key(1))
        box.stopSorting()
        await server.put("m9", "t0", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Et ça ?")
        await box.refresh()
        try await quiet(box)
        #expect(box.toSort.count == all)
    }

    /// Déjà dans À faire et resté dans Inbox : le tri ne le repropose pas, sauf nouveau message ou jour venu.
    @Test func leavesTasksAlone() async throws {
        let (box, server) = try await mailbox { server, me in
            for i in 0..<3 { await server.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: 0.1 + Double(i) * 0.01, ["INBOX"], "Peux-tu relire ?") }
        }
        try await quiet(box)
        let all = box.toSort.count
        box.addTodo(box.draftTodo(try #require(box.shown.first { $0.key == key(0) })), title: "Relire", due: nil, archives: false)
        box.addTodo(box.draftTodo(try #require(box.shown.first { $0.key == key(1) })), title: "Relire aussi", due: Date().addingTimeInterval(4 * 86_400), archives: false)
        try await quiet(box)
        #expect(box.shown.contains { $0.key == key(0) } && box.toSort.count <= all - 1)
        box.startSorting()
        #expect(box.sorting?.queue.contains(key(0)) == false && box.sorting?.queue.contains(key(1)) == false && box.sorting?.queue.contains(key(2)) == true)
        box.stopSorting()
        let left = box.toSort.count
        await server.put("m9", "t0", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Et ça ?")
        await box.refresh()
        try await quiet(box)
        #expect(box.toSort.count == left + 1)
        box.startSorting()
        #expect(box.sorting?.queue.contains(key(0)) == true)
        box.stopSorting()
        // Remise à plus tard après ce message : elle est vue, le tri la laisse de nouveau tranquille.
        let todo = try #require(box.openTodos.first { $0.title == "Relire" })
        box.clock = { Date().addingTimeInterval(3_600) }
        box.change(todo, title: "Relire", due: Date().addingTimeInterval(2 * 86_400))
        try await quiet(box)
        #expect(box.toSort.count == left)
        box.startSorting()
        #expect(box.sorting?.queue.contains(key(0)) != true)
    }

    @Test func undoComesBack() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        box.dismiss(box.selected, .archive)
        box.dismiss(box.selected, .trash)
        #expect(box.openKey == key(2))
        // Le bouton du message, puis ⌘Z : chacun ramène la sienne.
        box.runNoticeAction()
        #expect(box.openKey == key(1) && box.sortingRest.count == total - 1)
        box.undoLast()
        #expect(box.openKey == key(0) && box.sortingRest.count == total && box.sorting?.steps.isEmpty == true)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        #expect(await has(server, "m1", "INBOX"))
        // Sans tri, rien ne bouge.
        box.dismiss(box.selected, .archive)
        box.stopSorting()
        let open = box.openKey
        box.undoLast()
        #expect(box.sorting == nil && box.openKey == open)
    }

    /// La place dit de quel côté l'écran suivant arrive.
    @Test func placeFollowsTheQueue() async throws {
        let (box, _) = try await three()
        box.startSorting()
        let total = try #require(box.sorting).queue.count
        #expect(box.sorting?.place == 0)
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.place == 1)
        box.runNoticeAction()
        #expect(box.sorting?.place == 0)
        for _ in 0..<total { box.step(1) }
        #expect(box.sorting?.at == nil && box.sorting?.place == total)
    }

    @Test func passingLeavesItInInbox() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        box.step(1)
        #expect(box.openKey == key(1) && box.sortingRest.count == total - 1)
        box.step(-1)
        #expect(box.openKey == key(0) && box.sortingRest.count == total)
        box.step(-1)
        #expect(box.openKey == key(0))
        box.leaveUnread()
        try await quiet(box)
        #expect(box.openKey == key(1) && box.sorting?.passed == [key(0)])
        #expect(await has(server, "m0", "UNREAD"))
        #expect(await has(server, "m0", "INBOX"))
    }

    @Test func reachesTheEndAndGoesOn() async throws {
        let (box, _) = try await three()
        let start = Date()
        box.clock = { start }
        box.startSorting()
        box.clock = { start.addingTimeInterval(60) }
        box.step(1)
        // Une longue pause ne compte pas comme du travail.
        box.clock = { start.addingTimeInterval(7200) }
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        try await quiet(box)
        let sorting = try #require(box.sorting)
        #expect(sorting.spent == 180 && box.openKey == nil && box.sortingRest.isEmpty && box.sortingLeft == 0)
        #expect(box.shown.map(\.key) == [key(0)])
        // Ce qu'on a laissé l'a été exprès : c'est fini quand même. Revenir en arrière le reprend.
        #expect(box.isSortingClear)
        box.backSorting()
        #expect(box.openKey == key(0) && box.sortingRest == [key(0)])
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.at == nil && box.shown.isEmpty)
        // La toute dernière s'annule aussi, depuis l'écran de fin.
        box.undoLast()
        #expect(box.openKey == key(0) && box.sorting?.at == key(0))
    }

    /// Un nouveau message n'allonge pas la file. Au bout, il s'enchaîne sans repasser par l'écran de fin.
    @Test func whatArrivesComesLast() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        await server.put("n1", "n", from: "nouveau@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Coucou")
        await box.sync()
        try await quiet(box)
        #expect(box.shown.contains { $0.key == "p:nouveau@exemple.example" } && box.sortingRest.count == total)
        for _ in 0..<total { box.step(1) }
        #expect(box.openKey == "p:nouveau@exemple.example" && box.sortingRest.count == 1)
        box.dismiss(box.selected, .archive)
        #expect(box.isSortingClear)
    }

    /// Réglée, puis la personne répond pendant le tri : elle revient au bout, et ne compte qu'une fois.
    @Test func anAnswerComesBack() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let total = box.sortingRest.count
        box.dismiss(box.selected, .archive)
        try await quiet(box)
        await server.put("r1", "t0", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Merci, et ça ?")
        await box.sync()
        try await quiet(box)
        for _ in 1..<total { box.dismiss(box.selected, .archive) }
        #expect(box.openKey == key(0) && box.sorting?.steps.count == total - 1)
        box.dismiss(box.selected, .archive)
        #expect(box.isSortingClear && box.sorting?.steps.count == total)
    }

    @Test func keepingAnAnsweredConversationDuringSortIsUndoable() async throws {
        let (box, server) = try await three(answerAfter: 60)
        box.preferences.undoSeconds = 5
        box.startSorting()
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("Je regarde vendredi.", key(0))
        await box.sendKeepingDuringSort(key(1))
        #expect(box.outbox.isEmpty)
        await box.sendKeepingDuringSort(key(0))
        #expect(box.openKey == key(1) && box.outbox.count == 1)
        #expect(box.sorting?.passed == [key(0)] && box.sorting?.steps.isEmpty == true)
        #expect(box.shown.contains { $0.key == key(0) })
        box.undoLast()
        #expect(box.openKey == key(0) && box.outbox.isEmpty && box.replyText(key(0)) == "Je regarde vendredi.")
        #expect(box.sorting?.passed.isEmpty == true)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
    }

    @Test func aReplyArchivesAndStaysUndoable() async throws {
        let (box, server) = try await three(answerAfter: 60)
        box.preferences.undoSeconds = 5
        box.startSorting()
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("C’est relu.", key(0))
        await box.sendReply(key(0))
        #expect(box.openKey == key(1) && box.outbox.count == 1 && box.sorting?.steps.count { $0.move == .reply } == 1)
        #expect(!box.shown.contains { $0.key == key(0) })
        box.undoLast()
        #expect(box.openKey == key(0) && box.outbox.isEmpty && box.replyText(key(0)) == "C’est relu.")
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        // Déjà partie : la discussion revient, et on le dit.
        box.preferences.undoSeconds = 0
        await box.sendReply(key(0))
        for _ in 0..<200 where !box.outbox.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        box.undoLast()
        #expect(box.openKey == key(0) && box.notice?.text.contains("déjà partie") == true)
    }

    /// Une publicité pose une question : ce n'est pas à elle qu'on répond. La même mise en page, d'une personne à qui j'écris, en attend une.
    @Test func anAdAsksNothing() async throws {
        let page = String(repeating: "<table><tr><td>Nouveau</td></tr></table>", count: 4) + "<h1>Votre nouvelle boutique</h1><p>Voulez-vous l’essayer ?</p>"
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "a", from: "vente@novelo.example", to: me, days: 0.1, ["INBOX"], "Voulez-vous l’essayer ?", html: page)
            await server.put("b1", "b", from: "bob@exemple.example", to: me, days: 0.2, ["INBOX"], "Voulez-vous l’essayer ?", html: page)
            await server.put("b0", "b", from: me, to: "bob@exemple.example", days: 9, ["SENT"], "Bonjour Bob")
        }
        for (key, id, asks) in [("p:vente@novelo.example", "a1", false), ("p:bob@exemple.example", "b1", true)] {
            box.open(key)
            try await quiet(box)
            for _ in 0..<200 where box.bodies[id] == nil { try await Task.sleep(for: .milliseconds(5)) }
            #expect((box.question(in: try #require(box.current)) != nil) == asks, "\(key)")
        }
    }

    /* --- Déjà dans mes tâches --- */

    /// La première est déjà notée, et restée dans Inbox.
    private func planned() async throws -> (Mailbox, DemoServer, Todo) {
        let (box, server) = try await three()
        let row = try #require(box.shown.first)
        let todo = try #require(box.addTodo(box.draftTodo(row), title: "Relire", due: nil, archives: false))
        box.startSorting()
        #expect(box.openKey == key(0) && box.sortingTodo?.id == todo.id && box.staysAfterReply)
        return (box, server, todo)
    }

    /// Cocher règle la discussion : elle s'archive, la suivante arrive, et « Annuler » ramène les deux.
    @Test func tickingSettlesTheConversation() async throws {
        let (box, server, todo) = try await planned()
        #expect(box.closes(todo))
        box.finish(todo)
        // Un clic sur la case, puis E dans la foulée : la seconde fois ne défait pas l'annulation.
        box.finish(todo)
        #expect(box.openKey == key(1) && box.openTodos.isEmpty && box.doneTodos.map(\.id) == [todo.id] && box.sorting?.steps.map(\.key) == [key(0)])
        #expect(box.notice?.text == "C’est fait, discussion archivée" && box.sortingTodo == nil)
        try await quiet(box)
        #expect(await !has(server, "m0", "INBOX"))
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos.map(\.id) == [todo.id] && box.sorting?.steps.isEmpty == true && box.sortingTodo?.id == todo.id)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Supprimer la tâche règle aussi la discussion : elle s'archive, la suivante arrive, et « Annuler » ramène les deux.
    @Test func deletingSettlesTheConversation() async throws {
        let (box, server, todo) = try await planned()
        box.settle(todo, removing: true)
        box.settle(todo, removing: true)
        #expect(box.openKey == key(1) && box.todos.isEmpty && box.sorting?.steps.map(\.key) == [key(0)] && box.notice?.text == "Tâche supprimée, discussion archivée")
        try await quiet(box)
        #expect(await !has(server, "m0", "INBOX"))
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos == [todo] && box.sorting?.steps.isEmpty == true && box.sortingTodo?.id == todo.id)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Un autre jour : la même tâche, son titre intact, et son e-mail quitte Inbox jusque-là.
    @Test func replanningKeepsTheTask() async throws {
        let (box, server, todo) = try await planned()
        let day = box.clock().addingTimeInterval(86_400)
        box.replan(todo, day)
        let next = try #require(box.openTodos.first)
        #expect(box.openKey == key(1) && box.todos.count == 1 && next.id == todo.id && next.title == "Relire" && next.reminder?.due == day && next.reminder?.landed == false)
        try await quiet(box)
        #expect(await !has(server, "m0", "INBOX"))
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos == [todo])
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
        // Cochée ailleurs pendant que la carte était ouverte : elle ne renaît pas, et l'e-mail ne bouge pas.
        box.check(todo)
        box.replan(todo, day)
        #expect(box.openKey == key(0) && box.openTodos.isEmpty && box.todos.count == 1)
    }

    /// Corriger le titre n'est pas trier : on reste sur la discussion.
    @Test func renamingStaysPut() async throws {
        let (box, server, todo) = try await planned()
        box.addTodo(try #require(box.savedTodo(todo)), title: "Relire le contrat", due: nil, archives: false)
        #expect(box.openKey == key(0) && box.sorting?.steps.isEmpty == true && box.openTodos.map(\.title) == ["Relire le contrat"] && box.sortingTodo?.id == todo.id)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Hors du tri aussi, décider d'une tâche range son e-mail. Depuis la liste « À faire », on reste sur la tâche. Si un autre sujet attend, elle s'en va seule.
    @Test func settlingOutsideTheSort() async throws {
        let (box, server) = try await three()
        let row = try #require(box.shown.first)
        let todo = try #require(box.addTodo(box.draftTodo(row), title: "Relire", due: nil, archives: false))
        box.open(row.key)
        try await quiet(box)
        #expect(box.closes(todo))
        box.settle(todo, removing: true)
        #expect(box.openKey == key(1) && box.todos.isEmpty)
        box.undoLast()
        try await quiet(box)
        #expect(box.openTodos == [todo])
        #expect(await has(server, "m0", "INBOX"))
        box.setView(Folder.todos.rawValue)
        try await quiet(box)
        box.open(todo)
        for _ in 0..<200 where box.openKey != key(0) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!box.closes(todo) && box.leaving(with: todo).map(\.id) == ["t0"])
        box.settle(todo)
        #expect(box.openKey == key(0) && box.doneTodos.map(\.id) == [todo.id] && box.notice?.text == "C’est fait, e-mail archivé")
        try await quiet(box)
        #expect(await !has(server, "m0", "INBOX"))
        box.undoLast()
        try await quiet(box)
        #expect(box.openTodos == [todo])
        #expect(await has(server, "m0", "INBOX"))
        box.goHome()
        #expect(box.leaving(with: todo).map(\.id) == ["t0"])
        box.setView(Folder.inbox.rawValue)
        // Depuis le menu d'une autre ligne : celle qu'on lit reste ouverte.
        box.open(key(1))
        try await quiet(box)
        box.settle(todo, removing: true)
        #expect(box.openKey == key(1) && box.todos.isEmpty && box.notice?.text == "Tâche supprimée, e-mail archivé")
        box.undoLast()
        try await quiet(box)
        await server.put("n0", "autre", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX"], "Et le devis ?")
        await box.refresh()
        try await quiet(box)
        box.open(key(0))
        #expect(!box.closes(todo) && box.leaving(with: todo).isEmpty)
        box.settle(todo, removing: true)
        try await quiet(box)
        #expect(box.openKey == key(0) && box.todos.isEmpty && box.notice?.text == "Tâche supprimée")
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Un autre sujet de la même personne attend encore : la tâche se coche, et on y reste.
    @Test func tickingStaysWhenMoreIsWaiting() async throws {
        let (box, server) = try await three()
        let row = try #require(box.shown.first)
        let todo = try #require(box.addTodo(box.draftTodo(row), title: "Relire", due: nil, archives: false))
        await server.put("n0", "autre", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX"], "Et le devis ?")
        await box.refresh()
        try await quiet(box)
        box.startSorting()
        #expect(box.openKey == key(0) && box.sortingTodo?.id == todo.id && !box.closes(todo))
        box.finish(todo)
        #expect(box.openKey == key(0) && box.openTodos.isEmpty && box.sortingTodo == nil && box.sorting?.steps.isEmpty == true && box.notice?.text == "C’est fait")
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Une tâche dont l'e-mail est déjà rangé ne change rien à ce qu'on trie : on peut noter et archiver comme d'habitude.
    @Test func aFiledTaskDoesNotCount() async throws {
        let (box, server) = try await three()
        box.addTodo(box.draftTodo(try #require(box.shown.first)), title: "Relire", due: nil)
        await server.put("n0", "autre", from: "p0@exemple.example", to: box.me.email, days: -0.02, ["INBOX"], "Et le devis ?")
        await box.refresh()
        try await quiet(box)
        box.startSorting()
        #expect(box.openKey == key(0) && box.openTodos.count == 1 && box.sortingTodo == nil && !box.staysAfterReply)
        box.dismiss(box.selected, .archive)
        #expect(box.openKey == key(1) && box.openTodos.count == 1)
    }

    /// Répondre n'archive pas et ne coche rien en douce : on y reste, et la question se pose dès l'envoi.
    @Test func aReplyAsksIfItIsDone() async throws {
        let (box, server, todo) = try await planned()
        box.preferences.undoSeconds = 5
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(!box.isAnswered(todo))
        box.setReplyText("C’est relu.", key(0))
        await box.sendReply(key(0))
        #expect(box.openKey == key(0) && box.outbox.count == 1 && box.isAnswered(todo) && box.openTodos.count == 1 && box.sorting?.steps.isEmpty == true)
        // Reprise avant de partir, même une fois à la suivante : je n'ai rien répondu.
        box.passSorting()
        #expect(box.openKey == key(1) && !box.isAnswered(todo))
        box.undoLast()
        #expect(box.openKey == key(0) && box.outbox.isEmpty && !box.isAnswered(todo) && box.replyText(key(0)) == "C’est relu." && box.openTodos.count == 1)
        await box.sendReply(key(0))
        // « Pas encore », dit avant qu'elle parte : son arrivée ne repose pas la question.
        box.keep(todo)
        #expect(!box.isAnswered(todo))
        box.sendNow(try #require(box.outbox.first).id)
        for _ in 0..<400 where !box.outbox.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(box.outbox.isEmpty && !box.isAnswered(todo) && box.sortingTodo?.id == todo.id)
        // Laissée là : ma propre réponse n'en fait pas une nouvelle à trier.
        let all = box.toSort.count
        box.passSorting()
        #expect(box.openKey == key(1) && box.openTodos.count == 1 && box.toSort.count == all - 1)
        try await quiet(box)
        #expect(await has(server, "m0", "INBOX"))
    }

    /// Un autre jour, c'est « pas encore » : la question ne se repose pas.
    @Test func anotherDayMeansNotYet() async throws {
        let (box, _, todo) = try await planned()
        box.preferences.undoSeconds = 0
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("Je regarde.", key(0))
        await box.sendReply(key(0))
        for _ in 0..<400 where !box.outbox.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(box.openKey == key(0) && box.isAnswered(todo))
        let draft = try #require(box.savedTodo(todo))
        box.addTodo(draft, title: "Relire", due: Date().addingTimeInterval(86_400))
        #expect(box.openKey == key(1) && box.openTodos.count == 1 && !box.isAnswered(todo))
        box.undoLast()
        #expect(box.openKey == key(0) && box.isAnswered(todo))
    }

    /// Une relance revenue est faite dès qu'on écrit : la réponse archive, et le dit.
    @Test func answeringAChaseEndsIt() async throws {
        let (box, _) = try await mailbox { server, me in
            for i in 0..<2 { await server.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: -0.01 + Double(i) * 0.001, ["INBOX"], "Peux-tu relire ?") }
        }
        try await quiet(box)
        let row = try #require(box.shown.first { $0.key == key(0) })
        let todo = try #require(box.addTodo(box.draftTodo(row), title: "Relancer", due: nil, archives: false))
        // Comme au retour d'une relance : son heure est passée, et j'attends toujours.
        box.edit(todo.id) { $0.reminder = Reminder(id: todo.id, threads: ["t0"], known: ["m0"], made: box.clock(), due: box.clock(), unlessAnswered: true, landed: true) }
        box.startSorting()
        #expect(box.openKey == key(0) && box.sortingTodo?.id == todo.id && !box.staysAfterReply)
        box.preferences.undoSeconds = 5
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("Tu as pu regarder ?", key(0))
        await box.sendReply(key(0))
        #expect(box.openKey == key(1) && box.openTodos.isEmpty && box.notice?.text == "Réponse envoyée, discussion archivée, tâche faite")
        box.undoLast()
        #expect(box.openKey == key(0) && box.openTodos.map(\.id) == [todo.id])
    }

    /* --- Plusieurs pages --- */

    /// `news` newsletters toutes fraîches, puis `people` personnes plus anciennes : Gmail donne vingt-cinq sujets à la fois.
    private func deep(news: Int, people: Int, cut: Flaky? = nil) async throws -> Mailbox {
        let transport = cut ?? Flaky(), me = "camille@atelier-roche.example"
        for i in 0..<news {
            await transport.demo.put("n\(i)", "n\(i)", from: "lettre\(i)@boutique.example", to: me, days: -0.01 + Double(i) * 0.0001, ["INBOX", "CATEGORY_PROMOTIONS"], "Moins 20 %", headers: ["List-Unsubscribe": "<https://boutique.example/stop>"])
        }
        for i in 0..<people { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: 200 + Double(i), ["INBOX"], "Peux-tu relire ?") }
        let box = try await open(transport)
        box.split(true)
        try await quiet(box)
        return box
    }

    /// Une discussion, ou une vraie fin.
    private func settled(_ box: Mailbox) async throws { try await wait("la suite") { box.sorting?.at != nil || box.sorting?.end != .looking } }

    /// Les newsletters prennent les premières pages. Les gens trouvés derrière s'enchaînent, sans écran entre deux.
    @Test func goesThroughThePages() async throws {
        let box = try await deep(news: 60, people: 8)
        let first = box.shown.count
        #expect(box.hasMore && !box.shown.contains { $0.key == key(7) })
        box.startSorting()
        try await settled(box)
        var count = 0
        while let at = box.sorting?.at, count < 60 {
            box.dismiss(box.selected, .archive)
            count += 1
            #expect(box.sorting?.at != at)
            try await settled(box)
            if box.isAtEnd, box.sorting?.end == .pause { box.continueSorting() }
        }
        #expect(count > first && box.isSortingClear && box.shown.isEmpty && !box.hasMore)
        #expect(box.sorting?.steps.count == count && box.sorting?.steps.contains { $0.key == key(7) } == true)
    }

    /// Rien que des newsletters à l'écran : le tri part quand même chercher les gens.
    @Test func startsBeforeAnyoneIsFound() async throws {
        let box = try await deep(news: 60, people: 2)
        while let row = box.shown.first { box.dismiss([row], .archive) }
        try await quiet(box)
        #expect(box.hasMore)
        box.startSorting()
        #expect(box.sorting?.at == nil && box.sorting?.end == .looking)
        try await wait("quelqu'un") { box.sorting?.at != nil }
        #expect(box.openKey == box.sorting?.at)
    }

    @Test func breathesEveryTwentyFive() async throws {
        let box = try await deep(news: 0, people: 60)
        box.startSorting()
        for turn in 1...2 {
            for _ in 0..<Sorting.batch {
                #expect(box.sorting?.at != nil)
                box.dismiss(box.selected, .archive)
                try await settled(box)
            }
            #expect(box.isAtEnd && box.sorting?.end == .pause && box.sorting?.steps.count == turn * Sorting.batch && box.sortingLeft > 0)
            box.continueSorting()
            #expect(box.sorting?.at != nil)
        }
        for _ in 0..<100 where !box.isSortingClear {
            if box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
            try await settled(box)
            if box.isAtEnd, box.sorting?.end == .pause { box.continueSorting() }
        }
        // Archiver entre deux pages décale les suivantes : personne n'a été sauté pour autant.
        #expect(box.isSortingClear && box.shown.isEmpty)
        let done = Set(box.sorting?.steps.map(\.key) ?? [])
        #expect((0..<60).allSatisfy { done.contains(key($0)) })
    }

    /// Le réseau coupé, on ne dit pas « Tout est trié ». Quand il revient, « Chercher plus loin » reprend.
    @Test func cannotTellWithoutTheNetwork() async throws {
        let flaky = Flaky()
        let box = try await deep(news: 60, people: 3, cut: flaky)
        flaky.isCut = true
        box.startSorting()
        for _ in 0..<60 where box.sorting?.at != nil { box.passSorting() }
        try await settled(box)
        #expect(box.isAtEnd)
        #expect(box.sorting?.end == .unsure && !box.isSortingClear)
        flaky.isCut = false
        await box.sync()
        try await quiet(box)
        for _ in 0..<5 where box.sorting?.at == nil && box.sorting?.end == .unsure {
            box.continueSorting()
            try await settled(box)
        }
        #expect(box.sorting?.at != nil)
    }

    @Test func leavingEndsIt() async throws {
        let (box, _) = try await three()
        box.startSorting()
        box.open(key(2))
        #expect(box.sorting == nil && box.openKey == key(2))
        box.startSorting()
        box.setView("SENT")
        #expect(box.sorting == nil)
        // Depuis un autre dossier, le tri revient de lui-même dans Inbox.
        box.startSorting()
        #expect(box.view == "INBOX" && box.sorting?.at == box.openKey && box.openKey != nil)
    }

    @Test func saysHowLong() {
        #expect(Sorting.duration(12) == "moins d’une minute")
        #expect(Sorting.duration(65) == "1 minute")
        #expect(Sorting.duration(360) == "6 minutes")
        #expect(Sorting.duration(3600) == "1 heure")
        #expect(Sorting.duration(7500) == "2 heures 5")
    }

    /* --- Deux minutes --- */

    @Test func twoMinutesEachTime() async throws {
        let (box, _) = try await three()
        var now = Date()
        box.clock = { now }
        box.startSorting()
        #expect(box.sorting?.sprint == nil)
        box.sprint()
        let first = try #require(box.sorting?.sprint)
        #expect(first.key == key(0) && first.ends.timeIntervalSince(now) == 120 && !first.isOver)
        // Réglée à temps : on sait en combien, et la suivante n'a pas de compteur sans qu'on le demande.
        now += 72
        box.dismiss(box.selected, .archive)
        let step = try #require(box.sorting?.steps.last)
        #expect(step.sprinted == 72 && step.seconds == 72 && box.sorting?.sprint == nil)
        // Un second appui l'arrête.
        box.sprint()
        box.sprint()
        #expect(box.sorting?.sprint == nil && box.openKey == key(1))
        // Le temps passé ne ferme rien. Deux minutes de plus comptent depuis le départ.
        box.sprint()
        now += 121
        box.lapseSprint()
        #expect(box.sorting?.sprint?.isOver == true && box.openKey == key(1))
        box.sprint()
        #expect(box.sorting?.sprint?.isOver == false && box.sorting?.sprint?.ends == now + 120)
        now += 30
        box.dismiss(box.selected, .archive)
        let long = try #require(box.sorting?.steps.last)
        #expect(long.sprinted == 151)
        // Trop tard : pas de verdict.
        box.sprint()
        now += 130
        box.lapseSprint()
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.steps.last?.sprinted == nil)
        // Quitter le tri arrête tout.
        box.sprint()
        box.stopSorting()
        box.sprint()
        box.lapseSprint()
        #expect(box.sorting == nil)
    }

    /// Deux minutes pour une seule : la suivante n'en hérite pas, ni la fournée d'après.
    @Test func theClockStaysWithOne() async throws {
        let (box, _) = try await three()
        box.startSorting()
        box.sprint()
        #expect(box.sorting?.sprint?.key == box.sorting?.at)
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.sprint == nil)
        box.sprint()
        box.passSorting()
        #expect(box.sorting?.sprint == nil)
        while box.sorting?.at != nil { box.passSorting() }
        box.sprint()
        #expect(box.sorting?.sprint == nil)
        box.backSorting()
        #expect(box.sorting?.at != nil && box.sorting?.sprint == nil)
    }

    @Test func absenceIsNotWork() async throws {
        let (box, _) = try await three()
        var now = Date()
        box.clock = { now }
        box.startSorting()
        box.sprint()
        // Parti déjeuner, puis « Encore 2 min » : l'heure d'absence n'est pas du temps passé.
        now += 3600
        box.lapseSprint()
        box.sprint()
        now += 20
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.steps.last?.sprinted == 200 && box.sorting?.spent == 200)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        // L'écran de fin resté ouvert non plus.
        now += 3600
        box.undoLast()
        #expect(box.sorting?.at != nil && box.sorting?.spent == 200)
    }

    /* --- Ma semaine --- */

    @Test func whatArrivesTakesNothingBack() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        try await quiet(box)
        let done = try #require(box.journal.sitting(id))
        #expect(box.isSortingClear && done.count == box.sorting?.steps.count)
        await server.put("n1", "n", from: "nouveau@exemple.example", to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Coucou")
        await box.sync()
        try await quiet(box)
        // C'était fini : l'écran ne repart pas tout seul.
        #expect(box.sortingLeft == 1 && box.isSortingClear && box.openKey == nil && box.journal.sitting(id) == done)
        box.stopSorting()
        box.startSorting()
        #expect(box.openKey == "p:nouveau@exemple.example")
    }

    /// Rouvert sans réseau : ce que ce Mac avait gardé ne dit pas qu'Inbox est vide.
    @Test func savedIsNotRead() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pli-tri-\(UUID())/boite.db")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let transport = Flaky()
        let first = try await open(transport, library: Library(url: url))
        try await quiet(first)
        first.stop()
        let api = GmailAPI(transport: transport, pace: Pace(unlimited: true))
        let box = Mailbox(me: try await api.me(), api: api, library: Library(url: url), preferences: first.preferences)
        await box.restore()
        #expect(!box.shown.isEmpty)
        box.startSorting()
        _ = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.passSorting() }
        while !box.shown.isEmpty, let row = box.shown.first { box.dismiss([row], .archive) }
        #expect(box.shown.isEmpty && !box.isReadThrough && !box.isSortingClear)
        box.stop()
    }

    @Test func undoingLaterStillCorrects() async throws {
        let (box, _) = try await three()
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        let count = try #require(box.journal.sitting(id)?.count)
        box.stopSorting()
        box.setView("SENT")
        box.undoLast()
        #expect(box.journal.sitting(id)?.count == count - 1 && box.sorting == nil)
    }

    @Test func anotherUndoChangesNothing() async throws {
        let (box, server) = try await three()
        box.startSorting()
        let id = try #require(box.sorting?.id)
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        let done = try #require(box.journal.sitting(id))
        box.stopSorting()
        // Quelqu'un déjà réglé réécrit, puis on annule tout autre chose.
        await server.put("r1", "r", from: String(key(0).dropFirst(2)), to: box.me.email, days: -0.02, ["INBOX", "UNREAD"], "Encore moi")
        await server.put("n1", "n", from: "nouveau@exemple.example", to: box.me.email, days: -0.03, ["INBOX", "UNREAD"], "Coucou")
        await box.sync()
        try await quiet(box)
        let other = try #require(box.shown.first { $0.key == "p:nouveau@exemple.example" })
        box.dismiss([other], .archive)
        box.undoLast()
        #expect(box.shown.contains { $0.key == key(0) } && box.journal.sitting(id) == done)
    }

    @Test func forgottenStaysForgotten() async throws {
        let (box, _) = try await three()
        box.startSorting()
        box.dismiss(box.selected, .archive)
        #expect(!box.journal.isEmpty)
        box.clearJournal()
        while box.sorting?.at != nil { box.dismiss(box.selected, .archive) }
        box.stopSorting()
        #expect(box.journal.isEmpty)
        // Le tri suivant compte de nouveau.
        box.undoLast()
        #expect(box.journal.isEmpty)
        box.startSorting()
        box.dismiss(box.selected, .archive)
        #expect(!box.journal.isEmpty)
    }

    @Test func readsTheTime() {
        #expect([0.2, 42, 60, 72, 119.6, 151].map(Sorting.brief) == ["1 s", "42 s", "1 min", "1 min 12", "2 min", "2 min 31"])
        #expect([120, 118.98, 119.02, 61, 9.4, 0, -3].map(Sorting.countdown) == ["2:00", "1:59", "1:59", "1:01", "0:10", "0:00", "0:00"])
    }

    @Test func notesWhatIsDone() async throws {
        let (box, _) = try await three()
        var now = Date()
        box.clock = { now }
        box.startSorting()
        let total = box.sortingRest.count
        for _ in 0..<total { now += 20; box.dismiss(box.selected, .archive) }
        try await quiet(box)
        #expect(box.shown.isEmpty && box.isSortingClear)
        let one = try #require(box.sorting.flatMap { box.journal.sitting($0.id) })
        #expect(one.count == total && one.seconds == Double(total) * 20 && box.journal.week(now).treated == total)
        // Annuler corrige le journal au lieu d'y ajouter une ligne.
        box.undoLast()
        #expect(box.journal.sittings.count == 1 && box.journal.week(now).treated == total - 1)
        box.dismiss(box.selected, .archive)
        try await quiet(box)
        #expect(box.journal.week(now).treated == total)
        box.clearJournal()
        #expect(box.journal.isEmpty)
    }

    /// Éteint, plus rien ne se note.
    @Test func countsOnlyIfAsked() async throws {
        let (box, _) = try await three()
        box.startSorting()
        for _ in 0..<2 { box.dismiss(box.selected, .archive) }
        #expect(box.journal.week(Date()).treated == 2)
        box.preferences.countsWeek = false
        box.dismiss(box.selected, .archive)
        #expect(box.sorting?.steps.count == 3 && box.journal.week(Date()).treated == 2)
    }

    @Test func countsRepliesOnceGone() async throws {
        let (box, _) = try await three()
        box.preferences.undoSeconds = 0
        box.open(key(0))
        for _ in 0..<200 where box.bodies["m0"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        box.setReplyText("Oui, mardi.", key(0))
        await box.sendReply(key(0))
        for _ in 0..<200 where !box.outbox.isEmpty { try await Task.sleep(for: .milliseconds(5)) }
        #expect(box.journal.week(Date()).replies == 1)
    }

    /// Transférer un e-mail au milieu du tri ne le referme pas : on reprend là où on en était.
    @Test func survivesAMessageWrittenMeanwhile() async throws {
        let (box, _) = try await three()
        box.startSorting()
        let model = try #require(box.composers[box.compose(to: [Address(email: "zoe@neuf.example")], subject: "Pour toi", text: "Regarde.")])
        #expect(await model.send())
        #expect(box.sorting?.at == key(0) && box.openKey == key(0))
        #expect(box.notice?.action == "Annuler")
    }
}
