import Foundation
import Testing
@testable import PliKit

private var calendar: Calendar { var one = Calendar(identifier: .gregorian); one.timeZone = TimeZone(identifier: "Europe/Paris")!; return one }
private func at(_ day: Int, _ hour: Int = 9, _ minute: Int = 0, month: Int = 12, year: Int = 2026) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))! }
private func soon(_ days: Int, _ hour: Int = 9) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: days, to: Date())!)! }

@Suite struct CadenceTests {
    /// Le lundi 21 décembre 2026 à midi, tâche posée le lundi à 9 h.
    @Test(arguments: [
        (Cadence.Unit.day, 1, at(21), at(22)), (.day, 3, at(21), at(24)), (.workday, 1, at(21), at(22)), (.week, 1, at(21), at(28)), (.week, 2, at(21), at(4, month: 1, year: 2027)),
        (.month, 1, at(21), at(21, month: 1, year: 2027)), (.month, 3, at(21), at(21, month: 3, year: 2027)), (.year, 1, at(21), at(21, year: 2027)),
        // Cochée avant l'heure : c'est la fois suivante qui vient, pas la même.
        (.day, 1, at(21, 18), at(22, 18)), (.week, 1, at(23), at(30)),
        // Oubliée longtemps : une seule fois, la prochaine, et toujours au bon rythme.
        (.day, 1, at(1), at(22)), (.week, 2, at(23, month: 11), at(4, month: 1, year: 2027)), (.day, 2, at(14), at(22)), (.month, 1, at(5, month: 3), at(5, month: 1, year: 2027)), (.day, 1, at(1, month: 1, year: 2020), at(22)),
    ]) func theNextTime(_ unit: Cadence.Unit, _ every: Int, _ from: Date, _ wanted: Date) { #expect(Cadence(unit, every: every, from: from, calendar).next(after: from, now: at(21, 12), calendar) == wanted) }

    @Test func monthsAreNotAllAsLong() {
        let last = Cadence(.month, from: at(31), calendar)
        var (date, days): (Date, [Int]) = (at(31), [])
        for _ in 0..<4 { date = last.next(after: date, now: date, calendar)!; days.append(calendar.component(.day, from: date)) }
        #expect(days == [31, 28, 31, 30])
        let leap = Cadence(.year, from: at(29, month: 2, year: 2028), calendar), next = leap.next(after: at(29, month: 2, year: 2028), now: at(1, month: 3, year: 2028), calendar)!
        #expect(next == at(28, month: 2, year: 2029) && leap.next(after: at(28, month: 2, year: 2031), now: at(1, month: 3, year: 2031), calendar) == at(29, month: 2, year: 2032))
    }
    @Test func workdaysSkipTheWeekend() {
        let one = Cadence(.workday, from: at(25), calendar)
        #expect(one.next(after: at(25), now: at(25, 12), calendar) == at(28) && one.next(after: at(26), now: at(26, 12), calendar) == at(28))
        #expect(one.first(now: at(26, 8), calendar) == at(28) && one.first(now: at(28, 8), calendar) == at(28) && one.first(now: at(28, 10), calendar) == at(29))
    }
    /// Reportée une fois, elle garde son jour et son heure pour la suite.
    @Test func movingOneTimeKeepsTheRule() {
        let mondays = Cadence(.week, from: at(21), calendar)
        #expect(mondays.next(after: at(22, 18), now: at(22, 19), calendar) == at(28))
    }
    @Test func saysItself() {
        func name(_ unit: Cadence.Unit, _ every: Int = 1, _ date: Date = at(31)) -> String { Cadence(unit, every: every, from: date, calendar).name }
        #expect([name(.day), name(.day, 3), name(.workday), name(.week), name(.week, 2), name(.month), name(.month, 1, at(1)), name(.month, 3), name(.year), name(.year, 2, at(1, month: 1))]
            == ["tous les jours", "tous les 3 jours", "du lundi au vendredi", "tous les jeudis", "toutes les 2 semaines, le jeudi", "le 31 de chaque mois", "le 1er de chaque mois", "tous les 3 mois, le 31", "tous les ans, le 31 décembre", "tous les 2 ans, le 1er janvier"])
        #expect(Cadence.choices(for: at(26), calendar).map(\.unit) == [.day, .week, .month, .year] && Cadence.choices(for: at(28), calendar).count == 5)
    }
    @Test func travelsInAFewLetters() {
        for one in Cadence.choices(for: at(31, 18, 30), calendar) + [Cadence(.week, every: 2, from: at(21), calendar)] { #expect(Cadence(code: one.code) == one) }
        #expect(["", "w1", "w1-9-900", "m1-0-900", "d1-0-2500", "x1-0-900", "d0-0-900", "y1-1331-900", "d1-0-961"].allSatisfy { Cadence(code: $0) == nil })
    }

    /// Écrit le lundi 21 décembre 2026 à midi.
    @Test(arguments: [
        ("Arroser les plantes tous les jours", "tous les jours", at(22), "Arroser les plantes"), ("Tous les matins, faire du yoga à 7h", "tous les jours", at(22, 7), "Faire du yoga"), ("Appeler maman tous les soirs", "tous les jours", at(21, 18), "Appeler maman"),
        ("Prendre le comprimé chaque soir à 8h", "tous les jours", at(21, 20), "Prendre le comprimé"), ("Sortir les poubelles tous les lundis à 19h", "tous les lundis", at(21, 19), "Sortir les poubelles"), ("Sortir les poubelles tous les lundis 19h", "tous les lundis", at(21, 19), "Sortir les poubelles"),
        ("Réunion chaque mardi matin", "tous les mardis", at(22), "Réunion"), ("Faire le point tous les jours du lundi au vendredi à 8h30", "du lundi au vendredi", at(22, 8, 30), "Faire le point"), ("Payer le loyer le 5 de chaque mois", "le 5 de chaque mois", at(5, month: 1, year: 2027), "Payer le loyer"),
        ("Déclarer la TVA tous les 3 mois", "tous les 3 mois, le 21", at(21, month: 1, year: 2027), "Déclarer la TVA"), ("Déclarer la TVA tous les 3 mois le 5", "tous les 3 mois, le 5", at(5, month: 1, year: 2027), "Déclarer la TVA"),
        ("Payer le loyer tous les mois le 5 à 9h", "le 5 de chaque mois", at(5, month: 1, year: 2027), "Payer le loyer"), ("Payer la nounou le premier de chaque mois", "le 1er de chaque mois", at(1, month: 1, year: 2027), "Payer la nounou"), ("Relever le compteur tous les 15 du mois", "le 15 de chaque mois", at(15, month: 1, year: 2027), "Relever le compteur"),
        ("Relancer les impayés tous les 2 jours ouvrés", "tous les 2 jours ouvrés", at(22), "Relancer les impayés"), ("Changer les filtres toutes les deux semaines", "toutes les 2 semaines, le lundi", at(28), "Changer les filtres"), ("Ménage un samedi sur deux", "toutes les 2 semaines, le samedi", at(26), "Ménage"),
        ("Renouveler l’assurance tous les ans le 3 mars", "tous les ans, le 3 mars", at(3, month: 3, year: 2027), "Renouveler l’assurance"), ("Relever le compteur chaque mois le 1er", "le 1er de chaque mois", at(1, month: 1, year: 2027), "Relever le compteur"), ("Facturer chaque semaine vendredi à 17h", "tous les vendredis", at(25, 17), "Facturer"),
    ]) func aPhraseSaysHowOften(_ said: String, _ name: String, _ moment: Date, _ title: String) {
        let found = TodoPhrase(said, now: at(21, 12), calendar, repeats: true)
        #expect(found.cadence?.name == name && found.moment == moment && found.title == title, "\(said) → \(found)")
        // Le Mac ne le demande pas encore : il ne doit pas croire à une répétition.
        #expect(TodoPhrase(said, now: at(21, 12), calendar).cadence == nil)
    }
    @Test(arguments: ["Appeler Karim demain à 14h", "Relire tous les devis", "Trier chaque facture", "Racheter du café", "Demain", "Lire les 3 mois de comptes", "Réserver l’hôtel du lundi au vendredi", "Réunion le premier lundi de chaque mois", "Faire les comptes le dernier jour de chaque mois", "Payer le loyer le 45 de chaque mois", "Courir tous les lundis et jeudis", "Courir chaque lundi soir, mercredi et vendredi", "Arroser tous les jours sauf le dimanche", "Ouvrir tous les jours du lundi au jeudi"]) func otherPhrasesDoNotRepeat(_ said: String) {
        #expect(TodoPhrase(said, now: at(21, 12), calendar, repeats: true) == TodoPhrase(said, now: at(21, 12), calendar))
    }
}

@MainActor private final class Pad: TodoMirror {
    var slips: [String: Slip] = [:]
    var writes = 0
    func slips(known: [String]) async throws -> [Slip] { slips.values.map { slip in var one = slip; one.todo = TodoLink.find(one.note); return one } }
    func write(_ slip: Slip, note: String) throws -> String {
        writes += 1
        var next = slip
        if next.id.isEmpty { next.id = "r\(slips.count + 1)" }
        if note.isEmpty { next.note = slips[next.id]?.note ?? "" }
        slips[next.id] = next
        return next.id
    }
    func erase(_ id: String) throws { slips[id] = nil }
    var one: Slip { slips["r1"]! }
}

@MainActor @Suite struct RepeatTests {
    private func box() async throws -> Mailbox { let (box, _) = try await mailbox { _, _ in }; box.clock = { soon(0, 12) }; return box }

    @Test func checkedItComesBack() async throws {
        let box = try await box(), todo = try #require(box.writeTodo(title: "Arroser", due: soon(0), repeats: Cadence(.day, from: soon(0))))
        box.check(todo)
        #expect(box.openTodos.map(\.id) == [todo.id] && box.openTodos[0].moment == soon(1) && box.openTodos[0].repeats == todo.repeats)
        #expect(box.doneTodos.map(\.title) == ["Arroser"] && box.doneTodos[0].repeats == nil && box.doneToday == 1)
        #expect(box.notice?.text == "Fait. Prochaine fois demain à 09:00")
        box.runNoticeAction()
        #expect(box.todos == [todo])
    }
    @Test func postponedOrStopped() async throws {
        let box = try await box(), rule = Cadence(.day, from: soon(1)), todo = try #require(box.writeTodo(title: "Arroser", due: soon(1), repeats: rule))
        box.replan(todo, soon(2, 18))
        #expect(box.todos[0].repeats == rule && box.todos[0].moment == soon(2, 18))
        box.writeTodo(box.todos[0], title: "Arroser", due: soon(2), repeats: .some(nil))
        #expect(box.todos[0].repeats == nil)
        box.writeTodo(box.todos[0], title: "Arroser", due: soon(2), repeats: rule)
        box.writeTodo(box.todos[0], title: "Arroser", due: nil)
        #expect(box.todos[0].repeats == nil && box.todos[0].moment == nil)
    }
    /// L'heure sonnée, la tâche n'a plus que son jour : la fois d'après retrouve son heure.
    @Test func theHourSurvivesItsOwnRinging() async throws {
        let box = try await box(), todo = try #require(box.writeTodo(title: "Yoga", due: soon(0, 18), repeats: Cadence(.day, from: soon(0, 18))))
        box.clock = { soon(0, 19) }
        await box.landReminders()
        #expect(box.todos[0].reminder == nil)
        box.check(todo)
        #expect(box.openTodos[0].moment == soon(1, 18))
    }
    /// Gardée par une version d'avant, une tâche se relit ; et l'inverse.
    @Test func oldTasksStillOpen() async throws {
        let box = try await box(), todo = try #require(box.writeTodo(title: "Yoga", due: soon(1), repeats: Cadence(.day, from: soon(1))))
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(todo)) as? [String: Any])
        #expect(try JSONDecoder().decode(Todo.self, from: JSONSerialization.data(withJSONObject: fields)) == todo)
        fields["repeats"] = nil
        #expect(try JSONDecoder().decode(Todo.self, from: JSONSerialization.data(withJSONObject: fields)).repeats == nil)
    }

    /* --- Par Rappels --- */

    @Test func checkedInRemindersItComesBackToo() async throws {
        let box = try await box(), pad = Pad()
        box.mirror(in: pad)
        let todo = try #require(box.writeTodo(title: "Arroser", due: soon(0, 18), repeats: Cadence(.day, from: soon(0, 18))))
        await box.matchTodos()
        #expect(pad.one.note.contains("?r=d1-0-1800") && TodoLink.find(pad.one.note) == todo.id)
        pad.slips["r1"]?.isDone = true
        await box.matchTodos()
        #expect(!pad.one.isDone && pad.one.due == Calendar.current.startOfDay(for: soon(1)) && box.openTodos.map(\.moment) == [soon(1, 18)] && box.doneTodos.count == 1)
        let writes = pad.writes, before = box.todos
        for _ in 0..<3 { await box.matchTodos() }
        #expect(pad.writes == writes && box.todos == before)
        // Cochée des deux côtés avant de s'être parlé : c'est la même fois.
        pad.slips["r1"]?.isDone = true
        box.check(box.openTodos[0])
        await box.matchTodos()
        #expect(!pad.one.isDone && box.openTodos.map(\.moment) == [soon(2, 18)] && box.doneTodos.count == 2)
    }
    /// Reportée ici pendant qu'on la cochait là-bas : ce qui est fait reste fait, et compte une fois.
    @Test func checkedThereWhileMovedHere() async throws {
        let box = try await box(), pad = Pad()
        box.mirror(in: pad)
        let todo = try #require(box.writeTodo(title: "Arroser", due: soon(1), repeats: Cadence(.day, from: soon(1))))
        await box.matchTodos()
        pad.slips["r1"]?.isDone = true
        box.replan(todo, soon(2))
        await box.matchTodos()
        #expect(box.doneTodos.count == 1 && box.openTodos.map(\.moment) == [soon(3)] && !pad.one.isDone && pad.one.due == Calendar.current.startOfDay(for: soon(3)))
    }
    @Test func twoDevicesFollowTheSameRule() async throws {
        let (one, two, pad) = (try await box(), try await box(), Pad())
        one.mirror(in: pad); two.mirror(in: pad)
        func both() async { for _ in 0..<3 { await one.matchTodos(); await two.matchTodos() } }
        let todo = try #require(one.writeTodo(title: "Arroser", due: soon(1), repeats: Cadence(.day, from: soon(1))))
        await both()
        #expect(two.todos.map(\.id) == [todo.id] && two.todos[0].repeats == todo.repeats && two.todos[0].moment == soon(1))
        two.check(two.todos[0])
        await both()
        #expect(one.openTodos.map(\.moment) == [soon(2)] && two.openTodos.map(\.moment) == [soon(2)] && pad.slips.count == 1)
        one.writeTodo(one.openTodos[0], title: "Arroser", due: soon(2), repeats: Cadence(.week, from: soon(2)))
        await both()
        #expect(two.openTodos[0].repeats == Cadence(.week, from: soon(2)))
        two.writeTodo(two.openTodos[0], title: "Arroser", due: soon(2), repeats: .some(nil))
        await both()
        #expect(one.openTodos[0].repeats == nil && !pad.one.note.contains("?r="))
        let writes = pad.writes
        await both()
        #expect(pad.writes == writes)
    }
    /// Une version qui ne connaît pas les cadences récrit l'adresse sans toucher à ce qui la suit.
    @Test func anOlderVersionLeavesTheRuleAlone() throws {
        let todo = Todo(title: "Arroser", message: "", thread: "", who: "", made: Date()), rule = Cadence(.day, from: soon(1))
        var trail = TodoTrail(todo, box: 7)
        let note = "à la main\n" + TodoLink.put(rule, of: todo.id, in: TodoLink.text(todo.id, trail)) + "\nsuite"
        trail.at = "1830"
        let after = TodoLink.put(trail, of: todo.id, in: note)
        #expect(after != note && TodoLink.cadence(after) == rule && TodoLink.trail(after)?.at == "1830" && after.hasPrefix("à la main\n") && after.hasSuffix("\nsuite"))
        #expect(TodoLink.put(nil, of: todo.id, in: after) == after.replacingOccurrences(of: "?r=\(rule.code)", with: "") && TodoLink.put(rule, of: UUID(), in: after) == after)
        #expect(TodoLink.cadence(TodoLink.text(todo.id)) == nil && TodoLink.cadence(TodoLink.put(rule, of: todo.id, in: TodoLink.text(todo.id))) == rule)
    }
}
