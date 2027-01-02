import CryptoKit
import Foundation

extension Mailbox {
    /// Espace stable de cette boîte pour les préférences des deux interfaces.
    public var preferenceScope: String { Self.preferenceScope(for: me) }
    static func preferenceScope(for me: Me) -> String {
        let name = "app.pli.v2.preferences/\(me.demo ? "demo" : "google")/\(me.email.lowercased())"
        return "pli2." + Data(SHA256.hash(data: Data(name.utf8))).base64url
    }

    /// La démo accepte un fichier local. Pour une boîte réelle, seule l’interface
    /// Handoff activée par la personne doit demander cet état, sans texte de message.
    public func continuityData() throws -> Data {
        let owner = try continuityOwner()
        if !me.demo { return try handoffData(owner: owner) }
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
        if !me.demo, data.count > ContinuityFile.handoffLimit { throw ContinuityFile.Problem.tooLarge }
        guard data.count <= ContinuityFile.limit else { throw ContinuityFile.Problem.size }
        guard let file = try? JSONDecoder().decode(ContinuityFile.self, from: data) else { throw ContinuityFile.Problem.invalid }
        let now = clock()
        try file.check(for: owner, now: now, live: !me.demo)
        guard sorting == nil else { throw ContinuityFile.Problem.busy }
        if !me.demo { return try resumeHandoff(file, now: now) }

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
        guard api.transport.isDemo == me.demo else { throw ContinuityFile.Problem.demo }
        guard isConfirmed, !isClosed, preferences.belongs(to: me), !me.email.isEmpty else {
            throw me.demo ? ContinuityFile.Problem.demo : ContinuityFile.Problem.pending
        }
        if !me.demo { return preferenceScope }
        guard me.email == ContinuityFile.demoEmail else { throw ContinuityFile.Problem.demo }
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
    var localOnly: Bool { headers != nil || target != nil || !toAll || !files.isEmpty || topic == .new || !subject.isEmpty || follow != nil }
}

// MARK: - Handoff d’une boîte réelle

private extension Mailbox {
    typealias Transfer = ContinuityFile

    /// La même personne et le même dernier message doivent exister des deux côtés.
    /// Un simple annuaire d’adresses ne permet pas de retrouver ces repères.
    func handoffRows(_ owner: String) -> [String: String] {
        let rows = conversations.prefix(96) + shown.prefix(96)
        var result: [String: String] = [:]
        for row in rows where !row.people.isEmpty {
            let name = Shelf.name(row)
            result[name] = Self.fingerprint(owner, "shelf", row.last.id + "\n" + name)
        }
        return result
    }

    static func fingerprint(_ owner: String, _ field: String, _ value: String) -> String {
        Data(SHA256.hash(data: Data("\(owner)/\(field)/\(value)".utf8))).base64url
    }

    func isDefault(_ value: Transfer.Options) -> Bool {
        value.grouping == .person && value.split && preferences.extraShelves == preferences.firstShelves &&
            value.order == ContactOrder.recent.rawValue && value.ignoresInvitations && value.undoSeconds == 5
    }

    func handoffData(owner: String) throws -> Data {
        let now = clock(), options = Transfer.Options(preferences)
        var history = preferences.continuity ?? ContinuityHistory()
        var stamp = try ContinuityHistory.stamp(options, at: history.options == nil && isDefault(options) ? Date(timeIntervalSince1970: 0) : now)
        if history.options?.digest != stamp.digest {
            stamp.base = history.options?.base
            history.options = stamp
        }
        // Une page non chargée ou un filtre devenu privé ne valent jamais suppression.
        let knownViews = Dictionary(views.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let allowed = knownViews.filter { Transfer.portable($0.value) }
        let viewIDs = Set(allowed.keys).union(history.views.keys.filter { knownViews[$0] == nil })
        let portable = try Transfer.changes(allowed, since: &history.views, at: now, only: viewIDs).recent(16)
        let rows = handoffRows(owner)
        let keys = Set(rows.keys.filter { preferences.shelves[$0] != nil || history.shelves[$0] != nil })
        let choices = try Transfer.changes(preferences.shelves, since: &history.shelves, at: now, only: keys).recent(64)
        // Les dates des gestes, jamais l’heure à laquelle le téléphone a proposé Handoff.
        func decisions(_ items: [String: Date], _ stamps: inout [String: ContinuityHistory.Stamp]) throws -> [String: Transfer.Change<Date>] {
            let recent = items.sorted { ($0.value, $0.key) > ($1.value, $1.key) }.prefix(64)
            let keys = Set(recent.map(\.key)).union(stamps.keys.filter { items[$0] == nil })
            var changes = try Transfer.changes(items, since: &stamps, at: now, only: keys)
            for (id, date) in recent where changes[id]?.value != nil {
                if stamps[id]?.date == now, stamps[id]?.base == nil { stamps[id]?.date = date; changes[id]?.date = date }
            }
            return changes.recent(64).mapped { Self.fingerprint(owner, "message", $0) }
        }
        let done = try decisions(preferences.settled[me.email] ?? [:], &history.settled)
        let kept = try decisions(preferences.kept[me.email] ?? [:], &history.kept)
        var file = Transfer(
            kind: Transfer.handoff, account: owner, date: history.latest,
            options: .init(date: history.options?.date ?? now, value: options, base: history.options?.base),
            views: portable, order: views.map(\.id).unique.filter { portable[$0]?.value != nil },
            shelves: choices.mapped { rows[$0] }, settled: done, kept: kept, replies: [:], omitted: 0,
            sorting: history.sortDate.map { .init(date: $0, value: history.sorting) })
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        // Si tous les gestes sont datés et annotés, garder en priorité la position du tri.
        try file.check(for: owner, now: now, live: true)
        var data = try encoder.encode(file)
        if data.count > Transfer.handoffLimit {
            file.shelves = file.shelves.recent(24)
            file.kept = file.kept.recent(24)
            file.settled = file.settled.recent(24)
            data = try encoder.encode(file)
        }
        guard data.count <= Transfer.handoffLimit else { throw Transfer.Problem.tooLarge }
        if preferences.continuity != history { preferences.continuity = history }
        return data
    }

    func resumeHandoff(_ file: Transfer, now: Date) throws -> String {
        // Aucune ouverture, recherche, relève ou relecture d’une discussion n’est déclenchée ici.
        guard selection.isEmpty, !isDirectory, !isSearching, underlyingView == nil,
              shelf == .people, criteria.isEmpty else { throw Transfer.Problem.reading }
        var history = preferences.continuity ?? ContinuityHistory()
        var byID = Dictionary(views.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        var categories = preferences.shelves, done = preferences.settled[me.email] ?? [:], kept = preferences.kept[me.email] ?? [:]
        let rows = Dictionary(handoffRows(file.account).map { ($0.value, $0.key) }, uniquingKeysWith: { first, _ in first })
        let wanted = Set(file.settled.keys).union(file.kept.keys)
        var local: [String: String] = [:]
        if !wanted.isEmpty {
            func match(_ id: String) {
                let token = Self.fingerprint(file.account, "message", id)
                if wanted.contains(token) { local[token] = id }
            }
            for id in Set(done.keys).union(kept.keys) { match(id) }
            for thread in summaries.values {
                if local.count == wanted.count { break }
                for message in thread.messages { match(message.id) }
            }
        }
        let safeViews = file.views.filter { id, _ in byID[id].map(Transfer.portable) ?? true }
        try Transfer.merge(safeViews, into: &byID, since: &history.views, protect: true)
        try Transfer.merge(file.shelves.mapped { rows[$0] }, into: &categories, since: &history.shelves, protect: true)
        try Transfer.merge(file.settled.mapped { local[$0] }, into: &done, since: &history.settled, protect: true)
        try Transfer.merge(file.kept.mapped { local[$0] }, into: &kept, since: &history.kept, protect: true)
        let nextViews = (views.map(\.id) + file.order).unique.compactMap { byID[$0] }
        let settings = Transfer.Options(preferences)
        let current = try ContinuityHistory.stamp(settings, at: now)
        var incoming = try ContinuityHistory.stamp(file.options.value, at: file.options.date)
        let useOptions = history.options.map { prior in
            current.digest == prior.digest && file.options.date > prior.date &&
                (prior.date.timeIntervalSince1970 == 0 || prior.base == current.digest ||
                 file.options.base == current.digest || incoming.digest == current.digest)
        } ?? (isDefault(settings) || current.digest == incoming.digest)
        if useOptions { incoming.base = incoming.digest; history.options = incoming }
        if let position = file.sorting, position.date > (history.sortDate ?? .distantPast) {
            history.sortDate = position.date
            history.sorting = position.value
            history.resume = position.value != nil && Calendar.current.isDate(position.date, inSameDayAs: now)
        }
        // Les méthodes de navigation changent la sélection et peuvent demander Gmail.
        // Appliquer les seuls réglages admis ici, puis rafraîchir la liste locale.
        if useOptions, let options = file.options.value {
            preferences.grouping = options.grouping
            preferences.splitsInbox = options.split
            preferences.extraShelves = Set(options.extra.compactMap(Shelf.init(rawValue:)))
            if let order = ContactOrder(rawValue: options.order) { contactOrder = order }
            if options.ignoresInvitations != preferences.ignoresInvitations {
                preferences.ignoresInvitations = options.ignoresInvitations
                enclosedAt = .distantPast
                for (key, old) in lists where key.criteria.files {
                    var fresh = Listing()
                    fresh.request = old.request + 1
                    lists[key] = fresh
                }
            }
            preferences.undoSeconds = options.undoSeconds
        }
        if history.sorting?.grouping != preferences.grouping { history.resume = false }
        if preferences.shelves != categories { preferences.shelves = categories }
        if views != nextViews { views = nextViews }
        preferences.settled[me.email] = done.filter { $0.value > now.addingTimeInterval(-40 * 86_400) }
        preferences.kept[me.email] = kept.filter { Calendar.current.isDate($0.value, inSameDayAs: now) }
        preferences.continuity = history
        if showsHome {
            // arrangeHome demanderait les corps manquants au serveur. Les questions
            // redevenues visibles réapparaîtront à la prochaine relève normale.
            home.answers.removeAll { done[$0.message.id] != nil }
        } else { rebuild() }
        let extra = history.resume ? " « Faire le tri » reprendra ta session." : ""
        return "Reprise terminée. Les choix locaux en conflit ont été conservés." + extra
    }
}

private extension Dictionary where Key == String {
    func mapped(_ key: (String) -> String?) -> Self {
        var result: Self = [:]
        for (id, value) in self { if let match = key(id) { result[match] = value } }
        return result
    }

    func recent<T>(_ limit: Int) -> Self where Value == ContinuityFile.Change<T> {
        guard count > limit else { return self }
        let changes = sorted { ($0.value.date, $0.key) > ($1.value.date, $1.key) }.prefix(limit)
        return Self(uniqueKeysWithValues: changes.map { ($0.key, $0.value) })
    }
}
