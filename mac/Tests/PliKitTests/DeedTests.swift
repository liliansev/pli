import Foundation
import SQLite3
import Testing
@testable import PliKit

private let lea = "p:lea.marchand@courriel.example"

/// Un dossier à soi, effacé à la fin.
final class Place {
    let folder = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)")
    var library: Library { Library(url: folder.appending(path: "boite.sqlite")) }
    deinit { try? FileManager.default.removeItem(at: folder) }
}

/// La même boîte après une fermeture : même disque, même Gmail, mais Google n'a pas encore répondu.
@MainActor func relaunch(_ box: Mailbox, _ transport: Flaky, _ place: Place) async -> Mailbox {
    box.stop()
    let next = Mailbox(me: box.me, api: GmailAPI(transport: transport, pace: Pace(unlimited: true)), library: place.library, preferences: box.preferences)
    await next.restore()
    return next
}

/// Le même Gmail, mais au nom de quelqu'un d'autre.
private struct SomeoneElse: GmailTransport {
    let inner: Flaky
    var isDemo: Bool { true }
    var fallbackName: String { "Autre" }
    func send(_ request: GmailRequest) async throws -> Data {
        let data = try await inner.send(request)
        return Data(String(decoding: data, as: UTF8.self).replacingOccurrences(of: "camille@atelier-roche.example", with: "autre@atelier-roche.example").utf8)
    }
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

    /// Gmail bute toujours sur la même action : une panne courte ne défait rien et n'arrête pas le courrier, une panne qui dure libère les suivantes.
    @Test func aStuckActionLetsGo() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let shown = box.shown
        (transport.fails, transport.error) = (.post, GmailError(status: 503, message: "Panne"))
        box.archive(box.shown[1].threads)
        await box.settle()
        #expect(box.deeds.count == 1 && box.shown.count == shown.count - 1)
        await transport.demo.put("nouveau", "fil-nouveau", from: "nouvelle@courriel.example", to: box.me.email, days: 0, ["INBOX", "UNREAD"], "Bonjour")
        for _ in 0..<8 { await box.sync() }
        #expect(box.deeds.count == 1 && box.shown.count == shown.count && box.shown.contains { $0.last.id == "nouveau" })
        for i in 0..<5 { box.stuck.count(Date(timeIntervalSinceNow: Double(i) * 11 - 700)) }
        // Le compte a commencé à la première vraie panne, il y a un instant.
        await box.sync()
        #expect(box.deeds.count == 1)
        box.stuck = Stuck()
        for i in 0..<5 { box.stuck.count(Date(timeIntervalSinceNow: Double(i) * 11 - 700)) }
        await box.sync()
        #expect(box.deeds.isEmpty && box.shown.count == shown.count + 1 && box.notice?.isError == true)
    }

    @Test func patience() {
        let start = Date(timeIntervalSince1970: 1_800_000_000)
        func after(_ seconds: [Double]) -> Bool {
            var stuck = Stuck()
            for second in seconds { stuck.count(start + second) }
            return stuck.isHopeless
        }
        #expect(!after([]) && !after([0, 1, 2, 3, 4, 5, 6]) && !after([0, 20, 40, 60, 80, 100]))
        // Le Mac a dormi une heure entre deux essais.
        #expect(!after([0, 3600, 3601, 3602, 3603]))
        #expect(after([0, 150, 300, 450, 600]))
    }

    /// Un fil entier emporterait une réponse arrivée entre-temps : dès que l'attente peut durer, seuls partent les messages vus.
    @Test func wholeThreadsOnlyAtOnce() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let few = try #require(box.shown.lazy.flatMap(\.threads).first { !$0.isUnread }), many = try #require(box.shown.lazy.flatMap(\.threads).first { $0.id != few.id })
        box.archive([few])
        await box.settle()
        #expect(transport.writes == ["messages/batchModify"])
        box.unarchive([try #require(box.summaries[few.id])])
        await box.settle()
        #expect(transport.writes.last == "threads/\(few.id)/modify")
        box.perform(Deed(messages: many.messages.map(\.id), threads: [many.id] + (0..<100).map { "fil-\($0)" }, remove: ["INBOX"]))
        await box.settle()
        #expect(transport.writes.count == 3 && transport.writes[2] == "messages/batchModify")
        await #expect(throws: GmailAPI.TooLate.self) { try await box.api.modify(threads: [few.id], add: ["INBOX"], remove: [], before: .distantPast) }
        await #expect(throws: GmailAPI.TooLate.self) { try await box.api.move(.trash, [few.id], before: .distantPast) }
        #expect(transport.writes.count == 3)
    }

    /// Un message qu'on vient de sortir de la corbeille y est encore pour Gmail : la vider maintenant l'effacerait pour toujours.
    @Test func emptyingTrashSparesWhatWasRestored() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let saved = box.shown[1].threads[0], lost = box.shown[2].threads[0]
        box.trash([saved, lost])
        await box.settle()
        box.setView("TRASH")
        try await wait { box.status == .ready && box.shown.contains { $0.threads.contains { $0.id == saved.id } } }
        (transport.fails, transport.error) = (.post, GmailError(status: 503, message: "Panne"))
        box.untrash([box.summaries[saved.id]!])
        await box.emptyFolder()
        #expect(box.notice?.isError == true && !box.deeds.isEmpty)
        var kept = await transport.demo.kept()
        #expect(lost.messages.allSatisfy { kept[$0.id] != nil })
        transport.fails = nil
        await box.emptyFolder()
        kept = await transport.demo.kept()
        #expect(saved.messages.allSatisfy { kept[$0.id]?.contains("TRASH") == false } && lost.messages.allSatisfy { kept[$0.id] == nil })
    }

    /// Restauré, et déjà su de Gmail, pendant qu'on lit la liste de ce qu'il faut effacer.
    @Test func emptyingTrashSparesWhatIsRestoredMeanwhile() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        box.isActive = false
        let saved = box.shown[1].threads[0], lost = box.shown[2].threads[0]
        box.trash([saved, lost])
        await box.settle()
        box.setView("TRASH")
        try await wait { box.status == .ready && box.shown.contains { $0.threads.contains { $0.id == saved.id } } }
        transport.meanwhile = { [weak transport] request in
            guard request.path == ["messages"], request.query.contains(where: { $0.1 == "TRASH" }) else { return }
            transport?.meanwhile = nil
            await MainActor.run { box.untrash([box.summaries[saved.id]!]) }
            await box.settle()
        }
        await box.emptyFolder()
        #expect(transport.meanwhile == nil && box.deeds.isEmpty && box.undoTitle != nil)
        let kept = await transport.demo.kept()
        #expect(saved.messages.allSatisfy { kept[$0.id]?.contains("TRASH") == false } && lost.messages.allSatisfy { kept[$0.id] == nil })
    }

    /// Accès expiré : rien n'est parti, il repartira. Panne de Gmail : on ne sait pas, la personne décide.
    @Test func onlyWhatNeverLeftLeavesAgain() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        (transport.fails, transport.error) = (.post, .signedOut)
        var input = Outgoing()
        (input.to, input.text) = ([Address(email: "nouveau@courriel.example")], "Bonjour")
        box.enqueue("p:nouveau@courriel.example", input)
        try await wait { box.outbox.first?.status == .offline }
        transport.error = GmailError(status: 502, message: "Panne")
        box.enqueue("none", input)
        try await wait { box.outbox.last?.status == .failed(GmailError.unsure.message) }
        // « Réessayer » est un bouton, pas une annulation : ⌘Z n'envoie rien.
        #expect(box.notice?.action == "Réessayer" && box.undoTitle == nil)
        transport.fails = nil
        box.undoLast()
        #expect(box.outbox.last?.status == .failed(GmailError.unsure.message))
        box.runNoticeAction()
        box.resume()
        try await wait { box.outbox.isEmpty }
        #expect(transport.writes.filter { $0.hasSuffix("send") }.count == 2)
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

    /// Écrit, puis l'app s'arrête pendant le délai d'annulation : il est déjà sur le disque et partira une seule fois.
    @Test func mailSurvivesAStopBeforeLeaving() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        box.preferences.undoSeconds = 30
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        box.setReplyText("Écrit juste avant la panne", lea)
        await box.sendReply(lea)
        await box.saved()
        #expect(box.outbox.first?.status == .waiting)
        #expect(await place.library.outbox().map(\.status) == [.offline])
        let next = await relaunch(box, transport, place)
        next.isActive = false
        await next.start()
        try await wait("parti") { next.outbox.isEmpty && transport.writes.contains { $0.hasSuffix("send") } }
        #expect(transport.writes.filter { $0.hasSuffix("send") }.count == 1)
        await next.saved()
        #expect(await place.library.outbox().isEmpty)
    }

    /// Arrêté pendant un premier envoi muet : ni perdu, ni renvoyé tout seul. Une réaction, elle, s'efface.
    @Test func mailSurvivesASilentSend() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        transport.hangs = .post
        box.setReplyText("Bien arrivé ?", lea)
        await box.sendReply(lea)
        box.react(try #require(box.timeline.last { $0.message != nil }?.message), "👍")
        try await wait { box.outbox.count == 2 && box.outbox.allSatisfy { $0.status == .sending } }
        await box.saved()
        #expect(await place.library.outbox().map(\.status) == [.failed(GmailError.cut.message), .failed(GmailError.cut.message)])
        transport.hangs = nil
        let next = await relaunch(box, transport, place)
        await next.start()
        await next.sync()
        #expect(next.outbox.map(\.input.text) == ["Bien arrivé ?"] && next.outbox[0].status == .failed(GmailError.cut.message))
        #expect(!transport.writes.contains { $0.hasSuffix("send") })
        // La liste ne montre pas ce doute : un message bref y mène.
        #expect(next.notice?.action == "Voir" && next.undoTitle == nil)
        next.runNoticeAction()
        #expect(next.openKey == lea)
        await next.saved()
        #expect(await place.library.outbox().count == 1)
    }

    /// Annulé puis fermé aussitôt : il ne revient pas.
    @Test func recalledMailStaysHere() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        box.preferences.undoSeconds = 30
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        box.setReplyText("Finalement non", lea)
        await box.sendReply(lea)
        box.recallToReply(try #require(box.outbox.first?.id))
        #expect(box.outbox.isEmpty && box.hasUnsent && box.replyText(lea) == "Finalement non")
        await box.flush()
        #expect(!box.hasUnsent && !transport.writes.contains { $0.hasSuffix("send") })
        #expect(await place.library.outbox().isEmpty)
    }

    /// Avant que Google dise à qui est la boîte, aucune écriture ne part, quel que soit le chemin.
    @Test func nothingIsWrittenBeforeTheAccountIsKnown() async throws {
        let (transport, place) = (Flaky(), Place())
        let box = try await open(transport, library: place.library)
        let next = await relaunch(box, transport, place)
        await #expect(throws: GmailError.unconfirmed) { try await next.api.destroy([box.shown[0].last.id]) }
        await #expect(throws: GmailError.unconfirmed) { try await next.api.modify(messages: ["a"], add: ["STARRED"], remove: []) }
        #expect(transport.writes.isEmpty && !next.isOffline)
        await next.start()
        try await next.api.modify(messages: [next.shown[0].last.id], add: ["STARRED"], remove: [])
        #expect(transport.writes.count == 1)
    }

    /// Un autre compte s'ouvre sur le même disque : ce qui attendait pour le premier n'atteint jamais le second.
    @Test func anotherAccountInheritsNothing() async throws {
        let (transport, place) = (Flaky(), Place())
        let defaults = MemoryDefaults()
        let session = Session(client: nil, defaults: defaults)
        await session.open(transport, place.library)
        let box = try #require(session.mailbox)
        box.isActive = false
        transport.isCut = true
        box.archive(box.shown[1].threads)
        await box.settle()
        box.stop()
        transport.isCut = false
        let other = Session(client: nil, defaults: defaults)
        await other.open(SomeoneElse(inner: transport), place.library)
        let next = try #require(other.mailbox)
        await next.settle()
        #expect(next.me.email == "autre@atelier-roche.example" && next.isConfirmed && next.deeds.isEmpty && transport.writes.isEmpty)
        #expect(await place.library.deeds().isEmpty)
    }

    /// Une adresse d'envoi ajoutée chez Gmail : la réponse commencée garde ses fichiers et son destinataire.
    @Test func aNewAliasKeepsWhatWasBegun() async throws {
        let (transport, place, defaults) = (Flaky(), Place(), MemoryDefaults())
        let session = Session(client: nil, defaults: defaults)
        await session.open(transport, place.library)
        let box = try #require(session.mailbox)
        var reply = Reply()
        reply.target = Message(meta: try #require(box.shown.first { $0.key == lea }?.last))
        (reply.toAll, reply.files) = (false, [LocalFile(name: "a.txt", mime: "text/plain", data: Data("a".utf8))])
        box.setReply(reply, lea)
        await box.saved()
        box.stop()
        var me = box.me
        me.aliases.append("autre@atelier-roche.example")
        await place.library.setState(me, "me")
        let next = Session(client: nil, defaults: defaults)
        await next.open(transport, place.library)
        let again = try #require(next.mailbox)
        #expect(again.isConfirmed && again.me.aliases == box.me.aliases && again.reply(lea).files.map(\.name) == ["a.txt"] && !again.reply(lea).toAll)
    }
    /// Après une nouvelle connexion, la copie d'un autre compte n'apparaît jamais, même un instant.
    @Test func anotherAccountNeverSeesTheCopy() async throws {
        let (transport, place, defaults) = (Flaky(), Place(), MemoryDefaults())
        let first = Session(client: nil, defaults: defaults)
        await first.open(transport, place.library)
        first.mailbox?.stop()
        let next = Session(client: nil, defaults: defaults)
        var seen: [String] = []
        next.onOpen = { seen.append($0.me.email) }
        await next.open(SomeoneElse(inner: transport), place.library, showsCopy: false)
        #expect(seen == ["autre@atelier-roche.example"])
    }
    /// Une copie d'une version à venir se refait, mais garde à qui elle est et ce qui attend.
    @Test func anotherVersionKeepsTheOwner() async throws {
        let place = Place(), first = place.library
        _ = await first.claim("camille@atelier-roche.example")
        await first.setState(["a"], "replies")
        await first.setState("12", "history")
        await first.save(Deed(messages: ["m"], add: ["STARRED"]))
        var db: OpaquePointer?
        sqlite3_open(place.folder.appending(path: "boite.sqlite").path, &db)
        #expect(sqlite3_exec(db, "PRAGMA user_version = 99", nil, nil, nil) == SQLITE_OK)
        sqlite3_close(db)
        let next = place.library
        #expect(await !next.claim("camille@atelier-roche.example"))
        #expect(await next.deeds().count == 1)
        #expect(await next.state([String].self, "replies") == ["a"])
        #expect(await next.state(String.self, "history") == nil)
    }

    /// Google ne répond jamais à une première ouverture : la suivante n'attend pas derrière elle.
    @Test func aSilentStartDoesNotBlockTheNext() async throws {
        let (mute, transport) = (Flaky(), Flaky())
        mute.hangs = .get
        let session = Session(client: nil, defaults: MemoryDefaults())
        let first = Task { await session.open(mute, Library(url: nil)) }
        try await wait { mute.isHanging }
        await session.open(transport, Library(url: nil))
        #expect(session.mailbox?.isConfirmed == true && session.mailbox?.shown.isEmpty == false)
        first.cancel()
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
        let defaults = MemoryDefaults()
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

    /// Une espace tapée pendant que Gmail cherche ne laisse pas la recherche en suspens.
    @Test func aTrailingSpaceChangesNothing() async throws {
        let (box, transport) = try await kept()
        let reads = transport.reads
        box.searchText = "gîte"
        try await wait { box.isSearching }
        box.searchText = "gîte "
        try await wait("Gmail a répondu") { box.status == .ready && transport.reads > reads }
        #expect(box.search == "gîte" && box.shown.count == 1)
        // Effacée puis retapée à l'identique, elle repart.
        box.searchText = ""
        box.searchText = "gîte"
        try await wait { box.isSearching && box.status == .ready && box.shown.count == 1 }
    }

    /// Des fils effacés ailleurs pendant que Pli était fermé quittent la liste, même au-delà des vingt premiers.
    @Test func doubtfulThreadsAreAllChecked() async throws {
        let (box, _) = try await kept()
        let real = box.shown[0].threads[0]
        let ghosts = (0..<45).map { i in
            var meta = real.messages[0]
            (meta.id, meta.threadId) = ("fantôme-\(i)", "ailleurs-\(i)")
            return ThreadSummary(id: "ailleurs-\(i)", messages: [meta])
        }
        for ghost in ghosts { box.summaries[ghost.id] = ghost }
        await box.verify(ghosts.map(\.id) + [real.id])
        #expect(ghosts.allSatisfy { box.summaries[$0.id] == nil } && box.summaries[real.id] != nil)
    }

    /// Tant que Gmail n'a pas dit ce qui a changé ailleurs, ce que ce Mac propose reste à vérifier.
    @Test func nothingIsCertainBeforeCatchingUp() async throws {
        let (box, transport) = try await kept()
        box.stop()
        let next = Mailbox(me: box.me, api: GmailAPI(transport: transport, pace: Pace(unlimited: true)), library: box.library, preferences: box.preferences)
        await next.restore()
        let key = Mailbox.ListKey(view: "SENT")
        await next.prefill(key)
        let listing = try #require(next.lists[key])
        #expect(!listing.ids.isEmpty && listing.doubtful == Set(listing.ids))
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

    /// Le dernier message d'un groupe n'était que pour moi : la réponse n'ira qu'à cette personne, et on le dit. Viser un message du groupe le règle.
    @Test func aPrivateAsideInAGroup() async throws {
        let me = "camille@atelier-roche.example"
        let (box, _) = try await mailbox { server, _ in
            await server.put("g1", "tg", from: "Zoé <zoe@x.example>", to: "\(me), marc@x.example", days: 0.02, ["INBOX"])
            await server.put("g2", "tg", from: "Marc <marc@x.example>", to: me, days: 0.01, ["INBOX"])
        }
        try await quiet(box)
        let row = try #require(box.shown.first { $0.threads.contains { $0.id == "tg" } })
        box.open(row.key)
        try await wait("lu") { box.timeline.contains { $0.message?.id == "g2" } }
        #expect(row.kind == .group && box.onlyReader(row.key)?.email == "marc@x.example")
        #expect(box.lastArrival == row.last.date || box.lastArrival! > row.last.date)
        var reply = box.reply(row.key)
        (reply.target, reply.toAll) = (try #require(box.timeline.first { $0.message?.id == "g1" }?.message), false)
        box.setReply(reply, row.key)
        #expect(box.onlyReader(row.key) == nil && !box.reply(row.key).toAll)
        // La croix enlève le message visé : « en privé » part avec lui.
        reply.target = nil
        box.setReply(reply, row.key)
        #expect(box.reply(row.key).toAll)
    }
}
