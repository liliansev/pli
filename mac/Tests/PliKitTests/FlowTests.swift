import Foundation
import Testing
@testable import PliKit

private extension DemoServer { func clear() { messages = [] } }

/// La courbe des mails reçus et traités.
@Suite @MainActor struct FlowTests {
    private static let paris: Calendar = { var one = Calendar(identifier: .gregorian); one.timeZone = TimeZone(identifier: "Europe/Paris")!; return one }()
    private func at(_ month: Int, _ day: Int, _ hour: Int = 10, year: Int = 2026) -> Date { Self.paris.date(from: DateComponents(year: year, month: month, day: day, hour: hour))! }

    /// Douze périodes qui se touchent, la dernière en cours. Une semaine commence le lundi, même quand l'année change.
    @Test func cutsTheYear() {
        for step in Flow.Step.allCases {
            let spans = Flow.spans(step, at(1, 1, year: 2027), Self.paris)
            #expect(spans.count == 12 && zip(spans, spans.dropFirst()).allSatisfy { $0.end == $1.start } && Set(spans.map(\.key)).count == 12)
            #expect(spans.last.map { $0.start <= at(1, 1, year: 2027) && $0.end > at(1, 1, year: 2027) } == true)
        }
        #expect(Flow.spans(.weeks, at(1, 1, year: 2027), Self.paris).last?.start == at(12, 28, 0) && Flow.spans(.weeks, at(12, 27, 23), Self.paris).last?.start == at(12, 21, 0))
        #expect(Flow.spans(.months, at(12, 27), Self.paris).first?.start == at(1, 1, 0))
    }

    /// Rien tant qu'un mois manque, rien avant la première lettre, et jamais plus de traités que de reçus.
    @Test func showsOnlyWhatIsWhole() {
        let now = at(12, 27), spans = Flow.spans(.months, now, Self.paris)
        var flow = Flow()
        for (index, span) in spans.enumerated().dropFirst() { flow.learn(span, received: index < 9 ? 0 : 10 * index, waiting: index == 11 ? 500 : 4, now) }
        #expect(flow.points(.months, now, Self.paris).isEmpty && !flow.isKnown(.months, now, Self.paris))
        flow.learn(spans[0], received: 0, waiting: 0, now)
        let points = flow.points(.months, now, Self.paris)
        #expect(points.map(\.received) == [90, 100, 110] && points.map(\.treated) == [86, 96, 0] && points.map(\.isNow) == [false, false, true])
        #expect(flow.points(.weeks, now, Self.paris).isEmpty)
        // Le mois suivant commence : la courbe reste, sans lui.
        #expect(flow.points(.months, at(1, 1, 0, year: 2027), Self.paris).map(\.received) == [90, 100, 110])
        // Un mail effacé pour de bon a quand même été reçu.
        flow.learn(spans[9], received: 70, waiting: 0, now)
        #expect(flow.points(.months, now, Self.paris).first?.received == 90)
        flow.forget(before: at(1, 5, year: 2027), Self.paris)
        #expect(flow.counts.count == 11 && flow.counts[spans[0].key] == nil)
    }

    /// Le mois en cours se recompte souvent, un mois fini et vidé presque jamais.
    @Test func asksAgainOnlyWhenNeeded() {
        let now = at(12, 27), spans = Flow.spans(.months, now, Self.paris), (old, last) = (spans[3], spans[11])
        var flow = Flow()
        #expect(flow.isStale(old, now))
        flow.learn(old, received: 5, waiting: 0, now)
        flow.learn(last, received: 5, waiting: 0, now)
        #expect(flow.isFinal(old) && !flow.isFinal(last) && !flow.isStale(old, now.addingTimeInterval(3600)) && flow.isStale(last, now.addingTimeInterval(60)))
        flow.learn(old, received: nil, waiting: 2, now)
        #expect(flow.isStale(old, now.addingTimeInterval(700)) && flow.counts[old.key]?.received == 5)
        // Compté dans les dernières minutes du mois : il en est arrivé depuis.
        flow.learn(last, received: 9, waiting: 0, last.end.addingTimeInterval(-300))
        #expect(!flow.isFinal(last) && flow.isStale(last, last.end.addingTimeInterval(7200)))
    }

    @Test func theSampleLooksLikeAYear() {
        for day in [1, 14, 27] {
            let now = at(12, day, 0), flow = Flow.sample(now, Self.paris)
            for step in Flow.Step.allCases {
                let points = flow.points(step, now, Self.paris)
                #expect(points.count == 12 && points.allSatisfy { $0.treated >= 0 && $0.treated <= $0.received } && points[0].received > 0)
            }
        }
    }

    private func year(_ me: String, _ server: DemoServer) async {
        await server.clear()
        // Ce mois-ci : quatre reçus. Un non lu dans Inbox, un lu, un archivé sans être lu, un à la corbeille.
        await server.put("a", "a", from: zoe, to: me, days: 0, ["INBOX", "UNREAD"])
        await server.put("b", "b", from: zoe, to: me, days: 0, ["INBOX"])
        await server.put("c", "c", from: zoe, to: me, days: 0, ["UNREAD"])
        await server.put("d", "d", from: zoe, to: me, days: 0, ["TRASH"])
        // Ni les miens, ni un brouillon, ni un indésirable, ni une note à moi-même.
        await server.put("e", "e", from: me, to: zoe, days: 0, ["SENT"])
        await server.put("f", "f", from: me, to: zoe, days: 0, ["DRAFT"])
        await server.put("g", "g", from: zoe, to: me, days: 0, ["SPAM", "UNREAD"])
        await server.put("h", "h", from: me, to: me, days: 0, ["SENT", "INBOX", "UNREAD"])
        // Il y a plus de deux mois, un non lu oublié. Il y a plus d'un an, rien ne se compte.
        await server.put("i", "i", from: zoe, to: me, days: 75, ["INBOX", "UNREAD"])
        await server.put("j", "j", from: zoe, to: me, days: 500, ["INBOX", "UNREAD"])
    }

    @Test func countsWithGmail() async throws {
        let (box, server) = try await mailbox { await year($1, $0) }
        #expect(box.flow == Flow(), "rien ne se compte tant qu'on ne regarde pas l'accueil")
        box.lookHome(true)
        try await wait("compté") { !box.isCounting && box.flow.isKnown(.months, Date()) && box.flow.isKnown(.weeks, Date()) }
        let months = box.flow.points(.months, Date()), weeks = box.flow.points(.weeks, Date())
        #expect(months.last?.received == 4 && months.last?.treated == 3 && weeks.last?.received == 4 && weeks.last?.treated == 3)
        #expect(months.first?.received == 1 && months.first?.treated == 0 && (3...4).contains(months.count))
        // Lu, il est traité, et une période finie ne redemande que ce qui attend.
        box.flow.counts = box.flow.counts.mapValues { .init(received: $0.received, waiting: $0.waiting, readAt: $0.readAt.addingTimeInterval(-3000)) }
        _ = try await server.send(GmailRequest(.post, "messages", "batchModify").with(["ids": ["a", "i"], "removeLabelIds": ["UNREAD"]]))
        await box.countFlow()
        #expect(box.flow.points(.months, Date()).allSatisfy { $0.received == $0.treated })
        box.stop()
    }

    /// Le compte se garde sur ce Mac, et se tait quand on l'a refusé.
    @Test func remembersAndObeys() async throws {
        let transport = Flaky(), library = Library(url: nil)
        await year("camille@atelier-roche.example", transport.demo)
        let box = try await open(transport, library: library)
        box.preferences.countsWeek = false
        box.lookHome(true)
        await box.countFlow()
        #expect(box.flow == Flow())
        box.preferences.countsWeek = true
        await box.countFlow()
        await box.saved()
        #expect(box.flow.isKnown(.weeks, Date()) && !box.isFlowCut)
        let kept = await library.state(Flow.self, "flow")
        #expect(kept == box.flow)
        // Tout vient d'être compté : revenir à l'accueil ne redemande rien.
        try await quiet(box)
        transport.reads = 0
        await box.countFlow()
        #expect(transport.reads == 0)
        box.stop()
    }

    /// Gmail se tait en route : l'écran le sait, et la fois suivante finit le travail.
    @Test func finishesLater() async throws {
        let transport = Flaky()
        await year("camille@atelier-roche.example", transport.demo)
        let box = try await open(transport)
        try await quiet(box)
        transport.isCut = true
        box.lookHome(true)
        try await wait("coupé") { box.isFlowCut && !box.isCounting }
        #expect(box.flow.points(.months, Date()).isEmpty)
        transport.isCut = false
        await box.countFlow()
        #expect(!box.isFlowCut && box.flow.points(.months, Date()).last?.received == 4)
        box.stop()
    }
}
