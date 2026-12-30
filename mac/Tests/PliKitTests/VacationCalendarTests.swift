import Foundation
import Testing
@testable import PliKit

@Suite struct VacationCalendarTests {
    private var paris: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/Paris")!
        return calendar
    }

    private func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 0) -> Date {
        paris.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    private func make(_ now: Date, field: VacationCalendar.Field = .start) -> VacationCalendar {
        VacationCalendar(VacationDraft(Vacation(), now: now, calendar: paris), field: field, now: now)
    }

    @Test(arguments: [(2026, 11, 6), (2026, 12, 5), (2024, 2, 5), (2027, 2, 5)])
    func wholeWeeks(year: Int, month: Int, rows: Int) throws {
        let first = date(year, month, 1)
        let weeks = make(first).weeks
        #expect(weeks.count == rows)
        for week in weeks {
            #expect(week.map { paris.component(.weekday, from: $0) } == [2, 3, 4, 5, 6, 7, 1])
        }
        let days = try #require(paris.range(of: .day, in: .month, for: first))
        let dates = weeks.joined().filter { paris.isDate($0, equalTo: first, toGranularity: .month) }
        #expect(dates == days.map { date(year, month, $0) })
    }

    @Test func newYearWithoutLosingPlace() {
        var selection = make(date(2026, 12, 25, hour: 21))
        let initialGrid = selection.weeks
        selection.select(date(2026, 12, 26))
        #expect(selection.field == .end)
        selection.select(date(2027, 1, 1))
        #expect(selection.weeks == initialGrid)
        #expect(selection.dayCount == 7)
        selection.move(months: 1)
        #expect(paris.isDate(selection.month, equalTo: date(2027, 1, 1), toGranularity: .month))
        selection.goToToday()
        #expect(selection.cursor == date(2026, 12, 25))
        #expect(selection.weeks == initialGrid && selection.dayCount == 7)
        selection.focus(.end)
        #expect(selection.cursor == date(2027, 1, 1))
        selection.move(days: -7)
        #expect(selection.cursor == selection.today)
        selection.move(days: 1)
        selection.select(selection.cursor)
        #expect(selection.dayCount == 1)
    }

    @Test func invalidRangeAndOptionalDates() {
        let now = date(2026, 12, 25, hour: 9)
        var draft = VacationDraft(Vacation(), now: now, calendar: paris)
        draft.reply.responseSubject = "En congés"
        var selection = VacationCalendar(draft, field: .start, now: now)
        selection.select(date(2027, 1, 1))
        selection.select(now)
        #expect(!selection.inOrder && selection.dayCount == nil)
        draft.apply(selection)
        #expect(!draft.hasStart && !draft.hasEnd)
        selection.clear(.end)
        draft.apply(selection)
        #expect(draft.hasStart && draft.value.endTime == nil)
        let reopened = VacationCalendar(draft, field: .end, now: now)
        #expect(reopened.cursor == draft.start)
        selection.select(date(2027, 1, 2))
        selection.clear(.start)
        draft.apply(selection)
        #expect(draft.hasEnd && draft.value.startTime == nil)
        selection.clear(.end)
        draft.apply(selection)
        #expect(draft.value.startTime == nil && draft.value.endTime == nil)
        #expect(draft.reply.responseSubject == "En congés")
    }

    @Test(arguments: [(3, 29, 71), (10, 25, 73)])
    func localDaysAcrossClockChange(month: Int, day: Int, hours: Int) throws {
        let midday = date(2026, month, day, hour: 12)
        var draft = VacationDraft(Vacation(), now: midday, calendar: paris)
        var selection = VacationCalendar(draft, field: .start, now: midday)
        selection.select(date(2026, month, day - 1, hour: 18))
        selection.move(days: 2)
        selection.select(selection.cursor)
        #expect(selection.dayCount == 3)
        #expect(selection.cursor == date(2026, month, day + 1))
        #expect(selection.weeks.joined().contains(selection.cursor))
        draft.apply(selection)
        let first = try #require(draft.value.startTime.flatMap(Int64.init))
        let exclusive = try #require(draft.value.endTime.flatMap(Int64.init))
        #expect(exclusive - first == Int64(hours) * 3_600_000)
        let saved = VacationDraft(draft.value, calendar: paris)
        let reopened = VacationCalendar(saved, field: .end, now: midday)
        #expect(reopened.start == selection.start && reopened.end == selection.end)
    }

    @Test func directEntry() throws {
        var selection = make(date(2026, 12, 25))
        let leapDay = try #require(selection.typedDay(" 29/2/2028 "))
        #expect(leapDay == date(2028, 2, 29))
        for invalid in ["", "31/02/2027", "29/02/2027", "14/13/2027", "01/00/2026", "5/02/27", "2//2026", "+1/4/2027"] {
            #expect(selection.typedDay(invalid) == nil)
        }
        selection.select(leapDay)
        #expect(selection.weeks.joined().contains(leapDay))
    }
}
