import Foundation
import Testing
@testable import PliKit

/// Deux appareils indépendants, deux serveurs fictifs et aucun service Apple ou Google.
@MainActor @Suite struct ContinuityTests {
    private func device(_ transport: Flaky = Flaky(), defaults: MemoryDefaults = MemoryDefaults()) async throws -> Mailbox {
        let api = GmailAPI(transport: transport, pace: Pace(unlimited: true))
        let preferences = Preferences(defaults)
        preferences.gatherInbox(with: [])
        preferences.offline = .opened
        let box = Mailbox(me: try await api.me(), api: api, library: Library(url: nil), preferences: preferences)
        box.readsOnly = true
        await box.restore()
        await box.start()
        return box
    }

    @Test func homeDecisionsArePerMessageAndReversible() async throws {
        let a = Flaky(), b = Flaky()
        for server in [a.demo, b.demo] {
            await server.put("question", "fil", from: zoe, to: "camille@atelier-roche.example", days: 0.02, ["INBOX"], "Peux-tu m'envoyer le plan ?")
        }
        let source = try await device(a), target = try await device(b)
        defer { source.stop(); target.stop() }
        for box in [source, target] {
            box.lookHome(true)
            try await wait("question visible") { box.home.isReady && box.home.answers.contains { $0.message.id == "question" } }
        }
        source.settle(try #require(source.home.answers.first { $0.message.id == "question" }))
        let first = try source.continuityData()
        _ = try target.resumeContinuity(first)
        #expect(!target.home.answers.contains { $0.message.id == "question" })
        source.undoLast()
        _ = try target.resumeContinuity(source.continuityData())
        _ = try target.resumeContinuity(first)
        #expect(target.home.answers.contains { $0.message.id == "question" })
        #expect(a.writes.isEmpty && b.writes.isEmpty)
    }

    @Test func transfersViewsCategoriesAndOnlyPortableSettings() async throws {
        let source = try await device(), defaults = MemoryDefaults(), target = try await device(defaults: defaults)
        defer { source.stop(); target.stop() }
        let local = SavedView.examples[1], shared = SavedView.examples[0]
        target.views = [local]
        source.views = [shared]
        source.preferences.views["autre@exemple.example"] = [SavedView(name: "Strictement privé", criteria: shared.criteria)]
        source.preferences.settled["autre@exemple.example"] = ["affaire-personnelle": Date()]
        source.preferences.shelves["autre@domaine.fr"] = Shelf.news.rawValue
        source.preferences.unsent["p:autre@domaine.fr"] = "Message personnel"
        source.preferences.blockImages = false
        source.preferences.notifications = true
        source.preferences.opensToAI = true
        source.preferences.copiesTodos = true
        source.preferences.undoSeconds = 20
        source.contactOrder = .name
        source.ignoreInvitations(false)
        source.separate(.promotions, true)
        let row = try #require(source.shown.first { $0.kind == .person })
        source.sort(row, .promotions)
        source.regroup(.subject)

        let data = try source.continuityData()
        let content = String(decoding: data, as: UTF8.self)
        for hidden in ["autre@", "Strictement privé", "affaire-personnelle", "Message personnel", row.last.snippet,
                       source.me.email, source.preferences.aiCode, "notifications", "copiesTodos", "blockImages", "aiCode"] {
            #expect(!content.contains(hidden))
        }
        #expect(data.count < 65536)
        #expect(try source.continuityData() == data)
        _ = try target.resumeContinuity(data)
        _ = try target.resumeContinuity(data)
        #expect(target.views == [local, shared])
        #expect(target.preferences.grouping == .subject && target.preferences.extraShelves == [.promotions])
        #expect(target.preferences.undoSeconds == 20 && target.contactOrder == .name && !target.preferences.ignoresInvitations)
        #expect(target.preferences.shelves[Shelf.name(row)] == Shelf.promotions.rawValue)
        #expect(target.preferences.blockImages && !target.preferences.opensToAI && !target.preferences.notifications && !target.preferences.copiesTodos)
        #expect(target.preferences.views["autre@exemple.example"] == nil)
        let again = try await device(defaults: defaults)
        defer { again.stop() }
        #expect(again.views == target.views && again.preferences.shelves == target.preferences.shelves)
        source.sort(row, nil)
        source.views = []
        _ = try again.resumeContinuity(source.continuityData())
        _ = try again.resumeContinuity(data)
        #expect(again.views == [local] && again.preferences.shelves[Shelf.name(row)] == nil)
    }

    @Test func aReplyIsOnlyTransferredToItsOriginalConversation() async throws {
        let a = Flaky(), b = Flaky(), source = try await device(a), target = try await device(b)
        defer { source.stop(); target.stop() }
        let key = try #require(source.shown.first { $0.kind == .person }?.key)
        let group = try #require(source.shown.first { $0.kind == .group }?.key)
        source.setReplyText("Je regarde mardi.", key)
        source.setReplyText("Réponse confidentielle", group)
        source.addFiles([LocalFile(name: "privé.pdf", mime: "application/pdf", data: Data("Interne".utf8))], group)
        let data = try source.continuityData()
        let content = String(decoding: data, as: UTF8.self)
        #expect(!content.contains("Réponse confidentielle") && !content.contains("privé.pdf") && !content.contains(key))
        let note = try target.resumeContinuity(data)
        #expect(target.replyText(key) == "Je regarde mardi." && target.replyText(group).isEmpty)
        #expect(note.contains("laissée"))
        // Complétée sur le second appareil, elle revient sur le premier qui n'y a pas touché.
        target.setReplyText("Mardi à 15 h.", key)
        let back = try target.continuityData()
        _ = try source.resumeContinuity(back)
        #expect(source.replyText(key) == "Mardi à 15 h.")
        // Deux éditions en parallèle, même si Handoff les a déjà proposées.
        target.setReplyText("Mon texte", key)
        _ = try target.continuityData()
        source.setReplyText("Un autre texte", key)
        let conflict = try target.resumeContinuity(source.continuityData())
        #expect(target.replyText(key) == "Mon texte" && conflict.contains("laissée"))
        target.setReplyText("", key)
        _ = try target.resumeContinuity(data)
        #expect(!target.hasReplyText(key))
        #expect(a.writes.isEmpty && b.writes.isEmpty)
    }

    @Test func sortingOnlyResumesOnRequestAndSurvivesRestart() async throws {
        let defaults = MemoryDefaults(), a = Flaky(), b = Flaky()
        let source = try await device(a), target = try await device(b, defaults: defaults)
        defer { source.stop(); target.stop() }
        source.startSorting()
        source.passSorting()
        source.passSorting()
        let before = try #require(source.sorting)
        source.stopSorting()
        let data = try source.continuityData()
        let note = try target.resumeContinuity(data)
        #expect(target.sorting == nil && target.openKey == nil && note.contains("Faire le tri"))
        #expect(a.writes.isEmpty && b.writes.isEmpty)
        target.stop()
        let again = try await device(b, defaults: defaults)
        defer { again.stop() }
        again.startSorting()
        #expect(again.sorting?.at == before.at && again.openKey == before.at && again.sorting?.place == before.place)
        #expect(again.sorting?.passed == before.passed && again.keptToday == source.keptToday)
        #expect(throws: ContinuityFile.Problem.busy) { _ = try again.resumeContinuity(data) }
        #expect(again.openKey == before.at)
        again.passSorting()
        let next = again.openKey
        again.stopSorting()
        _ = try again.resumeContinuity(data)
        again.startSorting()
        #expect(again.openKey == next)
        #expect(b.writes.isEmpty)
    }

    @Test func filesAreValidatedBeforeAnyChange() async throws {
        let a = try await device(), b = try await device()
        defer { a.stop(); b.stop() }
        a.views = SavedView.examples
        a.regroup(.subject)
        let data = try a.continuityData()
        let valid = try JSONDecoder().decode(ContinuityFile.self, from: data)
        var file = valid
        file.account = "autre compte"
        #expect(throws: ContinuityFile.Problem.wrongAccount) { _ = try b.resumeContinuity(JSONEncoder().encode(file)) }
        for bad in [Data(), Data("{}".utf8), Data(data.dropLast()), Data(count: 2 * 1024 * 1024 + 1)] {
            #expect(throws: ContinuityFile.Problem.self) { _ = try b.resumeContinuity(bad) }
        }
        file = valid
        file.version += 1
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try b.resumeContinuity(JSONEncoder().encode(file)) }
        file = valid
        file.order += file.order
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try b.resumeContinuity(JSONEncoder().encode(file)) }
        file = valid
        file.options.value?.undoSeconds = -10
        #expect(throws: ContinuityFile.Problem.invalid) { _ = try b.resumeContinuity(JSONEncoder().encode(file)) }
        #expect(b.preferences.grouping == .person && b.views.isEmpty && b.preferences.continuity == nil)
        b.me.demo = false
        #expect(throws: ContinuityFile.Problem.demo) { _ = try b.continuityData() }
        #expect(throws: ContinuityFile.Problem.demo) { _ = try b.resumeContinuity(data) }
        a.stop()
        #expect(throws: ContinuityFile.Problem.demo) { _ = try a.continuityData() }
    }

    @Test func accountBoundariesAndSignOut() async throws {
        let box = try await device()
        defer { box.stop() }
        let prefs = box.preferences
        var live = box.me
        live.demo = false
        prefs.bind(live)
        prefs.shelves[zoe] = Shelf.social.rawValue
        prefs.unsent[Z] = "Reste ici"
        prefs.followed["secret"] = Date()
        #expect(throws: ContinuityFile.Problem.demo) { _ = try box.continuityData() }
        prefs.bind(box.me)
        #expect(prefs.shelves.isEmpty && prefs.unsent.isEmpty && prefs.followed.isEmpty)
        box.setReplyText("Test", Z)
        _ = try box.continuityData()
        prefs.forgetTexts(box.me.email)
        prefs.bind(live)
        #expect(prefs.shelves[zoe] != nil && prefs.unsent[Z] == "Reste ici")
        prefs.bind(box.me)
        #expect(prefs.unsent.isEmpty && prefs.continuity == nil)
    }

    @Test func changedDraftBecomesASeparateCopy() async throws {
        let transport = Flaky(), first = try await device(transport), second = try await device(transport)
        defer { first.stop(); second.stop() }
        let id = try #require(first.drafts.first?.id)
        let one = try #require(await first.compose(draft: id)), two = try #require(await second.compose(draft: id))
        let mac = try #require(first.composers[one]), phone = try #require(second.composers[two])
        mac.text = "Texte du Mac"
        phone.text = "Texte du téléphone"
        await phone.close()
        await mac.close()
        #expect(mac.draftId != id && phone.draftId == id)
        #expect(try await first.api.draft(id).message.text.contains("Texte du téléphone"))
        #expect(first.drafts.contains { $0.id != id && $0.message.snippet.contains("Texte du Mac") })
        #expect(first.notice?.text.contains("à part") == true)
        #expect(transport.writes.filter { $0 == "drafts/" + id }.count == 1)
    }

    @Test func pendingSendCannotConsumeANewerDraft() async throws {
        let transport = Flaky(), first = try await device(transport), second = try await device(transport)
        defer { first.stop(); second.stop() }
        first.preferences.undoSeconds = 30
        let id = try #require(first.drafts.first?.id)
        let one = try #require(await first.compose(draft: id)), two = try #require(await second.compose(draft: id))
        let mac = try #require(first.composers[one]), phone = try #require(second.composers[two])
        mac.text = "Le texte en attente"
        #expect(await mac.send())
        let pending = try #require(first.outbox.first)
        phone.text = "Le texte plus récent"
        await phone.close()
        first.sendNow(pending.id)
        await first.sendTasks[pending.id]?.value
        #expect(first.outbox.first?.failure?.contains("brouillon") == true)
        #expect(first.outbox.first?.input.draftId == nil && first.shownDrafts.contains { $0.id == id })
        #expect(!transport.writes.contains { $0.hasSuffix("send") })
        #expect(try await first.api.draft(id).message.text.contains("Le texte plus récent"))
        #expect(first.recall(pending.id)?.input.text == "Le texte en attente")
    }

    @Test func noReplyReattachedToANewMessageOrAnExistingLocalText() async throws {
        let a = Flaky(), b = Flaky(), me = "camille@atelier-roche.example"
        for server in [a.demo, b.demo] { await server.put("hier", "fil", from: zoe, to: me, days: 0.02, ["INBOX"]) }
        let source = try await device(a), target = try await device(b)
        defer { source.stop(); target.stop() }
        source.setReplyText("Je confirme.", Z)
        target.setReplyText("Attends.", Z)
        let data = try source.continuityData()
        _ = try target.resumeContinuity(data)
        #expect(target.replyText(Z) == "Attends.")
        target.setReplyText("", Z)
        await b.demo.put("aujourdhui", "fil", from: zoe, to: me, days: 0, ["INBOX"])
        await target.refresh()
        _ = try target.resumeContinuity(data)
        #expect(!target.hasReplyText(Z) && b.writes.isEmpty)
    }

    @Test func todayKeepsTheChosenTopicEvenWhenAnotherIsMoreRecent() async throws {
        let a = Flaky(), b = Flaky(), c = Flaky(), me = "camille@atelier-roche.example"
        for server in [a.demo, b.demo] { await server.put("demande", "contrat", from: zoe, to: me, days: 0.02, ["INBOX"], "Peux-tu relire le contrat ?") }
        for server in [a.demo, b.demo, c.demo] { await server.put("nouvelle", "devis", from: zoe, to: me, days: 0, ["INBOX"]) }
        let defaults = MemoryDefaults()
        let source = try await device(a), target = try await device(b, defaults: defaults), missing = try await device(c)
        defer { source.stop(); target.stop(); missing.stop() }
        var reply = source.reply(Z)
        reply.topic = .thread("contrat")
        source.setReply(reply, Z)
        source.setReplyText("Je le relis ce soir.", Z)
        let data = try source.continuityData()
        _ = try target.resumeContinuity(data)
        #expect(target.replyText(Z) == "Je le relis ce soir." && target.reply(Z).topic == .thread("contrat"))
        target.open(Z)
        #expect(target.topic(Z)?.id == "contrat")
        let note = try missing.resumeContinuity(data)
        #expect(!missing.hasReplyText(Z) && note.contains("laissée"))
        #expect(a.writes.isEmpty && b.writes.isEmpty && c.writes.isEmpty)
        target.stop()
        let again = try await device(b, defaults: defaults)
        defer { again.stop() }
        #expect(again.replyText(Z) == "Je le relis ce soir." && again.reply(Z).topic == .thread("contrat"))
    }

    @Test func aLocalOnlyReplyDoesNotLeakAfterRestart() async throws {
        let defaults = MemoryDefaults()
        let box = try await device(defaults: defaults)
        let key = try #require(box.shown.first { $0.kind == .person }?.key)
        box.addFiles([LocalFile(name: "plan.pdf", mime: "application/pdf", data: Data("Fichier".utf8))], key)
        box.setReplyText("Le plan en pièce jointe", key)
        box.stop()
        let again = try await device(defaults: defaults)
        defer { again.stop() }
        let data = try again.continuityData()
        #expect(!String(decoding: data, as: UTF8.self).contains("Le plan en pièce jointe"))
        again.setReplyText("", key)
        again.setReplyText("Un nouveau texte", key)
        #expect(String(decoding: try again.continuityData(), as: UTF8.self).contains("Un nouveau texte"))
    }

    @Test func newDayDropsTheBookmarkAndKeptDecisions() async throws {
        let source = try await device(), target = try await device()
        defer { source.stop(); target.stop() }
        source.startSorting()
        let first = source.openKey
        source.passSorting()
        let data = try source.continuityData()
        target.clock = { Date().addingTimeInterval(86_400) }
        let note = try target.resumeContinuity(data)
        #expect(!note.contains("Faire le tri") && target.keptToday.isEmpty)
        target.startSorting()
        #expect(target.openKey == first)
    }

    @Test func automaticOfferDoesNotOverrideAnExplicitChoice() async throws {
        let source = try await device(), target = try await device()
        defer { source.stop(); target.stop() }
        source.separate(.social, true)
        source.preferences.undoSeconds = 10
        let first = try source.continuityData()
        // À l’ouverture, l’autre app propose spontanément ses réglages d’origine.
        _ = try target.continuityData()
        _ = try target.resumeContinuity(first)
        #expect(target.preferences.extraShelves == [.social] && target.preferences.undoSeconds == 10)
        target.preferences.undoSeconds = 30
        _ = try target.continuityData()
        _ = try target.resumeContinuity(first)
        #expect(target.preferences.undoSeconds == 30)
    }

    @Test func resumedSortSkipsArchivedRowsWithoutReplayingTheArchive() async throws {
        let transport = Flaky(), source = try await device(), destination = try await device(transport)
        defer { source.stop(); destination.stop() }
        source.startSorting()
        let previous = try #require(source.openKey)
        source.dismiss(source.selected, .archive)
        await source.settle()
        let current = try #require(source.openKey)
        let before = await transport.demo.kept()
        _ = try destination.resumeContinuity(source.continuityData())
        destination.startSorting()
        #expect(destination.openKey == current && !destination.sortingRest.contains(previous))
        #expect(destination.shown.contains { $0.key == previous })
        #expect(transport.writes.isEmpty && destination.outbox.isEmpty)
        #expect(await transport.demo.kept() == before)
    }

    @Test func draftVersionSurvivesOfflineBackup() async throws {
        let transport = Flaky(), first = try await device(transport), second = try await device(transport)
        defer { first.stop(); second.stop() }
        let id = try #require(first.drafts.first?.id)
        let one = try #require(await first.compose(draft: id)), two = try #require(await second.compose(draft: id))
        let mac = try #require(first.composers[one]), phone = try #require(second.composers[two])
        mac.text = "Repris hors ligne"
        mac.park()
        await first.saved()
        let snapshot = await first.library.unsaved().first
        #expect(snapshot?.draftVersion == first.drafts.first?.message.id)
        phone.text = "Texte enregistré ensuite"
        await phone.close()
        let kept = try #require(snapshot)
        let copy = try await first.store(kept)
        #expect(copy != id)
        #expect(try await first.api.draft(id).message.text.contains("Texte enregistré ensuite"))
        #expect(try await first.api.draft(copy).message.text.contains("Repris hors ligne"))
    }
}
