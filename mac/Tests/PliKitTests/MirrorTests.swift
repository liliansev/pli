import Foundation
import Testing
@testable import PliKit

/// Rappels, en faux : une liste en mémoire, qui peut disparaître ou refuser d'écrire.
@MainActor private final class Pad: TodoMirror {
    var slips: [String: Slip] = [:]
    var notes: [String: String] = [:]
    var writes = 0
    var failure: MirrorError?
    var refuses = false
    private var count = 0
    var all: [Slip] { slips.values.sorted { $0.title < $1.title } }

    func slips(known: [String]) async throws -> [Slip] {
        await Task.yield()
        if let failure { throw failure }
        return Array(slips.values)
    }
    func write(_ slip: Slip, note: String) throws -> String {
        if refuses { throw CocoaError(.fileWriteUnknown) }
        writes += 1
        var next = slip
        if slip.id.isEmpty { count += 1; next.id = "r\(count)"; notes[next.id] = note }
        next.todo = TodoLink.find(notes[next.id] ?? "")
        slips[next.id] = next
        return next.id
    }
    func erase(_ id: String) throws { if refuses { throw CocoaError(.fileWriteUnknown) }; slips[id] = nil }
}

private func day(_ offset: Int) -> Date { Calendar.current.date(byAdding: .day, value: offset, to: Calendar.current.startOfDay(for: Date()))! }

@MainActor private func ready() async throws -> (box: Mailbox, pad: Pad, todo: Todo) {
    let (box, _) = try await mailbox { server, me in
        await server.put("a1", "a", from: "ana@exemple.example", to: me, days: 2, ["INBOX"], "Tu peux m'envoyer le devis ?")
        await server.put("b1", "b", from: "bruno@exemple.example", to: me, days: 3, ["INBOX"], "Merci de relire le contrat.")
    }
    box.open("p:ana@exemple.example")
    try await quiet(box)
    let current = try #require(box.current)
    let todo = try #require(box.addTodo(box.draftTodo(current), title: "Envoyer le devis", due: day(1)))
    let pad = Pad()
    box.mirror(in: pad)
    await box.matchTodos()
    return (box, pad, todo)
}

@MainActor @Suite struct MirrorTests {
    @Test func aTaskIsCopiedOnceWithItsWayBack() async throws {
        let (box, pad, todo) = try await ready()
        #expect(pad.all.map(\.title) == ["Envoyer le devis"] && pad.all[0].due == day(1) && !pad.all[0].isDone)
        #expect(pad.notes["r1"]?.contains(TodoLink.text(todo.id)) == true)
        for _ in 0..<3 { await box.matchTodos() }
        #expect(pad.slips.count == 1 && pad.writes == 1)
    }

    @Test func whatChangesHereChangesThere() async throws {
        let (box, pad, todo) = try await ready()
        box.change(todo, title: "Envoyer le devis signé", due: nil)
        await box.matchTodos()
        #expect(pad.slips["r1"]?.title == "Envoyer le devis signé" && pad.slips["r1"]?.due == nil)
        box.check(todo)
        await box.matchTodos()
        #expect(pad.slips["r1"]?.isDone == true)
        box.undoLast()
        await box.matchTodos()
        #expect(pad.slips["r1"]?.isDone == false && box.openTodos.count == 1)
    }

    @Test func whatChangesThereChangesHere() async throws {
        let (box, pad, _) = try await ready()
        pad.slips["r1"]?.title = "  Devis pour Ana "
        pad.slips["r1"]?.due = day(4)
        await box.matchTodos()
        #expect(box.openTodos.map(\.title) == ["Devis pour Ana"] && box.openTodos[0].due == day(4))
        pad.slips["r1"]?.isDone = true
        await box.matchTodos()
        #expect(box.openTodos.isEmpty && box.doneTodos.count == 1)
        pad.slips["r1"]?.isDone = false
        await box.matchTodos()
        #expect(box.openTodos.count == 1 && box.doneTodos.isEmpty)
        // Un titre vidé là-bas n'efface pas le mien.
        pad.slips["r1"]?.title = " "
        await box.matchTodos()
        #expect(box.openTodos.map(\.title) == ["Devis pour Ana"])
    }

    /// Le titre changé ici, la case cochée là-bas : les deux comptent.
    @Test func bothSidesCountWhenTheyDiffer() async throws {
        let (box, pad, todo) = try await ready()
        box.change(todo, title: "Envoyer le devis final", due: day(1))
        pad.slips["r1"]?.title = "Autre titre"
        pad.slips["r1"]?.isDone = true
        await box.matchTodos()
        #expect(box.doneTodos.map(\.title) == ["Envoyer le devis final"])
        #expect(pad.slips["r1"]?.title == "Envoyer le devis final" && pad.slips["r1"]?.isDone == true)
    }

    @Test func erasedThereItStaysHereAndIsNotCopiedAgain() async throws {
        let (box, pad, todo) = try await ready()
        pad.slips = [:]
        for _ in 0..<2 { await box.matchTodos() }
        #expect(box.openTodos.map(\.id) == [todo.id] && pad.slips.isEmpty)
        box.change(todo, title: "Un autre titre", due: nil)
        await box.matchTodos()
        #expect(pad.slips.isEmpty)
        // Sauf si on redemande la copie.
        box.mirror(in: pad, afresh: true)
        await box.matchTodos()
        #expect(pad.all.map(\.title) == ["Un autre titre"])
    }

    @Test func removedHereItLeavesThereAndComesBackOnUndo() async throws {
        let (box, pad, todo) = try await ready()
        // Annulé avant que la copie ait suivi, puis après.
        box.remove(todo)
        box.undoLast()
        await box.matchTodos()
        #expect(pad.slips.keys.sorted() == ["r1"])
        box.remove(try #require(box.openTodos.first))
        await box.matchTodos()
        #expect(pad.slips.isEmpty)
        box.undoLast()
        await box.matchTodos()
        #expect(pad.all.map(\.title) == ["Envoyer le devis"] && box.openTodos.map(\.id) == [todo.id])
        await box.matchTodos()
        #expect(pad.slips.count == 1)
    }

    /// Ajoutée puis annulée, modifiée puis annulée : la copie suit l'annulation au lieu de la défaire.
    @Test func undoingAnAddOrAChangeIsFollowed() async throws {
        let (box, pad, _) = try await ready()
        let row = try #require(box.shown.first { $0.key == "p:bruno@exemple.example" })
        box.addTodo(box.draftTodo(row), title: "Relire le contrat", due: nil)
        await box.matchTodos()
        #expect(pad.slips.count == 2)
        box.undoLast()
        await box.matchTodos()
        #expect(pad.all.map(\.title) == ["Envoyer le devis"])

        let again = try #require(box.shown.first { $0.key == "p:bruno@exemple.example" })
        let draft = box.draftTodo(again)
        box.addTodo(draft, title: "Relire le contrat", due: nil)
        await box.matchTodos()
        box.addTodo(draft, title: "Relire et signer", due: nil)
        await box.matchTodos()
        #expect(pad.all.map(\.title).contains("Relire et signer"))
        box.undoLast()
        await box.matchTodos()
        #expect(pad.all.map(\.title) == ["Envoyer le devis", "Relire le contrat"] && box.openTodos.map(\.title).sorted() == ["Envoyer le devis", "Relire le contrat"])
    }

    @Test func theListErasedStopsTheCopy() async throws {
        let (box, pad, _) = try await ready()
        box.preferences.copiesTodos = true
        pad.failure = .noList
        await box.matchTodos()
        #expect(!box.preferences.copiesTodos && box.mirrorTrouble == .noList && box.openTodos.count == 1 && box.notice != nil)
        pad.failure = nil
        await box.matchTodos()
        #expect(pad.writes == 1)
    }

    /// Liste effacée, ou copies effacées pendant l'arrêt : redemander la copie remet tout ce qui reste à faire, une seule fois.
    @Test func askingAgainAfterALossCopiesEverythingBack() async throws {
        let (box, pad, _) = try await ready()
        pad.failure = .noList
        await box.matchTodos()
        (pad.failure, pad.slips) = (nil, [:])
        box.mirror(in: pad, afresh: true)
        for _ in 0..<2 { await box.matchTodos() }
        #expect(pad.all.map(\.title) == ["Envoyer le devis"])

        box.mirror(in: nil)
        pad.slips = [:]
        // Le premier passage échoue : la demande tient toujours.
        pad.failure = .unreadable
        box.mirror(in: pad, afresh: true)
        await box.matchTodos()
        pad.failure = nil
        for _ in 0..<2 { await box.matchTodos() }
        #expect(pad.all.map(\.title) == ["Envoyer le devis"])
        // Et ce qu'on efface ensuite reste effacé.
        pad.slips = [:]
        for _ in 0..<2 { await box.matchTodos() }
        #expect(pad.slips.isEmpty && box.openTodos.count == 1)
    }

    /// Accès retiré ou lecture ratée : rien n'est pris pour effacé.
    @Test func aFailedReadLosesNothing() async throws {
        let (box, pad, todo) = try await ready()
        for failure in [MirrorError.noAccess, .unreadable] {
            pad.failure = failure
            await box.matchTodos()
            #expect(box.mirrorTrouble == (failure == .noAccess ? .noAccess : .unwritable))
        }
        pad.failure = nil
        box.change(todo, title: "Envoyer le devis bis", due: nil)
        await box.matchTodos()
        #expect(box.mirrorTrouble == nil && pad.all.map(\.title) == ["Envoyer le devis bis"])
    }

    @Test func aRefusedWriteIsTriedAgain() async throws {
        let (box, pad, todo) = try await ready()
        pad.refuses = true
        box.change(todo, title: "Envoyer le devis signé", due: day(2))
        await box.matchTodos()
        #expect(box.mirrorTrouble == .unwritable && box.openTodos.map(\.title) == ["Envoyer le devis signé"] && pad.slips["r1"]?.title == "Envoyer le devis")
        pad.refuses = false
        await box.matchTodos()
        #expect(box.mirrorTrouble == nil && pad.slips["r1"]?.title == "Envoyer le devis signé" && pad.slips["r1"]?.due == day(2))
        // Pareil pour une copie à effacer.
        pad.refuses = true
        box.remove(todo)
        await box.matchTodos()
        #expect(pad.slips.count == 1)
        pad.refuses = false
        await box.matchTodos()
        #expect(pad.slips.isEmpty && box.mirrorTrouble == nil)
    }

    /// iCloud donne parfois un autre nom à tout : l'adresse écrite dans la note suffit à la reconnaître.
    @Test func aRenamedCopyIsRecognised() async throws {
        let (box, pad, _) = try await ready()
        pad.slips = pad.slips.reduce(into: [:]) { out, one in var slip = one.value; slip.id = "neuf"; out["neuf"] = slip }
        pad.slips["neuf"]?.isDone = true
        await box.matchTodos()
        #expect(pad.slips.count == 1 && box.doneTodos.count == 1 && box.todos.first?.copy?.id == "neuf")
    }

    @Test func someoneElsesTasksAreLeftAlone() async throws {
        let (box, pad, _) = try await ready()
        pad.slips["x"] = Slip(id: "x", todo: UUID(), title: "D’un autre Mac", due: nil, isDone: false)
        pad.slips["y"] = Slip(id: "y", todo: nil, title: "Écrite dans Rappels", due: nil, isDone: false)
        await box.matchTodos()
        #expect(box.todos.count == 1 && pad.slips.count == 3)
    }

    /// Sans qu'on le demande : ajouter suffit.
    @Test func itFollowsByItself() async throws {
        let (box, pad, todo) = try await ready()
        box.change(todo, title: "Tout seul", due: nil)
        for _ in 0..<200 where pad.slips["r1"]?.title != "Tout seul" { try await Task.sleep(for: .milliseconds(10)) }
        #expect(pad.slips["r1"]?.title == "Tout seul")
        box.mirror(in: nil)
        box.change(todo, title: "Plus suivi", due: nil)
        try await Task.sleep(for: .milliseconds(450))
        #expect(pad.slips["r1"]?.title == "Tout seul")
    }

    @Test func aLinkOnlyNamesATask() {
        let id = UUID()
        #expect(TodoLink.find("Ana\n\(TodoLink.text(id))") == id && TodoLink.find("PLI://TACHE/\(id.uuidString.lowercased())") == id)
        for text in ["pli://tache/", "pli://autre/\(id)", "pli://tache/\(id)0", "pli://tache/\(id)-1", "https://exemple.example"] { #expect(TodoLink.find(text) == nil, "\(text)") }
    }
}
