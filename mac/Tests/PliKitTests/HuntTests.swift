import Foundation
import Testing
@testable import PliKit

private let month = Criteria { ($0.kind, $0.turn, $0.period) = (.people, .waiting, .month) }
private let answer = Criteria { ($0.kind, $0.turn, $0.period) = (.people, .answer, .month) }

private func news(_ s: DemoServer, _ me: String, _ count: Int) async {
    for i in 0..<count { await s.put("n\(i)", "tn\(i)", from: "info@lettre\(i).example", to: me, days: 0.01 + Double(i) * 0.01, ["INBOX"], headers: ["List-Id": "<l\(i)>"]) }
}
/// Zoé est-elle dans la liste, une fois tout lu ?
@MainActor private func shows(_ folder: String, _ c: Criteria, _ fill: (DemoServer, String) async throws -> Void) async throws -> Bool {
    let (box, _) = try await mailbox(fill)
    if folder != "INBOX" { box.setView(folder) }
    // « Toute la boîte » n'est pas un dossier : seule une vue y cherche.
    if folder == "ALL" { box.views = [SavedView(id: "vue-t", name: "T", scope: "ALL", criteria: c)]; box.setView("vue-t") } else { box.filter(c) }
    // Jamais une réponse fausse, même un instant.
    var flash = false
    for _ in 0..<400 where box.status != .ready { flash = flash || box.shown.contains { $0.key == Z }; try await Task.sleep(for: .milliseconds(3)) }
    for _ in 0..<40 where box.hasMore { await box.loadMore() }
    #expect(!box.hasMore, "la recherche finit")
    let there = box.shown.contains { $0.key == Z }
    #expect(there || !flash, "montrée puis retirée")
    return there
}

@MainActor @Suite struct HuntTests {
    @Test func waiting() async throws {
        #expect(try await shows("ALL", month) { s, me in await s.put("a", "ta", from: me, to: zoe, days: 5, ["SENT"]) })
        // Elle a répondu ailleurs : dans un fil archivé, ou dans la boîte derrière soixante plus récents.
        #expect(try await !shows("ALL", month) { s, me in
            await s.put("a", "ta", from: me, to: zoe, days: 5, ["SENT"])
            await s.put("b", "tb", from: zoe, to: me, days: 2, []) })
        #expect(try await !shows("ALL", month) { s, me in
            await news(s, me, 60)
            await s.put("a", "ta", from: me, to: zoe, days: 5, ["SENT"])
            await s.put("b", "tb", from: zoe, to: me, days: 2, ["INBOX"]) })
        // Dans Discussions et Archives : ma réponse est partie dans un nouveau fil, sa question compte quand même.
        #expect(try await shows("INBOX", month) { s, me in
            await s.put("b", "tb", from: zoe, to: me, days: 50, ["INBOX"])
            await s.put("a", "ta", from: me, to: zoe, days: 1, ["SENT"]) })
        #expect(try await shows("ARCHIVE", Criteria { $0.turn = .waiting }) { s, me in
            await s.put("b", "tb", from: zoe, to: me, days: 5, ["Label_1"])
            await s.put("a", "tb", from: me, to: zoe, days: 1, ["SENT"]) })
        // Avec un autre critère, qui porte sur un autre message du fil.
        for (word, found) in [("canoé", true), ("facture", false)] {
            #expect(try await shows("INBOX", month.with { $0.words = word }) { s, me in
                await s.put("b", "tb", from: zoe, to: me, days: 5, ["INBOX"], "On prend le canoé ?")
                await s.put("a", "tb", from: me, to: zoe, days: 1, ["SENT"], "Oui") } == found)
        }
    }

    @Test func answering() async throws {
        #expect(try await shows("INBOX", answer) { s, me in await s.put("b", "tb", from: zoe, to: me, days: 5, ["INBOX"]) })
        // J'ai répondu dans un autre fil, même loin derrière trente envois plus récents.
        #expect(try await !shows("INBOX", answer) { s, me in
            await s.put("b", "tb", from: zoe, to: me, days: 12, ["INBOX"])
            await s.put("a", "ta", from: me, to: zoe, days: 11, ["SENT"])
            for i in 0..<30 { await s.put("s\(i)", "ts\(i)", from: me, to: "p\(i)@exemple.example", days: Double(i) / 10, ["SENT"]) } })
        // Seule une vraie réaction clôt l'échange, quelle que soit la langue.
        for (text, emoji, found) in [("Bonjour, Paul a réagi à ta proposition, tu en penses quoi ?", nil, true), ("The client reacted badly, call me 😅", nil, true),
                                     ("Zoé hat über Gmail mit 👍 reagiert", "👍", false), ("Zoé a réagi avec 👍", "👍", false)] as [(String, String?, Bool)] {
            #expect(try await shows("INBOX", answer) { s, me in await s.put("b", "tb", from: zoe, to: me, days: 1, ["INBOX"], text, emoji: emoji) } == found, "\(text)")
        }
    }

    @Test func criteriaMeetOnTheThread() async throws {
        func thread(_ s: DemoServer, _ me: String) async {
            await s.put("a", "ta", from: zoe, to: me, days: 5, ["INBOX", "STARRED", "Label_1"], file: true)
            await s.put("b", "ta", from: me, to: zoe, days: 4, ["SENT"], "Le mot canoé-kayak")
            await s.put("c", "ta", from: zoe, to: me, days: 1, ["INBOX", "UNREAD"], "Relance promo")
        }
        for (folder, c) in [
            ("STARRED", Criteria { $0.unread = true }), ("INBOX", Criteria { ($0.unread, $0.starred) = (true, true) }), ("INBOX", Criteria { ($0.unread, $0.files) = (true, true) }),
            ("INBOX", Criteria { $0.words = "kayak" }), ("ALL", Criteria { ($0.words, $0.unread) = ("kayak", true) }), ("Label_1", Criteria { ($0.unread, $0.period) = (true, .week) }),
            ("ALL", Criteria { ($0.labels, $0.period, $0.unread) = (["Label_1", "Label_2"], .week, true) }), ("ALL", Criteria { $0.without = "bon de relance" }), ("SENT", Criteria { $0.unread = true }),
        ] { #expect(try await shows(folder, c, thread), "\(folder) \(c.parts([]).map(\.text))") }
        for c in [Criteria { $0.without = "promo" }, Criteria { $0.without = "rien, relance promo" }, Criteria { ($0.labels, $0.unread) = (["Label_2"], true) }, Criteria { $0.period = .overMonth }] {
            #expect(try await !shows("ALL", c, thread), "\(c.parts([]).map(\.text))")
        }
        // Deux fils différents ne font pas un fil qui répond à tout.
        #expect(try await !shows("INBOX", Criteria { ($0.unread, $0.files) = (true, true) }) { s, me in
            await s.put("a", "ta", from: zoe, to: me, days: 5, ["INBOX"], file: true)
            await s.put("b", "tb", from: zoe, to: me, days: 4, ["INBOX", "UNREAD"]) })
    }

    @Test func oldMeansNothingRecent() async throws {
        let old = Criteria { $0.period = .overMonth }
        #expect(try await shows("INBOX", old) { s, me in await s.put("a", "ta", from: zoe, to: me, days: 60, ["INBOX"]) })
        #expect(try await !shows("INBOX", old) { s, me in
            await news(s, me, 60)
            await s.put("a", "ta", from: zoe, to: me, days: 60, ["INBOX"])
            await s.put("b", "tb", from: zoe, to: me, days: 2, []) })
        // Une correspondance très active ne se lit pas en entier.
        #expect(try await !shows("INBOX", old) { s, me in
            await s.put("a", "ta", from: zoe, to: me, days: 60, ["INBOX"])
            for i in 0..<130 { await s.put("b\(i)", "tb\(i)", from: zoe, to: me, days: Double(i) / 10, []) } })
    }

    /// Une réaction arrivée pendant que l'app est ouverte sort aussitôt de « À répondre ».
    @Test func arrivals() async throws {
        let (box, server) = try await mailbox { s, me in await s.put("b", "tb", from: zoe, to: me, days: 5, ["INBOX"]) }
        box.filter(answer)
        try await quiet(box)
        #expect(box.shown.contains { $0.key == Z })
        await server.put("r", "tb", from: zoe, to: "camille@atelier-roche.example", days: 0, ["INBOX"], "Zoé a réagi avec 👍", emoji: "👍")
        await box.sync()
        try await wait("close") { !box.shown.contains { $0.key == Z } }
        await server.put("c", "tc", from: zoe, to: "camille@atelier-roche.example", days: 0, ["INBOX"], "Alors ?")
        await box.sync()
        try await wait("de retour") { box.shown.contains { $0.key == Z } }
    }

    /// Grosse boîte : on ne dit jamais qu'il n'y a rien avant d'avoir fini, et ouvrir une vue coûte peu.
    @Test func bigMailbox() async throws {
        let transport = Flaky()
        for i in 0..<2600 { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i % 900)@exemple.example", to: "camille@atelier-roche.example", days: 1 + Double(i) / 100, i % 5 == 0 ? ["INBOX", "UNREAD"] : ["INBOX"], file: i % 7 == 0) }
        await transport.demo.put("z", "tz", from: zoe, to: "camille@atelier-roche.example", days: 200, ["INBOX", "UNREAD"], "aiguille", file: true)
        let box = try await open(transport)
        transport.reads = 0
        box.filter(Criteria { ($0.unread, $0.files, $0.words) = (true, true, "aiguille") })
        try await quiet(box)
        #expect(box.shown.map(\.key) == [Z] && !box.hasMore)
        #expect(transport.reads < 30, "\(transport.reads) lectures")
        transport.reads = 0
        box.filter(Criteria { ($0.unread, $0.files) = (true, true) })
        try await quiet(box)
        #expect(box.hasMore && box.shown.count >= 40)
        #expect(transport.reads < 90, "\(transport.reads) lectures")
        for _ in 0..<20 where box.hasMore { await box.loadMore() }
        #expect(!box.hasMore && box.conversations.flatMap(\.threads).count { $0.id.hasPrefix("t") } == 76)
    }

    @Test func failuresCanBeRetried() async throws {
        let transport = Flaky()
        for i in 0..<120 { await transport.demo.put("m\(i)", "t\(i)", from: "p\(i)@exemple.example", to: "camille@atelier-roche.example", days: Double(i) / 10, ["INBOX", "UNREAD"]) }
        let box = try await open(transport)
        box.filter(Criteria { $0.unread = true })
        try await quiet(box)
        let count = box.shown.count
        #expect(box.hasMore)
        transport.fails = .get
        await box.loadMore()
        #expect(box.moreFailed && box.hasMore && box.shown.count == count)
        transport.fails = nil
        await box.loadMore()
        #expect(!box.moreFailed && box.shown.count > count)
        // Aucune ne manque : ce que l'échec avait pris est revenu.
        for _ in 0..<10 where box.hasMore { await box.loadMore() }
        #expect(Set(box.conversations.flatMap(\.threads).map(\.id)).isSuperset(of: (0..<120).map { "t\($0)" }))
    }
}

@Suite struct PaceTests {
    /// Compter les vues ne retarde jamais l'ouverture d'une discussion.
    @Test func openingGoesFirst() async {
        let pace = Pace(unlimited: false), now = Date()
        while await pace.delay(400, .background, now: now) == 0 { await pace.spend(400, now: now) }
        #expect(await pace.delay(1000, .reading, now: now) == 0)
        while await pace.delay(400, .reading, now: now) == 0 { await pace.spend(400, now: now) }
        #expect(await pace.delay(520, .action, now: now) == 0)
    }
}
