import Foundation
import Testing
@testable import PliKit

private let ana = "ana@exemple.example", bruno = "bruno@exemple.example"
private func morning(_ days: Int, _ hour: Int = 9) -> Date { Calendar.current.date(bySettingHour: hour, minute: 0, second: 0, of: Calendar.current.date(byAdding: .day, value: days, to: Date())!)! }

@MainActor @Suite struct TodoDayTests {
    /// Chaque jour qui vient a son titre ; au-delà d'une semaine, un seul groupe.
    @Test func eachDayHasItsTitle() async throws {
        let (box, _) = try await mailbox { _, _ in }
        box.clock = { morning(0, 10) }
        for (title, date) in [("tard", morning(9)), ("dans six jours", morning(6)), ("dans sept jours", morning(7)), ("demain", morning(1)), ("hier", morning(-1)), ("ce soir", morning(0, 18)), ("un jour", nil), ("demain soir", morning(1, 19))] { box.writeTodo(title: title, due: date) }
        let days = box.todoDays
        #expect(days.map { $0.todos.map(\.title) } == [["hier"], ["ce soir"], ["un jour"], ["demain", "demain soir"], ["dans six jours"], ["dans sept jours", "tard"]])
        #expect(days.flatMap(\.todos) == box.openTodos)
        #expect([0, 1, 2, 3, 5].map { days[$0].title } == ["En retard", "Aujourd’hui", "Sans date", "Demain", "Plus tard"] && days[4].title.lowercased() == Dates.weekdayName(morning(6)))
        #expect(days.map(\.isSingle) == [false, true, false, true, true, false] && days[1].detail == Dates.fullDay(morning(0)) && days[4].detail == Dates.plainDay(morning(6)))
    }
    @Test func theFirstOfTheMonthIsSaidInFrench() {
        let day = Calendar.current.date(from: DateComponents(year: 2027, month: 1, day: 1))!
        #expect(Dates.fullDay(day) == "vendredi 1er janvier" && Dates.plainDay(day.addingTimeInterval(11 * 86_400)) == "12 janvier")
    }
    /// Deux e-mails et une tâche à moi, tous en retard : un seul geste, un seul « Annuler ».
    @Test func lateTasksMoveTogether() async throws {
        let (box, server) = try await mailbox { server, me in
            await server.put("a1", "a", from: ana, to: me, days: 3, ["INBOX"], "Tu peux m'envoyer le devis ?")
            await server.put("b1", "b", from: bruno, to: me, days: 3, ["INBOX"], "Merci de relire le contrat.")
        }
        for key in ["p:\(ana)", "p:\(bruno)"] { box.addTodo(box.draftTodo(try #require(box.shown.first { $0.key == key })), title: key, due: morning(-1), archives: false) }
        box.writeTodo(title: "Payer le loyer", due: morning(-2))
        box.writeTodo(title: "Sans rapport", due: nil)
        try await quiet(box)
        let before = box.todos.sorted { $0.title < $1.title }, late = box.openTodos.filter(box.isLate)
        #expect(late.count == 3)
        box.replan(late, morning(1))
        try await quiet(box)
        #expect(box.todoDays.map(\.title) == ["Sans date", "Demain"] && box.todoDays[1].todos.count == 3 && box.todoDays[1].todos.allSatisfy { $0.moment == morning(1) })
        #expect(box.notice?.text == "3 tâches à faire demain à 09:00")
        // Leurs e-mails attendent ce jour-là hors d'Inbox, comme pour une seule.
        var kept = await server.kept()
        #expect(kept["a1"]?.contains("INBOX") == false && kept["b1"]?.contains("INBOX") == false)
        box.runNoticeAction()
        try await quiet(box)
        kept = await server.kept()
        #expect(kept["a1"]?.contains("INBOX") == true && kept["b1"]?.contains("INBOX") == true)
        #expect(box.todos.sorted { $0.title < $1.title } == before)
        // Rien d'autre ne reste à défaire de ce geste.
        #expect(box.undoTitle != "3 tâches à faire demain à 09:00")
    }
    @Test func countsWhatWasDoneToday() async throws {
        let (box, _) = try await mailbox { _, _ in }
        for title in ["un", "deux", "trois"] { box.writeTodo(title: title, due: nil) }
        box.openTodos.prefix(2).forEach { box.check($0) }
        #expect(box.doneToday == 2)
        box.clock = { morning(1) }
        box.turnDay()
        #expect(box.doneToday == 0)
    }
}
