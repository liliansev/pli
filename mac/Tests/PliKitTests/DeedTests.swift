import Foundation
import Testing
@testable import PliKit

private let lea = "p:lea.marchand@courriel.example"

/// Un dossier à soi, effacé à la fin.
private final class Place {
    let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
    var library: Library { Library(url: folder.appending(path: "boite.sqlite")) }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

/// La même boîte après une fermeture : même disque, même Gmail, mais Google n'a pas encore répondu.
@MainActor private func relaunch(_ box: Mailbox, _ transport: Flaky, _ place: Place) async -> Mailbox {
    box.stop()
    let next = Mailbox(me: box.me, api: GmailAPI(transport: transport, pace: Pace(unlimited: true)), library: place.library, preferences: box.preferences)
    await next.restore()
    return next
}

@MainActor @Suite struct DeedTests {
    /// Tout ce qu'on range sans réseau se voit tout de suite, survit à une fermeture, puis arrive chez Gmail dans l'ordre.
    @Test func survivesQuitting() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        box.isActive = false
        let count = box.shown.count, (archived, read, labelled) = (box.shown[1], box.shown.first { $0.unread > 0 }!, box.shown[4])
        let before = await transport.demo.kept()
        transport.isCut = true
        box.archive(archived.threads)
        box.markRead(read.threads)
        box.change(threads: labelled.threads, add: ["Label_2"])
        await box.settle()
        #expect(box.isOffline && box.shown.count == count - 1 && box.notice?.isError != true)
        #expect(box.waitingCount == 3 && box.unsent == "3 modifications")
        #expect(await transport.demo.kept() == before && transport.writes.isEmpty)

        let next = await relaunch(box, transport, place)
        #expect(next.shown.count == count - 1 && !next.shown.contains { $0.key == archived.key } && next.shown.first { $0.key == read.key }?.unread == 0)
        next.push()
        await next.settle()
        #expect(next.deeds.count == 3 && transport.writes.isEmpty)

        transport.isCut = false
        await next.start()
        await next.settle()
        let after = await transport.demo.kept()
        #expect(next.deeds.isEmpty && next.waitingCount == 0 && next.unsent == nil && !next.isOffline)
        for thread in archived.threads { for message in thread.messages { #expect(after[message.id]?.contains("INBOX") == false) } }
        for thread in read.threads { for message in thread.messages { #expect(after[message.id]?.contains("UNREAD") == false) } }
        for thread in labelled.threads { for message in thread.messages { #expect(after[message.id]?.contains("Label_2") == true) } }
        #expect(await place.library.deeds().isEmpty)
        #expect(next.shown.count == count - 1)
    }

    /// Une réponse arrivée pendant la coupure ne doit pas partir aux archives avec le reste : personne ne l'a vue.
    @Test func neverTouchesWhatNobodySaw() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let row = box.shown.first { $0.key == lea }!, thread = row.threads[0]
        transport.isCut = true
        box.archive([thread])
        await box.settle()
        box.deeds[0].at = Date(timeIntervalSinceNow: -3600)
        await transport.demo.put("tardif", thread.id, from: "lea.marchand@courriel.example", to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Et pour demain ?")
        transport.isCut = false
        await box.sync()
        let kept = await transport.demo.kept()
        #expect(kept["tardif"] == ["INBOX", "UNREAD"] && thread.messages.allSatisfy { kept[$0.id]?.contains("INBOX") == false })
        let back = box.shown.first { $0.key == lea }
        #expect(back?.threads.contains { $0.id == thread.id } == true)
        #expect(back?.last.id == "tardif")
    }

    @Test func undoneOfflineLeavesNoTrace() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let (before, shown, labels) = (await transport.demo.kept(), box.shown, box.labels)
        transport.isCut = true
        box.dismiss([box.shown[2]], .trash)
        #expect(box.shown.count == shown.count - 1 && box.waitingCount == 1)
        box.undoLast()
        await box.settle()
        #expect(box.shown.map(\.key) == shown.map(\.key))
        #expect(box.waitingCount == 0)
        #expect(box.labels == labels)
        transport.isCut = false
        await box.sync()
        await box.settle()
        #expect(await transport.demo.kept() == before && box.deeds.isEmpty)
        #expect(box.shown.map(\.key) == shown.map(\.key))
    }

    /// Un refus ne défait que sa propre action.
    @Test func refusalOnlyUndoesItself() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let thread = box.shown[1].threads[0]
        transport.isCut = true
        box.change(threads: [thread], add: ["STARRED"])
        box.change(threads: [thread], add: ["Label_1"])
        await box.settle()
        (transport.isCut, transport.fails, transport.error) = (false, .post, GmailError(status: 400, message: "Non"))
        // Le premier est refusé, le second passe.
        transport.onlyFailsOnce = true
        await box.sync()
        await box.settle()
        let now = box.summaries[thread.id]!.messages, kept = await transport.demo.kept()
        #expect(now.allSatisfy { !$0.has("STARRED") && $0.has("Label_1") } && box.notice?.isError == true && box.deeds.isEmpty)
        #expect(thread.messages.allSatisfy { kept[$0.id]?.contains("STARRED") == false && kept[$0.id]?.contains("Label_1") == true })
    }

    /// Gmail bute toujours sur la même action : après cinq essais, elle libère les suivantes.
    @Test func aStuckActionLetsGo() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let shown = box.shown
        (transport.fails, transport.error) = (.post, GmailError(status: 503, message: "Panne"))
        box.archive(box.shown[1].threads)
        await box.settle()
        #expect(box.deeds.count == 1 && box.shown.count == shown.count - 1)
        for _ in 0..<3 { await box.sync() }
        #expect(box.deeds.count == 1)
        await box.sync()
        #expect(box.deeds.isEmpty && box.shown == shown && box.notice?.isError == true)
    }

    /// Relire la boîte sans réseau rétabli ailleurs ne ramène pas l'ancien état.
    @Test func freshReadKeepsWhatWaits() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        (transport.fails, transport.error) = (.post, .offline)
        let gone = box.shown[1]
        box.archive(gone.threads)
        await box.settle()
        await box.refresh()
        #expect(!box.shown.contains { $0.key == gone.key } && box.deeds.count == 1)
        box.setView("ALL")
        try await wait { box.shown.contains { $0.key == gone.key } }
        #expect(box.shown.first { $0.key == gone.key }?.inInbox == false)
    }

    /// Un e-mail écrit sans réseau est gardé, repart tout seul, et une seule fois.
    @Test func mailLeavesOnce() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        transport.isCut = true
        var reply = box.reply(lea)
        reply.files = [LocalFile(name: "plan.pdf", mime: "application/pdf", data: Data("plan".utf8))]
        box.setReply(reply, lea)
        box.setReplyText("Je t'écris du train", lea)
        await box.sendReply(lea)
        try await wait("en attente") { box.outbox.first?.status == .offline }
        try await Task.sleep(for: .milliseconds(50))

        let next = await relaunch(box, transport, place)
        #expect(next.outbox.count == 1 && next.outbox[0].status == .offline && next.outbox[0].files == reply.files && next.outbox[0].input.text == "Je t'écris du train" && next.unsent?.hasPrefix("1 message") == true)
        next.sendNow(next.outbox[0].id)
        try await wait("compte pas encore confirmé") { next.outbox[0].status == .offline }
        #expect(!transport.writes.contains { $0.hasSuffix("send") })

        transport.isCut = false
        next.isActive = false
        await next.start()
        next.resume()
        next.linkChanged(false)
        next.linkChanged(true)
        try await wait("parti") { next.outbox.isEmpty }
        await next.sync()
        #expect(transport.writes.filter { $0.hasSuffix("send") }.count == 1)
        #expect(await place.library.outbox().isEmpty)
        next.open(lea)
        try await wait("dans la discussion") { next.timeline.contains { $0.message?.text.contains("du train") == true } }
    }

    /// Coupé en plein envoi, puis fermé : Gmail l'a peut-être reçu, il ne repart jamais tout seul.
    @Test func doubtfulMailWaitsForThePerson() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        (transport.fails, transport.error) = (.post, .cut)
        box.setReplyText("Bien reçu", lea)
        await box.sendReply(lea)
        try await wait("échec") { box.outbox.first?.status == .failed(GmailError.cut.message) }
        try await Task.sleep(for: .milliseconds(50))
        let next = await relaunch(box, transport, place)
        transport.fails = nil
        await next.start()
        await next.sync()
        #expect(next.outbox.count == 1 && !transport.writes.contains { $0.hasSuffix("send") })
        next.sendNow(next.outbox[0].id)
        try await wait("envoyé à la demande") { next.outbox.isEmpty }
    }

    @Test func deletingForGoodNeedsTheNetwork() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.trash(box.shown[1].threads)
        await box.settle()
        box.setView("TRASH")
        try await wait { box.status == .ready && !box.shown.isEmpty }
        let count = box.shown.count
        transport.isCut = true
        await box.refresh()
        box.destroy(box.shown[0].threads)
        #expect(box.shown.count == count && box.notice?.isError == true)
    }

    /// Lancé sans réseau : la copie s'affiche, rien ne part, et tout reprend dès que Google confirme le compte.
    @Test func startsWithoutNetwork() async throws {
        let (transport, place) = (Flaky(), Place())
        let defaults = UserDefaults(suiteName: "pli.tests.\(UUID().uuidString)")!
        let first = Session(client: nil, defaults: defaults)
        await first.open(transport, place.library)
        let count = try #require(first.mailbox?.shown.count)
        first.mailbox?.stop()

        transport.isCut = true
        let session = Session(client: nil, defaults: defaults)
        await session.open(transport, place.library)
        let box = try #require(session.mailbox)
        box.isActive = false
        #expect(box.shown.count == count && box.isOffline && !box.isConfirmed && box.notice == nil)
        box.archive(box.shown[1].threads)
        await session.beat()
        #expect(!box.isConfirmed && box.notice?.isError != true && transport.writes.isEmpty)
        transport.isCut = false
        await session.beat()
        await box.settle()
        #expect(session.mailbox === box && box.isConfirmed && !box.isOffline && box.deeds.isEmpty && transport.writes.count == 1 && box.shown.count == count - 1)
    }
}

@MainActor @Suite struct LocalSearchTests {
    private func kept() async throws -> (Mailbox, Flaky) {
        let transport = Flaky()
        let box = try await open(transport, offline: .year)
        try await wait("tout est sur le Mac") { box.downloads.state == .done }
        return (box, transport)
    }

    /// Les résultats de ce Mac arrivent avant que Gmail soit interrogé, puis Gmail complète sans rien doubler.
    @Test func answersBeforeGmail() async throws {
        let (box, transport) = try await kept()
        let reads = transport.reads
        box.searchText = "gîte"
        try await wait { box.isSearching && !box.shown.isEmpty }
        #expect(transport.reads == reads && box.shown.count == 1 && box.shown[0].hit != nil)
        let hit = box.shown[0].hit?.id
        try await wait { box.status == .ready }
        try await Task.sleep(for: .milliseconds(80))
        #expect(transport.reads > reads && box.shown.count == 1 && box.shown[0].hit?.id == hit)
        box.searchText = ""
        #expect(!box.isSearching && box.shown.count > 1)
    }

    @Test func worksWithoutNetwork() async throws {
        let (box, transport) = try await kept()
        transport.isCut = true
        box.searchText = "gite"
        try await wait { box.isSearching && box.shown.count == 1 }
        try await wait { box.isOffline }
        #expect(box.shown.count == 1 && !box.needsGmail)
        box.open(box.shown[0].key)
        try await wait("le message s'ouvre") { box.timeline.contains { $0.message != nil } }
        // Gmail seul connaît cet opérateur : on le dit, sans montrer de faux résultats.
        box.searchText = "list:equipe"
        try await wait { box.search == "list:equipe" && box.status != .loading }
        #expect(box.needsGmail && box.shown.isEmpty)
        transport.isCut = false
        box.searchText = "gite"
        try await wait { box.search == "gite" && box.status == .ready && !box.isOffline }
        #expect(box.shown.count == 1)
    }

    /// Une action en attente compte dans la recherche : on cherche dans ce qu'on voit.
    @Test func knowsWhatWaits() async throws {
        let (box, transport) = try await kept()
        box.isActive = false
        transport.isCut = true
        let row = box.shown[1]
        box.trash(row.threads)
        await box.settle()
        let subject = row.threads[0].messages[0].subject
        box.searchText = "subject:\"\(subject)\""
        try await wait { box.isSearching && box.status != .loading }
        #expect(!box.shown.contains { $0.threads.contains { $0.id == row.threads[0].id } })
    }

    /// Les dossiers et les filtres répondent aussi sans réseau, même jamais ouverts.
    @Test func foldersAndFilters() async throws {
        let (box, transport) = try await kept()
        let online = await transport.demo.kept().values.count { $0.contains("SENT") && !$0.contains("TRASH") }
        transport.isCut = true
        box.setView("SENT")
        try await wait { !box.shown.isEmpty }
        #expect(online > 0 && box.shown.allSatisfy { $0.threads.contains { $0.messages.contains { $0.has("SENT") } } })
        box.setView("INBOX")
        box.filter(Criteria { $0.files = true })
        try await wait { box.status != .loading && !box.shown.isEmpty }
        box.filter(Criteria { $0.unread = true })
        try await wait { box.status != .loading }
        #expect(!box.shown.isEmpty && box.shown.allSatisfy { $0.unread > 0 })
    }
}
