import Foundation
import Testing
@testable import PliKit

/// Une démo qu'on peut faire tomber en panne.
final class Flaky: GmailTransport, @unchecked Sendable {
    let demo: DemoServer
    /// `answerAfter` : la boîte de démonstration répond toute seule, aussitôt. À repousser quand sa réponse ramènerait la discussion.
    init(answerAfter: Double = 0.05) { demo = DemoServer(latency: 0, answerAfter: answerAfter) }
    var fails: GmailRequest.Method?
    var error = GmailError.offline
    var onlyFailsOnce = false
    /// Gmail coupe au milieu du prochain envoi, et de lui seul.
    var failsSending = false
    /// Tout le réseau est coupé.
    var isCut = false
    /// Google ne donne plus d'accès aux envois, un instant : ce n'est pas une coupure.
    var refusesWrites = false
    /// Gmail ne répond ni oui ni non.
    var hangs: GmailRequest.Method?
    var isHanging: Bool { lock.withLock { hung } }
    private var hung = false
    /// Ce que Gmail répond à la place de la démo, par chemin.
    var says: [String: String] = [:]
    /// Ce qui se passe ailleurs pendant qu'une réponse arrive.
    var meanwhile: (@Sendable (GmailRequest) async -> Void)?
    /// Les écritures reçues, dans l'ordre.
    var writes: [String] { lock.withLock { written } }
    private var written: [String] = []
    private let lock = NSLock()
    var reads = 0
    /// Ce qui a été lu, dans l'ordre.
    var trace: [String] = []
    let isDemo = true
    let fallbackName = "Camille Roche"
    func send(_ request: GmailRequest) async throws -> Data {
        if isCut { throw GmailError.offline }
        if refusesWrites, request.method != .get { throw SignInError("Google ne répond pas.") }
        if failsSending, request.path.last == "send" { failsSending = false; throw GmailError.cut }
        if request.method == hangs { lock.withLock { hung = true }; try await Task.sleep(for: .seconds(60)) }
        if request.method == fails {
            if onlyFailsOnce { fails = nil }
            throw error
        }
        lock.withLock { if request.method == .get { reads += 1; trace.append(request.path.joined(separator: "/")) } else { written.append(request.path.joined(separator: "/")) } }
        if request.method == .get, let text = says[request.path.joined(separator: "/")] { return Data(text.utf8) }
        let data = try await demo.send(request)
        await meanwhile?(request)
        return data
    }
}

@MainActor func open(_ transport: Flaky = Flaky(), library: Library = Library(url: nil), offline: Offline = .opened) async throws -> Mailbox {
    let api = GmailAPI(transport: transport, pace: Pace(unlimited: true))
    let defaults = MemoryDefaults()
    let preferences = Preferences(defaults)
    preferences.undoSeconds = 0
    preferences.splitsInbox = false
    preferences.offline = offline
    let box = Mailbox(me: try await api.me(), api: api, library: library, preferences: preferences)
    await box.start()
    return box
}

@MainActor func wait(_ what: String = "", _ condition: () -> Bool) async throws {
    for _ in 0..<300 where !condition() { try await Task.sleep(for: .milliseconds(10)) }
    #expect(condition(), "\(what)")
}

private let lea = "p:lea.marchand@courriel.example"

@MainActor @Suite struct MailboxTests {
    @Test func foldedLabelsAreLocalToEachAccount() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let defaults = MemoryDefaults()
        func copy() -> Mailbox {
            let other = Mailbox(me: box.me, api: box.api, library: box.library, preferences: Preferences(defaults))
            other.labels = box.labels
            return other
        }
        let first = copy()
        let before = transport.reads
        let account = first.me.email
        first.preferences.foldedLabels["autre@example.org"] = ["Label_6"]
        first.toggleLabel("Label_1")
        #expect(!first.labelRows.contains { $0.id == "Label_6" })
        let reopened = copy()
        #expect(reopened.labelRows.first { $0.id == "Label_1" }?.folded == true)
        reopened.toggleLabel("Label_1")
        #expect(reopened.labelRows.contains { $0.id == "Label_6" })
        reopened.toggleLabel("Label_1")
        reopened.preferences.forgetTexts(account)
        #expect(copy().preferences.foldedLabels == ["autre@example.org": ["Label_6"]])
        #expect(transport.reads == before && first.labels == box.labels)
        box.setView("Label_1")
        #expect(box.expandCurrent(false))
        #expect(!box.expandCurrent(false))
        #expect(box.expandCurrent(true))
        // Groupe replié : la ligne choisie est seule à l'écran, les flèches n'ont rien à ouvrir.
        box.toggle(.labels)
        #expect(!box.expandCurrent(false))
        box.toggle(.labels)
    }

    @Test func splitsPeopleAndNews() async throws {
        let box = try await open()
        let all = box.shown
        box.split(true)
        let people = box.shown
        #expect(box.title == "Inbox" && people.contains { $0.key == lea } && !people.contains { $0.kind == .channel })
        box.setView("INBOX", .news)
        #expect(box.title == "Notifications" && box.shown.contains { $0.kind == .channel } && Set((people + box.shown).map(\.key)) == Set(all.map(\.key)))
        #expect(people.count + box.shown.count == all.count)
        #expect(box.unread("INBOX", .people) == people.count { $0.unread > 0 } && box.unread("INBOX", .news) == box.shown.count { $0.unread > 0 })

        // Le choix de la personne l'emporte, et se défait.
        let moved = try #require(box.shown.first)
        box.sort(moved, .people)
        #expect(!box.shown.contains { $0.key == moved.key } && box.shelf(of: moved) == .people)
        box.undoLast()
        #expect(box.shown.contains { $0.key == moved.key })

        // Une discussion s'ouvre du bon côté.
        box.reveal(lea)
        #expect(box.shelf == .people && box.openKey == lea)
        box.reveal(moved.key)
        #expect(box.shelf == .news && box.openKey == moved.key)
    }

    /// Une vieille règle sans critère ni action s'affiche ; une règle illisible n'emporte ni la signature ni l'absence.
    @Test func oneOddRuleDoesNotCloseTheSettings() async throws {
        let transport = Flaky(), box = try await open(transport)
        transport.says["settings/filters"] = #"{"filter":[{"id":"r1","criteria":{"from":"a@x.fr"},"action":{"removeLabelIds":["INBOX"]}},{"id":"r2","action":{"addLabelIds":["TRASH"]}},{"id":"r3","criteria":{"from":"b@x.fr"}}]}"#
        #expect(try await box.settings().rulesFailure == nil && box.rules.map(\.id) == ["r1", "r2", "r3"])
        #expect(box.rules[1].words([]).when == "critère réglé dans Gmail" && box.rules[2].words([]).then == "action réglée dans Gmail")

        transport.says["settings/filters"] = #"{"filter":[{"id":"r1","criteria":{"from":"a@x.fr"}},{"id":"r2","criteria":{"from":["secret"]}}]}"#
        let settings = try await box.settings(), failure = try #require(settings.rulesFailure)
        #expect(settings.sendAs.first?.signature?.isEmpty == false && settings.filters.isEmpty && box.rules.count == 3)
        #expect(explain(failure).contains("filter > 1 > criteria > from") && !explain(failure).contains("secret"))
        #expect(await box.plainSignature(from: nil).hasPrefix("Camille Roche"))
        await #expect(throws: DecodingError.self) { try await box.loadRules() }
    }

    @Test func ruleFromAnEmail() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        func rules() async throws -> Int { try await box.api.settings().filters.count }
        let before = try await rules()
        let first = try #require(box.shown.first { $0.key == lea })
        let kept = first.threads.flatMap(\.messages).map { ($0.id, Set($0.labelIds)) }
        func labels() -> [String: Set<String>] { Dictionary(uniqueKeysWithValues: box.summaries.values.flatMap(\.messages).map { ($0.id, Set($0.labelIds)) }) }

        // Archivée et lue tout de suite, puis tout revient, règle comprise.
        try await box.addRule(FilterCriteria(from: "lea.marchand@courriel.example"), FilterAction(addLabelIds: ["STARRED"], removeLabelIds: ["INBOX", "UNREAD"]), title: "Règle créée", also: first.threads)
        await box.settle()
        #expect(!box.shown.contains { $0.key == lea } && box.notice?.action == "Annuler")
        #expect(try await rules() == before + 1)
        box.undoLast()
        await box.settle()
        try await wait("retour") { box.shown.contains { $0.key == lea } }
        for (id, old) in kept { #expect(labels()[id] == old, "\(id)") }
        for _ in 0..<100 { if try await rules() == before { break }; try await Task.sleep(for: .milliseconds(10)) }
        #expect(try await rules() == before)

        // La corbeille aussi, et sans rien toucher aux anciens si on ne le demande pas.
        try await box.addRule(FilterCriteria(from: "lea.marchand@courriel.example"), FilterAction(addLabelIds: ["TRASH"]), title: "Règle créée", also: [])
        #expect(box.shown.contains { $0.key == lea })
        try await box.addRule(FilterCriteria(from: "@courriel.example"), FilterAction(addLabelIds: ["TRASH"]), title: "Règle créée", also: first.threads)
        #expect(!box.shown.contains { $0.key == lea })
        box.undoLast()
        await box.settle()
        for (id, old) in kept { #expect(labels()[id] == old, "corbeille \(id)") }

        // Google refuse : rien ne bouge.
        transport.fails = .post
        await #expect(throws: GmailError.offline) { try await box.addRule(FilterCriteria(from: "x@y.fr"), FilterAction(removeLabelIds: ["INBOX"]), title: "Non", also: first.threads) }
        #expect(box.shown.contains { $0.key == lea })
    }

    @Test func editsRulesAndSortsOldMail() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        func labels() async throws -> [String: Set<String>] {
            var all: [String: Set<String>] = [:]
            for label in ["INBOX", "UNREAD", "STARRED", "IMPORTANT", "TRASH", "CATEGORY_UPDATES"] {
                for id in try await box.api.found("in:anywhere", label: label).ids { all[id, default: []].insert(label) }
            }
            return all
        }
        func online() async throws -> [FilterRule] { try await box.api.filters() }
        try await box.loadRules()
        let (start, original) = (try await labels(), box.rules)
        #expect(original.count == 1)

        // Une nouvelle règle, appliquée à tout ce qui est déjà reçu.
        var draft = RuleDraft(from: "lea.marchand@courriel.example")
        (draft.archives, draft.reads, draft.stars, draft.importance, draft.category) = (true, true, true, .always, "CATEGORY_UPDATES")
        let count = try await box.countMatches(draft.criteria).count
        #expect(count > 1)
        try await box.saveRule(draft, everywhere: true)
        await box.settle()
        let ids = try await box.api.found(draft.criteria.search!).ids
        let sorted = try await labels()
        #expect(ids.count == count && ids.allSatisfy { sorted[$0] == ["STARRED", "IMPORTANT", "CATEGORY_UPDATES"] })
        #expect(sorted.filter { !ids.contains($0.key) } == start.filter { !ids.contains($0.key) } && !box.shown.contains { $0.key == lea })
        #expect(try await online() == box.rules && box.rules.count == 2)
        box.undoLast()
        await box.settle()
        #expect(try await labels() == start)
        try await wait("règle retirée") { box.rules == original }
        #expect(try await online() == original)

        // Modifier : la nouvelle remplace l'ancienne à la même place, et « Annuler » la rétablit.
        var edit = RuleDraft(original[0])
        (edit.without, edit.trashes) = ("urgent", true)
        try await box.saveRule(edit, replacing: original[0], everywhere: false)
        #expect(try await online() == box.rules && box.rules.count == 1 && box.rules[0].criteria.negatedQuery == "urgent")
        box.undoLast()
        try await wait("ancienne règle") { box.rules[0].criteria == original[0].criteria && box.rules[0].action == original[0].action }
        #expect(try await labels() == start)

        // Rien de changé : rien d'envoyé. Une copie exacte : Gmail refuse, et la règle reste.
        let same = box.rules
        try await box.saveRule(RuleDraft(same[0]), replacing: same[0], everywhere: false)
        #expect(try await online() == same)
        await #expect(throws: GmailError.self) { try await box.saveRule(RuleDraft(same[0]), everywhere: false) }

        // L'ancienne ne s'efface pas : on retire la nouvelle plutôt que d'en laisser deux.
        transport.fails = .delete
        await #expect(throws: GmailError.offline) { try await box.saveRule(edit, replacing: same[0], everywhere: false) }
        #expect(box.rules == same)
    }

    @Test func opensAndReads() async throws {
        let box = try await open()
        #expect(box.shown.count == 13 && box.shown.first?.title == "Léa Marchand" && box.shown.first?.unread == 2)
        #expect(box.drafts.count == 1 && box.draftCount == 1)
        let unread = box.labels.first { $0.id == "INBOX" }!.unread
        box.open(lea)
        try await wait("messages") { box.timeline.count == 8 && box.timeline.allSatisfy { $0.message != nil } }
        // La crémaillère, archivée, est retrouvée par l'historique ; le cœur est une réaction, pas un message.
        #expect(box.timeline.first?.meta.subject == "Crémaillère")
        #expect(box.timeline.contains { $0.reactions.first?.emoji == "❤️" })
        #expect(box.firstUnread != nil && box.current?.unread == 0)
        #expect(box.labels.first { $0.id == "INBOX" }!.unread == unread - 1)
        await box.settle()
        await box.loadLabels()
        #expect(box.labels.first { $0.id == "INBOX" }!.unread == unread - 1)
    }

    @Test func extendThenStepPastTheSelection() async throws {
        let box = try await open()
        defer { box.stop() }
        box.isActive = false
        let keys = box.shown.map(\.key)
        box.open(keys[1])
        box.step(1, extending: true)
        #expect(box.selected.map(\.key) == [keys[1], keys[2]])
        box.step(1)
        #expect(box.openKey == keys[3])
        box.step(-1, extending: true)
        #expect(box.selected.map(\.key) == [keys[2], keys[3]])
        box.step(-1)
        #expect(box.openKey == keys[1])
        box.step(-1)
        box.step(-1, extending: true)
        #expect(box.openKey == keys[0])
    }

    @Test func archiveMovesOnAndUndoes() async throws {
        let box = try await open()
        let second = box.shown[1].key
        box.open(box.shown[0].key)
        box.dismiss(box.selected, .archive)
        #expect(box.openKey == second && box.shown.count == 12 && box.notice?.action == "Annuler")
        box.undoLast()
        #expect(box.shown.count == 13 && box.undoTitle == nil && box.notice == nil)
        await box.settle()
        await box.refresh()
        #expect(box.shown.count == 13)
        box.dismiss(Array(box.shown.suffix(3)), .trash)
        await box.settle()
        await box.refresh()
        #expect(box.shown.count == 10)
        box.setView("TRASH")
        try await wait("corbeille") { box.shown.count == 3 && box.shown.flatMap(\.threads).count == 4 }
    }

    @Test func failureRestoresEverything() async throws {
        let transport = Flaky()
        let box = try await open(transport)
        let before = box.shown
        let labels = box.labels
        (transport.fails, transport.error) = (.post, GmailError(status: 403, message: "Refusé"))
        box.isActive = false
        box.dismiss([box.shown[2]], .archive)
        #expect(box.shown.count == 12)
        await box.settle()
        #expect(box.shown == before && box.labels == labels && box.notice?.isError == true)
    }

    /// Une lecture partie avant l'action ne doit pas ramener l'ancien état.
    @Test func staleReadDoesNotUndo() async throws {
        let box = try await open()
        let thread = box.shown[0].threads[0]
        let started = box.epoch
        box.archive([thread])
        box.receive([thread], since: started)
        box.rebuild()
        #expect(box.shown.count == 12)
        await box.settle()
        box.receive([thread], since: started)
        box.rebuild()
        #expect(box.shown.count == 12)
    }

    @Test func replyAndAnswer() async throws {
        let box = try await open(Flaky(answerAfter: 1))
        var incoming: [String] = []
        box.onIncoming = { message, key in incoming.append("\(key) \(message.from.name)") }
        box.open(lea)
        try await wait { box.timeline.count == 8 && box.timeline.last?.message != nil }
        #expect(!box.canSend(lea) && box.topic(lea)?.messages[0].subject == "Week-end canoë")
        box.setReplyText("J'arrive !", lea)
        await box.sendReply(lea)
        #expect(box.outbox.count == 1 && box.replyText(lea).isEmpty)
        try await wait("envoyé") { box.outbox.isEmpty }
        #expect(box.timeline.last?.message?.text.hasPrefix("J'arrive !") == true && box.timeline.last?.meta.subject == "Re: Week-end canoë")
        try await Task.sleep(for: .milliseconds(1100))
        await box.sync()
        #expect(incoming == ["\(lea) Léa Marchand"])
        try await wait { box.timeline.last?.message?.text.contains("Bien reçu") == true }
        // La fenêtre est devant : la réponse est aussitôt lue.
        try await wait("lu") { box.current?.unread == 0 }
    }

    /// Un brouillon commencé à part, vers la même personne, n'est pas un sujet : la réponse va au dernier message échangé.
    @Test func loneDraftIsNoTopic() async throws {
        let (box, _) = try await mailbox { server, me in
            await server.put("a1", "a", from: zoe, to: me, days: 2, ["INBOX"])
            await server.put("b1", "b", from: zoe, to: me, days: 9, [])
            await server.put("d1", "d", from: me, to: zoe, days: 1, ["DRAFT"])
        }
        box.open(Z)
        try await wait("l’historique") { box.timeline.map(\.id) == ["b1", "a1"] && box.timeline.last?.message != nil }
        #expect(box.current?.threads.map(\.id) == ["b", "a"] && box.topic(Z)?.id == "a")
        box.setReplyText("Bien reçu", Z)
        await box.sendReply(Z)
        #expect(box.outbox.first?.input.replyToId == "a1" && box.replyText(Z).isEmpty)
    }

    @Test func recallAndFail() async throws {
        // Sa réponse passerait après « Surprise ».
        let transport = Flaky(answerAfter: 600)
        let box = try await open(transport)
        box.preferences.undoSeconds = 30
        box.open(lea)
        try await wait { box.timeline.last?.message != nil }
        var reply = box.reply(lea)
        (reply.topic, reply.subject) = (.new, "Surprise")
        reply.files = [LocalFile(name: "a.txt", mime: "text/plain", data: Data("a".utf8))]
        box.setReply(reply, lea)
        box.setReplyText("Nouveau", lea)
        await box.sendReply(lea)
        box.recallToReply(box.outbox[0].id)
        #expect(box.outbox.isEmpty && box.replyText(lea) == "Nouveau" && box.reply(lea).subject == "Surprise" && box.reply(lea).files.count == 1 && box.topic(lea) == nil)
        transport.fails = .post
        await box.sendReply(lea)
        box.sendNow(box.outbox[0].id)
        try await wait("en attente du réseau") { box.outbox.first?.status == .offline }
        // Coupé en plein envoi : Gmail l'a peut-être reçu, c'est à la personne de décider.
        transport.error = .cut
        box.sendNow(box.outbox[0].id)
        try await wait("échec") { box.outbox.first?.status == .failed(GmailError.cut.message) }
        #expect(box.unsent(lea)?.isDoubtful == true && box.unsent("autre") == nil)
        transport.fails = nil
        box.sendNow(box.outbox[0].id)
        try await wait("réessai") { box.outbox.isEmpty }
        #expect(box.timeline.last?.meta.subject == "Surprise" && box.unsent(lea) == nil)
    }

    @Test func reactionShowsAtOnce() async throws {
        let box = try await open()
        box.open("p:hugo.delmas@courriel.example")
        try await wait { box.timeline.first?.message != nil }
        box.react(box.timeline[0].message!, "😂")
        #expect(box.timeline[0].reactions == [ReactionGroup(emoji: "😂", names: ["Toi"], pending: true)])
        box.react(box.timeline[0].message!, "😂")
        #expect(box.outbox.count == 1)
        try await wait { box.outbox.isEmpty }
        #expect(box.timeline[0].reactions == [ReactionGroup(emoji: "😂", names: ["Toi"])] && box.timeline.count == 3)
        box.react(box.timeline[0].message!, "😂")
        #expect(box.outbox.isEmpty)
    }

    @Test func search() async throws {
        let box = try await open()
        box.searchText = "gîte"
        try await wait { box.isSearching && box.shown.count == 1 && box.shown[0].hit != nil }
        #expect(box.title == "Recherche" && box.shown[0].hit?.snippet.folded.contains("gite") == true)
        box.open(box.shown[0].key)
        #expect(box.aim == box.shown[0].hit?.id)
        box.searchText = ""
        #expect(!box.isSearching && box.shown.count == 13)
        box.filter(Criteria { $0.kind = .channel })
        #expect(box.shown.allSatisfy { $0.kind == .channel } && !box.shown.isEmpty)
    }

    /// Un sujet choisi dans Archives s'ouvre dessus, et ne fait pas passer pour lu un message plus récent qu'on n'a pas vu.
    @Test func opensOnTheChosenTopic() async throws {
        let box = try await open()
        box.isActive = true
        box.setView("ARCHIVE")
        try await wait { box.shown.contains { $0.title == "La Gazette du Dehors" } }
        let row = try #require(box.shown.first { $0.title == "La Gazette du Dehors" })
        box.open(row.key)
        #expect(box.aim == row.last.id)
        try await wait { box.timeline.count == 2 && box.timeline.allSatisfy { $0.message != nil } }
        try await Task.sleep(for: .milliseconds(60))
        #expect(box.timeline.last?.meta.has("UNREAD") == true && box.timeline.last?.id != row.last.id)
        box.reachEnd()
        try await wait { box.timeline.last?.meta.has("UNREAD") == false }
        // Dans Inbox, on arrive toujours au plus récent.
        box.setView("INBOX", .newsletters)
        try await wait { box.shown.contains { $0.key == row.key } }
        box.open(row.key)
        #expect(box.aim == nil)
    }

    @Test func composeDraftSend() async throws {
        let box = try await open()
        let model = box.composers[box.compose()]!
        #expect(await model.send() == false && model.error == "Ajoute au moins un destinataire.")
        model.typedTo = "pas une adresse"
        #expect(await model.send() == false && model.error?.contains("pas une adresse") == true)
        model.typedTo = "Nina <nina@exemple.example>"
        (model.subject, model.text) = ("Bonjour", "Premier jet")
        await model.close()
        #expect(box.draftCount == 2 && box.drafts.first?.message.subject == "Bonjour" && box.composers.isEmpty)
        #expect(box.draft(key: "p:nina@exemple.example") != nil)
        let again = box.composers[await box.compose(draft: box.drafts[0].id)!]!
        #expect(again.text == "Premier jet" && again.to.map(\.email) == ["nina@exemple.example"] && again.isUnchanged)
        again.text = "Version finale"
        #expect(await again.send() && box.openKey == "p:nina@exemple.example")
        try await wait("envoyé") { box.outbox.isEmpty && box.timeline.last?.message != nil }
        #expect(box.timeline.contains { $0.message.map(Reader.plain) == "Version finale" } && box.drafts.count == 1)
    }

    /// Refermer puis rouvrir ne perd ni les signes de mise en forme, ni la signature.
    @Test func draftKeepsItsMarksAndSignature() async throws {
        let box = try await open()
        for forward in [nil, box.bodies.values.first { !$0.html.isEmpty }] {
            let model = box.composers[box.compose(forward: forward)]!
            let typed = "Bonjour **toi**,\n\n- un\n- _deux_\n\n\\*tel quel\\*\nLe [site](x.fr)"
            (model.to, model.subject, model.text) = ([Address(email: "nina@exemple.example")], "Essai", typed)
            await model.close()
            let again = box.composers[await box.compose(draft: box.drafts[0].id)!]!
            #expect(again.text == typed && again.isUnchanged)
            await again.loadSignature()
            #expect(again.signature.contains("Atelier Roche"))
            // Le message transmis suit, même après un second enregistrement.
            #expect((again.below != nil) == (forward != nil) && again.below?.who == forward.map { displayName($0.from) })
            again.subject = "Essai repris"
            await again.close()
            let last = box.composers[await box.compose(draft: box.drafts[0].id)!]!
            #expect(last.text == typed && last.below?.who == again.below?.who)
            #expect(await last.send())
            // La démo répond vite : on cherche le message envoyé, pas le dernier.
            func sent() -> Message? { box.timeline.compactMap(\.message).last { $0.text.hasPrefix(typed) } }
            try await wait("envoyé") { box.outbox.isEmpty && sent() != nil }
            let html = sent()!.html
            #expect(html.contains("<b>toi</b>") && html.contains("<li>un</li>") && html.contains("gmail_signature"))
            #expect(html.components(separatedBy: "gmail_signature").count == 2 && html.components(separatedBy: "Message transféré").count == (forward == nil ? 1 : 2))
            if let forward { #expect(html.contains(forward.html.suffix(60)) && sent()!.text.contains("De : \(displayName(forward.from))")) }
        }
    }

    @Test func discardIsUndoable() async throws {
        let box = try await open()
        var reopened: [UUID] = []
        box.onReopen = { reopened.append($0) }
        let id = await box.compose(draft: box.drafts[0].id)!
        box.composers[id]!.discard()
        #expect(box.drafts.isEmpty && box.draftCount == 0)
        box.runNoticeAction()
        #expect(box.drafts.count == 1 && box.draftCount == 1 && reopened == [id] && box.composers[id] != nil)
    }

    @Test func contactsAndSuggestions() async throws {
        let box = try await open()
        let contacts = box.contacts
        #expect(!contacts.contains { $0.email.contains("gazette") } && contacts.count >= 8)
        #expect(Mailbox.suggest(contacts, "mar", except: []).first?.name == "Léa Marchand")
        #expect(Mailbox.suggest(contacts, "kar", except: ["karim@studio-lumen.example"]).isEmpty)
        // La fin des adresses est la même pour tout le monde : elle ne désigne personne.
        #expect(Mailbox.suggest(contacts, "exam", except: []).isEmpty)
        for word in ["lumen", "studio-lum", "studio-lumen.example"] { #expect(Mailbox.suggest(contacts, word, except: []).contains { $0.email == "karim@studio-lumen.example" }) }
        #expect(Mailbox.suggest(contacts, "karim@studio-lumen.ex", except: []).map(\.email) == ["karim@studio-lumen.example"])
    }

    /// À la réouverture, la boîte s'affiche sans rien demander, puis ne relit que ce qui a changé.
    @Test func reopensFromDisk() async throws {
        let url = FileManager.default.temporaryDirectory.appending(path: "pli-\(UUID().uuidString)/boite.sqlite")
        defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
        let transport = Flaky()
        let first = try await open(transport, library: Library(url: url))
        first.open(lea)
        try await wait { first.timeline.count == 8 && first.timeline.allSatisfy { $0.message != nil } }
        await first.settle()
        // La première session est fermée : sa vérification différée des libellés ne fait pas partie du redémarrage.
        first.stop()
        await first.saved()

        let library = Library(url: url)
        let api = GmailAPI(transport: transport, pace: Pace(unlimited: true))
        let box = Mailbox(me: first.me, api: api, library: library, preferences: first.preferences)
        transport.reads = 0
        transport.trace = []
        await box.restore()
        #expect(box.shown.count == 13 && !box.labels.isEmpty && transport.reads == 0)
        await box.start()
        // La liste, un seul fil modifié par la lecture, les libellés (10 + la liste), les brouillons (1 + 1), ce qui a changé depuis. Rien n'est relu deux fois.
        #expect(box.shown.count == 13)
        #expect(transport.reads <= 16 && Set(transport.trace).count == transport.trace.count && transport.trace.filter { $0.hasPrefix("threads/") }.count <= 1, "\(transport.trace)")
        _ = await library.claim("quelquun@dautre.example")
        #expect(await library.take(ThreadSummary.self, from: .summaries, box.shown.map(\.threads[0].id)).isEmpty)
    }

    @Test func groupingBySubject() async throws {
        let box = try await open()
        box.regroup(.subject)
        #expect(box.shown.allSatisfy { $0.key.hasPrefix("t:") } && box.shown.first?.title == "Week-end canoë")
        box.open(box.shown[0].key)
        try await wait { box.timeline.count == 6 }
    }

    @Test func spamFolder() async throws {
        let box = try await open()
        box.setView("SPAM")
        try await wait { box.shown.count == 1 }
        box.open(box.shown[0].key)
        #expect(box.timeline.count == 1 && box.isElsewhere)
        box.notSpam(box.current!.threads)
        #expect(box.shown.isEmpty && box.openKey == nil)
        await box.settle()
        box.setView("INBOX")
        await box.refresh()
        #expect(box.shown.count == 14)
    }
}
