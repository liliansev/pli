import Foundation
import Testing
@testable import PliKit

private func read(_ event: String, head: String = "METHOD:REQUEST") -> Invitation? {
    Invitation(Data("BEGIN:VCALENDAR\r\nVERSION:2.0\r\n\(head)\r\nBEGIN:VEVENT\r\n\(event.replacingOccurrences(of: "\n", with: "\r\n"))\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n".utf8))
}
private func at(_ text: String) -> Date { try! Date(text, strategy: .iso8601) }

@Suite struct InvitationTests {
    @Test func aGoogleInvitation() throws {
        let one = try #require(read(#"""
        DTSTART:20270114T130000Z
        DTEND:20270114T140000Z
        SUMMARY:Point chantier\, deuxième
          étage
        LOCATION:12 rue des Lilas\nLyon
        DESCRIPTION:Apporter les plans.
        STATUS:CONFIRMED
        BEGIN:VALARM
        DESCRIPTION:This is an event reminder
        END:VALARM
        """#))
        #expect(one.title == "Point chantier, deuxième étage" && one.place == "12 rue des Lilas\nLyon" && one.notes == "Apporter les plans.")
        #expect(one.start == at("2027-01-14T13:00:00Z") && one.end == at("2027-01-14T14:00:00Z") && !one.isAllDay && one.rhythm == nil && !one.isCancelled)
    }

    /// L'heure est celle du lieu, avec l'heure d'été.
    @Test(arguments: [("Romance Standard Time", "08"), ("\"Europe/Paris\"", "08"), ("/citadel.org/20210210_1/Europe/Paris", "08"), ("Eastern Standard Time", "14")]) func timeZones(_ zone: String, _ hour: String) {
        #expect(read("DTSTART;TZID=\(zone):20270714T100000\nDURATION:PT1H30M\nSUMMARY:X")?.start == at("2027-07-14T\(hour):00:00Z"))
    }
    @Test func theZoneIsKept() {
        #expect(read("DTSTART;TZID=Eastern Standard Time:20270714T100000")?.zone?.identifier == "America/New_York")
        #expect(read("DTSTART:20270714T100000Z")?.zone == .gmt && read("DTSTART:20270714T100000")?.start != nil && read("DTSTART:20270714T100000")?.zone == nil && read("DTSTART;VALUE=DATE:20270714")?.zone == nil)
    }
    @Test func aZoneWeDoNotKnowIsNotGuessed() { #expect(read("DTSTART;TZID=Chez moi:20270714T100000\nSUMMARY:X") == nil) }

    @Test func wholeDaysAndLengths() throws {
        let day = try #require(read("DTSTART;VALUE=DATE:20270114\nDTEND;VALUE=DATE:20270115\nSUMMARY:Congé")), calendar = Calendar.current
        #expect(day.isAllDay && calendar.isDate(day.start, inSameDayAs: day.end) && calendar.component(.day, from: day.start) == 14)
        let trip = try #require(read("DTSTART;VALUE=DATE:20270114\nDTEND;VALUE=DATE:20270117\nSUMMARY:Salon"))
        #expect(calendar.component(.day, from: trip.end) == 16)
        let short = try #require(read("DTSTART:20270114T130000Z\nDURATION:PT1H30M"))
        #expect(short.end.timeIntervalSince(short.start) == 5_400 && short.title == "Rendez-vous")
    }

    @Test func rhythms() throws {
        let one = try #require(read("DTSTART:20270114T130000Z\nRRULE:FREQ=WEEKLY;INTERVAL=2;BYDAY=TU,TH;UNTIL=20270601T000000Z;WKST=MO")?.rhythm)
        #expect(one.unit == .week && one.every == 2 && one.days.map(\.weekday) == [3, 5] && one.until == at("2027-06-01T00:00:00Z"))
        #expect(read("DTSTART:20270114T130000Z\nRRULE:FREQ=MONTHLY;BYDAY=-1FR;COUNT=6")?.rhythm == Invitation.Rhythm(unit: .month, count: 6, days: [.init(weekday: 6, rank: -1)]))
        // Une règle qu'on ne sait pas dire à l'agenda : le fichier s'ouvre tel quel.
        #expect(read("DTSTART:20270114T130000Z\nRRULE:FREQ=MONTHLY;BYSETPOS=2;BYDAY=TU") == nil)
        // Une séance sautée non plus : l'agenda la montrerait quand même.
        #expect(read("DTSTART:20270114T130000Z\nRRULE:FREQ=WEEKLY\nEXDATE:20270121T130000Z") == nil)
    }

    @Test func cancelledRepliedOrBroken() {
        #expect(read("DTSTART:20270114T130000Z", head: "METHOD:CANCEL")?.isCancelled == true && read("DTSTART:20270114T130000Z\nSTATUS:CANCELLED")?.isCancelled == true)
        #expect(read("DTSTART:20270114T130000Z", head: "METHOD:REPLY") == nil)
        for text in ["SUMMARY:Sans date", "DTSTART:bientôt", "DTSTART:2027", "DTSTART:20270114T130000Z\nDTEND:20270113T130000Z", ":::", ""] { #expect(read(text) == nil, "\(text)") }
        #expect(Invitation(Data()) == nil && Invitation(Data([0xff, 0xfe, 0x00])) == nil)
    }
}
