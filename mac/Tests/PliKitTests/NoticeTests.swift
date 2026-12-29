import Foundation
import Testing
@testable import PliKit

/// Les boutons des notifications : ils agissent sans qu'on regarde Pli, et ne touchent donc qu'à ce qui a été annoncé.
@MainActor @Suite struct NoticeTests {
    private func two() async throws -> (box: Mailbox, server: DemoServer) {
        try await mailbox { server, me in
            await server.put("a1", "a", from: "ana@exemple.example", to: me, days: 0.02, ["INBOX", "UNREAD"], "Le devis")
            await server.put("a2", "a", from: "ana@exemple.example", to: me, days: 0.01, ["INBOX", "UNREAD"], "Et la suite")
            await server.put("b1", "b", from: "ana@exemple.example", to: me, days: 0.03, ["INBOX", "UNREAD"], "Autre sujet")
        }
    }

    @Test func archivesWhatWasTold() async throws {
        let (box, server) = try await two()
        #expect(box.isWaiting(announced: "a2", in: "a") && box.isWaiting(announced: "x", in: "inconnu"))
        await box.tidy(announced: "a2", in: "a", archiving: true)
        await box.settle()
        var kept = await server.kept()
        #expect(kept["a1"]?.isDisjoint(with: ["INBOX", "UNREAD"]) == true && kept["a2"]?.isDisjoint(with: ["INBOX", "UNREAD"]) == true)
        // L'autre sujet de la même personne n'a pas été annoncé ici.
        #expect(kept["b1"]?.isSuperset(of: ["INBOX", "UNREAD"]) == true && !box.isWaiting(announced: "a2", in: "a"))
        box.undoLast()
        await box.settle()
        kept = await server.kept()
        #expect(kept["a2"]?.isSuperset(of: ["INBOX", "UNREAD"]) == true)
    }

    /// Le bouton d'une notification déjà dépassée ne range pas le message que personne n'a vu.
    @Test func sparesWhatCameAfter() async throws {
        let (box, server) = try await two()
        await box.tidy(announced: "a1", in: "a", archiving: true)
        await box.settle()
        let kept = await server.kept()
        #expect(kept["a1"]?.contains("UNREAD") == false && kept["a1"]?.contains("INBOX") == true && kept["a2"]?.isSuperset(of: ["INBOX", "UNREAD"]) == true)
        #expect(box.notice?.text.contains("plus récent") == true)
    }

    @Test func readsWithoutMoving() async throws {
        let (box, server) = try await two()
        await box.tidy(announced: "b1", in: "b", archiving: false)
        await box.settle()
        let kept = await server.kept()
        #expect(kept["b1"]?.contains("UNREAD") == false && kept["b1"]?.contains("INBOX") == true && kept["a1"]?.contains("UNREAD") == true)
    }

    @Test func ticksOrPutsOffATask() async throws {
        let (box, _) = try await two()
        let one = try #require(box.writeTodo(title: "Appeler", due: Date().addingTimeInterval(60)))
        // Pas encore l'heure : rien n'a pu être annoncé.
        #expect(!box.tidy(todo: one.id, isDone: true))
        #expect(box.openTodos.map(\.id) == [one.id] && !box.isWaiting(todo: one.id))
        box.clock = { Date().addingTimeInterval(120) }
        #expect(box.isWaiting(todo: one.id))
        #expect(box.tidy(todo: one.id, isDone: false))
        #expect((box.todos.first?.moment ?? .distantPast) > box.clock() && !box.isWaiting(todo: one.id))
        // Une vieille notification, une fois la tâche reportée, ne la coche plus.
        #expect(!box.tidy(todo: one.id, isDone: true))
        #expect(box.openTodos.count == 1)
        box.clock = { Date().addingTimeInterval(3 * 86_400) }
        #expect(box.tidy(todo: one.id, isDone: true))
        #expect(box.openTodos.isEmpty && box.doneTodos.count == 1)
    }
}
