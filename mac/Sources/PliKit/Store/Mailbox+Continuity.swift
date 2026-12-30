import CryptoKit
import Foundation

extension Mailbox {
    /// Espace stable de cette boîte pour les préférences des deux interfaces.
    public var preferenceScope: String { Self.preferenceScope(for: me) }
    static func preferenceScope(for me: Me) -> String {
        let name = "app.pli.v2.preferences/\(me.demo ? "demo" : "google")/\(me.email.lowercased())"
        return "pli2." + Data(SHA256.hash(data: Data(name.utf8))).base64url
    }

    /// Le fichier contient les filtres et les réponses commencées dans la démo, en clair.
    /// La démo n’a ni serveur commun, ni besoin d’un compte iCloud.
    public func continuityData() throws -> Data {
        let owner = try continuityOwner()
        let now = clock(), options = ContinuityFile.Options(preferences)
        var history = preferences.continuity ?? ContinuityHistory()
        // L’ouverture de l’app avant le premier Handoff n’est pas un changement de réglages.
        let preset = options.grouping == .person && options.split && preferences.extraShelves == preferences.firstShelves &&
            options.order == ContactOrder.recent.rawValue && options.ignoresInvitations && options.undoSeconds == 5
        let stamp = try ContinuityHistory.stamp(options, at: history.options == nil && preset ? Date(timeIntervalSince1970: 0) : now)
        if history.options?.digest != stamp.digest { history.options = stamp }
        let byID = Dictionary(views.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let shelves = preferences.shelves.filter { ContinuityFile.example($0.key) }
        let answers = portableReplies()
        var file = try ContinuityFile(
            account: owner, date: now, options: .init(date: history.options?.date ?? now, value: options),
            views: ContinuityFile.changes(byID, since: &history.views, at: now), order: views.map(\.id),
            shelves: ContinuityFile.changes(shelves, since: &history.shelves, at: now),
            settled: ContinuityFile.changes(preferences.settled[me.email] ?? [:], since: &history.settled, at: now),
            kept: ContinuityFile.changes(preferences.kept[me.email] ?? [:], since: &history.kept, at: now),
            replies: ContinuityFile.changes(answers, since: &history.replies, at: now).filter { $0.value.value != nil },
            omitted: preferences.unsent.count - answers.count,
            sorting: history.sortDate.map { .init(date: $0, value: history.sorting) })
        file.date = history.latest
        try file.check(for: owner, now: now)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        let data = try encoder.encode(file)
        guard data.count <= ContinuityFile.limit else { throw ContinuityFile.Problem.size }
        if preferences.continuity != history { preferences.continuity = history }
        return data
    }

    /// Ne choisit ni discussion ni brouillon. Une importation seule ne marque rien lu et
    /// n’envoie rien. La suite du tri attend le prochain appui sur « Faire le tri ».
    public func resumeContinuity(_ data: Data) throws -> String {
        let owner = try continuityOwner()
        guard data.count <= ContinuityFile.limit else { throw ContinuityFile.Problem.size }
        guard let file = try? JSONDecoder().decode(ContinuityFile.self, from: data) else { throw ContinuityFile.Problem.invalid }
        let now = clock()
        try file.check(for: owner, now: now)
        guard sorting == nil else { throw ContinuityFile.Problem.busy }

        var history = preferences.continuity ?? ContinuityHistory()
        var byID = Dictionary(views.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var categories = preferences.shelves, done = preferences.settled[me.email] ?? [:], kept = preferences.kept[me.email] ?? [:]
        try ContinuityFile.merge(file.views, into: &byID, since: &history.views)
        try ContinuityFile.merge(file.shelves, into: &categories, since: &history.shelves)
        try ContinuityFile.merge(file.settled, into: &done, since: &history.settled)
        try ContinuityFile.merge(file.kept, into: &kept, since: &history.kept)
        let nextViews = (views.map(\.id) + file.order).unique.compactMap { byID[$0] }
        let current = try ContinuityHistory.stamp(ContinuityFile.Options(preferences), at: now)
        let useOptions = history.options.map { current.digest == $0.digest && (file.options.date > $0.date || $0.date.timeIntervalSince1970 == 0) } ?? true
        if useOptions { history.options = try ContinuityHistory.stamp(file.options.value, at: file.options.date) }
        if let position = file.sorting, position.date > (history.sortDate ?? .distantPast) {
            history.sortDate = position.date
            history.sorting = position.value
            history.resume = position.value != nil && Calendar.current.isDate(position.date, inSameDayAs: now)
        }
        if history.sorting?.grouping != (useOptions ? file.options.value?.grouping : preferences.grouping) { history.resume = false }
        let answers = try resumedReplies(file, history: &history)

        // Tout ce qui pouvait échouer est terminé.
        if useOptions, let options = file.options.value {
            regroup(options.grouping)
            split(options.split)
            for side in Shelf.optional { separate(side, options.extra.contains(side.rawValue)) }
            if let order = ContactOrder(rawValue: options.order) { contactOrder = order }
            ignoreInvitations(options.ignoresInvitations)
            preferences.undoSeconds = options.undoSeconds
        }
        if preferences.shelves != categories { selection = []; preferences.shelves = categories }
        if nextViews != views {
            let open = underlyingView
            views = nextViews
            if let open, open != underlyingView {
                if underlyingView == nil { setView(Folder.inbox.rawValue) }
                else if !isSearching { restoreView() }
            }
            Task { if !isClosed { await loadViewCounts() } }
        }
        preferences.settled[me.email] = done.filter { $0.value > now.addingTimeInterval(-40 * 86_400) }
        preferences.kept[me.email] = kept.filter { Calendar.current.isDate($0.value, inSameDayAs: now) }
        preferences.continuity = history
        for (key, answer) in answers.updates {
            var reply = Reply()
            reply.topic = answer.thread.map(Reply.Topic.thread) ?? .latest
            setReply(reply, key)
            setReplyText(answer.text, key)
        }
        rebuild()

        var parts = ["Démo reprise."]
        if !answers.updates.isEmpty { parts.append(answers.updates.count == 1 ? "Une réponse reprise." : "\(answers.updates.count) réponses reprises.") }
        if answers.skipped > 0 { parts.append(answers.skipped == 1 ? "Une réponse laissée sur son appareil." : "\(answers.skipped) réponses laissées sur leur appareil.") }
        if history.resume { parts.append("« Faire le tri » reprendra ta session.") }
        return parts.joined(separator: " ")
    }

    private func continuityOwner() throws -> String {
        guard isConfirmed, !isClosed, api.transport.isDemo, me.demo, me.email == ContinuityFile.demoEmail,
              preferences.belongs(to: me) else { throw ContinuityFile.Problem.demo }
        return Data(SHA256.hash(data: Data("\(ContinuityFile.format)/\(me.email)".utf8))).base64url
    }

    /// Jamais de destinataire reconstruit d’après le fichier. On reconnaît sur place le
    /// même échange de démo et le même dernier message, ou le texte reste sur sa machine.
    private func answerRows() -> [Conversation] {
        let threads = summaries.values.filter { $0.messages.contains { isShown($0, in: "ALL") } }
        return [Grouping.person, .subject].flatMap {
            Conversations.group(threads, mine: mine, grouping: $0, view: "ALL")
        }.filter { row in row.people.allSatisfy { $0.email.hasSuffix(".example") } }
    }
    private func plainReply(_ row: Conversation) -> ContinuityFile.Answer? {
        let key = row.key, reply = replies[key] ?? Reply()
        guard preferences.continuity?.context?.localOnly.contains(key) != true, !reply.localOnly,
              !launching.contains(key), !outbox.contains(where: { $0.key == key }) else { return nil }
        switch reply.topic {
        case .latest: return .init(text: replyText(key))
        case .thread(let id) where row.threads.contains(where: { $0.id == id }): return .init(text: replyText(key), thread: id)
        default: return nil
        }
    }

    func keepDemoContext(from old: [String: Reply]) {
        guard me.demo, preferences.belongs(to: me) else { return }
        var history = preferences.continuity ?? ContinuityHistory()
        var context = history.context ?? .init()
        for key in Set(old.keys).union(replies.keys) {
            if case .thread(let id) = replies[key]?.topic { context.topics[key] = id }
            else { context.topics[key] = nil }
            if replies[key]?.localOnly == true { context.localOnly.insert(key) }
            else { context.localOnly.remove(key) }
        }
        history.context = context.topics.isEmpty && context.localOnly.isEmpty ? nil : context
        if history.context != preferences.continuity?.context { preferences.continuity = history }
    }
    private func portableReplies() -> [String: ContinuityFile.Answer] {
        guard !preferences.unsent.isEmpty else { return [:] }
        var result: [String: ContinuityFile.Answer] = [:]
        for row in answerRows() where hasReplyText(row.key) { result[SortingBookmark.token(row)] = plainReply(row) }
        return result
    }
    private func resumedReplies(_ file: ContinuityFile, history: inout ContinuityHistory) throws -> (updates: [String: ContinuityFile.Answer], skipped: Int) {
        guard !file.replies.isEmpty else { return ([:], file.omitted) }
        let known = Dictionary(answerRows().map { (SortingBookmark.token($0), $0) }, uniquingKeysWith: { first, _ in first })
        var result: [String: ContinuityFile.Answer] = [:], skipped = file.omitted
        for (token, incoming) in file.replies {
            guard let answer = incoming.value, !answer.text.isEmpty else { continue } // Ne supprime jamais un texte local.
            let prior = history.replies[token]
            guard incoming.date > (prior?.date ?? .distantPast) else { continue }
            guard let row = known[token], let here = plainReply(row),
                  answer.thread.map({ id in row.threads.contains { $0.id == id } }) != false,
                  here.thread == nil || here.thread == answer.thread else { skipped += 1; continue }
            let local = here.text.isEmpty ? nil : here
            let digest = try ContinuityHistory.stamp(local, at: incoming.date).digest
            let unchanged = prior.map { $0.digest == digest && ($0.base == digest || incoming.base == digest) } ?? (local == nil)
            guard local == answer || unchanged else { skipped += 1; continue }
            if local != answer { result[row.key] = answer }
            var accepted = try ContinuityHistory.stamp(answer, at: incoming.date)
            accepted.base = accepted.digest
            history.replies[token] = accepted
        }
        return (result, skipped)
    }
}

private extension Reply {
    var localOnly: Bool { target != nil || !toAll || !files.isEmpty || topic == .new || !subject.isEmpty || follow != nil }
}
