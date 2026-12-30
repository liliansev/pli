import Foundation
import Testing
@testable import PliKit

@Suite struct SettingsTests {
    @Test func signaturesStaySeparate() {
        let work = SendAs(sendAsEmail: "pro@pli.example", signature: "<b>Camille</b>")
        let home = SendAs(sendAsEmail: "moi@pli.example", signature: "Camille<br>Roche")
        var drafts = [work, home].map(SignatureDraft.init)
        #expect(drafts[0].formatted && drafts[0].text == "Camille" && !drafts[0].changed)
        #expect(!drafts[1].formatted && drafts[1].text == "Camille\nRoche")
        drafts[0].text = " Camille\nDesign <web> & édition  "
        drafts[1].text = "À bientôt !"
        #expect(drafts[0].changed && drafts[0].html == "Camille<br>Design &lt;web&gt; &amp; édition")
        drafts[0].markSaved()
        #expect(!drafts[0].changed && !drafts[0].formatted && drafts[1].changed)
        drafts[1].reset()
        #expect(drafts[1].text == "Camille\nRoche")
        drafts[0].text = ""
        #expect(drafts[0].changed && drafts[0].html.isEmpty)
        drafts[0].reset()
        #expect(drafts[0].text == "Camille\nDesign <web> & édition")
    }

    @Test func automaticReply() {
        var draft = VacationDraft(Vacation())
        #expect(!draft.changed && draft.problem == nil)
        draft.reply.enableAutoReply = true
        draft.reply.responseSubject = "  "
        draft.reply.responseBodyPlainText = "\n"
        #expect(draft.changed && draft.problem != nil)
        draft.reply.responseSubject = "De retour lundi"
        #expect(draft.problem == nil && draft.value.startTime == nil && draft.value.endTime == nil)
        draft.hasStart = true
        draft.hasEnd = true
        draft.end = draft.start.addingTimeInterval(-90_000)
        #expect(draft.problem != nil)
        draft.reset()
        #expect(!draft.changed && !draft.hasStart && !draft.hasEnd && !draft.reply.enableAutoReply)
    }

    @Test(arguments: [(3, 29, 23), (10, 25, 25)])
    func lastDayIsInclusive(month: Int, day: Int, hours: Int) throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "Europe/Paris"))
        let noon = try #require(calendar.date(from: DateComponents(year: 2026, month: month, day: day, hour: 12)))
        var draft = VacationDraft(Vacation(), now: noon, calendar: calendar)
        draft.hasStart = true
        draft.hasEnd = true
        draft.end = noon
        #expect(draft.problem == nil)
        let first = try #require(draft.value.startTime.flatMap(Int64.init))
        let exclusive = try #require(draft.value.endTime.flatMap(Int64.init))
        #expect(exclusive - first == Int64(hours) * 3_600_000)
        draft.markSaved()
        #expect(!draft.changed)
        let reopened = VacationDraft(draft.value, calendar: calendar)
        #expect(calendar.isDate(reopened.start, inSameDayAs: noon))
        #expect(calendar.isDate(reopened.end, inSameDayAs: noon))
        #expect(!reopened.changed)
        draft.hasEnd = false
        #expect(draft.changed && draft.value.endTime == nil)
        draft.reset()
        #expect(!draft.changed && draft.value == reopened.value)
    }

    @Test func editingMessageKeepsOriginalTimes() {
        var reply = Vacation()
        reply.startTime = "1788023550000"
        reply.endTime = "1788196350000"
        var draft = VacationDraft(reply)
        draft.reply.responseBodyPlainText = "Bonjour !"
        #expect(draft.value.startTime == reply.startTime && draft.value.endTime == reply.endTime)
    }
}
