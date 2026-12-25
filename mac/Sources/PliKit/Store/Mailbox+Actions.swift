import Foundation

/// Actions sur la boîte. L'écran change tout de suite, Gmail suit, et une erreur remet tout en place.
extension Mailbox {
    private func write(messages ids: Set<String>, patch: ([String]) -> [String], _ work: @escaping @Sendable () async throws -> Void) {
        var before: [String: [String]] = [:]
        var threads: Set<String> = []
        for (id, thread) in summaries {
            guard thread.messages.contains(where: { ids.contains($0.id) }) else { continue }
            var next = thread
            for i in next.messages.indices where ids.contains(next.messages[i].id) {
                before[next.messages[i].id] = next.messages[i].labelIds
                next.messages[i].labelIds = patch(next.messages[i].labelIds).unique
            }
            adjustCounts(from: thread, to: next)
            summaries[id] = next
            threads.insert(id)
        }
        epoch += 1
        for id in threads { writing[id, default: 0] += 1; touched[id] = epoch }
        rebuild()

        let previous = lastWrite
        lastWrite = Task {
            // Dans l'ordre : annuler une action ne doit jamais dépasser l'action elle-même.
            await previous?.value
            var failure: (any Error)?
            do { try await work() } catch { failure = error }
            epoch += 1
            for id in threads {
                touched[id] = epoch
                writing[id] = (writing[id] ?? 1) - 1
                if writing[id] == 0 { writing[id] = nil }
            }
            if let failure {
                for id in threads {
                    guard let thread = summaries[id] else { continue }
                    var next = thread
                    for i in next.messages.indices { if let old = before[next.messages[i].id] { next.messages[i].labelIds = old } }
                    adjustCounts(from: thread, to: next)
                    summaries[id] = next
                }
                rebuild()
                showError(failure)
            } else { await library.keep(threads.compactMap { summaries[$0] }, in: .summaries) }
            scheduleLabels()
        }
    }

    /// Les compteurs suivent l'action sans attendre Gmail.
    private func adjustCounts(from old: ThreadSummary, to new: ThreadSummary) {
        func unread(_ thread: ThreadSummary) -> Set<String> {
            Set(thread.messages.filter { $0.has("UNREAD") }.flatMap(\.labelIds))
        }
        let (was, now) = (unread(old), unread(new))
        for i in labels.indices {
            let id = labels[i].id
            if was.contains(id), !now.contains(id) { labels[i].unread = max(0, labels[i].unread - 1) }
            if !was.contains(id), now.contains(id) { labels[i].unread += 1 }
        }
    }

    public func change(threads: [ThreadSummary] = [], messages: [String] = [], add: [String] = [], remove: [String] = []) {
        let threadIds = threads.map(\.id)
        let ids = Set(messages).union(threadIds.flatMap { summaries[$0]?.messages.map(\.id) ?? [] })
        write(messages: ids, patch: { ($0 + add).filter { !remove.contains($0) } }) { [api] in
            try await api.modify(threads: threadIds, messages: messages, add: add, remove: remove)
        }
    }

    private func carrying(_ threads: [ThreadSummary], _ label: String) -> [String] {
        threads.flatMap(\.messages).filter { $0.has(label) }.map(\.id)
    }
    private func words(_ threads: [ThreadSummary], _ one: String, _ many: String) -> String {
        threads.count > 1 ? many.replacingOccurrences(of: "#", with: String(threads.count)) : one
    }

    public func archive(_ threads: [ThreadSummary]) {
        let inbox = carrying(threads, "INBOX")
        guard !inbox.isEmpty else { return }
        change(threads: threads, remove: ["INBOX"])
        show(words(threads, "Archivé", "# sujets archivés")) { [weak self] in self?.change(messages: inbox, add: ["INBOX"]) }
    }
    public func unarchive(_ threads: [ThreadSummary]) {
        change(threads: threads, add: ["INBOX"])
        show("Remis dans les discussions") { [weak self] in self?.change(threads: threads, remove: ["INBOX"]) }
    }

    private func move(_ threads: [ThreadSummary], _ move: GmailAPI.Move) {
        let ids = threads.map(\.id)
        write(messages: Set(threads.flatMap(\.messages).map(\.id)),
              patch: { move == .trash ? $0.filter { $0 != "INBOX" } + ["TRASH"] : $0.filter { $0 != "TRASH" } }) { [api] in try await api.move(move, ids) }
    }
    public func trash(_ threads: [ThreadSummary]) {
        let inbox = carrying(threads, "INBOX")
        move(threads, .trash)
        show(words(threads, "Mis à la corbeille", "# sujets mis à la corbeille")) { [weak self] in
            self?.move(threads, .untrash)
            if !inbox.isEmpty { self?.change(messages: inbox, add: ["INBOX"]) }
        }
    }
    public func untrash(_ threads: [ThreadSummary]) {
        move(threads, .untrash)
        change(threads: threads, add: ["INBOX"])
        show("Restauré dans les discussions") { [weak self] in self?.move(threads, .trash) }
    }
    public func spam(_ threads: [ThreadSummary]) {
        let inbox = carrying(threads, "INBOX")
        change(threads: threads, add: ["SPAM"], remove: ["INBOX"])
        show("Signalé comme spam") { [weak self] in
            self?.change(threads: threads, remove: ["SPAM"])
            if !inbox.isEmpty { self?.change(messages: inbox, add: ["INBOX"]) }
        }
    }
    public func notSpam(_ threads: [ThreadSummary]) {
        change(threads: threads, add: ["INBOX"], remove: ["SPAM"])
        show("Remis dans les discussions") { [weak self] in self?.change(threads: threads, add: ["SPAM"], remove: ["INBOX"]) }
    }

    public func markRead(_ threads: [ThreadSummary]) {
        let ids = carrying(threads, "UNREAD")
        if !ids.isEmpty { change(messages: ids, remove: ["UNREAD"]) }
    }
    /// Le dernier message reçu redevient non lu. La discussion se referme, sinon elle serait relue aussitôt.
    public func markUnread(_ conversation: Conversation) {
        let last = conversation.threads.flatMap(\.messages).filter { !mine.contains($0.from.email) && !$0.has("DRAFT") }.max { $0.date < $1.date }
        guard let last else { return }
        if selection.contains(conversation.key) { close() }
        change(messages: [last.id], add: ["UNREAD"])
    }
    public func markUnread(message id: String) {
        close()
        change(messages: [id], add: ["UNREAD"])
    }
    public func star(_ id: String, _ on: Bool) { change(messages: [id], add: on ? ["STARRED"] : [], remove: on ? [] : ["STARRED"]) }

    public func trashMessage(_ id: String, restore: Bool = false) {
        func run(_ move: GmailAPI.Move) {
            write(messages: [id], patch: { move == .trash ? $0 + ["TRASH"] : $0.filter { $0 != "TRASH" } }) { [api] in try await api.move(move, [id], messages: true) }
        }
        run(restore ? .untrash : .trash)
        if !restore { show("Message mis à la corbeille") { run(.untrash) } }
    }

    /// Sans retour possible : toujours précédé d'une confirmation.
    public func destroy(_ threads: [ThreadSummary]) {
        let ids = threads.map(\.id)
        close()
        forget(ids)
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            do {
                try await api.move(.delete, ids)
                show(words(threads, "Supprimé définitivement", "# sujets supprimés définitivement"))
            } catch {
                showError(error)
                await refresh()
            }
            scheduleLabels()
        }
    }

    /// Vide la corbeille ou les spams.
    public func emptyFolder() async {
        let folder = view
        close()
        show("Suppression en cours…", seconds: 120)
        do {
            // On relit la première page tant qu'il en reste : supprimer décale la pagination.
            for _ in 0..<50 {
                let ids = try await api.threads(label: folder, max: 100, priority: .action).threads.map(\.id)
                if ids.isEmpty { break }
                try await api.move(.delete, ids)
                forget(ids)
            }
            show("Dossier vidé")
        } catch { showError(error) }
        await refresh()
    }

    /* --- Trier depuis la liste --- */

    /// Les sujets d'une discussion qui sont dans le dossier affiché : trier ici ne touche pas au reste.
    public func scope(_ conversation: Conversation) -> [ThreadSummary] {
        let here = isSearching || saved != nil || !criteria.isEmpty ? conversations.first { $0.key == conversation.key }?.threads ?? [] : conversation.threads.filter { belongs($0, to: view) }
        return here.isEmpty ? conversation.threads : here
    }

    public enum Dismissal: Sendable { case archive, trash, spam }

    /// Range puis passe à la suite, comme on trie une pile de courrier.
    public func dismiss(_ list: [Conversation], _ how: Dismissal) {
        let keys = Set(list.map(\.key))
        let threads = list.flatMap { scope($0) }
        guard !threads.isEmpty else { return }
        if !selection.isDisjoint(with: keys) {
            let last = shown.lastIndex { keys.contains($0.key) } ?? -1
            let next: Conversation? = last < 0 ? nil : shown[(last + 1)...].first ?? shown[..<last].last { !keys.contains($0.key) }
            // Dans une recherche ou les favoris, ce qu'on range reste souvent visible : on avance quand même.
            selection = next.map { [$0.key] } ?? []
        }
        switch how {
        case .archive: archive(threads)
        case .trash: trash(threads)
        case .spam: spam(threads)
        }
    }

    /// Les discussions sélectionnées dans la liste, ou celle qui est ouverte.
    public var selected: [Conversation] {
        let list = shown.filter { selection.contains($0.key) }
        return list.isEmpty ? current.map { [$0] } ?? [] : list
    }

    /* --- Libellés et réglages --- */

    /// Ce que portent ces fils : tous, une partie ou aucun.
    public func coverage(_ label: MailLabel, _ threads: [ThreadSummary]) -> (some: Bool, all: Bool) {
        let count = threads.count { thread in (summaries[thread.id] ?? thread).messages.contains { $0.has(label.id) } }
        return (count > 0, count == threads.count && count > 0)
    }

    public func createLabel(_ name: String, _ color: LabelColor? = nil) async throws -> MailLabel {
        let label = try await api.createLabel(name, color)
        labels = (labels + [label]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        return label
    }
    public func updateLabel(_ label: MailLabel, name: String, color: LabelColor?) async throws {
        try await api.updateLabel(label.id, name, color)
        await loadLabels()
    }
    public func deleteLabel(_ label: MailLabel) async throws {
        try await api.deleteLabel(label.id)
        for (id, thread) in summaries {
            var next = thread
            for i in next.messages.indices { next.messages[i].labelIds.removeAll { $0 == label.id } }
            summaries[id] = next
        }
        labels.removeAll { $0.id == label.id }
        if view == label.id { setView(Folder.inbox.rawValue) } else { rebuild() }
    }

    public func settings() async throws -> MailSettings {
        let settings = try await api.settings()
        rules = settings.filters
        return settings
    }
    /// Relit les règles chez Gmail : elles ont pu changer sur le site ou sur un autre appareil.
    public func loadRules() async throws { rules = try await api.filters() }
    public func save(_ vacation: Vacation) async throws { try await api.saveVacation(vacation) }
    public func saveSignature(_ email: String, _ html: String) async throws { try await api.saveSignature(email, html); signature = nil }
    /// Crée une règle depuis un e-mail et l'applique aussitôt aux sujets donnés. « Annuler » défait les deux.
    public func addRule(_ criteria: FilterCriteria, _ action: FilterAction, title: String, also threads: [ThreadSummary]) async throws {
        let rule = try await api.createFilter(criteria, action)
        rules.append(rule)
        let (add, remove) = ((action.addLabelIds ?? []).filter { $0 != "TRASH" }, action.removeLabelIds ?? [])
        let trashes = action.addLabelIds?.contains("TRASH") == true
        let messages = threads.flatMap(\.messages).filter { !mine.contains($0.from.email) }
        let added = add.map { label in (label, messages.filter { !$0.has(label) }.map(\.id)) }.filter { !$0.1.isEmpty }
        let removed = (remove + (trashes ? ["INBOX"] : [])).map { label in (label, messages.filter { $0.has(label) }.map(\.id)) }.filter { !$0.1.isEmpty }
        if trashes, !threads.isEmpty { move(threads, .trash) } else {
            for (label, ids) in added { change(messages: ids, add: [label]) }
            for (label, ids) in removed { change(messages: ids, remove: [label]) }
        }
        show(title) { [weak self] in
            guard let self else { return }
            if trashes, !threads.isEmpty { move(threads, .untrash) }
            for (label, ids) in added { change(messages: ids, remove: [label]) }
            for (label, ids) in removed { change(messages: ids, add: [label]) }
            Task { do { try await self.deleteRule(rule) } catch { self.showError(error) } }
        }
    }
    public func deleteRule(_ rule: FilterRule) async throws {
        try await api.deleteFilter(rule.id)
        rules.removeAll { $0.id == rule.id }
    }

    /// Combien d'e-mails déjà reçus répondent à ces critères. `more` : il y en a encore plus.
    public func countMatches(_ criteria: FilterCriteria) async throws -> (count: Int, more: Bool) {
        guard let search = criteria.search else { return (0, false) }
        let found = try await api.found(search, pages: 1)
        return (found.ids.count, found.more)
    }

    /// Enregistre une règle, nouvelle ou modifiée. `everywhere` l'applique aussi aux e-mails déjà reçus. « Annuler » remet tout comme avant.
    public func saveRule(_ draft: RuleDraft, replacing old: FilterRule? = nil, everywhere: Bool) async throws {
        let (criteria, action) = (draft.criteria, draft.action)
        // On cherche d'abord : si la recherche échoue, rien n'a encore bougé.
        let changes = everywhere ? try await pending(criteria, action) : []
        var made: FilterRule?
        if old?.criteria != criteria || old?.action != action { made = try await replace(old, criteria, action) }
        for change in changes { self.change(messages: change.ids, add: change.adds ? [change.label] : [], remove: change.adds ? [] : [change.label]) }
        guard made != nil || !changes.isEmpty else { return }
        let count = Set(changes.flatMap(\.ids)).count
        let title = made == nil ? "Règle appliquée" : old == nil ? "Règle créée" : "Règle modifiée"
        show(count == 0 ? title : "\(title), \(count) e-mail\(count > 1 ? "s" : "") rangé\(count > 1 ? "s" : "")") { [weak self] in
            guard let self else { return }
            for change in changes.reversed() { self.change(messages: change.ids, add: change.adds ? [] : [change.label], remove: change.adds ? [change.label] : []) }
            guard let made else { return }
            Task {
                do { if let old { _ = try await self.replace(made, old.criteria, old.action) } else { try await self.deleteRule(made) } } catch { self.showError(error) }
            }
        }
    }

    /// Gmail ne sait pas modifier un filtre. On crée le nouveau avant d'effacer l'ancien : jamais un instant sans règle.
    private func replace(_ old: FilterRule?, _ criteria: FilterCriteria, _ action: FilterAction) async throws -> FilterRule {
        let made = try await api.createFilter(criteria, action)
        if let old {
            do { try await api.deleteFilter(old.id) } catch let error as GmailError where error.status == 404 {
                // Déjà effacé ailleurs.
            } catch {
                try? await api.deleteFilter(made.id)
                throw error
            }
        }
        if let old, let index = rules.firstIndex(where: { $0.id == old.id }) { rules[index] = made } else { rules.append(made) }
        return made
    }

    private struct Change { var label: String; var adds: Bool; var ids: [String] }
    /// Ce que la règle changerait vraiment sur les e-mails déjà reçus, libellé par libellé. Ce qui est déjà rangé n'y est pas, pour qu'« Annuler » soit exact.
    private func pending(_ criteria: FilterCriteria, _ action: FilterAction) async throws -> [Change] {
        guard let search = criteria.search else { return [] }
        let add = action.addLabelIds ?? []
        var remove = (action.removeLabelIds ?? []).filter { $0 != "SPAM" }
        if add.contains("TRASH"), !remove.contains("INBOX") { remove.append("INBOX") }
        // Un e-mail n'a qu'une catégorie.
        if let category = add.first(where: { $0.hasPrefix("CATEGORY_") }) { remove += RuleDraft.categories.map(\.0).filter { $0 != category } }
        var changes: [Change] = []
        for label in remove { changes.append(Change(label: label, adds: false, ids: try await api.found(search, label: label).ids)) }
        if !add.isEmpty {
            let all = try await api.found(search).ids
            for label in add {
                let have = Set(try await api.found(search, label: label).ids)
                changes.append(Change(label: label, adds: true, ids: all.filter { !have.contains($0) }))
            }
        }
        return changes.filter { !$0.ids.isEmpty }
    }
}
