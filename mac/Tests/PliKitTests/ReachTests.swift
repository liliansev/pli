import Foundation
import Testing
@testable import PliKit

/// Choisir plus que ce qu'on a fait défiler.
@MainActor @Suite struct ReachTests {
    /// Quarante-cinq brouillons, dont vingt affichés.
    private func drafting(_ transport: Flaky = Flaky()) async throws -> Mailbox {
        let box = try await open(transport)
        for i in 1...45 {
            var out = Outgoing()
            (out.to, out.subject, out.text) = ([Address(email: "p\(i)@neuf.example")], "Sujet \(i)", "Texte \(i)")
            _ = try await box.api.saveDraft(out, files: [], id: nil)
        }
        await box.loadLabels()
        box.setView("DRAFT")
        try await wait("liste") { box.shownDrafts.count >= 20 && box.draftsNext != nil }
        return box
    }

    @Test func everyDraftGoesAtOnce() async throws {
        let transport = Flaky(), box = try await drafting(transport), rows = box.shownDrafts.map(\.id), next = box.draftsNext, count = box.draftCount
        let reads = transport.reads, all = try await box.everyDraft()
        // Leurs numéros suffisent : aucun n'est lu.
        #expect(all.count == count && count >= 45 && all.isSuperset(of: rows) && transport.reads == reads + 1)
        box.deleteDrafts(all)
        #expect(box.shownDrafts.isEmpty && box.draftCount == 0 && box.draftsNext == nil && box.notice?.text == "\(count) brouillons supprimés")
        // Pendant le délai, relire la liste ne les ramène pas.
        await box.loadDrafts(afresh: true)
        #expect(box.shownDrafts.isEmpty)
        #expect(try await box.everyDraft().isEmpty)
        box.runNoticeAction()
        #expect(box.shownDrafts.map(\.id) == rows && box.draftsNext != nil && box.draftCount == count && box.discarding.isEmpty)
        #expect(next != nil)
        #expect(try await Set(box.api.draftIds()) == all)

        // Cette fois, on en garde deux : un affiché, et un que la liste n'a pas encore lu.
        box.discardDelay = .milliseconds(20)
        let kept: Set = [rows[3], try #require(all.subtracting(rows).sorted().first)]
        box.deleteDrafts(all.subtracting(kept))
        #expect(box.notice?.text == "\(count - 2) brouillons supprimés" && box.shownDrafts.map(\.id) == [rows[3]])
        try await wait("effacés") { box.discarding.isEmpty }
        #expect(try await Set(box.api.draftIds()) == kept)
        await box.loadDrafts(afresh: true)
        #expect(Set(box.shownDrafts.map(\.id)) == kept && box.draftCount == 2)
    }

    /// Le brouillon qu'on lisait part avec les autres. Un brouillon ouvert dans sa fenêtre, jamais.
    @Test func openDrafts() async throws {
        let box = try await drafting(), rows = box.shownDrafts.map(\.id)
        box.discardDelay = .milliseconds(20)
        let window = try #require(try await box.everyDraft().subtracting(rows).sorted().first)
        #expect(await box.compose(draft: window) != nil)
        box.pickedDrafts = [rows[0]]
        try await wait("ouvert") { box.openDraft?.model != nil }
        box.openDraft?.model?.text = "Changé"
        let all = try await box.everyDraft()
        box.discardDelay = .seconds(30)
        box.deleteDrafts(all)
        #expect(box.shownDrafts.isEmpty && box.openDraft == nil && box.notice?.text == "\(all.count - 1) brouillons supprimés")
        // Annulé : il revient avec ce qu'on y avait écrit.
        box.runNoticeAction()
        box.pickedDrafts = [rows[0]]
        try await wait("rouvert") { box.openDraft?.model != nil }
        #expect(box.openDraft?.model?.text == "Changé" && box.shownDrafts.map(\.id) == rows)
        box.discardDelay = .milliseconds(20)
        box.deleteDrafts(all)
        try await wait("effacés") { box.shownDrafts.allSatisfy { $0.id == window } && box.discarding.isEmpty }
        #expect(try await box.api.draftIds() == [window])
        #expect(box.openDraft == nil && box.unsaved.isEmpty)
    }

    /// Coupé en route, rien n'est perdu : ce que Gmail a encore revient, le reste non.
    @Test func quittingFinishesTheJob() async throws {
        let box = try await drafting()
        box.discardDelay = .seconds(30)
        box.deleteDrafts(try await box.everyDraft())
        await box.flush()
        #expect(try await box.api.draftIds().isEmpty)
        #expect(box.discarding.isEmpty)
    }

    /// Soixante personnes, et un vieux sujet de la toute première.
    private func crowd() async throws -> (box: Mailbox, server: DemoServer) {
        let (box, server) = try await mailbox { server, me in
            for i in 0..<60 { await server.put("n\(i)", "tn\(i)", from: "n\(i)@foule.example", to: me, days: 0.001 + Double(i) * 0.0001, ["INBOX"]) }
            await server.put("vieux", "tvieux", from: "n0@foule.example", to: me, days: 900, ["INBOX"])
        }
        try await quiet(box)
        #expect(box.hasMore && box.shown.count < 60)
        return (box, server)
    }

    @Test func selectsBeyondTheScroll() async throws {
        let (box, server) = try await crowd()
        box.selection = Set(box.shown.map(\.key))
        let first = box.selection.count
        #expect(await box.selectThrough())
        #expect(!box.hasMore && box.selection == Set(box.shown.map(\.key)) && box.selection.count > first && box.selection.count >= 60)
        // Le vieux sujet de la première ligne compte, même arrivé bien après elle.
        #expect(box.scope(try #require(box.shown.first { $0.key == "p:n0@foule.example" })).map(\.id).contains("tvieux"))
        box.dismiss(box.selected, .archive)
        await box.settle()
        let after = await server.kept()
        #expect(!after.values.contains { $0.contains("INBOX") && !$0.contains("TRASH") })
        box.runNoticeAction()
        await box.settle()
        let back = await server.kept()
        #expect(back["vieux"]?.contains("INBOX") == true && back["n59"]?.contains("INBOX") == true)
    }

    /// La liste s'est relue entre l'archivage et « Annuler » : les lignes reviennent aussitôt, sans attendre Gmail.
    @Test func undoneAfterRereading() async throws {
        let (box, _) = try await crowd()
        let rows = box.shown
        box.dismiss(rows, .archive)
        await box.settle()
        await box.refresh()
        #expect(box.shown.allSatisfy { row in !rows.contains { $0.key == row.key } })
        box.runNoticeAction()
        #expect(Set(rows.map(\.key)).isSubset(of: Set(box.shown.map(\.key))))
    }

    /// Annulé, mais Gmail ne le sait pas encore : la liste relue à cet instant ne se vide pas.
    @Test func undoneBeforeGmailKnows() async throws {
        let transport = Flaky(answerAfter: 60), box = try await open(transport)
        box.setView("INBOX")
        try await quiet(box)
        let rows = Set(box.shown.map(\.key))
        box.dismiss(box.shown, .archive)
        await box.settle()
        await box.refresh()
        #expect(rows.count > 3 && rows.isDisjoint(with: box.shown.map(\.key)))
        transport.fails = .post
        box.runNoticeAction()
        await box.refresh()
        #expect(rows.isSubset(of: box.shown.map(\.key)))
        // Archivées de nouveau, elles ne reviennent pas.
        box.dismiss(box.shown, .archive)
        await box.refresh()
        #expect(rows.isDisjoint(with: box.shown.map(\.key)))
    }

    /// Décocher pendant la lecture tient, tout fermer l'arrête, et ce qui tombe entre-temps n'est pas choisi.
    @Test func whatChangesMeanwhile() async throws {
        let (box, server) = try await crowd()
        var pages = 0, seen: Set<String> = [], isLate = false
        let done = await box.readThrough { rows, fresh in
            pages += 1
            #expect(seen.isDisjoint(with: fresh))
            seen.formUnion(fresh)
            isLate = isLate || rows.contains { $0.threads.contains { $0.id == "tard" } }
            if pages == 1 { Task { await server.put("tard", "tard", from: "n0@foule.example", to: "camille@atelier-roche.example", days: -0.01, ["INBOX"]); await box.sync() } }
            return true
        }
        #expect(done && pages > 1 && !isLate)
        try await wait("arrivé") { box.shown.contains { $0.threads.contains { $0.id == "tard" } } }

        let (other, _) = try await crowd()
        other.selection = Set(other.shown.map(\.key))
        async let whole = other.selectThrough()
        await Task.yield()
        other.selection = []
        #expect(await whole == false)
        #expect(other.selection.isEmpty)
        // Ouvrir une ligne l'arrête aussi.
        other.selection = Set(other.shown.map(\.key))
        let one = try #require(other.shown.last?.key)
        async let rest = other.selectThrough()
        await Task.yield()
        other.selection = [one]
        #expect(await rest == false || !other.hasMore)
        #expect(other.selection == [one])
    }

    /// La dernière page arrivait déjà, en faisant défiler : elle compte aussi.
    @Test func thePageAlreadyOnItsWay() async throws {
        let transport = Flaky(answerAfter: 60)
        for i in 0..<60 { await transport.demo.put("n\(i)", "tn\(i)", from: "n\(i)@foule.example", to: "camille@atelier-roche.example", days: 0.001 + Double(i) * 0.0001, ["INBOX"]) }
        let box = try await open(transport)
        try await quiet(box)
        while box.hasMore, box.shown.count < 50 { await box.loadMore(asked: true) }
        box.selection = Set(box.shown.map(\.key))
        let scroll = Task { while box.hasMore { await box.loadMore(asked: true) } }
        await Task.yield()
        #expect(await box.selectThrough())
        await scroll.value
        #expect(!box.hasMore && box.selection == Set(box.shown.map(\.key)) && box.selection.count >= 60)
    }

    /// Le réseau tombe : ce qui était choisi le reste, et on sait qu'il en manque.
    @Test func cutHalfway() async throws {
        let transport = Flaky()
        for i in 0..<60 { await transport.demo.put("n\(i)", "tn\(i)", from: "n\(i)@foule.example", to: "camille@atelier-roche.example", days: 0.001 + Double(i) * 0.0001, ["INBOX"]) }
        let box = try await open(transport)
        try await quiet(box)
        box.selection = Set(box.shown.map(\.key))
        let first = box.selection
        transport.isCut = true
        #expect(await box.selectThrough() == false)
        #expect(box.selection.isSuperset(of: first))
        transport.isCut = false
        await box.sync()
        try await wait("reprise") { !box.isOffline }
        #expect(await box.selectThrough())
        #expect(box.selection == Set(box.shown.map(\.key)) && !box.hasMore)
    }

    /// Ouvert sans réseau : on choisit ce que l'appareil connaît, sans prétendre que c'est tout.
    @Test func offlineFromTheStart() async throws {
        let place = Place(), transport = Flaky()
        for i in 0..<60 { await transport.demo.put("n\(i)", "tn\(i)", from: "n\(i)@foule.example", to: "camille@atelier-roche.example", days: 0.001 + Double(i) * 0.0001, ["INBOX"]) }
        let before = try await open(transport, library: place.library)
        try await quiet(before)
        await before.loadMore(asked: true)
        await before.settle()
        transport.isCut = true
        let box = await relaunch(before, transport, place)
        await box.start()
        try await wait("liste") { !box.shown.isEmpty }
        box.selection = Set(box.shown.map(\.key))
        #expect(await box.selectThrough() == false)
        #expect(box.selection == Set(box.shown.map(\.key)) && !box.hasMore)
    }

    /// Avec un filtre aussi, et sans jamais rien lire d'une liste qui n'est plus à l'écran.
    @Test func filteredOrLeft() async throws {
        let (box, _) = try await crowd()
        box.filter(Criteria { $0.period = .month })
        try await quiet(box)
        box.selection = Set(box.shown.map(\.key))
        #expect(await box.selectThrough())
        #expect(!box.hasMore && box.selection == Set(box.shown.map(\.key)))
        box.filter(Criteria())
        box.setView("INBOX")
        let left = await box.readThrough { _, _ in box.setView("SENT"); return true }
        #expect(!left || !box.hasMore)
        box.setView("DRAFT")
        #expect(await box.readThrough { _, _ in true } == false)
    }
}
