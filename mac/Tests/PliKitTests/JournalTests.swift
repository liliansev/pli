import Foundation
import Testing
@testable import PliKit

@Suite struct JournalTests {
    private static let paris: Calendar = { var one = Calendar(identifier: .gregorian); one.timeZone = TimeZone(identifier: "Europe/Paris")!; return one }()
    private func at(_ month: Int, _ day: Int, _ hour: Int = 10, year: Int = 2026) -> Date { Self.paris.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }
    private func sat(_ date: Date, _ count: Int, _ seconds: Double, clear: Bool = true) -> Journal.Sitting { .init(id: UUID(), date: date, count: count, quick: count, seconds: seconds, isClear: clear) }

    @Test func keepsTheBest() {
        var journal = Journal()
        // Trop peu pour en faire un exploit.
        journal.note(sat(at(12, 1), 2, 20))
        #expect(journal.fastest == nil && journal.biggest == nil && !journal.isEmpty)
        let first = sat(at(12, 2), 12, 600)
        journal.note(first)
        // Le premier record ne bat personne.
        #expect(journal.fastest == first && journal.feat(first.id) == nil)
        let quicker = sat(at(12, 3), 8, 360), longer = sat(at(12, 4), 30, 1500, clear: false), slower = sat(at(12, 5), 10, 900)
        for one in [quicker, longer, slower] { journal.note(one) }
        #expect(journal.fastest == quicker && journal.feat(quicker.id) == .fastest)
        #expect(journal.biggest == longer && journal.feat(longer.id) == .biggest && journal.feat(slower.id) == nil)
        // La même séance, annulée jusqu'au bout, disparaît.
        var none = longer
        none.count = 0
        journal.note(none)
        #expect(journal.biggest == first)
    }

    @Test func comparesTheSameDays() {
        var journal = Journal()
        // Lundi 14 et vendredi 18, puis lundi 21 et mercredi 23 décembre 2026.
        for (day, count) in [(14, 3), (18, 6), (21, 4), (23, 1)] { for _ in 0..<count { journal.noteReply(at(12, day), Self.paris) } }
        journal.note(sat(at(12, 20, 23), 7, 300))
        journal.note(sat(at(12, 21, 0), 9, 300))
        let wednesday = at(12, 23, 18)
        #expect(journal.week(wednesday, Self.paris) == .init(replies: 5, treated: 9, quick: 9))
        // Mercredi se compare au mercredi d'avant : les six de vendredi n'étaient pas encore faites.
        #expect(journal.week(wednesday, ago: 1, Self.paris) == .init(replies: 3))
        #expect(journal.week(at(12, 27, 23), ago: 1, Self.paris) == .init(replies: 9, treated: 7, quick: 7))
        let best = journal.bestWeek(Self.paris)
        #expect(best?.replies == 9 && best?.monday == at(12, 14, 0))
    }

    /// La semaine se dessine du lundi au dimanche, et ne se vante que de ce qui est mieux.
    @Test func drawsTheWeek() {
        var journal = Journal()
        #expect(journal.days(at(12, 23), Self.paris).map(\.replies) == Array(repeating: 0, count: 7) && journal.gain(at(12, 23), Self.paris) == nil)
        for (day, count) in [(14, 3), (18, 6), (21, 4), (23, 1)] { for _ in 0..<count { journal.noteReply(at(12, day), Self.paris) } }
        // Deux tris le même jour s'ajoutent. Celui de dimanche soir reste à la semaine d'avant.
        for (day, hour, count) in [(20, 23, 7), (21, 0, 9), (21, 18, 3)] { journal.note(sat(at(12, day, hour), count, 300)) }
        let days = journal.days(at(12, 23, 18), Self.paris)
        #expect(days.map(\.replies) == [4, 0, 1, 0, 0, 0, 0] && days.map(\.treated) == [12, 0, 0, 0, 0, 0, 0])
        #expect(days.first?.date == at(12, 21, 0) && days.last?.date == at(12, 27, 0))
        #expect(journal.gain(at(12, 23, 18), Self.paris) == .init(count: 2, isReplies: true))
        // Vendredi, la semaine d'avant en avait neuf : on compare les tris, qui sont mieux.
        #expect(journal.gain(at(12, 25, 18), Self.paris) == nil && journal.gain(at(12, 27, 23), Self.paris) == .init(count: 5, isReplies: false))
    }

    /// La boîte d'exemple a déjà deux semaines derrière elle, jamais un jour à venir.
    @Test(arguments: [21, 23, 27]) func theSampleStopsToday(_ day: Int) {
        let now = at(12, day, 8), journal = Journal.sample(now, Self.paris)
        let days = journal.days(now, Self.paris)
        #expect(days.filter { $0.date > now }.allSatisfy { $0.replies == 0 && $0.treated == 0 } && days[0].replies > 0)
        #expect(journal.sittings.allSatisfy { $0.date <= now } && journal.fastest != nil && journal.gain(now, Self.paris) != nil)
    }

    @Test func crossesTheYear() {
        var journal = Journal()
        journal.noteReply(at(12, 31, year: 2026), Self.paris)
        journal.noteReply(at(1, 1, year: 2027), Self.paris)
        #expect(journal.week(at(1, 2, year: 2027), Self.paris).replies == 2 && journal.bestWeek(Self.paris)?.replies == 2)
    }

    @Test func forgetsTheOldNotTheBest() throws {
        var journal = Journal()
        let best = sat(at(1, 10, year: 2025), 40, 200)
        journal.note(best)
        journal.note(sat(at(1, 11, year: 2025), 10, 900))
        journal.noteReply(at(1, 10, year: 2025), Self.paris)
        journal.note(sat(at(12, 20, year: 2026), 6, 500))
        journal.noteReply(at(12, 20, year: 2026), Self.paris)
        #expect(journal.sittings.count == 2 && journal.fastest == best && journal.replies.count == 1)
        #expect(try JSONDecoder().decode(Journal.self, from: JSONEncoder().encode(journal)) == journal)
    }
}

@Suite struct SortingPaceTests {
    /// Pas d'estimation sur deux messages ; ensuite, ce sont les derniers tris qui comptent.
    @Test func learnsMyPace() {
        var journal = Journal()
        func note(_ days: Double, _ count: Int, _ seconds: Double) { journal.note(.init(id: UUID(), date: Date().addingTimeInterval(-days * 86_400), count: count, quick: 0, seconds: seconds, isClear: false)) }
        note(1, 2, 60)
        #expect(journal.pace == nil)
        note(2, 8, 240)
        #expect(journal.pace == 30)
        for day in 3..<13 { note(Double(day), 5, 150) }
        note(40, 5, 9000)
        #expect(journal.pace == 30)
    }
    @Test func saysHowLong() { #expect([10, 60, 61, 3600, 3900, 5400].map { Sorting.span($0) } == ["1 min", "1 min", "2 min", "1 h", "1 h 05", "1 h 30"]) }
}

@Suite struct QuickTests {
    @Test(arguments: ["Tu es libre mardi à 14 h ?", "Salut,\n\nTu peux me confirmer l’adresse ?\n\nMerci !", "On se retrouve à la gare ou au bureau ? Et à quelle heure ?", "Can you send me the address?", "Tu es libre mardi pour faire le point ?"])
    func fits(_ text: String) { #expect(Quick.fits(text) && Ask.find(text) != nil) }

    @Test(arguments: [
        "Peux-tu relire le contrat ?", "Tu pourrais me préparer un devis pour jeudi ?", "Peux-tu remplir le formulaire ?", "Tu m’envoies le compte rendu ?", "Tu pourrais nous faire un logo ?",
        "On se voit mardi ? À quelle heure ? Et qui apporte le café ?",
        "Tu viens ? " + String(repeating: "Voici toute l’histoire. ", count: 20),
    ])
    func needsMore(_ text: String) { #expect(!Quick.fits(text)) }

    @Test func aimsLong() { #expect([1, 2, 5, 6, 10].map(Quick.minutes) == [2, 3, 8, 9, 15]) }
}

@MainActor @Suite struct QuickHomeTests {
    /// Ce qui se règle en deux minutes : une question courte, sans fichier, venue de quelqu'un, et encore dans Inbox.
    @Test func findsThem() async throws {
        let (box, _) = try await mailbox { server, me in
            func ask(_ name: String, _ body: String, file: Bool = false, _ labels: [String] = ["INBOX"]) async { await server.put(name, name, from: "\(name)@exemple.example", to: me, days: 0.1, labels, body, file: file) }
            await ask("court", "Tu es libre mardi ?")
            await ask("lourd", "Tu peux relire le contrat ?")
            await ask("joint", "C’est bon pour toi ?", file: true)
            await ask("range", "Tu viens samedi ?", [])
            // La question est courte, mais un long message l'a suivie.
            await ask("suite", "On garde jeudi ?")
            await server.put("suite2", "suite", from: "suite@exemple.example", to: me, days: 0.05, ["INBOX"], String(repeating: "Voici le détail du dossier. ", count: 20))
        }
        try await quiet(box)
        box.lookHome(true)
        for _ in 0..<300 where !box.home.isReady { try await Task.sleep(for: .milliseconds(5)) }
        func item(_ name: String) -> Home.Item? { box.home.answers.first { $0.id == "p:\(name)@exemple.example" } }
        #expect(item("court")?.isQuick == true)
        for name in ["lourd", "joint", "suite"] { #expect(item(name) != nil, "\(name)") }
        #expect(["lourd", "joint", "suite"].allSatisfy { item($0)?.isQuick == false })
        #expect(box.quickKeys.contains("p:court@exemple.example") && !box.quickKeys.contains("p:range@exemple.example"))
        let row = try #require(box.shown.first { $0.key == "p:court@exemple.example" })
        #expect(box.isQuick(row))
        box.dismiss([row], .archive)
        #expect(!box.quickKeys.contains("p:court@exemple.example"))
    }
}
