import Foundation
import Testing
@testable import PliKit

private var calendar: Calendar { var one = Calendar(identifier: .gregorian); one.timeZone = TimeZone(identifier: "Europe/Paris")!; return one }
private func at(_ day: Int, _ hour: Int = 10, month: Int = 12, year: Int = 2026) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }

@Suite struct TodoRulesTests {
    @Test(arguments: [
        ("Je te laisse m'envoyer la facture du solde ?", "Envoyer la facture du solde"),
        ("Tu peux m’envoyer le plan corrigé avant jeudi ?", "Envoyer le plan corrigé avant jeudi"),
        ("Salut Camille, est-ce que tu pourrais aussi relire mon texte stp ?", "Relire son texte"),
        ("Merci de me retourner le devis signé.", "Retourner le devis signé"),
        ("Merci de bien vouloir confirmer votre présence.", "Confirmer votre présence"),
        ("Dis-moi si ça te va.", "Dire à Karim si ça me va"),
        ("Dis moi si ça te va", "Dire à Karim si ça me va"),
        ("Envoie-moi ta carte d'identité, s'il te plaît !", "Envoyer ma carte d'identité"),
        ("Rappelle-moi quand tu peux.", "Rappeler Karim"),
        ("Pouvez-vous me rappeler demain matin ?", "Rappeler Karim demain matin"),
        ("Tiens-moi au courant.", "Tenir Karim au courant"),
        ("Tu m'envoies les photos ?", "Envoyer les photos"),
        ("N'oublie pas de prendre ta doudoune !", "Prendre ma doudoune"),
        ("Merci de vous connecter à votre espace.", "Me connecter à votre espace"),
        ("Pense à me les renvoyer.", "Les renvoyer"),
        ("Tu peux passer chez moi ce soir ?", "Passer chez Karim ce soir"),
        ("Could you send me your invoice?", "Send my invoice"),
        // Ce qu'on ne sait pas tourner sans se tromper reste dans ses mots.
        ("On dit mardi à 14 h. Et toi ?", "Répondre à Karim : « On dit mardi à 14 h. Et toi ? »"),
        ("Tu peux me dire quand tu arrives ?", "Répondre à Karim : « Tu peux me dire quand tu arrives ? »"),
        ("Il nous faut notre accord avant lundi.", "Répondre à Karim : « Il nous faut notre accord avant lundi. »"),
        ("On peut se voir mardi ?", "Répondre à Karim : « On peut se voir mardi ? »"),
    ])
    func turnsTheAskAround(_ ask: String, _ wanted: String) { #expect(TodoTitle.suggest(ask, who: "Karim", subject: "Refonte") == wanted) }

    @Test(arguments: [
        ("Appeler le plombier demain", "Appeler le plombier"), ("Payer le loyer aujourd’hui.", "Payer le loyer"), ("Voir Karim Lundi", "Voir Karim"), ("Courses après-demain", "Courses"), ("Appeler Ana demain matin", "Appeler Ana"),
        // Le jour fait partie de la phrase.
        ("Préparer la réunion de lundi", "Préparer la réunion de lundi"), ("Rendre le devis avant jeudi", "Rendre le devis avant jeudi"), ("Demain", "Demain"), ("Voir lundi ou mardi", "Voir lundi ou mardi"), ("Relire", "Relire"),
        ("Appeler Ana lundi 4 janvier", "Appeler Ana"),
        ("Finir le rapport d’ici vendredi", "Finir le rapport d’ici vendredi"), ("Annuler la séance du prochain lundi", "Annuler la séance du prochain lundi"), ("Relire le contrat du 3 mai demain", "Relire le contrat du 3 mai demain"),
    ]) func theDayLeavesTheTitle(_ said: String, _ wanted: String) { #expect(TodoPhrase(said, now: at(21, 12), calendar).title == wanted) }

    /// Écrit le lundi 21 à midi.
    @Test(arguments: [
        ("Appeler Karim demain à 14h", 22, 14, 0, "Appeler Karim", ["demain", "à 14h"]), ("Appeler Karim demain 14h30", 22, 14, 30, "Appeler Karim", ["demain", "14h30"]), ("Appeler Karim à 18 h", 21, 18, 0, "Appeler Karim", ["à 18 h"]),
        ("Sortir les poubelles à 9h", 22, 9, 0, "Sortir les poubelles", ["à 9h"]), ("Appeler Ana demain soir", 22, 18, 0, "Appeler Ana", ["demain soir"]), ("Appeler maman ce soir", 21, 18, 0, "Appeler maman", ["ce soir"]),
        ("Demain, rendre les livres", 22, 9, 0, "Rendre les livres", ["Demain"]), ("Déjeuner jeudi à midi", 24, 12, 0, "Déjeuner", ["jeudi", "à midi"]), ("Vers 16:45 jeudi rappeler Zoé", 24, 16, 45, "Rappeler Zoé", ["Vers 16:45", "jeudi"]),
        ("Confirmer le RDV du 5 janvier à 9h30 avec Ana", 36, 9, 30, "Confirmer le RDV du 5 janvier à 9h30 avec Ana", ["5 janvier", "à 9h30"]), ("Préparer la réunion de lundi à 14h", 28, 14, 0, "Préparer la réunion de lundi à 14h", ["lundi", "à 14h"]),
        ("Préparer la réunion dans 4 jours", 25, 9, 0, "Préparer la réunion", ["dans 4 jours"]), ("Rappeler Ana dans une semaine à 14h", 28, 14, 0, "Rappeler Ana", ["dans une semaine", "à 14h"]), ("Renouveler l’assurance d’ici un mois", 52, 9, 0, "Renouveler l’assurance", ["d’ici un mois"]),
        ("Dîner demain soir à 8h", 22, 20, 0, "Dîner", ["demain soir", "à 8h"]), ("Appeler Ana ce soir à 8h30", 21, 20, 30, "Appeler Ana", ["ce soir", "à 8h30"]), ("Goûter jeudi après-midi à 4h", 24, 16, 0, "Goûter", ["jeudi après-midi", "à 4h"]),
        ("Appeler Ana cet après-midi", 21, 14, 0, "Appeler Ana", ["cet après-midi"]), ("Goûter cet après-midi à 4h", 21, 16, 0, "Goûter", ["cet après-midi", "à 4h"]),
        ("Courir demain matin à 7h", 22, 7, 0, "Courir", ["demain matin", "à 7h"]), ("Louer un gîte à 2h de Paris demain", 22, 9, 0, "Louer un gîte à 2h de Paris", ["demain"]), ("Bloquer 3h demain", 22, 9, 0, "Bloquer 3h", ["demain"]), ("Lundi de Pentecôte à vérifier", 28, 9, 0, "Lundi de Pentecôte à vérifier", ["Lundi"]),
    ] as [(String, Int, Int, Int, String, [String])])
    func aPhraseSaysWhen(_ said: String, _ day: Int, _ hour: Int, _ minute: Int, _ title: String, _ marks: [String]) {
        let found = TodoPhrase(said, now: at(21, 12), calendar)
        let wanted = calendar.date(byAdding: .day, value: day - 1, to: at(1)).flatMap { calendar.date(bySettingHour: hour, minute: minute, second: 0, of: $0) }
        #expect(found.moment == wanted && found.title == title && found.marks.map { String(said[$0]) } == marks, "\(said) → \(found)")
    }
    /// Écrit tôt : « ce matin » et « ce midi » gardent leur heure. Trop tard, il reste la journée.
    @Test func partsOfToday() {
        #expect(TodoPhrase("Appeler Ana ce matin", now: at(21, 7), calendar).moment == at(21, 9))
        #expect(TodoPhrase("Appeler Ana ce midi", now: at(21, 7), calendar).moment == at(21, 12))
        #expect(TodoPhrase("Appeler Ana cet après-midi", now: at(21, 15), calendar).moment.map { $0 > at(21, 15) && calendar.isDate($0, inSameDayAs: at(21)) } == true)
    }
    @Test(arguments: ["Racheter du café", "Courir 2h", "Ouvert jusqu’à 18h", "Appeler à 25h", "Lire 24/7", "Répondre dans 2 jours ouvrés", "Venir dans le jour", "", "Aujourd’hui à 9h"])
    func aPhraseWithoutADate(_ said: String) { let found = TodoPhrase(said, now: at(21, 12), calendar); #expect(found.moment == nil && found.marks.isEmpty && found.title == said) }

    @Test func fallsBackOnTheSubject() {
        #expect(TodoTitle.suggest(nil, who: "Karim", subject: "Refonte du site") == "Refonte du site")
        #expect(TodoTitle.suggest("", who: "Karim", subject: "Sans objet") == "Répondre à Karim")
        let long = TodoTitle.suggest("Peux-tu relire " + String(repeating: "ce long document ", count: 20) + "?", who: "Karim", subject: "")
        #expect(long.count <= TodoTitle.longest + 1 && long.hasPrefix("Relire ce long") && long.hasSuffix("…"))
    }

    /// Le 21 décembre 2026 est un lundi.
    @Test(arguments: [
        ("Tu peux m'envoyer ça avant jeudi ?", 21, 24), ("Il me le faut pour demain", 21, 22), ("après-demain au plus tard", 21, 23), ("Réponds-moi ce soir", 21, 21),
        ("On se voit lundi ?", 21, 28), ("d'ici la fin de semaine", 21, 25), ("d'ici la fin de la semaine", 26, 32), ("à rendre fin du mois", 21, 31), ("avant le 30/12 si possible", 21, 30), ("pour le 1er janvier", 21, 32), ("lundi dernier délai", 21, 28), ("Suite à lundi dernier, réponds avant jeudi", 21, 24),
    ])
    func readsTheDay(_ text: String, _ sent: Int, _ wanted: Int) {
        let found = Due.find(text, sent: at(sent), now: at(sent, 12), calendar)
        #expect(found == calendar.date(byAdding: .day, value: wanted - 1, to: calendar.startOfDay(for: at(1))), "\(text) → \(String(describing: found))")
    }
    @Test func refusesDatesThatAreNot() {
        for text in ["Je suis joignable 24/7", "Il en manque 1/2", "Le 45/12 ou le 31/02", "Tous les lundis", "Voir la page 12", "Merci !", "Suite à notre appel de lundi dernier"] { #expect(Due.find(text, sent: at(21), now: at(21), calendar) == nil, "\(text)") }
        // Le prochain 29 février est l'année d'après.
        #expect(Due.find("le 29 février", sent: at(1, month: 6, year: 2027), now: at(1, month: 6, year: 2027), calendar) == calendar.startOfDay(for: at(29, month: 2, year: 2028)))
        // « Demain » d'il y a une semaine est passé.
        #expect(Due.find("pour demain", sent: at(14), now: at(21), calendar) == nil)
        #expect(Due.find("le 12 janvier", sent: at(21), now: at(21), calendar) == calendar.startOfDay(for: at(12, month: 1, year: 2027)))
    }
}

private let ana = "ana@exemple.example", A = "p:ana@exemple.example"

@MainActor private func has(_ server: DemoServer, _ id: String, _ label: String) async -> Bool { await server.kept()[id]?.contains(label) == true }

@MainActor @Suite struct TodoTests {
    @Test func anAskBecomesATaskAndLeavesTheInbox() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "a", from: ana, to: me, days: 2, ["INBOX"], "Tu peux m'envoyer le devis ?")
        }
        box.open(A)
        try await quiet(box)
        for _ in 0..<200 where box.bodies["a1"] == nil { try await Task.sleep(for: .milliseconds(5)) }
        let draft = box.draftTodo(try #require(box.current))
        #expect(draft.title == "Envoyer le devis" && draft.message.id == "a1" && !draft.isGuess)
        let after = box.shown.drop { $0.key != A }.dropFirst().first?.key
        let todo = try #require(box.addTodo(draft, title: draft.title, due: nil))
        try await quiet(box)
        #expect(box.openTodos.map(\.title) == ["Envoyer le devis"] && box.openTodos[0].message == "a1")
        #expect(await !has(server, "a1", "INBOX"))
        #expect(!box.shown.contains { $0.key == A })
        // On passe à la suivante, comme pour un archivage.
        #expect(box.openKey == after)
        box.undoLast()
        try await quiet(box)
        #expect(await has(server, "a1", "INBOX"))
        #expect(box.todos.isEmpty && box.shown.contains { $0.key == A })
        #expect(todo.done == nil)
    }

    /// Notée sans archiver : la tâche existe, l'e-mail ne bouge pas, et on reste où l'on est.
    @Test func savingCanLeaveTheMailWhereItIs() async throws {
        let (box, server) = try await mailbox { server, me in await server.put("a1", "a", from: ana, to: me, days: 2, ["INBOX"], "Tu peux m'envoyer le devis ?") }
        box.open(A)
        try await quiet(box)
        let draft = box.draftTodo(try #require(box.current))
        #expect(!box.isArchived(draft))
        let todo = try #require(box.addTodo(draft, title: "Envoyer le devis", due: nil, archives: false))
        try await quiet(box)
        #expect(box.openTodos.map(\.title) == ["Envoyer le devis"] && box.notice?.text == "Ajouté à ta liste")
        #expect(await has(server, "a1", "INBOX"))
        #expect(box.openKey == A && box.shown.contains { $0.key == A })
        // Rouverte, elle sait encore où est son e-mail : on peut l'archiver après coup.
        let again = try #require(box.savedTodo(todo))
        #expect(again.title == "Envoyer le devis" && again.message.id == "a1" && again.threads.contains(where: \.inInbox))
        box.addTodo(again, title: "Envoyer le devis signé", due: at(3), archives: false)
        #expect(box.todos.map(\.id) == [todo.id] && box.todos[0].title == "Envoyer le devis signé" && box.notice?.text == "Tâche enregistrée")
        box.undoLast()
        #expect(box.todos == [todo])
        box.addTodo(again, title: "Envoyer le devis", due: nil)
        try await quiet(box)
        #expect(await !has(server, "a1", "INBOX"))
        #expect(box.todos.map(\.id) == [todo.id])
        #expect(box.isArchived(try #require(box.savedTodo(todo))))
        box.undoLast()
        try await quiet(box)
        #expect(await has(server, "a1", "INBOX"))
        #expect(box.todos == [todo])
    }

    /// Depuis la liste « À faire », archiver l'e-mail ne fait pas sauter à une autre discussion.
    @Test func archivingFromTheListStaysOnTheTask() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "a", from: ana, to: me, days: 2, ["INBOX"], "Tu peux m'envoyer le devis ?")
            await server.put("b1", "b", from: "bob@exemple.example", to: me, days: 3, ["INBOX"], "Peux-tu relire le contrat ?")
        }
        for name in ["p:bob@exemple.example", A] {
            box.open(name)
            try await quiet(box)
            box.addTodo(box.draftTodo(try #require(box.current)), title: name, due: nil, archives: false)
        }
        box.setView(Folder.todos.rawValue)
        try await quiet(box)
        let todo = try #require(box.openTodos.first { $0.message == "a1" })
        box.open(todo)
        for _ in 0..<200 where box.openKey != A { try await Task.sleep(for: .milliseconds(5)) }
        box.addTodo(try #require(box.savedTodo(todo)), title: todo.title, due: nil)
        try await quiet(box)
        #expect(await !has(server, "a1", "INBOX"))
        #expect(box.openKey == A && box.pickedTodo == todo.id)
    }

    @Test func addingItTwiceOnlyUpdatesIt() async throws {
        let (box, server) = try await mailbox { server, me in await server.put("a1", "a", from: ana, to: me, days: 2, ["INBOX"], "Peux-tu appeler la mairie ?") }
        box.open(A)
        try await quiet(box)
        let row = try #require(box.current)
        let first = try #require(box.addTodo(box.draftTodo(row), title: "Appeler", due: nil))
        box.change(threads: row.threads, add: ["INBOX"])
        box.addTodo(box.draftTodo(row), title: "Appeler la mairie", due: at(3))
        try await quiet(box)
        #expect(box.todos.map(\.id) == [first.id] && box.todos[0].title == "Appeler la mairie")
        #expect(await !has(server, "a1", "INBOX"))
        box.undoLast()
        #expect(box.todos.map(\.title) == ["Appeler"])
        try await quiet(box)
        #expect(await has(server, "a1", "INBOX"))
    }

    @Test func aBubbleOnlyTakesItsOwnSubject() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "a", from: ana, to: me, days: 5, ["INBOX"], "Peux-tu relire le contrat ?")
            await server.put("c1", "c", from: ana, to: me, days: 1, ["INBOX"], "Voici les photos.")
        }
        box.open(A)
        try await quiet(box)
        let conversation = try #require(box.current)
        let first = try #require(conversation.threads.flatMap(\.messages).first { $0.id == "a1" })
        let draft = box.draftTodo(conversation, message: first)
        #expect(draft.title == "Relire le contrat" && draft.threads.map(\.id) == ["a"])
        box.addTodo(draft, title: draft.title, due: nil)
        try await quiet(box)
        #expect(await !has(server, "a1", "INBOX"))
        #expect(await has(server, "c1", "INBOX"))
        #expect(box.openKey == A)
        let now = try #require(box.current)
        #expect(box.todos(of: now).count == 1)
    }

    @Test func checksChangesAndRemoves() async throws {
        let (box, _) = try await mailbox { server, me in await server.put("a1", "a", from: ana, to: me, days: 2, ["INBOX"], "Peux-tu appeler la mairie ?") }
        box.open(A)
        try await quiet(box)
        let row = try #require(box.current)
        let todo = try #require(box.addTodo(box.draftTodo(row), title: "  Appeler la mairie ", due: at(3)))
        #expect(todo.title == "Appeler la mairie" && todo.due == Calendar.current.startOfDay(for: at(3)))
        box.check(todo)
        #expect(box.openTodos.isEmpty && box.doneTodos.count == 1)
        box.undoLast()
        #expect(box.openTodos.count == 1)
        box.change(todo, title: "", due: nil)
        #expect(box.openTodos[0].title == "Appeler la mairie" && box.openTodos[0].due == nil)
        box.remove(todo)
        #expect(box.todos.isEmpty)
        box.undoLast()
        #expect(box.openTodos.count == 1)
        // Un mois après, ce qui est fait s'efface tout seul.
        box.check(todo)
        box.clock = { Date().addingTimeInterval(31 * 86_400) }
        box.tidyTodos()
        #expect(box.todos.isEmpty)
    }

    @Test func noticesMyAnswer() async throws {
        let (box, server) = try await mailbox { server, me in await server.put("a1", "a", from: ana, to: me, days: 2, ["INBOX"], "Peux-tu envoyer le devis ?") }
        box.open(A)
        try await quiet(box)
        let row = try #require(box.current)
        let todo = try #require(box.addTodo(box.draftTodo(row), title: "Envoyer le devis", due: nil))
        #expect(!box.isAnswered(todo))
        await server.put("a2", "a", from: box.me.email, to: ana, days: -0.001, ["SENT"], "Le voici.")
        await box.sync()
        try await quiet(box)
        #expect(box.isAnswered(todo))
        #expect(await box.place(of: todo.thread) == A)
    }

    @Test func sortsWhatPressesFirst() async throws {
        let (box, _) = try await mailbox { server, me in for i in 0..<4 { await server.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: Double(i), ["INBOX"], "Peux-tu relire ?") } }
        let now = Date()
        for (i, due) in [nil, now.addingTimeInterval(3 * 86_400), now.addingTimeInterval(-2 * 86_400), nil].enumerated() {
            box.clock = { now.addingTimeInterval(Double(i)) }
            let row = try #require(box.shown.first { $0.key == "p:p\(i)@exemple.example" })
            box.addTodo(box.draftTodo(row), title: "\(i)", due: due)
        }
        #expect(box.openTodos.map(\.title) == ["2", "3", "0", "1"])
        // L’accueil montre les échéances, puis complète avec ce qui n’en a pas.
        #expect(box.urgentTodos.map(\.title) == ["2", "1", "3"])
        #expect(box.isLate(box.openTodos[0]) && !box.isLate(box.openTodos[1]) && box.laterTodos.map(\.title) == ["1"])
    }

    /// Une tâche pour ce soir n'est pas « plus tard », et la liste ne dit jamais « rien » au-dessus d'une tâche.
    @Test func groupsByDay() async throws {
        let (box, _) = try await mailbox { server, me in for i in 0..<5 { await server.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: me, days: Double(i), ["INBOX"], "Peux-tu relire ?") } }
        let one = Calendar.current.startOfDay(for: Date()).addingTimeInterval(3600)
        box.clock = { one }
        for (i, due) in [one.addingTimeInterval(8 * 3600), nil, one.addingTimeInterval(32 * 3600), one.addingTimeInterval(-86_400)].enumerated() {
            let row = try #require(box.shown.first { $0.key == "p:p\(i)@exemple.example" })
            box.addTodo(box.draftTodo(row), title: "\(i)", due: due, archives: false)
        }
        func groups() -> [String] { box.todoGroups.map { "\($0.when.title) : \($0.todos.map(\.title).joined(separator: ", "))" } }
        #expect(groups() == ["En retard : 3", "Aujourd’hui : 0", "Sans date : 1", "Plus tard : 2"])
        // Les flèches suivent l'ordre de l'écran.
        #expect(box.todoGroups.flatMap(\.todos) == box.openTodos && box.dueTodos.count == 3)
        // L'heure passée, elle reste à faire aujourd'hui. Le lendemain, elle est en retard.
        box.clock = { one.addingTimeInterval(12 * 3600) }
        #expect(groups()[1] == "Aujourd’hui : 0")
        box.clock = { one.addingTimeInterval(86_400) }
        #expect(groups() == ["En retard : 3, 0", "Aujourd’hui : 2", "Sans date : 1"])
    }

    /// Mon propre message demande quelque chose aux autres : ce n'est pas à moi de le faire.
    @Test func myOwnWordsAreNotAnAsk() async throws {
        let (box, _) = try await mailbox { server, me in await server.put("a1", "a", from: me, to: ana, days: 1, ["SENT", "INBOX"], "Peux-tu m'envoyer le devis ?") }
        let row = try #require(box.shown.first)
        #expect(!box.draftTodo(row).title.contains("nvoyer le devis"))
    }
}
