import Foundation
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
        #expect(names(at(22, 10)) == ["Ce soir 22 à 18", "Demain matin 23 à 9", "Samedi 26 à 9", "Lundi prochain 28 à 9", "Dans une semaine 29 à 9"])
        // Passé 17 h, « ce soir » serait tout de suite. Le lundi, « lundi prochain » et « dans une semaine » se confondent.
        #expect(names(at(21, 17, 5)) == ["Demain matin 22 à 9", "Samedi 26 à 9", "Lundi prochain 28 à 9"])
        // Le vendredi, demain est samedi ; le dimanche, demain est lundi.
        #expect(names(at(25, 20)) == ["Demain matin 26 à 9", "Lundi prochain 28 à 9", "Dans une semaine 1 à 9"])
        #expect(names(at(27, 20)) == ["Demain matin 28 à 9", "Dans une semaine 3 à 9"])
        #expect(names(at(23, 2)) == ["Ce matin 23 à 9", "Ce soir 23 à 18", "Demain matin 24 à 9", "Samedi 26 à 9", "Lundi prochain 28 à 9", "Dans une semaine 30 à 9"])
        #expect(names(at(22, 10), waits: true) == ["Demain matin 23 à 9", "Dans trois jours 25 à 9", "Lundi prochain 28 à 9", "Dans une semaine 29 à 9"])
        for hour in 0..<240 { let now = at(21, 0).addingTimeInterval(Double(hour) * 3600); #expect(ReminderTime.choices(now: now, calendar).allSatisfy { $0.date > now }) }
    }

    @Test(arguments: [
        ("Salut Camille,\n\nLe chantier avance bien. Tu peux m'envoyer le plan corrigé avant jeudi ?\n\nMerci,\nKarim", "Tu peux m'envoyer le plan corrigé avant jeudi ?"),
        ("Bonjour,\nMerci de me retourner le devis signé.\nCordialement", "Merci de me retourner le devis signé."),
        ("Dis-moi si ça te va.", "Dis-moi si ça te va."),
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

    /// La discussion quitte Inbox et ses compteurs sans que Gmail n'en sache rien, puis revient en tête, à l'heure dite.
    @Test func leavesThenComesBack() async throws {
        let (box, server) = try await plain()
        let (before, unread) = (await server.kept(), box.alerting)
        #expect(unread >= 1)
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(2 * day))
        #expect(row(box, Z) == nil && row(box, A) != nil && box.alerting == unread - 1)
        #expect(box.notice?.text.hasPrefix("Reviendra") == true && box.pendingReminders.count == 1)
        await box.landReminders()
        await box.sync()
        #expect(row(box, Z) == nil)
        #expect(await server.kept() == before)

        await later(box, 2.1)
        #expect(box.shown.first?.key == Z && box.pendingReminders.isEmpty && box.reminder(for: box.shown[0])?.landed == true)
        // Le message était non lu : il ne compte pas deux fois.
        #expect(box.alerting == unread)
        #expect(await server.kept() == before)
        // L'ouvrir suffit à éteindre la pastille, pas à terminer le rappel.
        box.isActive = true
        box.open(Z)
        await box.settle()
        try await wait("pastille éteinte") { box.alerting == unread - 1 }
        #expect(box.reminders.count == 1 && box.reminders.first?.seen == true)
        box.finish(box.reminders[0])
        #expect(box.reminders.isEmpty && row(box, Z) != nil)
        box.undoLast()
        #expect(box.reminders.count == 1)
    }

    /// Elle reste trouvable ailleurs, et la vue Rappels la montre avec les autres, la plus proche d'abord.
    /// Seul un rappel revenu puis repoussé compte. Changer la date d'un rappel qui dort, non.
    @Test func countsPostponements() async throws {
        let (box, _) = try await plain()
        func row() throws -> Conversation { try #require(box.shown.first { $0.key == Z }) }
        let start = Date()
        box.remind([try row()], at: start.addingTimeInterval(day))
        #expect(box.reminders.map(\.postponed) == [1])
        // Au réveil, deux jours de suite.
        await later(box, 1.1)
        #expect(box.reminders.first?.landed == true && box.reminders.first?.postponed == 1)
        box.remind([try row()], at: start.addingTimeInterval(2 * day))
        #expect(box.reminders.map(\.postponed) == [2])
        box.setView(Folder.reminders.rawValue)
        box.remind([try row()], at: start.addingTimeInterval(3 * day))
        #expect(box.reminders.map(\.postponed) == [2])
        box.setView(Folder.inbox.rawValue)
        await later(box, 3.1)
        #expect(box.reminders.first?.landed == true && box.reminders.first?.postponed == 2)
        // Un rappel posé par une ancienne version ne le disait pas.
        let old = Data(#"{"id":"6F1B7C1E-3C1C-4B0A-9B49-0D3C5C0E9A11","threads":["z"],"known":[],"made":0,"due":0,"unlessAnswered":false,"landed":true,"seen":false}"#.utf8)
        #expect(try JSONDecoder().decode(Reminder.self, from: old).postponed == 1)
    }

    @Test func staysFindable() async throws {
        let (box, _) = try await plain()
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(5 * day))
        box.remind([try #require(row(box, A))], at: Date().addingTimeInterval(2 * day))
        box.setView(Folder.reminders.rawValue)
        try await quiet(box)
        #expect(box.shown.map(\.key) == [A, Z] && !box.canFilter)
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
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day))
        box.undoLast()
        #expect(box.shown.map(\.key) == order && box.reminders.isEmpty)
        // Changer d'heure remplace, et l'annulation rend la première heure.
        let (first, second) = (Date().addingTimeInterval(day), Date().addingTimeInterval(3 * day))
        let zed = try #require(row(box, Z))
        box.remind([zed], at: first)
        box.remind([zed], at: second)
        #expect(box.reminders.map(\.due) == [second])
        box.undoLast()
        #expect(box.reminders.map(\.due) == [first])
    }

    /// Un message reçu entre-temps ramène la discussion tout de suite, sans perdre le rappel.
    @Test func newMessageWakes() async throws {
        let (box, server) = try await plain()
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(2 * day))
        await server.put("z2", "TZ", from: zoe, to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Finalement non")
        await box.sync()
        #expect(row(box, Z) != nil && box.pendingReminders.count == 1)
        await later(box, 2.1)
        #expect(box.reminders.count == 1 && box.reminders[0].landed)
        // Ma réponse termine le rappel revenu.
        await server.put("z3", "TZ", from: box.me.email, to: zoe, days: 0, ["SENT"], "C'est noté")
        await box.sync()
        #expect(box.reminders.isEmpty)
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
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(3 * day), unlessAnswered: true)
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
        #expect(box.reminders.count == (comes ? 1 : 0), "\(what)")
        box.setView("INBOX")
        await box.sync()
        try await quiet(box)
        // Le message d'absence l'avait déjà remise dans Inbox.
        #expect(await server.kept()["z2"]?.contains("INBOX") == (comes && what != "absence"), "\(what)")
        #expect(row(box, Z) != nil)
    }

    /// Réagir d'un emoji n'attend rien : ce sera un simple rappel.
    @Test func reactionExpectsNothing() async throws {
        let (box, _) = try await plain { s, me in await s.put("z2", "TZ", from: me, to: zoe, days: 0.5, ["SENT"], "👍 Camille a réagi", emoji: "👍") }
        box.open(Z)
        try await wait("messages lus") { box.bodies["z2"] != nil }
        let zed = try #require(row(box, Z))
        #expect(!box.isWaiting(zed))
        box.remind([zed], at: Date().addingTimeInterval(day), unlessAnswered: true)
        #expect(box.reminders.first?.unlessAnswered == false)
    }

    /// Hors connexion, une relance attend : on ne réveille personne sur un doute.
    @Test func waitsForNetwork() async throws {
        let transport = Flaky()
        await transport.demo.put("z1", "TZ", from: "camille@atelier-roche.example", to: zoe, days: 1, ["SENT"], "Peux-tu m'envoyer le devis ?")
        let box = try await open(transport)
        box.setView("SENT")
        try await quiet(box)
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day), unlessAnswered: true)
        transport.isCut = true
        await later(box, 1.1)
        #expect(box.pendingReminders.count == 1)
        transport.isCut = false
        await box.landReminders()
        #expect(box.pendingReminders.isEmpty && box.reminders.count == 1)
    }

    /// Ranger ou jeter, c'est en avoir fini. Annuler remet tout.
    @Test func filingEndsIt() async throws {
        let (box, server) = try await plain()
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day))
        await later(box, 1.1)
        await box.sync()
        box.dismiss([try #require(row(box, Z))], .archive)
        #expect(box.reminders.isEmpty && row(box, Z) == nil)
        box.undoLast()
        #expect(box.reminders.count == 1 && row(box, Z) != nil)
        await box.settle()
        // Archivée sur le téléphone : le rappel revenu n'a plus rien à dire.
        await server.shelve("z1")
        await box.sync()
        #expect(box.reminders.isEmpty)
    }

    /// Archivée puis rappelée : elle revient vraiment dans Inbox.
    @Test func bringsBackArchived() async throws {
        let (box, server) = try await plain()
        box.archive(try #require(row(box, A)).threads)
        await box.settle()
        box.setView(Folder.archive.rawValue)
        try await quiet(box)
        box.remind([try #require(row(box, A))], at: Date().addingTimeInterval(day))
        // Elle n'a pas bougé d'Archives.
        #expect(row(box, A) != nil)
        await later(box, 1.1)
        await box.settle()
        #expect(await server.kept()["a1"]?.contains("INBOX") == true)
        box.setView("INBOX")
        try await quiet(box)
        #expect(box.shown.first?.key == A)
    }

    /// Fermer Pli ne perd aucun rappel, même si l'heure passe entre-temps et sans réseau.
    @Test func survivesQuitting() async throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }
        let (transport, url) = (Flaky(), folder.appending(path: "boite.sqlite"))
        await transport.demo.put("z1", "TZ", from: zoe, to: "camille@atelier-roche.example", days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Coucou")
        let box = try await open(transport, library: Library(url: url))
        try await quiet(box)
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day))
        await box.settle()
        box.stop()
        let saved = try JSONEncoder().encode(box.preferences.reminders)
        #expect(try JSONDecoder().decode([String: [Reminder]].self, from: saved) == box.preferences.reminders)

        let next = Mailbox(me: box.me, api: GmailAPI(transport: transport, pace: Pace(unlimited: true)), library: Library(url: url), preferences: box.preferences)
        await next.restore()
        #expect(!next.shown.contains { $0.key == Z } && next.pendingReminders.count == 1)
        next.clock = { Date().addingTimeInterval(1.1 * day) }
        transport.isCut = true
        await next.landReminders()
        #expect(next.shown.first?.key == Z)
    }

    /// Trop ancien pour la première page, le rappel revenu reste en tête à chaque relecture, et seulement là où il a sa place.
    @Test func staysOnTopAfterReading() async throws {
        let (box, _) = try await mailbox { s, me in
            await s.put("z1", "TZ", from: zoe, to: me, days: 200, ["INBOX", "CATEGORY_PERSONAL"], "Le devis")
            for i in 0..<40 { await s.put("f\(i)", "TF\(i)", from: "f\(i)@exemple.example", to: me, days: 0.1 + Double(i) / 100, ["INBOX", "CATEGORY_PERSONAL"]) }
        }
        try await quiet(box)
        #expect(row(box, Z) == nil)
        box.searchText = "devis"
        for _ in 0..<200 where row(box, Z) == nil { try await Task.sleep(for: .milliseconds(10)) }
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day))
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
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(what == "nouveau" ? 9 * day : day))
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
        if what == "nouveau" { #expect(next.pendingReminders.count == 1 && row(next, Z) != nil) } else { #expect(next.reminders.isEmpty, "\(what)") }
        next.stop()
    }

    /// Revenu sans réseau alors qu'on l'avait archivé ailleurs : dès que Gmail répond, il revient pour de bon.
    @Test func landsAgainOnceOnline() async throws {
        let transport = Flaky()
        await transport.demo.put("z1", "TZ", from: zoe, to: "camille@atelier-roche.example", days: 1, ["INBOX", "CATEGORY_PERSONAL"], "Le devis")
        let box = try await open(transport)
        try await quiet(box)
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day))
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
        box.remind([try #require(row(box, A))], at: Date().addingTimeInterval(9 * day), unlessAnswered: true)
        box.setView(Folder.archive.rawValue)
        try await quiet(box)
        box.remind([try #require(row(box, Z))], at: Date().addingTimeInterval(day))
        #expect(box.reminders.map(\.threads) == [["TA"], ["TZ"]])
        // Ana a répondu, et l'écran ne le sait pas encore : c'est le retour de Zoé qui le fera voir.
        await server.put("a3", "TA", from: ana, to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Le voilà")
        box.summaries["TA"] = try await box.api.summaries(["TA"], priority: .reading).first
        await later(box, 1.1)
        #expect(box.reminders.map(\.threads) == [["TZ"]] && box.reminders[0].landed)
    }

    /// Une même personne, deux rappels revenus : ouvrir la discussion les a vus tous les deux.
    @Test func seesThemAll() async throws {
        let (box, _) = try await plain { s, me in await s.put("z2", "TZ2", from: zoe, to: me, days: 2, ["INBOX", "CATEGORY_PERSONAL"], "Autre chose") }
        let zed = try #require(row(box, Z)), threads = zed.threads
        #expect(threads.count == 2)
        for thread in threads { box.remind([zed], at: Date().addingTimeInterval(day), only: [thread]) }
        #expect(box.pendingReminders.count == 2)
        box.isActive = false
        await later(box, 1.1)
        box.open(Z)
        #expect(box.reminders.allSatisfy { !$0.seen })
        // Revenir devant suffit, sans rouvrir.
        box.isActive = true
        #expect(box.reminders.count == 2 && box.reminders.allSatisfy(\.seen))
    }

    /// Changer un rappel depuis le carnet change celui-là, pas le dernier sujet de la personne.
    @Test func changesTheRightOne() async throws {
        let (box, _) = try await plain { s, me in await s.put("z2", "TZ2", from: zoe, to: me, days: 0.2, ["INBOX", "CATEGORY_PERSONAL"], "Autre chose") }
        let zed = try #require(row(box, Z))
        box.remind([zed], at: Date().addingTimeInterval(day), only: zed.threads.filter { $0.id == "TZ" })
        // Il reste une ligne, avec l'autre sujet seulement : B y pose un second rappel.
        #expect(row(box, Z).map { box.remindable($0).map(\.id) } == ["TZ2"])
        box.setView(Folder.contacts.rawValue)
        try await quiet(box)
        box.open(Z)
        try await wait("échange ouvert") { box.current?.threads.count == 2 }
        #expect(box.remindable(try #require(box.current)).map(\.id) == ["TZ"])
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
        #expect(box.isHome && box.title == "Accueil" && box.openKey == nil)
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

    /// Les prochains rappels se voient sur l'accueil, le plus proche d'abord, et « rien ne t'attend » reste vrai.
    @Test func showsWhatIsPlanned() async throws {
        let box = try await asked()
        let now = box.clock()
        box.remind([try #require(box.home.answers.first { $0.id == Z }).conversation], at: now.addingTimeInterval(3 * 86_400))
        box.remind([try #require(box.home.answers.first { $0.id == A }).conversation], at: now.addingTimeInterval(86_400))
        #expect(box.home.planned.map(\.id) == [A, Z] && box.home.planned.first?.text == "Tu viens samedi ?")
        #expect(!box.home.answers.contains { $0.id == A || $0.id == Z } && box.home.keys.suffix(2) == [A, Z])
        box.finish(try #require(box.home.planned.first?.reminder))
        #expect(box.home.planned.map(\.id) == [Z] && box.home.answers.contains { $0.id == A })
    }

    /// Les fichiers reçus depuis un mois, d'où qu'ils viennent, sans les miens ni les invitations.
    @Test func showsTheLatestFiles() async throws {
        let (box, server) = try await home { s, me in
            await s.put("f1", "F1", from: zoe, to: me, days: 0.001, ["INBOX", "CATEGORY_PERSONAL"], file: true)
            await s.put("f2", "F2", from: ana, to: me, days: 0.002, [], file: true)
            await s.put("f3", "F3", from: me, to: zoe, days: 0.0005, ["SENT"], file: true)
            await s.put("f4", "F4", from: zoe, to: me, days: 40, ["INBOX"], file: true)
            await s.put("f5", "F5", from: zoe, to: me, days: 0.003, ["SPAM"], file: true)
        }
        box.goHome()
        try await wait("fichiers lus") { box.filesReadAt > .distantPast }
        let threads = box.homeFiles.map(\.thread)
        // Le même devis, du même poids, venu de deux personnes : le plus récent suffit.
        #expect(threads.first == "F1" && Set(threads).isDisjoint(with: ["F2", "F3", "F4", "F5"]))
        #expect(threads.count > 3 && box.homeFiles.count <= Mailbox.arrivalsShown && box.homeFiles == box.homeFiles.sorted { $0.date > $1.date })
        // Il en arrive un autre pendant qu'on regarde.
        await server.put("f6", "F6", from: ana, to: box.me.email, days: -0.001, ["INBOX", "CATEGORY_PERSONAL"], file: true)
        await box.sync()
        try await wait("nouveau fichier") { box.homeFiles.first?.thread == "F6" }
        // Le clic ouvre la discussion par-dessus l'accueil, au bon message.
        box.open(try #require(box.homeFiles.first))
        try await wait("ouverte") { box.openKey == A }
        #expect(box.isHome && box.aim == "f6")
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
        box.startSorting(only: [Z])
        box.dismiss(box.selected, .archive)
        #expect(box.sorting != nil && box.sorting?.at == nil)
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
        box.remind([try #require(box.conversations.first { $0.key == Z })], at: Date().addingTimeInterval(86_400))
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

    /// Une relance ne se propose qu'après trois jours, sur une vraie question.
    @Test func chasesAfterThreeDays() async throws {
        let (box, _) = try await home { s, me in
            await s.put("z1", "TZ", from: me, to: zoe, days: 4, ["SENT"], "Peux-tu m'envoyer le devis ?")
            await s.put("a1", "TA", from: me, to: ana, days: 1, ["SENT"], "Peux-tu m'envoyer le devis ?")
            await s.put("b1", "TB", from: me, to: "bob@exemple.example", days: 5, ["SENT"], "C'est noté, merci.")
        }
        let keys = box.home.chases.map(\.id)
        #expect(keys.contains(Z) && !keys.contains(A) && !keys.contains("p:bob@exemple.example"))
        // Mise de côté, elle quitte l'accueil ; revenue, elle y passe en rappel.
        let item = try #require(box.home.chases.first { $0.id == Z })
        box.remind([item.conversation], at: Date().addingTimeInterval(day), unlessAnswered: true)
        #expect(!box.home.chases.contains { $0.id == Z })
        box.clock = { Date().addingTimeInterval(1.1 * day) }
        await box.landReminders()
        #expect(box.home.reminders.map(\.id) == [Z] && !box.home.chases.contains { $0.id == Z })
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
        let item = try #require(box.home.chases.first { $0.id == Z })
        box.remind([item.conversation], at: Date().addingTimeInterval(day), unlessAnswered: true, only: item.threads)
        box.clock = { Date().addingTimeInterval(1.1 * day) }
        await box.landReminders()
        box.settle(try #require(box.home.reminders.first))
        #expect(!box.home.reminders.contains { $0.id == Z } && !box.home.chases.contains { $0.id == Z })
        box.undoLast()
        #expect(box.home.reminders.contains { $0.id == Z })
    }

    /// Une relance posée d'ici n'emporte que la question, pas les vieux sujets archivés avec la même personne.
    @Test func takesOnlyTheQuestion() async throws {
        let (box, server) = try await home { s, me in
            await s.put("z1", "TZ", from: me, to: zoe, days: 5, ["SENT"], "Peux-tu m'envoyer le devis ?")
            await s.put("z0", "TZ0", from: me, to: zoe, days: 9, ["SENT"], "Les photos sont en ligne.")
        }
        let item = try #require(box.home.chases.first { $0.id == Z })
        #expect(item.threads.map(\.id) == ["TZ"])
        box.remind([item.conversation], at: Date().addingTimeInterval(day), unlessAnswered: true, only: item.threads)
        #expect(!box.home.chases.contains { $0.id == Z })
        box.clock = { Date().addingTimeInterval(1.1 * day) }
        await box.landReminders()
        await box.settle()
        let kept = await server.kept()
        #expect(kept["z1"]?.contains("INBOX") == true && kept["z0"]?.contains("INBOX") == false)
    }

    /// Gmail muet : l'accueil ne dit pas que tout va bien, et se complète dès son retour.
    @Test func claimsNothingWhenCut() async throws {
        let transport = Flaky()
        await transport.demo.put("z1", "TZ", from: "camille@atelier-roche.example", to: zoe, days: 5, ["SENT"], "Peux-tu m'envoyer le devis ?")
        let box = try await open(transport)
        try await quiet(box)
        transport.isCut = true
        box.lookHome(true)
        try await wait("échec dit") { box.home.isCut }
        #expect(!box.home.isReady)
        transport.isCut = false
        box.reloadFailed()
        try await wait("lu") { box.home.isReady }
        #expect(!box.home.isCut && box.home.chases.contains { $0.id == Z })
    }
}
