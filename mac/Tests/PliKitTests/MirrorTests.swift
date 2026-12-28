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
        return slips.values.map { slip in var one = slip; one.note = notes[slip.id] ?? ""; one.todo = TodoLink.find(one.note) ?? slip.todo; return one }
    }
    func write(_ slip: Slip, note: String) throws -> String {
        if refuses { throw CocoaError(.fileWriteUnknown) }
        writes += 1
        var next = slip
        if slip.id.isEmpty { count += 1; next.id = "r\(count)" }
        if !note.isEmpty { notes[next.id] = note }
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
        #expect(TodoLink.find(pad.notes["r1"] ?? "") == todo.id)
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
        pad.notes["neuf"] = pad.notes["r1"]
        pad.slips["neuf"]?.isDone = true
        await box.matchTodos()
        #expect(pad.slips.count == 1 && box.doneTodos.count == 1 && box.todos.first?.copy?.id == "neuf")
    }

    @Test func someoneElsesTasksAreLeftAlone() async throws {
        let (box, pad, _) = try await ready()
        pad.slips["x"] = Slip(id: "x", todo: UUID(), title: "D’un autre Mac", due: nil, isDone: false)
        // Une adresse que cette version ne sait pas lire vient d'un Pli plus récent.
        (pad.slips["y"], pad.notes["y"]) = (Slip(id: "y", todo: nil, title: "D’une autre version", due: nil, isDone: false), "pli://tache/plus-tard")
        await box.matchTodos()
        #expect(box.todos.count == 1 && pad.slips.count == 3)
    }

    /* --- Sans e-mail --- */

    @Test func aTaskIWriteMyselfReachesTheOtherDevice() async throws {
        let (mac, phone, pad, _) = try await pair()
        await link(phone, mac, pad)
        let due = try #require(ReminderTime.on(day(2)))
        let own = try #require(phone.writeTodo(title: " Appeler le plombier ", due: due))
        #expect(own.isFree && own.title == "Appeler le plombier" && phone.notice?.text.contains("faire") == true)
        await phone.matchNow(); await mac.matchNow()
        let there = try #require(mac.openTodos.first { $0.id == own.id })
        #expect(there.isFree && there.who.isEmpty && there.title == own.title && there.moment == due && mac.openTodos.count == 2)
        #expect(pad.notes.values.contains { TodoLink.find($0) == own.id && $0.hasPrefix("pli://tache/") && !$0.contains("\n") })
        // Corrigée ici, cochée là-bas, puis retirée : l'autre suit chaque fois.
        mac.writeTodo(there, title: "Appeler le chauffagiste", due: nil)
        await mac.matchNow(); await phone.matchNow()
        #expect(phone.openTodos.first { $0.id == own.id }?.title == "Appeler le chauffagiste" && phone.openTodos.first { $0.id == own.id }?.moment == nil)
        phone.check(own)
        await phone.matchNow(); await mac.matchNow()
        #expect(mac.doneTodos.map(\.id) == [own.id])
        phone.remove(own)
        await phone.matchNow(); await mac.matchNow()
        #expect(mac.todos.count == 1 && phone.todos.count == 1)
        let writes = pad.writes
        for _ in 0..<3 { await mac.matchNow(); await phone.matchNow() }
        #expect(pad.writes == writes)
    }

    /// Deux tâches écrites à la main n'ont pas de message en commun : l'une ne doit pas passer pour l'autre.
    @Test func twoOwnTasksAreNeverConfused() async throws {
        let (mac, phone, pad, _) = try await pair()
        mac.writeTodo(title: "Une", due: nil)
        phone.writeTodo(title: "Deux", due: nil)
        await link(phone, mac, pad)
        #expect(Set(mac.openTodos.map(\.title)) == ["Envoyer le devis", "Une", "Deux"] && Set(phone.openTodos.map(\.id)) == Set(mac.openTodos.map(\.id)))
    }

    @Test func aReminderWrittenByHandBecomesATask() async throws {
        let (mac, phone, pad, _) = try await pair()
        await link(phone, mac, pad)
        var slip = Slip(id: "main", todo: nil, title: "Acheter du pain", due: day(1), isDone: false)
        (slip.time, slip.common) = ("1430", "nuage")
        (pad.slips["main"], pad.notes["main"]) = (slip, "Complet, tranché")
        pad.slips["fait"] = Slip(id: "fait", todo: nil, title: "Déjà fait", due: nil, isDone: true)
        await mac.matchNow()
        let todo = try #require(mac.openTodos.first { $0.title == "Acheter du pain" })
        #expect(todo.isFree && todo.moment == Calendar.current.date(bySettingHour: 14, minute: 30, second: 0, of: day(1)))
        #expect(pad.notes["main"]?.hasPrefix("Complet, tranché\npli://tache/") == true && TodoLink.find(pad.notes["main"] ?? "") == todo.id)
        await phone.matchNow()
        #expect(phone.openTodos.contains { $0.id == todo.id && $0.moment == todo.moment })
        let writes = pad.writes
        for _ in 0..<3 { await mac.matchNow(); await phone.matchNow() }
        #expect(mac.todos.count == 2 && phone.todos.count == 2 && pad.writes <= writes + 1)
        // L'heure réglée après coup dans Rappels compte sur les deux ; celle choisie dans Pli se dit à Rappels.
        func at(_ hour: Int, _ minute: Int) -> Date? { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: day(1)) }
        pad.slips["main"]?.time = "1615"
        await phone.matchNow(); await mac.matchNow(); await phone.matchNow()
        #expect(mac.openTodos.first { $0.id == todo.id }?.moment == at(16, 15) && phone.openTodos.first { $0.id == todo.id }?.moment == at(16, 15))
        mac.writeTodo(todo, title: "Acheter du pain", due: at(18, 0))
        await mac.matchNow(); await phone.matchNow(); await mac.matchNow()
        #expect(pad.slips["main"]?.time == "1800" && phone.openTodos.first { $0.id == todo.id }?.moment == at(18, 0) && mac.openTodos.first { $0.id == todo.id }?.moment == at(18, 0))
    }

    /// Les deux appareils la voient avant que la note de l'un n'arrive chez l'autre.
    @Test func seenByBothAtOnceItStaysOneTask() async throws {
        let (mac, phone, pad, _) = try await pair()
        let apart = Pad()
        await link(phone, mac, pad)
        (apart.slips, apart.notes) = (pad.slips, pad.notes)
        for one in [pad, apart] { var slip = Slip(id: one === pad ? "ici" : "là", todo: nil, title: "Pain", due: nil, isDone: false); slip.common = "nuage"; one.slips[slip.id] = slip }
        phone.mirror(in: apart)
        await mac.matchNow(); await phone.matchNow()
        await link(phone, mac, pad)
        #expect(mac.openTodos.filter(\.isFree).count == 1 && phone.openTodos.filter(\.isFree).map(\.id) == mac.openTodos.filter(\.isFree).map(\.id))
        // La retirer de l'un la retire de l'autre.
        let one = try #require(phone.openTodos.filter(\.isFree).first)
        phone.remove(one)
        await phone.matchNow(); await mac.matchNow()
        #expect(!mac.todos.contains(where: \.isFree) && !phone.todos.contains(where: \.isFree))
    }

    /* --- Le même compte sur deux appareils, une seule liste --- */

    private func pair() async throws -> (mac: Mailbox, phone: Mailbox, pad: Pad, todo: Todo) {
        let (mac, pad, todo) = try await ready()
        let (phone, _) = try await mailbox { server, me in
            await server.put("a1", "a", from: "ana@exemple.example", to: me, days: 2, ["INBOX"], "Tu peux m'envoyer le devis ?")
            await server.put("b1", "b", from: "bruno@exemple.example", to: me, days: 3, ["INBOX"], "Merci de relire le contrat.")
        }
        try await quiet(phone)
        return (mac, phone, pad, todo)
    }
    private func link(_ phone: Mailbox, _ mac: Mailbox, _ pad: Pad) async {
        phone.mirror(in: pad)
        for _ in 0..<2 { await phone.matchNow(); await mac.matchNow() }
    }

    @Test func aTaskReachesTheOtherDeviceWhole() async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        let one = try #require(phone.openTodos.first)
        #expect(phone.openTodos.count == 1 && one.id == todo.id && one.title == todo.title && one.due == day(1) && one.who == todo.who && one.thread == "a" && one.message == "a1")
        #expect(one.reminder?.due == todo.reminder?.due && phone.subject(of: one) != nil && pad.slips.count == 1)
        // Rien ne bouge plus une fois d'accord.
        let writes = pad.writes
        for _ in 0..<3 { await phone.matchNow(); await mac.matchNow() }
        #expect(pad.writes == writes && phone.openTodos.count == 1 && mac.openTodos.count == 1)
    }

    @Test func checkingOrMovingItCountsOnBoth() async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        let at = Calendar.current.date(bySettingHour: 14, minute: 30, second: 0, of: day(3))!
        mac.change(todo, title: "Envoyer le devis signé", due: at)
        await mac.matchNow(); await phone.matchNow(); await mac.matchNow()
        #expect(phone.openTodos.first?.title == "Envoyer le devis signé" && phone.openTodos.first?.moment == at && mac.openTodos.first?.moment == at)
        // Sans date, puis de nouveau : l'heure est celle qu'on vient de choisir.
        phone.change(todo, title: "Envoyer le devis signé", due: nil)
        await phone.matchNow(); await mac.matchNow()
        #expect(mac.openTodos.first?.moment == nil)
        let next = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: day(5))!
        phone.change(todo, title: "Envoyer le devis signé", due: next)
        await phone.matchNow(); await mac.matchNow(); await phone.matchNow()
        #expect(mac.openTodos.first?.moment == next && phone.openTodos.first?.moment == next)
        phone.check(todo)
        await phone.matchNow(); await mac.matchNow()
        #expect(mac.openTodos.isEmpty && mac.doneTodos.count == 1)
    }

    /// Retirée d'un côté, elle l'est de l'autre, et rien ne traîne dans Rappels. « Annuler » la rend aux deux.
    @Test func removingItRemovesItOnBoth() async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        phone.remove(todo)
        await phone.matchNow()
        #expect(pad.all.map(\.isDone) == [true])
        await mac.matchNow()
        #expect(mac.todos.isEmpty && pad.slips.isEmpty)
        for _ in 0..<2 { await phone.matchNow(); await mac.matchNow() }
        #expect(phone.todos.isEmpty && mac.todos.isEmpty && pad.slips.isEmpty)
    }
    @Test func undoingARemovalGivesItBackToBoth() async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        phone.remove(todo)
        await phone.matchNow()
        phone.undoLast()
        for _ in 0..<2 { await phone.matchNow(); await mac.matchNow() }
        #expect(phone.openTodos.map(\.id) == [todo.id] && mac.openTodos.map(\.id) == [todo.id] && pad.slips.count == 1)
    }
    /// Effacée dans Rappels même : personne ne l'a retirée de Pli, elle reste des deux côtés.
    @Test func erasedInRemindersItStaysOnBoth() async throws {
        let (mac, phone, pad, _) = try await pair()
        await link(phone, mac, pad)
        pad.slips = [:]
        for _ in 0..<2 { await phone.matchNow(); await mac.matchNow() }
        #expect(phone.openTodos.count == 1 && mac.openTodos.count == 1 && pad.slips.isEmpty)
    }

    /// Quand les deux n'ont pas la même heure en tête, la note ne change qu'une fois : sinon chaque appareil réveille l'autre sans fin.
    @Test func aPassedHourOrAMissingTopicIsNotFoughtOver() async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        // L'heure est passée sur l'iPhone, resté hors ligne ; le Mac connaît un second sujet.
        mac.preferences.todos[mac.me.email]?[0].reminder?.threads = ["a", "b"]
        phone.clock = { day(1).addingTimeInterval(20 * 3_600) }
        mac.change(todo, title: todo.title, due: day(1).addingTimeInterval(19 * 3_600))
        mac.preferences.todos[mac.me.email]?[0].reminder?.threads = ["a", "b"]
        for _ in 0..<2 { await mac.matchNow(); await phone.matchNow() }
        let writes = pad.writes
        for _ in 0..<4 { await mac.matchNow(); await phone.matchNow() }
        #expect(pad.writes == writes && TodoLink.trail(pad.notes["r1"] ?? "")?.at == "1900" && TodoLink.trail(pad.notes["r1"] ?? "")?.threads == ["a", "b"])
        #expect(mac.openTodos.first?.moment == day(1).addingTimeInterval(19 * 3_600))
    }

    /// Revenu des deux côtés, puis reporté d'un seul : l'autre le laisse repartir au lieu de le croire fait.
    @Test func postponingAReturnedTaskCountsOnBoth() async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        for box in [mac, phone] { box.preferences.todos[box.me.email]?[0].reminder?.landed = true }
        let next = Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: day(1))!
        phone.change(todo, title: todo.title, due: next)
        // Gmail l'a déjà sorti d'Inbox.
        mac.summaries["a"]?.messages[0].labelIds = []
        mac.tidyReminders()
        #expect(mac.openTodos.count == 1)
        for _ in 0..<2 { await phone.matchNow(); await mac.matchNow() }
        #expect(mac.openTodos.first?.moment == next && mac.openTodos.first?.reminder?.landed == false && phone.openTodos.first?.moment == next)
    }

    /// Les messages d'avant ne répondent pas à une relance qui vient d'arriver.
    @Test func aChaseFromTheOtherDeviceStillWaits() async throws {
        let (mac, phone, pad, todo) = try await pair()
        mac.change(todo, title: "Relancer Ana", due: day(3).addingTimeInterval(9 * 3_600), unlessAnswered: true)
        await link(phone, mac, pad)
        phone.tidyReminders()
        #expect(phone.openTodos.first?.reminder?.unlessAnswered == true && mac.openTodos.count == 1)
    }

    /// iCloud a donné un autre nom à la copie juste avant qu'on la retire.
    @Test(arguments: [false, true]) func aRemovalSurvivesARenamedCopy(_ isAfter: Bool) async throws {
        let (mac, phone, pad, todo) = try await pair()
        await link(phone, mac, pad)
        func rename() { pad.slips = ["neuf": { var one = $0; one.id = "neuf"; return one }(pad.slips["r1"]!)]; pad.notes["neuf"] = pad.notes["r1"] }
        phone.remove(todo)
        if isAfter { await phone.matchNow(); rename() } else { rename(); await phone.matchNow() }
        for _ in 0..<2 { await mac.matchNow(); await phone.matchNow() }
        #expect(phone.todos.isEmpty && mac.todos.isEmpty && pad.slips.isEmpty)
    }

    /// Notée des deux côtés avant de se connaître, avec ou sans copie : une seule tâche, sous le même nom.
    @Test(arguments: [false, true]) func theSameRequestNotedTwiceIsOneTask(_ isCopied: Bool) async throws {
        let (mac, phone, pad, _) = try await pair()
        let row = try #require(phone.shown.first { $0.key == "p:ana@exemple.example" })
        let own = try #require(phone.addTodo(phone.draftTodo(row), title: "Le devis d’Ana", due: nil))
        if isCopied {
            let apart = Pad()
            phone.mirror(in: apart)
            await phone.matchNow()
            // iCloud réunit les deux listes.
            let slip = try #require(apart.slips["r1"])
            (pad.slips["autre"], pad.notes["autre"]) = (Slip(id: "autre", todo: own.id, title: slip.title, due: slip.due, isDone: false), apart.notes["r1"])
            phone.preferences.todos[phone.me.email]?[0].copy?.id = "autre"
        }
        await link(phone, mac, pad)
        await link(phone, mac, pad)
        #expect(phone.openTodos.count == 1 && mac.openTodos.count == 1 && phone.openTodos.first?.id == mac.openTodos.first?.id && phone.openTodos.first?.title == mac.openTodos.first?.title)
        #expect(pad.slips.count == 1)
    }

    /// Une tâche d'avant cette version ne disait pas d'où elle venait : le Mac complète sa note, sans toucher à ce que j'y ai écrit.
    @Test func anOldCopyLearnsWhereItComesFrom() async throws {
        let (mac, phone, pad, todo) = try await pair()
        pad.notes["r1"] = "Ana\n\(TodoLink.text(todo.id))\nPenser à la TVA"
        phone.mirror(in: pad)
        await phone.matchNow()
        #expect(phone.todos.isEmpty)
        await mac.matchNow(); await phone.matchNow()
        #expect(phone.openTodos.map(\.id) == [todo.id] && pad.notes["r1"]?.hasSuffix("\nPenser à la TVA") == true && TodoLink.find(pad.notes["r1"] ?? "") == todo.id)
        #expect(pad.notes["r1"]?.contains(mac.me.email) == false)
    }

    @Test func doneOrForeignCopiesAreNotAdopted() async throws {
        let (_, phone, pad, todo) = try await pair()
        let trail = TodoTrail(todo, box: TodoTrail.box("quelquun@exemple.example"))
        pad.notes["r1"] = "Ana\n\(TodoLink.text(todo.id, trail))"
        phone.mirror(in: pad)
        await phone.matchNow()
        #expect(phone.todos.isEmpty)
        pad.notes["r1"] = "Ana\n\(TodoLink.text(todo.id, TodoTrail(todo, box: TodoTrail.box(phone.me.email))))"
        pad.slips["r1"]?.isDone = true
        await phone.matchNow()
        #expect(phone.todos.isEmpty)
        // Décochée là-bas : elle est de nouveau à faire, ici aussi.
        pad.slips["r1"]?.isDone = false
        await phone.matchNow()
        #expect(phone.openTodos.count == 1)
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

    @Test func aTrailReadsBackAsWritten() async throws {
        let (_, _, todo) = try await ready()
        var trail = TodoTrail(todo, box: TodoTrail.box("camille@atelier-roche.example"))
        for (threads, message, at) in [([], "", nil), ([], "", "0930"), (["18c3f0a1b2c3d4e5"], "18c3f0a1b2c3d4e5", nil), (["18c3f0a1b2c3d4e5", "19b"], "ffffffffffffffff", "0930r"), (["a"], "a1", "0000")] as [([String], String, String?)] {
            for (isShared, gone) in [(false, nil), (true, Date(timeIntervalSince1970: 1_798_000_000))] as [(Bool, Date?)] {
                (trail.threads, trail.message, trail.at, trail.isShared, trail.gone) = (threads, message, at, isShared, gone)
                let note = "Ana\n\(TodoLink.text(todo.id, trail))\nÀ voir"
                #expect(TodoLink.trail(note) == trail && TodoLink.find(note) == todo.id)
                #expect(TodoLink.put(trail, in: note) == note)
            }
        }
        // Deux lignes au plus sous la tâche, dans Rappels.
        (trail.threads, trail.message, trail.at, trail.gone) = (["18c3f0a1b2c3d4e5"], "18c3f0a1b2c3d4e6", "0930", nil)
        let text = TodoLink.text(todo.id, trail)
        #expect(text.count <= 66)
        #expect(TodoLink.trail(String(text.dropLast(3))) == nil && TodoLink.trail(TodoLink.text(todo.id)) == nil)
        #expect(TodoLink.put(trail, in: "Sans adresse") == "Sans adresse")
        // Des numéros qui ne sont pas de Gmail : le lien ouvre toujours la tâche, sans la partager.
        trail.message = "message-1"
        #expect(TodoLink.text(todo.id, trail) == TodoLink.text(todo.id))
    }

    @Test func aLinkOnlyNamesATask() {
        let id = UUID()
        #expect(TodoLink.find("Ana\n\(TodoLink.text(id))") == id && TodoLink.find("PLI://TACHE/\(id.uuidString.lowercased())") == id)
        for text in ["pli://tache/", "pli://autre/\(id)", "pli://tache/\(id)0", "pli://tache/\(id)-1", "https://exemple.example"] { #expect(TodoLink.find(text) == nil, "\(text)") }
    }
}
