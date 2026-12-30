import Foundation
import Observation
import Testing
@testable import PliKit

private var calendar: Calendar { var one = Calendar(identifier: .gregorian); one.timeZone = TimeZone(identifier: "Europe/Paris")!; return one }
private func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { calendar.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))! }
private let ana = "ana@exemple.example", A = "p:ana@exemple.example"
private let day: TimeInterval = 86_400

@Suite struct ReminderRulesTests {
    /// Le 21 décembre 2026 est un lundi.
    @Test func offersTheRightMoments() {
        func names(_ now: Date, waits: Bool = false) -> [String] { ReminderTime.choices(now: now, waits: waits, calendar).map { "\($0.title) \(calendar.component(.day, from: $0.date)) à \(calendar.component(.hour, from: $0.date))" } }
        #expect(names(at(22, 10)) == ["Ce soir 22 à 18", "Demain 23 à 9", "Lundi 28 à 9"])
        // Passé 17 h, « ce soir » serait tout de suite.
        #expect(names(at(21, 17, 5)) == ["Demain 22 à 9", "Lundi 28 à 9"])
        // Le dimanche, demain est déjà lundi.
        #expect(names(at(27, 20)) == ["Demain 28 à 9"])
        #expect(names(at(23, 2)) == ["Ce matin 23 à 9", "Demain 24 à 9", "Lundi 28 à 9"])
        #expect(names(at(22, 10), waits: true) == ["Demain 23 à 9", "Dans 3 jours 25 à 9", "Lundi 28 à 9"])
        #expect(names(at(25, 10), waits: true) == ["Demain 26 à 9", "Dans 3 jours 28 à 9"])
        for hour in 0..<240 { let now = at(21, 0).addingTimeInterval(Double(hour) * 3600); #expect(ReminderTime.choices(now: now, calendar).allSatisfy { $0.date > now }) }
        // Sans choisir : demain, ou trois jours si j'attends une réponse.
        #expect(ReminderTime.usual(now: at(22, 10), calendar) == at(23, 9) && ReminderTime.usual(now: at(25, 10), waits: true, calendar) == at(28, 9))
        // Un jour sans heure revient le matin, ou ce soir si c'est aujourd'hui.
        #expect(ReminderTime.on(at(24, 0), now: at(22, 10), calendar) == at(24, 9) && ReminderTime.on(at(22, 0), now: at(22, 10), calendar) == at(22, 18))
        #expect(ReminderTime.on(at(22, 0), now: at(22, 19), calendar) == nil && ReminderTime.on(at(20, 0), now: at(22, 10), calendar) == nil)
    }

    @Test(arguments: [
        ("Salut Camille,\n\nLe chantier avance bien. Tu peux m'envoyer le plan corrigé avant jeudi ?\n\nMerci,\nKarim", "Tu peux m'envoyer le plan corrigé avant jeudi ?"),
        ("Bonjour,\nMerci de me retourner le devis signé.\nCordialement", "Merci de me retourner le devis signé."),
        ("Dis-moi si ça te va.", "Dis-moi si ça te va."),
        // Beaucoup oublient le point d'interrogation.
        ("Bonjour Camille\n\nBelle journée à toi, est-il possible de plutôt livrer les carreaux au dépôt.\n\nBonne réception,\nPaul", "Belle journée à toi, est-il possible de plutôt livrer les carreaux au dépôt."),
        ("Est-ce que le plan est prêt.", "Est-ce que le plan est prêt."),
        ("Je voulais savoir si vous passez par l'atelier.", "Je voulais savoir si vous passez par l'atelier."),
        ("Seriez-vous disponible en fin de journée.", "Seriez-vous disponible en fin de journée."),
        ("Notre rendez-vous est confirmé. C'est possible de venir à pied.", nil),
        ("Je te laisse m'envoyer la facture du solde ? Bonne soirée !", "Je te laisse m'envoyer la facture du solde ?"),
        ("On dit mardi à 14 h. Et toi ?", "On dit mardi à 14 h. Et toi ?"),
        ("Voir https://exemple.example/page?id=3 pour les horaires. Bonne journée.", nil),
        ("C'est noté, merci beaucoup !", nil),
        ("Merci pour ton retour.", nil),
        ("Voici le compte rendu. N'hésite pas si tu as des questions.", nil),
        ("Bonjour, comment vas-tu ?\nVoici les photos du chantier.\nBon week-end", nil),
        ("Salut, ça va ?", "ça va ?"),
        ("Could you confirm the date? Thanks", "Could you confirm the date?"),
        ("???", nil),
        ("", nil),
    ] as [(String, String?)])
    func findsWhatIsAsked(_ text: String, _ wanted: String?) {
        let found = Ask.find(text)
        if text.hasPrefix("Salut, ça va") { #expect(found?.hasSuffix(wanted!) == true) } else { #expect(found == wanted) }
    }

    @Test func showsAroundWhatIsAsked() {
        let short = Ask.passage("Bonjour,\n\nTout est bon.  Tu peux envoyer la facture ?\nMerci !", "Tu peux envoyer la facture ?")
        #expect(short.map(\.text) == ["Bonjour,\nTout est bon. ", "Tu peux envoyer la facture ?", "\nMerci !"] && short.map(\.hit) == [false, true, false])
        // Un long message : ce qui précède de près, et le début de la suite, sans couper un mot.
        let long = Ask.passage(String(repeating: "Voici le détail. ", count: 60) + "On signe lundi ? " + String(repeating: "Bonne journée. ", count: 40), "On signe lundi ?")
        #expect(long.count == 3 && long[0].text.hasPrefix("… ") && long[0].text.count <= 262 && long[1].hit && long[2].text.hasSuffix(" …") && long[2].text.count <= 142)
        #expect(!long[0].text.dropFirst(2).hasPrefix(" ") && ["Voici", "le", "détail."].contains(String(long[0].text.dropFirst(2).prefix { !$0.isWhitespace })))
        // Une demande lue ailleurs que dans le texte se montre seule.
        #expect(Ask.passage("Rien à voir.", "Tu viens ?").map(\.text) == ["Tu viens ?"])
    }

    @Test func tellsWhen() {
        let now = at(22, 10)
        #expect(Dates.moment(at(22, 18), now: now).contains("18:00") && Dates.moment(at(23, 9), now: now).hasPrefix("demain"))
        #expect(!Dates.moment(at(28, 9), now: now).isEmpty && !Dates.brief(at(28, 9), now: now).isEmpty)
    }
}

private extension DemoServer {
    /// Supprimer pour de bon.
    func erase(_ thread: String) { messages.removeAll { $0.threadId == thread }; touch(thread) }
    /// Archiver sur le téléphone.
    func shelve(_ id: String) { for i in messages.indices where messages[i].id == id { messages[i].labelIds?.removeAll { $0 == "INBOX" }; touch(messages[i].threadId) } }
}

@MainActor @Suite struct ReminderTests {
    /// Zoé m'a écrit hier, Ana attend sous une autre ligne.
    private func plain(_ more: (DemoServer, String) async throws -> Void = { _, _ in }) async throws -> (box: Mailbox, server: DemoServer) {
        let (box, server) = try await mailbox { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 1, ["INBOX", "UNREAD", "CATEGORY_PERSONAL"], "Tu me confirmes la date ?")
            await s.put("a1", "TA", from: ana, to: me, days: 2, ["INBOX", "CATEGORY_PERSONAL"], "Bonjour")
            try await more(s, me)
        }
        try await quiet(box)
        return (box, server)
    }
    private func row(_ box: Mailbox, _ key: String) -> Conversation? { box.shown.first { $0.key == key } }
    private func later(_ box: Mailbox, _ days: Double) async { box.clock = { Date().addingTimeInterval(days * day) }; await box.landReminders() }

    /// Écrite par moi : elle a sa date et sa place dans la liste, et aucun e-mail ne bouge pour elle.
    @Test func aTaskIWriteMyselfNeedsNoMail() async throws {
        let (box, _) = try await mailbox { server, me in await server.put("a1", "a", from: "ana@exemple.example", to: me, days: 2, ["INBOX"], "Bonjour") }
        let due = Date().addingTimeInterval(2 * day), rows = box.shown.map(\.key)
        #expect(box.writeTodo(title: "  ", due: nil) == nil && box.todos.isEmpty)
        let todo = try #require(box.writeTodo(title: "Appeler le plombier", due: due))
        #expect(todo.isFree && todo.moment == due && box.pendingTodos.map(\.id) == [todo.id] && box.laterTodos.count == 1)
        #expect(box.subject(of: todo) == nil && box.savedTodo(todo) == nil && box.leaving(with: todo).isEmpty && !box.isAnswered(todo) && box.shown.map(\.key) == rows)
        // Corriger, annuler, reporter, cocher : comme les autres.
        let next = try #require(box.writeTodo(todo, title: "Appeler le chauffagiste", due: due))
        #expect(next.id == todo.id && box.todos.count == 1)
        box.undoLast()
        #expect(box.todos.map(\.title) == ["Appeler le plombier"])
        box.replan(todo, due.addingTimeInterval(day))
        #expect(box.todos.first?.moment == due.addingTimeInterval(day) && box.notice != nil)
        // La liste s'ouvre et se relit sans demander à Gmail un sujet qui n'existe pas.
        box.setView(Folder.todos.rawValue)
        try await quiet(box)
        box.open(todo)
        #expect(box.pickedTodo == todo.id && box.openKey == nil && box.notice?.isError != true)
        #expect(await box.brief(todo)?.text.contains("Appeler le plombier") == true)
        // L'heure passée, elle reste à faire ce jour-là, puis elle est en retard.
        await later(box, 3.01)
        #expect(box.pendingTodos.isEmpty && box.openTodos.count == 1)
        await later(box, 5)
        #expect(box.isLate(box.openTodos[0]))
        box.settle(box.openTodos[0])
        #expect(box.openTodos.isEmpty && box.doneTodos.count == 1)
        #expect(box.writeTodo(todo, title: "Trop tard", due: nil) == nil)
        box.remove(box.doneTodos[0])
        #expect(box.todos.isEmpty)
        // Une tâche neuve s'annule en entier.
        box.writeTodo(title: "Essai", due: nil)
        box.undoLast()
        #expect(box.todos.isEmpty)
    }

    /// Laissé ouvert la nuit, l'accueil passe au lendemain sans attendre un e-mail.
    @Test func turnsTheDay() async throws {
        let (box, _) = try await plain()
        let changes = Changes()
        withObservationTracking { _ = box.now } onChange: { changes.count += 1 }
        await box.landReminders()
        #expect(changes.count == 0)
        await later(box, 1)
        #expect(changes.count == 1 && Calendar.current.isDateInTomorrow(box.now))
    }
    private final class Changes: @unchecked Sendable { var count = 0 }

    /// L'e-mail est archivé pour de bon, puis revient en tête d'Inbox à l'heure dite.
    @Test func leavesThenComesBack() async throws {
        let (box, server) = try await plain()
        let unread = box.alerting
        #expect(unread >= 1)
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(2 * day))
        #expect(row(box, Z) == nil && row(box, A) != nil && box.alerting == unread - 1)
        #expect(box.notice?.text.hasPrefix("Archivé, à faire ") == true)
        // Pas encore à faire : elle attend sous « Plus tard ».
        #expect(box.dueTodos.isEmpty && box.laterTodos.map(\.id) == [todo.id] && box.pendingTodos.count == 1)
        await box.landReminders()
        await box.settle()
        await box.sync()
        #expect(row(box, Z) == nil)
        #expect(await server.kept()["z1"]?.contains("INBOX") == false)

        await later(box, 2.1)
        await box.settle()
        #expect(await server.kept()["z1"]?.contains("INBOX") == true)
        #expect(box.shown.first?.key == Z && box.pendingTodos.isEmpty && box.todo(of: box.shown[0])?.reminder?.landed == true)
        #expect(box.dueTodos.map(\.id) == [todo.id] && box.laterTodos.isEmpty)
        // Le message était non lu : il ne compte pas deux fois.
        #expect(box.alerting == unread)
        // L'ouvrir suffit à éteindre la pastille, pas à terminer la tâche.
        box.isActive = true
        box.open(Z)
        await box.settle()
        try await wait("pastille éteinte") { box.alerting == unread - 1 }
        #expect(box.openTodos.count == 1 && box.reminders.first?.seen == true)
        box.check(todo)
        #expect(box.openTodos.isEmpty && row(box, Z) != nil)
        box.undoLast()
        #expect(box.openTodos.count == 1 && box.reminders.count == 1)
    }

    /// Enregistrée sans archiver : l'e-mail reste où il est, et remonte en tête le moment venu.
    @Test func canStayThenComesUp() async throws {
        let (box, server) = try await plain()
        let before = await server.kept()
        try box.plan(row(box, A), at: Date().addingTimeInterval(day), archives: false)
        #expect(row(box, A) != nil && box.shown.first?.key != A && box.notice?.text.hasPrefix("À faire ") == true)
        await later(box, 1.1)
        #expect(box.shown.first?.key == A && box.dueTodos.count == 1)
        await box.settle()
        #expect(await server.kept() == before)
    }

    /// L'e-mail reste trouvable ailleurs, et la liste montre ce qui attend, le plus proche d'abord.
    @Test func staysFindable() async throws {
        let (box, _) = try await plain()
        try box.plan(row(box, Z), at: Date().addingTimeInterval(5 * day))
        try box.plan(row(box, A), at: Date().addingTimeInterval(2 * day))
        #expect(box.laterTodos.map(\.thread) == ["TA", "TZ"])
        box.setView(Folder.contacts.rawValue)
        try await quiet(box)
        #expect(box.directory.contains { $0.address.email == zoe })
        box.setView("INBOX")
        box.searchText = "date"
        for _ in 0..<200 where !box.shown.contains(where: { $0.key == Z }) { try await Task.sleep(for: .milliseconds(10)) }
        #expect(row(box, Z) != nil)
    }

    @Test func undoPutsItBack() async throws {
        let (box, _) = try await plain()
        let order = box.shown.map(\.key)
        try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        box.undoLast()
        #expect(box.shown.map(\.key) == order && box.todos.isEmpty)
        // Changer d'heure remplace, et l'annulation rend la première heure.
        let (first, second) = (Date().addingTimeInterval(day), Date().addingTimeInterval(3 * day))
        let todo = try box.plan(row(box, Z), at: first)
        box.addTodo(try #require(box.savedTodo(todo)), title: todo.title, due: second)
        #expect(box.openTodos.map(\.moment) == [second] && box.reminders.map(\.due) == [second])
        box.undoLast()
        #expect(box.openTodos.map(\.moment) == [first] && box.reminders.map(\.due) == [first])
        // Sans date, plus rien ne revient. L'e-mail, lui, reste archivé.
        box.addTodo(try #require(box.savedTodo(todo)), title: todo.title, due: nil)
        #expect(box.reminders.isEmpty && box.dueTodos.map(\.id) == [todo.id] && row(box, Z) == nil)
    }

    /// Un message reçu entre-temps ramène la discussion tout de suite, sans perdre la date.
    @Test func newMessageWakes() async throws {
        let (box, server) = try await plain()
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(2 * day))
        await box.settle()
        await server.put("z2", "TZ", from: zoe, to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Finalement non")
        await box.sync()
        #expect(row(box, Z) != nil && box.pendingTodos.count == 1)
        await later(box, 2.1)
        #expect(box.reminders.count == 1 && box.reminders[0].landed)
        // Ma réponse suffit à ne plus la garder en tête. La tâche, elle, demande si c'est fait.
        await server.put("z3", "TZ", from: box.me.email, to: zoe, days: 0, ["SENT"], "C'est noté")
        await box.sync()
        #expect(box.reminders.isEmpty && box.dueTodos.map(\.id) == [todo.id] && box.isAnswered(todo))
    }

    /// Une relance ne revient que si personne n'a répondu, dans ce sujet ou dans un autre.
    @Test(arguments: ["rien", "ici", "ailleurs", "absence", "moi"])
    func chasesOnlySilence(_ what: String) async throws {
        let (box, server) = try await plain { s, me in await s.put("z2", "TZ", from: me, to: zoe, days: 0.5, ["SENT"], "Peux-tu m'envoyer le devis ?") }
        let zed = try #require(row(box, Z))
        #expect(box.isWaiting(zed))
        box.archive(zed.threads)
        box.setView("SENT")
        try await quiet(box)
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(3 * day), unlessAnswered: true)
        #expect(todo.title == "Relancer zoe : S-TZ" && todo.reminder?.unlessAnswered == true)
        let me = box.me.email
        switch what {
        case "ici": await server.put("z3", "TZ", from: zoe, to: me, days: 0, ["INBOX", "UNREAD"], "Le voilà")
        case "ailleurs": await server.put("z3", "TZ2", from: zoe, to: me, days: -0.001, ["INBOX", "UNREAD"], "Le voilà")
        case "absence": await server.put("z3", "TZ", from: zoe, to: me, days: 0, ["INBOX", "UNREAD"], "Je suis absente", headers: ["Auto-Submitted": "auto-replied"])
        case "moi": await server.put("z3", "TZ", from: me, to: zoe, days: 0, ["SENT"], "Je relance")
        default: break
        }
        // Rien n'a été synchronisé entre-temps : c'est au moment de revenir qu'on demande à Gmail.
        await later(box, 3.1)
        await box.settle()
        let comes = what != "ici" && what != "ailleurs"
        // On m'a répondu : la relance est faite, sans que rien ne revienne.
        #expect(box.reminders.count == (comes ? 1 : 0) && box.openTodos.count == (comes ? 1 : 0) && box.doneTodos.count == (comes ? 0 : 1), "\(what)")
        box.setView("INBOX")
        await box.sync()
        try await quiet(box)
        // Le message d'absence l'avait déjà remise dans Inbox.
        #expect(await server.kept()["z2"]?.contains("INBOX") == (comes && what != "absence"), "\(what)")
        #expect(row(box, Z) != nil)
    }

    /// Réagir d'un emoji n'attend rien : ce sera un simple retour.
    @Test func reactionExpectsNothing() async throws {
        let (box, _) = try await plain { s, me in await s.put("z2", "TZ", from: me, to: zoe, days: 0.5, ["SENT"], "👍 Camille a réagi", emoji: "👍") }
        box.open(Z)
        try await wait("messages lus") { box.bodies["z2"] != nil }
        let zed = try #require(row(box, Z))
        #expect(!box.isWaiting(zed))
        try box.plan(zed, at: Date().addingTimeInterval(day), unlessAnswered: true)
        #expect(box.reminders.first?.unlessAnswered == false)
    }

    /// Hors connexion, une relance attend : on ne réveille personne sur un doute.
    @Test func waitsForNetwork() async throws {
        let transport = Flaky()
        await transport.demo.put("z1", "TZ", from: "camille@atelier-roche.example", to: zoe, days: 1, ["SENT"], "Peux-tu m'envoyer le devis ?")
        let box = try await open(transport)
        box.setView("SENT")
        try await quiet(box)
        try box.plan(row(box, Z), at: Date().addingTimeInterval(day), unlessAnswered: true)
        transport.isCut = true
        await later(box, 1.1)
        #expect(box.pendingTodos.count == 1)
        transport.isCut = false
        await box.landReminders()
        #expect(box.pendingTodos.isEmpty && box.reminders.count == 1)
    }

    /// Ranger ou jeter un e-mail revenu, c'est en avoir fini. Annuler remet tout.
    @Test func filingEndsIt() async throws {
        let (box, server) = try await plain()
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        await later(box, 1.1)
        await box.sync()
        // Le tri le sait : il ne pousse pas à archiver celle-ci, et pousse toujours à archiver les autres.
        let back = try #require(row(box, Z)), other = try #require(row(box, A))
        #expect(box.endsTodo(back) && !box.endsTodo(other))
        for (move, text) in [(Mailbox.Dismissal.archive, "Archivé, tâche faite"), (.trash, "Mis à la corbeille, tâche faite")] {
            box.dismiss([try #require(row(box, Z))], move)
            #expect(box.openTodos.isEmpty && box.doneTodos.map(\.id) == [todo.id] && row(box, Z) == nil && box.notice?.text == text)
            box.undoLast()
            #expect(box.openTodos.count == 1 && box.reminders.count == 1 && row(box, Z) != nil)
        }
        await box.settle()
        // Archivée sur le téléphone : pareil.
        await server.shelve("z1")
        await box.sync()
        #expect(box.openTodos.isEmpty && box.doneTodos.map(\.id) == [todo.id])
    }

    /// Un e-mail revenu se range aussi depuis la carte : la tâche reste, elle.
    @Test func filingFromTheCardKeepsTheTask() async throws {
        let (box, _) = try await plain()
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        await later(box, 1.1)
        let back = try #require(box.openTodos.first)
        // Sans archiver, elle change de titre et l'e-mail reste en tête.
        box.addTodo(try #require(box.savedTodo(back)), title: "Confirmer lundi", due: back.moment, archives: false)
        #expect(box.reminders.first?.landed == true && box.dueTodos.map(\.title) == ["Confirmer lundi"] && box.notice?.text == "Tâche enregistrée")
        box.addTodo(try #require(box.savedTodo(back)), title: "Confirmer mardi", due: back.moment)
        #expect(box.dueTodos.map(\.title) == ["Confirmer mardi"] && box.doneTodos.isEmpty && row(box, Z) == nil && box.notice?.text == "Archivé, tâche enregistrée")
        await box.settle()
        await box.sync()
        #expect(box.dueTodos.map(\.id) == [todo.id] && row(box, Z) == nil)
        box.undoLast()
        #expect(box.reminders.first?.landed == true && box.dueTodos.map(\.title) == ["Confirmer lundi"] && row(box, Z) != nil)
    }

    /// Le seul message d'un e-mail revenu, jeté depuis sa bulle, puis repris.
    @Test func undoingABinnedMessageReopensTheTask() async throws {
        let (box, _) = try await plain()
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        await later(box, 1.1)
        await box.sync()
        box.trashMessage("z1")
        #expect(box.doneTodos.map(\.id) == [todo.id])
        box.undoLast()
        #expect(box.dueTodos.map(\.id) == [todo.id] && box.reminders.count == 1 && row(box, Z) != nil)
    }

    /// Cochée par erreur, une relance retrouve sa date et sa condition. La réponse déjà reçue ne la recoche pas, la suivante si.
    @Test func reopeningAChaseKeepsItsDate() async throws {
        let (box, server) = try await plain { s, me in await s.put("z2", "TZ", from: me, to: zoe, days: 0.5, ["SENT"], "Peux-tu m'envoyer le devis ?") }
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(3 * day), unlessAnswered: true)
        box.check(todo)
        box.check(todo, false)
        #expect(box.reminders.map(\.due) == [todo.reminder?.due] && box.reminders.first?.unlessAnswered == true)
        await box.settle()
        await server.put("z3", "TZ", from: zoe, to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Je regarde")
        await box.sync()
        #expect(box.doneTodos.map(\.id) == [todo.id])
        box.check(todo, false)
        await box.sync()
        #expect(box.laterTodos.map(\.id) == [todo.id])
        await server.put("z4", "TZ", from: zoe, to: box.me.email, days: -0.001, ["INBOX", "UNREAD"], "Le voilà")
        await box.sync()
        #expect(box.doneTodos.map(\.id) == [todo.id])
    }

    /// Redatée quand son e-mail n'est pas sur ce Mac : ses vieux messages ne passent pas pour une réponse.
    @Test func redatingBlindKeepsWhatWasKnown() throws {
        let now = Date()
        var todo = Todo(title: "Relancer", message: "z2", thread: "TZ", who: "Zoé", made: now)
        todo.reminder = Reminder(id: todo.id, threads: ["TZ", "TY"], known: ["z1", "z2"], made: now, due: now.addingTimeInterval(day), unlessAnswered: true, stays: true)
        todo.plan(now.addingTimeInterval(3 * day), unlessAnswered: true, now: now.addingTimeInterval(60))
        #expect(todo.reminder?.known == ["z1", "z2"] && todo.reminder?.threads == ["TZ", "TY"] && todo.reminder?.made == now && todo.reminder?.due == now.addingTimeInterval(3 * day))
    }

    /// Jeté avant l'heure : rien ne revient de la corbeille, mais la tâche reste.
    @Test func binnedBeforehandStaysThere() async throws {
        let (box, server) = try await plain()
        let todo = try box.plan(row(box, Z), at: Date().addingTimeInterval(day), archives: false)
        box.dismiss([try #require(row(box, Z))], .trash)
        #expect(box.laterTodos.map(\.id) == [todo.id] && box.notice?.text == "Mis à la corbeille")
        await box.settle()
        await later(box, 1.1)
        await box.settle()
        #expect(box.dueTodos.map(\.id) == [todo.id] && box.reminders.isEmpty && row(box, Z) == nil)
        #expect(await server.kept()["z1"]?.contains("TRASH") == true)
    }

    /// Datée depuis l'app d'Apple, ou par une ancienne version : son e-mail revient aussi, le matin de ce jour-là.
    @Test func aBareDateBringsItBack() async throws {
        let (box, _) = try await plain()
        let zed = try #require(row(box, Z)), todo = try #require(box.addTodo(box.draftTodo(zed), title: "Confirmer", due: nil))
        #expect(box.reminders.isEmpty)
        let morning = Calendar.current.startOfDay(for: Date().addingTimeInterval(3 * day))
        box.edit(todo.id) { $0.move(to: morning) }
        #expect(box.reminders.map(\.due) == [ReminderTime.on(morning)] && box.laterTodos.map(\.id) == [todo.id])
        await later(box, 4)
        #expect(box.shown.first?.key == Z && box.dueTodos.map(\.id) == [todo.id])
        // Un autre jour garde l'heure choisie ici.
        let evening = try #require(Calendar.current.date(bySettingHour: 18, minute: 0, second: 0, of: Date().addingTimeInterval(6 * day)))
        box.addTodo(try #require(box.savedTodo(todo)), title: "Confirmer", due: evening)
        box.edit(todo.id) { $0.move(to: Calendar.current.startOfDay(for: evening.addingTimeInterval(day))) }
        #expect(box.reminders.map { Calendar.current.dateComponents([.day, .hour], from: $0.due) } == [Calendar.current.dateComponents([.day, .hour], from: evening.addingTimeInterval(day))])
    }

    /// Les rappels d'une ancienne version : chacun devient une tâche, avec son heure. Leur e-mail, jamais archivé, reste caché d'ici là.
    @Test func adoptsOldReminders() async throws {
        let (box, server) = try await plain { s, me in await s.put("b1", "TB", from: "bob@exemple.example", to: me, days: 3, ["INBOX", "CATEGORY_PERSONAL"], "Voilà.") }
        let (before, due) = (await server.kept(), Date().addingTimeInterval(2 * day))
        func old(_ id: String, _ thread: String, _ due: Date, landed: Bool) throws -> Reminder {
            let text = #"{"id":"\#(id)","threads":["\#(thread)"],"known":["z1","b1"],"made":0,"due":\#(due.timeIntervalSinceReferenceDate),"times":2,"unlessAnswered":false,"landed":\#(landed),"seen":\#(landed)}"#
            return try JSONDecoder().decode(Reminder.self, from: Data(text.utf8))
        }
        box.preferences.reminders[box.me.email] = [
            try old("6F1B7C1E-3C1C-4B0A-9B49-0D3C5C0E9A11", "TZ", due, landed: false), try old("6F1B7C1E-3C1C-4B0A-9B49-0D3C5C0E9A12", "TB", Date().addingTimeInterval(-60), landed: true),
        ]
        await box.sync()
        box.rebuild()
        #expect(box.preferences.reminders[box.me.email] == nil)
        #expect(box.laterTodos.map(\.title) == ["Confirmer la date"] && box.laterTodos.first?.moment.map { abs($0.timeIntervalSince(due)) < 1 } == true)
        #expect(box.dueTodos.map(\.thread) == ["TB"] && box.shown.first?.key == "p:bob@exemple.example")
        #expect(row(box, Z) == nil)
        #expect(await server.kept() == before)
        await later(box, 2.1)
        #expect(row(box, Z) != nil && box.dueTodos.count == 2 && box.laterTodos.isEmpty)
    }

    /// Plusieurs discussions d'un coup : une tâche chacune, et une seule annulation.
    @Test func plansSeveralAtOnce() async throws {
        let (box, _) = try await plain()
        let rows = [try #require(row(box, Z)), try #require(row(box, A))], order = box.shown.map(\.key)
        box.addTodos(rows.map { box.draftTodo($0) }, due: Date().addingTimeInterval(day))
        #expect(box.laterTodos.count == 2 && Set(box.laterTodos.map(\.title)).count == 2 && row(box, Z) == nil && row(box, A) == nil)
        #expect(box.notice?.text.hasPrefix("2 discussions archivées, à faire ") == true)
        box.undoLast()
        #expect(box.todos.isEmpty && box.shown.map(\.key) == order)
        // L'une a déjà son titre et sa date : la reprendre parmi d'autres, sans date, n'y touche pas.
        let monday = Date().addingTimeInterval(4 * day)
        box.addTodo(box.draftTodo(rows[0]), title: "Mon titre", due: monday, archives: false)
        box.addTodos(rows.map { box.draftTodo($0) }, due: nil)
        #expect(box.openTodos.count == 2 && box.laterTodos.map(\.title) == ["Mon titre"] && box.laterTodos.map(\.moment) == [monday])
    }

    /// Déjà archivée : elle revient vraiment dans Inbox.
    @Test func bringsBackArchived() async throws {
        let (box, server) = try await plain()
        box.archive(try #require(row(box, A)).threads)
        await box.settle()
        box.setView(Folder.archive.rawValue)
        try await quiet(box)
        try box.plan(row(box, A), at: Date().addingTimeInterval(day))
        // Elle n'a pas bougé d'Archives.
        #expect(row(box, A) != nil)
        await later(box, 1.1)
        await box.settle()
        #expect(await server.kept()["a1"]?.contains("INBOX") == true)
        box.setView("INBOX")
        try await quiet(box)
        #expect(box.shown.first?.key == A)
    }

    /// Fermer Pli ne perd aucune date, même si l'heure passe entre-temps et sans réseau.
    @Test func survivesQuitting() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (transport, url) = (Flaky(), folder.appending(path: "boite.sqlite"))
        await transport.demo.put("z1", "TZ", from: zoe, to: "camille@atelier-roche.example", days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Coucou")
        let box = try await open(transport, library: Library(url: url))
        try await quiet(box)
        try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        await box.settle()
        box.stop()
        let saved = try JSONEncoder().encode(box.preferences.todos)
        #expect(try JSONDecoder().decode([String: [Todo]].self, from: saved) == box.preferences.todos)

        let next = Mailbox(me: box.me, api: GmailAPI(transport: transport, pace: Pace(unlimited: true)), library: Library(url: url), preferences: box.preferences)
        await next.restore()
        #expect(!next.shown.contains { $0.key == Z } && next.pendingTodos.count == 1)
        next.clock = { Date().addingTimeInterval(1.1 * day) }
        transport.isCut = true
        // Sans réseau, on ne sait pas encore à qui est cette boîte : la tâche presse déjà, l'e-mail suivra.
        await next.landReminders()
        #expect(next.dueTodos.count == 1 && next.pendingTodos.count == 1)
        transport.isCut = false
        await next.start()
        try await quiet(next)
        #expect(next.shown.first?.key == Z && next.pendingTodos.isEmpty)
        next.stop()
    }

    /// Trop ancien pour la première page, l'e-mail revenu reste en tête à chaque relecture, et seulement là où il a sa place.
    @Test func staysOnTopAfterReading() async throws {
        let (box, _) = try await mailbox { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 200, ["INBOX", "CATEGORY_PERSONAL"], "Le devis")
            for i in 0..<40 { await s.put("f\(i)", "TF\(i)", from: "f\(i)@exemple.example", to: me, days: 0.1 + Double(i) / 100, ["INBOX", "CATEGORY_PERSONAL"]) }
        }
        try await quiet(box)
        #expect(row(box, Z) == nil)
        box.searchText = "devis"
        for _ in 0..<200 where row(box, Z) == nil { try await Task.sleep(for: .milliseconds(10)) }
        try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        box.searchText = ""
        await later(box, 1.1)
        try await quiet(box)
        #expect(box.shown.first?.key == Z)
        await box.refresh()
        #expect(box.shown.first?.key == Z)
        // Lu : il n'a rien à faire parmi les non lus.
        box.filter(Criteria { $0.unread = true })
        try await quiet(box)
        #expect(row(box, Z) == nil)
        box.filter(Criteria())
        try await quiet(box)
        #expect(box.shown.first?.key == Z)
    }

    /// Ce qui s'est passé sur le téléphone pendant que Pli était fermé compte, même sur des sujets que rien d'autre ne relit.
    @Test(arguments: ["archivé", "répondu", "supprimé", "nouveau"])
    func hearsWhatHappenedElsewhere(_ what: String) async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (transport, url, me) = (Flaky(), folder.appending(path: "boite.sqlite"), "camille@atelier-roche.example")
        await transport.demo.put("z1", "TZ", from: zoe, to: me, days: 200, ["INBOX", "CATEGORY_PERSONAL"], "Le devis")
        for i in 0..<40 { await transport.demo.put("f\(i)", "TF\(i)", from: "f\(i)@exemple.example", to: me, days: 0.1 + Double(i) / 100, ["INBOX", "CATEGORY_PERSONAL"]) }
        let box = try await open(transport, library: Library(url: url))
        box.searchText = "devis"
        for _ in 0..<200 where row(box, Z) == nil { try await Task.sleep(for: .milliseconds(10)) }
        try box.plan(row(box, Z), at: Date().addingTimeInterval(what == "nouveau" ? 9 * day : day))
        if what != "nouveau" { await later(box, 1.1) }
        #expect(box.reminders.first?.landed == (what != "nouveau"))
        await box.settle()
        box.stop()
        switch what {
        case "archivé": await transport.demo.shelve("z1")
        case "répondu": await transport.demo.put("z2", "TZ", from: me, to: zoe, days: -2, ["SENT"], "Je m'en occupe")
        case "supprimé": await transport.demo.erase("TZ")
        default: await transport.demo.put("z2", "TZ", from: zoe, to: me, days: 0, ["INBOX", "UNREAD", "CATEGORY_PERSONAL"], "Finalement non")
        }
        let next = Mailbox(me: try await box.api.me(), api: GmailAPI(transport: transport, pace: Pace(unlimited: true)), library: Library(url: url), preferences: box.preferences)
        next.clock = { Date().addingTimeInterval(1.2 * day) }
        await next.restore()
        await next.start()
        try await quiet(next)
        if what == "nouveau" { #expect(next.pendingTodos.count == 1 && row(next, Z) != nil) } else { #expect(next.reminders.isEmpty, "\(what)") }
        // Répondre ne dit pas que c'est fait : la tâche le demande.
        #expect(next.openTodos.count == (what == "répondu" || what == "nouveau" ? 1 : 0), "\(what)")
        next.stop()
    }

    /// Revenu sans réseau alors qu'on l'avait archivé ailleurs : dès que Gmail répond, il revient pour de bon.
    @Test func landsAgainOnceOnline() async throws {
        let transport = Flaky()
        await transport.demo.put("z1", "TZ", from: zoe, to: "camille@atelier-roche.example", days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Le devis")
        let box = try await open(transport)
        try await quiet(box)
        try box.plan(row(box, Z), at: Date().addingTimeInterval(day), archives: false)
        box.areRemindersRead = false
        await transport.demo.shelve("z1")
        transport.isCut = true
        await later(box, 1.1)
        #expect(row(box, Z) != nil && box.reminders.first?.landed == true)
        transport.isCut = false
        await box.sync()
        await box.settle()
        #expect(row(box, Z) != nil && box.reminders.first?.landed == true)
        #expect(await transport.demo.kept()["z1"]?.contains("INBOX") == true)
    }

    /// En revenir un peut en retirer un autre : chacun garde le sien.
    @Test func landsTheRightOne() async throws {
        let (box, server) = try await plain { s, me in await s.put("a2", "TA", from: me, to: ana, days: 1, ["SENT"], "Peux-tu m'envoyer le devis ?") }
        box.archive(try #require(row(box, Z)).threads)
        await box.settle()
        try box.plan(row(box, A), at: Date().addingTimeInterval(9 * day), unlessAnswered: true)
        box.setView(Folder.archive.rawValue)
        try await quiet(box)
        try box.plan(row(box, Z), at: Date().addingTimeInterval(day))
        #expect(box.reminders.map(\.threads) == [["TA"], ["TZ"]])
        // Ana a répondu, et l'écran ne le sait pas encore : c'est le retour de Zoé qui le fera voir.
        await server.put("a3", "TA", from: ana, to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Le voilà")
        box.summaries["TA"] = try await box.api.summaries(["TA"], priority: .reading).first
        await later(box, 1.1)
        #expect(box.reminders.map(\.threads) == [["TZ"]] && box.reminders[0].landed)
    }

    /// Une même personne, deux e-mails revenus : ouvrir la discussion les a vus tous les deux.
    @Test func seesThemAll() async throws {
        let (box, _) = try await plain { s, me in await s.put("z2", "TZ2", from: zoe, to: me, days: 2, ["INBOX", "CATEGORY_PERSONAL"], "Autre chose") }
        let zed = try #require(row(box, Z)), threads = zed.threads
        #expect(threads.count == 2)
        for thread in threads { try box.plan(zed, at: Date().addingTimeInterval(day), message: thread.messages.last) }
        #expect(box.pendingTodos.count == 2)
        box.isActive = false
        await later(box, 1.1)
        box.open(Z)
        #expect(box.reminders.allSatisfy { !$0.seen })
        // Revenir devant suffit, sans rouvrir.
        box.isActive = true
        #expect(box.reminders.count == 2 && box.reminders.allSatisfy(\.seen))
    }

    /// Deux sujets avec la même personne : dater l'un laisse l'autre, et la tâche retrouve le sien.
    @Test func changesTheRightOne() async throws {
        let (box, _) = try await plain { s, me in await s.put("z2", "TZ2", from: zoe, to: me, days: 0.2, ["INBOX", "CATEGORY_PERSONAL"], "Autre chose") }
        let zed = try #require(row(box, Z)), todo = try box.plan(zed, at: Date().addingTimeInterval(day), message: zed.threads.first { $0.id == "TZ" }?.messages.last)
        #expect(row(box, Z).map { box.draftTodo($0).threads.map(\.id) } == ["TZ2"])
        box.setView(Folder.contacts.rawValue)
        try await quiet(box)
        box.open(Z)
        try await wait("échange ouvert") { box.current?.threads.count == 2 }
        #expect(box.todos(of: try #require(box.current)).map(\.id) == [todo.id])
        #expect(box.savedTodo(todo)?.threads.map(\.id) == ["TZ"])
    }
}

@MainActor @Suite struct HomeTests {
    private func home(_ fill: (DemoServer, String) async throws -> Void) async throws -> (box: Mailbox, server: DemoServer) {
        let (box, server) = try await mailbox(fill)
        try await quiet(box)
        box.lookHome(true)
        for _ in 0..<600 where !box.home.isReady { try await Task.sleep(for: .milliseconds(5)) }
        await box.settle()
        #expect(box.home.isReady)
        return (box, server)
    }

    private func asked() async throws -> Mailbox {
        let (box, _) = try await home { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 0.02, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?")
            await s.put("a1", "TA", from: ana, to: me, days: 0.01, ["INBOX", "CATEGORY_PERSONAL"], "Tu viens samedi ?")
        }
        box.goHome()
        return box
    }

    /// Ce qu'on ouvre depuis l'accueil s'y referme, et la touche suivante suit son ordre à lui.
    @Test func opensOverHome() async throws {
        let box = try await asked()
        #expect(box.isHome && box.title == "Aujourd’hui" && box.openKey == nil)
        let order = box.home.keys
        #expect(order.count > 2 && order.contains(Z) && order.contains(A))
        box.step(1)
        #expect(box.openKey == order[0])
        box.step(1)
        #expect(box.openKey == order[1] && box.isHome)
        box.open(Z)
        box.dismiss(box.selected, .archive)
        // L'accueil montre ce qui reste, au lieu d'ouvrir la suivante d'Inbox.
        #expect(box.isHome && box.openKey == nil && !box.home.answers.contains { $0.id == Z })
        box.undoLast()
        #expect(box.isHome && box.home.answers.contains { $0.id == Z })
    }

    /// La fenêtre devient étroite : l'accueil se redessine ailleurs, puis l'ancien s'en va. Il doit continuer à se remplir.
    @Test func survivesAChangeOfShape() async throws {
        let box = try await asked()
        box.lookHome(true)
        box.lookHome(false)
        #expect(box.showsHome)
        box.dismiss([try #require(box.home.answers.first { $0.id == Z }).conversation], .archive)
        #expect(!box.home.answers.contains { $0.id == Z })
        box.lookHome(false)
        #expect(!box.showsHome)
        box.lookHome(false)
        box.lookHome(true)
        #expect(box.showsHome)
    }

    /// E sur une ligne de l'accueil : seul l'e-mail montré est archivé, et il n'attend plus, même si la discussion a un autre sujet dans Inbox.
    @Test func archivesTheShownQuestion() async throws {
        let (box, server) = try await home { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 0.02, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?")
            await s.put("z2", "TY", from: zoe, to: me, days: 0.03, ["INBOX", "CATEGORY_PERSONAL"], "Les photos du chantier.")
        }
        box.goHome()
        func inbox(_ id: String) async -> Bool { await server.kept()[id]?.contains("INBOX") == true }
        let item = try #require(box.home.answers.first { $0.message.id == "z1" })
        #expect(box.isInInbox(item))
        box.dismiss(item, .archive)
        #expect(box.notice?.text == "Archivé : \(item.conversation.title)" && box.isHome && box.openKey == nil && !box.home.answers.contains { $0.id == Z })
        await box.settle()
        #expect(await !inbox("z1"))
        #expect(await inbox("z2"))
        box.undoLast()
        #expect(box.home.answers.contains { $0.message.id == "z1" })
        await box.settle()
        #expect(await inbox("z1"))

        // À la corbeille, puis de retour.
        box.dismiss(item, .trash)
        #expect(box.notice?.text == "Mis à la corbeille : \(item.conversation.title)" && !box.home.answers.contains { $0.message.id == "z1" })
        box.undoLast()
        await box.settle()
        #expect(box.home.answers.contains { $0.message.id == "z1" })
        #expect(await inbox("z1"))

        // Lu, puis non lu : elle attend toujours ma réponse.
        box.markUnread(item)
        await box.settle()
        #expect(await server.kept()["z1"]?.contains("UNREAD") == true)
        box.toggleRead(item)
        await box.settle()
        #expect(await server.kept()["z1"]?.contains("UNREAD") != true)
        #expect(box.home.answers.contains { $0.message.id == "z1" })
    }

    /// Déjà sortie d'Inbox, elle n'a plus rien à archiver : le même geste la retire d'ici.
    @Test func archivingWhatLeftInboxHidesIt() async throws {
        let (box, _) = try await home { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 0.02, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?")
        }
        box.goHome()
        let item = try #require(box.home.answers.first { $0.message.id == "z1" })
        box.archive(item.threads)
        #expect(!box.isInInbox(item))
        box.dismiss(item, .archive)
        #expect(box.notice?.text == "Retiré de l’accueil" && box.preferences.settled[box.me.email]?["z1"] != nil)
        box.undoLast()
        #expect(box.preferences.settled[box.me.email]?["z1"] == nil)
    }

    /// Une ligne visée sans l'ouvrir : l'e-mail ouvert reste ouvert, et le message dit de qui était l'autre.
    @Test func namesTheOneNotOpened() async throws {
        let box = try await asked()
        box.setView("INBOX")
        box.open(A)
        let other = try #require(box.shown.first { $0.key == Z })
        box.dismiss([other], .archive, named: true)
        #expect(box.openKey == A && box.notice?.text == "Archivé : \(other.title)" && !box.shown.contains { $0.key == Z })
    }

    /// Ce qui reviendra un autre jour n'est pas réglé : il garde son « non lu ». Sans date, l'archiver le rend lu.
    @Test func whatComesBackStaysUnread() async throws {
        let (box, server) = try await home { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 0.02, ["INBOX", "CATEGORY_PERSONAL", "UNREAD"], "Peux-tu m'envoyer le plan ?")
            await s.put("t1", "TT", from: "tom@exemple.example", to: me, days: 0.03, ["INBOX", "CATEGORY_PERSONAL", "UNREAD"], "Peux-tu relire le devis ?")
        }
        box.setView("INBOX")
        func row(_ key: String) throws -> Conversation { try #require(box.shown.first { $0.key == key }) }
        func labels(_ id: String) async -> Set<String> { (await server.kept()[id] ?? []).intersection(["INBOX", "UNREAD"]) }
        box.addTodo(box.draftTodo(try row(Z)), title: "Envoyer le plan", due: box.clock().addingTimeInterval(3 * 86_400))
        await box.settle()
        #expect(await labels("z1") == ["UNREAD"])
        // Une date qui arrive plus tard ne le range pas parmi les oubliés.
        #expect(try #require(await box.unreadArchives()).contains("z1") == false)
        box.addTodo(box.draftTodo(try row("p:tom@exemple.example")), title: "Relire le devis", due: nil)
        await box.settle()
        #expect(await labels("t1") == [])
        box.undoLast()
        await box.settle()
        #expect(await labels("t1") == ["INBOX", "UNREAD"])
    }

    /// Mise de côté, une question ne se compte plus parmi celles qui attendent. Annuler la rend.
    @Test func hidesWhatIsPlanned() async throws {
        let box = try await asked()
        try box.plan(try #require(box.home.answers.first { $0.id == A }).conversation, at: box.clock().addingTimeInterval(86_400))
        #expect(!box.home.answers.contains { $0.id == A } && !box.home.keys.contains(A))
        box.undoLast()
        #expect(box.home.answers.contains { $0.id == A })
    }

    @Test func leavesHome() async throws {
        let box = try await asked()
        box.setView("INBOX")
        #expect(!box.isHome && box.title == "Inbox" && !box.shown.isEmpty)
        box.goHome()
        box.reveal(Z)
        #expect(!box.isHome && box.openKey == Z)
        box.goHome()
        #expect(box.isHome && box.openKey == nil)
        box.filter(Criteria().with { $0.unread = true })
        #expect(!box.isHome)
        box.goHome()
        #expect(box.isHome && box.criteria.isEmpty)
        box.searchText = "plan"
        #expect(!box.isHome)
        box.setView("ARCHIVE")
        box.goHome()
        #expect(box.isHome && box.view == "INBOX" && box.searchText.isEmpty)
    }

    /// Une tâche tirée d'une newsletter s'ouvre par-dessus l'accueil, et ne laisse pas sa catégorie derrière elle.
    @Test func opensAnything() async throws {
        let (box, _) = try await home { s, me in await s.put("n1", "TN", from: "news@lettre.example", to: me, days: 0.01, ["INBOX", "CATEGORY_PROMOTIONS"], "Offre valable jusqu'à lundi.") }
        box.setView("INBOX", .news)
        let row = try #require(box.shown.first { $0.threads.contains { $0.id == "TN" } })
        box.goHome()
        box.addTodo(box.draftTodo(row), title: "Commander", due: nil)
        await box.settle()
        box.open(try #require(box.openTodos.first))
        for _ in 0..<200 where box.current == nil { try await Task.sleep(for: .milliseconds(5)) }
        #expect(box.isHome && box.current?.threads.contains { $0.id == "TN" } == true)
        box.close()
        #expect(box.isHome && box.shelf == .people)
    }

    /// Parti de l'accueil, ou fini, le tri y ramène. Quitté en route depuis Inbox, il y laisse la discussion ouverte.
    @Test func sortingComesBackWhereItBegan() async throws {
        let box = try await asked()
        box.startSorting()
        #expect(!box.isHome && box.sorting != nil)
        box.passSorting()
        box.stopSorting()
        #expect(box.isHome && box.openKey == nil)
        box.setView("INBOX")
        box.startSorting()
        let first = box.openKey
        box.stopSorting()
        #expect(!box.isHome && first != nil && box.openKey == first)
        box.startSorting()
        while box.sorting?.at != nil { box.passSorting() }
        #expect(box.sorting != nil)
        box.stopSorting()
        #expect(box.isHome && box.sorting == nil)
    }

    /// Le bouton du tri compte ce que le tri montrerait, où qu'on soit.
    @Test func countsWhatIsLeftToSort() async throws {
        let box = try await asked()
        box.lookHome(false)
        box.split(true)
        box.setView("INBOX")
        let all = box.shown.count
        #expect(box.toSort.isReady && box.toSort.count == all && all > 2)
        box.dismiss([try #require(box.shown.first { $0.key == Z })], .archive)
        #expect(box.toSort.count == all - 1)
        await box.settle()
        box.setView("ARCHIVE")
        try await quiet(box)
        #expect(box.toSort.count == all - 1)
        try box.plan(box.conversations.first { $0.key == Z }, at: Date().addingTimeInterval(86_400))
        #expect(box.toSort.count == all - 1)
        box.split(false)
        box.setView("INBOX")
        try await quiet(box)
        #expect(box.toSort.count == box.shown.count && box.toSort.count > all - 1)
    }

    /// La demande peut être suivie d'un « Merci ! » : c'est elle qu'on montre.
    @Test func showsWhatIsAsked() async throws {
        let (box, server) = try await home { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?")
            await s.put("z2", "TZ", from: zoe, to: me, days: 0.9, ["INBOX", "CATEGORY_PERSONAL"], "Merci !")
            await s.put("a1", "TA", from: ana, to: me, days: 1, ["INBOX", "CATEGORY_PERSONAL"], "C'est bien reçu, bonne soirée.")
        }
        #expect(box.home.answers.first { $0.id == Z }?.text == "Peux-tu m'envoyer le plan ?")
        #expect(!box.home.answers.contains { $0.id == A })
        await server.put("z3", "TZ", from: box.me.email, to: zoe, days: 0, ["SENT"], "Le voici")
        await box.sync()
        await box.settle()
        #expect(!box.home.answers.contains { $0.id == Z })
    }

    /// Mes messages envoyés, déjà connus de ce Mac.
    private func sent(_ box: Mailbox, _ thread: String = "TZ") async throws -> Conversation {
        box.setView("SENT")
        try await quiet(box)
        return try #require(box.subject(of: [thread]))
    }

    /// Une question restée sans réponse ne se relance pas toute seule : seulement si j'ai demandé à la suivre.
    @Test func chasesOnlyWhatIFollow() async throws {
        let (box, _) = try await home { s, me in
            await s.put("z1", "TZ", from: me, to: zoe, days: 4, ["SENT"], "Peux-tu m'envoyer le devis ?")
            await s.put("a1", "TA", from: me, to: ana, days: 5, ["SENT"], "Peux-tu m'envoyer le devis ?")
        }
        let row = try await sent(box)
        #expect(box.home.chases.isEmpty)
        try box.plan(row, at: Date().addingTimeInterval(day), unlessAnswered: true)
        #expect(box.home.chases.isEmpty && box.urgentTodos.map(\.thread) == ["TZ"])
        box.clock = { Date().addingTimeInterval(1.1 * day) }
        await box.landReminders()
        #expect(box.home.chases.map(\.id) == [Z] && box.dueTodos.map(\.thread) == ["TZ"] && box.urgentTodos.isEmpty)
        // Une tâche ordinaire du même jour ne passe pas pour une relance.
        try box.plan(try await sent(box, "TA"), at: box.clock().addingTimeInterval(day))
        box.clock = { Date().addingTimeInterval(2.2 * day) }
        await box.landReminders()
        #expect(box.home.chases.map(\.id) == [Z] && box.urgentTodos.map(\.thread) == ["TA"])
    }

    /// Répondre sans ouvrir la discussion : dans le sujet de la question, à tous ceux qui la lisaient, et sans revenir tant que c'est en route.
    @Test func answersFromHome() async throws {
        let (box, _) = try await home { s, me in
            await s.put("z1", "TZ", from: zoe, to: "\(me), \(ana)", days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Tout est prêt. Peux-tu m'envoyer le plan ?")
            await s.put("b1", "TB", from: "bob@exemple.example", to: me, days: 2, ["INBOX", "CATEGORY_PERSONAL"], "Tu viens samedi ?")
        }
        box.preferences.undoSeconds = 30
        let item = try #require(box.home.answers.first { $0.message.id == "z1" }), left = box.home.answers.count
        let question = try #require(await box.question(item))
        #expect(question.parts.map(\.text) == ["Tout est prêt. ", "Peux-tu m'envoyer le plan ?"] && question.parts.last?.hit == true && question.detour.isEmpty)
        #expect(Set(question.readers.map(\.email)) == ["zoe@exemple.example", "ana@exemple.example"])
        // Rien d'écrit : rien ne part.
        await box.answer(item)
        #expect(box.outbox.isEmpty)
        box.setReplyText("Le voici.", item.id)
        await box.answer(item)
        #expect(box.outbox.first?.input.replyToId == "z1" && box.outbox.first?.input.text == "Le voici." && box.openKey == nil && box.replyText(item.id).isEmpty)
        #expect(Set((box.outbox[0].input.to + box.outbox[0].input.cc).map(\.email)) == ["zoe@exemple.example", "ana@exemple.example"])
        #expect(!box.home.answers.contains { $0.id == item.id } && box.home.answers.count == left - 1)
        // « Annuler » : la question revient, avec ce qu'on avait écrit, et se finit toujours d'ici.
        box.undoLast()
        #expect(box.outbox.isEmpty && box.home.answers.contains { $0.id == item.id } && box.replyText(item.id) == "Le voici." && !box.isBegunElsewhere(item))
        #expect(box.givenBack == [item.id])
        await box.answer(item)
        box.sendNow(try #require(box.outbox.first?.id))
        try await wait("envoyé") { box.outbox.isEmpty }
        #expect(!box.home.answers.contains { $0.id == item.id })
        box.undoLast()
        #expect(box.notice?.text == "Ta réponse était déjà partie." && box.outbox.isEmpty && box.givenBack.count == 1)
    }

    /// Sa réponse recopie mon message, avec ou sans marque : l'Accueil montre ses mots, jamais les miens. Sans question d'elle, rien ne m'attend.
    @Test(arguments: [("Deux pots de blanc, ça te va ?", true), ("Deux pots de blanc suffiront.", false)])
    func neverQuotesMeBack(_ hers: String, _ waits: Bool) async throws {
        let mine = "Bonjour Zoé, je passe au magasin ce soir pour la peinture. Dis-moi combien de pots il te faut. Camille"
        let logos = String(repeating: "<img src=\"https://x.fr/a.png\">", count: 5)
        for html in [nil, "<p>\(hers)</p>\(logos)<div class=\"gmail_quote\"><blockquote>\(mine)</blockquote></div>"] {
            let (box, _) = try await home { s, me in
                await s.put("z0", "TZ", from: me, to: zoe, days: 2, ["SENT"], mine)
                await s.put("z1", "TZ", from: zoe, to: me, days: 1, ["INBOX", "CATEGORY_PERSONAL"], "\(hers)\n\n\(mine)", html: html)
            }
            let item = box.home.answers.first { $0.id == Z }
            #expect((item != nil) == waits)
            guard let item else { continue }
            let question = try #require(await box.question(item))
            #expect(item.text == hers && question.parts.map(\.text) == [hers])
        }
    }

    /// Un fichier joint dans la discussion ne se voit pas d'ici : la réponse s'y termine.
    @Test func leavesElaborateRepliesAlone() async throws {
        let (box, _) = try await home { s, me in await s.put("z1", "TZ", from: zoe, to: me, days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?") }
        let item = try #require(box.home.answers.first { $0.id == Z })
        box.addFiles([LocalFile(name: "plan.txt", mime: "text/plain", data: Data("a".utf8))], Z)
        box.setReplyText("Le voici.", Z)
        #expect(box.isBegunElsewhere(item))
        await box.answer(item)
        #expect(box.outbox.isEmpty && box.replyText(Z) == "Le voici.")
    }

    /// « C'est bon » écarte ce message-là, pas les suivants.
    @Test func settles() async throws {
        let (box, server) = try await home { s, me in await s.put("z1", "TZ", from: zoe, to: me, days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le plan ?") }
        let item = try #require(box.home.answers.first { $0.id == Z })
        box.settle(item)
        #expect(!box.home.answers.contains { $0.id == Z })
        box.undoLast()
        #expect(box.home.answers.contains { $0.id == Z })
        box.settle(item)
        await server.put("z2", "TZ", from: zoe, to: box.me.email, days: 0, ["INBOX", "UNREAD", "CATEGORY_PERSONAL"], "Et les photos, tu les as ?")
        await box.sync()
        for _ in 0..<300 where !box.home.answers.contains(where: { $0.id == Z }) { try await Task.sleep(for: .milliseconds(5)) }
        #expect(box.home.answers.first { $0.id == Z }?.text == "Et les photos, tu les as ?")
    }

    /// « C'est fait » vaut aussi pour la question : elle ne reparaît pas sous un autre titre. Annuler remet tout.
    @Test func doneIsDone() async throws {
        let (box, _) = try await home { s, me in await s.put("z1", "TZ", from: me, to: zoe, days: 5, ["SENT"], "Peux-tu m'envoyer le devis ?") }
        try box.plan(try await sent(box), at: Date().addingTimeInterval(day), unlessAnswered: true)
        box.clock = { Date().addingTimeInterval(1.1 * day) }
        await box.landReminders()
        #expect(box.home.chases.map(\.id) == [Z])
        box.check(try #require(box.dueTodos.first))
        #expect(box.dueTodos.isEmpty && box.home.chases.isEmpty)
        box.undoLast()
        #expect(box.dueTodos.map(\.thread) == ["TZ"] && box.home.chases.map(\.id) == [Z])
    }

    /// Une relance posée d'ici n'emporte que la question, pas les vieux sujets archivés avec la même personne.
    @Test func takesOnlyTheQuestion() async throws {
        let (box, server) = try await home { s, me in
            await s.put("z1", "TZ", from: me, to: zoe, days: 5, ["SENT"], "Peux-tu m'envoyer le devis ?")
            await s.put("z0", "TZ0", from: me, to: zoe, days: 9, ["SENT"], "Les photos sont en ligne.")
        }
        let row = try await sent(box)
        try box.plan(row, at: Date().addingTimeInterval(day), unlessAnswered: true, message: row.last)
        #expect(box.home.chases.isEmpty)
        box.clock = { Date().addingTimeInterval(1.1 * day) }
        await box.landReminders()
        #expect(box.home.chases.first?.threads.map(\.id) == ["TZ"])
        await box.settle()
        let kept = await server.kept()
        #expect(kept["z1"]?.contains("INBOX") == true && kept["z0"]?.contains("INBOX") == false)
    }

    /// Gmail muet : l'accueil ne dit pas que tout va bien, et se complète dès son retour.
    @Test func claimsNothingWhenCut() async throws {
        let transport = Flaky()
        await transport.demo.put("z1", "TZ", from: zoe, to: "camille@atelier-roche.example", days: 0.02, ["INBOX", "CATEGORY_PERSONAL"], "Peux-tu m'envoyer le devis ?")
        let box = try await open(transport)
        try await quiet(box)
        transport.isCut = true
        box.lookHome(true)
        try await wait("échec dit") { box.home.isCut }
        #expect(!box.home.isReady)
        transport.isCut = false
        box.reloadFailed()
        try await wait("lu") { box.home.isReady }
        #expect(!box.home.isCut && box.home.answers.contains { $0.id == Z })
    }
}
