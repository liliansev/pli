import Foundation

/// Actions sur la boîte. L'écran change tout de suite, Gmail suit quand il peut (`Deeds.swift`), et un refus remet tout en place.
extension Mailbox {
    /// Les compteurs suivent l'action sans attendre Gmail.
    func adjustCounts(from old: ThreadSummary, to new: ThreadSummary) {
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
        let ids = messages + threads.flatMap { summaries[$0.id]?.messages.map(\.id) ?? [] }
        perform(Deed(messages: ids, threads: messages.isEmpty ? threads.map(\.id) : [], add: add, remove: remove))
    }

    func carrying(_ threads: [ThreadSummary], _ label: String) -> [String] {
        threads.flatMap(\.messages).filter { $0.has(label) }.map(\.id)
    }
    private func unread(_ threads: [ThreadSummary]) -> [String] {
        threads.flatMap(\.messages).filter { isShown($0, in: "ALL") && $0.has("UNREAD") }.map(\.id)
    }
    /// Ce qu'archiver ces discussions marquera comme lu : tout, sauf ce qui reviendra un autre jour.
    func unseen(archiving threads: [ThreadSummary]) -> [String] {
        let returning = returning
        return unread(threads.filter { !returning.contains($0.id) })
    }
    private func lacking(_ threads: [ThreadSummary], _ label: String) -> [String] {
        threads.flatMap(\.messages).filter { !$0.has(label) }.map(\.id)
    }
    private func words(_ threads: [ThreadSummary], _ one: String, _ many: String) -> String {
        threads.count > 1 ? many.replacingOccurrences(of: "#", with: String(threads.count)) : one
    }

    /// « : Léa Marchand », quand le geste a visé une ligne qu'on n'avait pas ouverte.
    func of(_ name: String) -> String { name.isEmpty ? "" : " : \(name)" }
    /// `limit` : ce qui manque peut-être au geste, dit à la suite.
    public func archive(_ threads: [ThreadSummary], of name: String = "", limit: String = "") {
        let here = threads.filter(\.inInbox), ends = ending(with: here).count
        guard let undo = shelve(threads) else { return }
        show(words(here, "Archivé", "# sujets archivés") + of(name) + checked(ends) + limit, undo: undo)
    }
    /// Ranger un e-mail revenu coche sa tâche : autant le dire.
    func checked(_ count: Int) -> String { count == 0 ? "" : count == 1 ? ", tâche faite" : ", \(count) tâches faites" }
    /// Archive sans rien annoncer. Rend de quoi revenir en arrière, ou rien s'il n'y avait rien à archiver.
    /// Archiver, c'est en avoir fini : ce qui n'était pas lu le devient, même archivé plus tôt.
    /// Toujours message par message : une réponse arrivée entre-temps, que personne n'a vue, reste non lue dans Inbox.
    func shelve(_ all: [ThreadSummary]) -> (() -> Void)? {
        let threads = all.filter(\.inInbox), inbox = carrying(threads, "INBOX"), unread = unseen(archiving: all)
        guard !inbox.isEmpty else { return nil }
        let isWhole = returning.isDisjoint(with: threads.map(\.id)), reopen = end(ending(with: threads))
        if !unread.isEmpty, isWhole {
            change(messages: (inbox + unread).unique, remove: ["INBOX", "UNREAD"])
        } else {
            change(messages: inbox, remove: ["INBOX"])
            if !unread.isEmpty { change(messages: unread, remove: ["UNREAD"]) }
        }
        return { [weak self] in
            self?.change(messages: inbox, add: ["INBOX"])
            if !unread.isEmpty { self?.change(messages: unread, add: ["UNREAD"]) }
            reopen()
        }
    }
    public func unarchive(_ threads: [ThreadSummary]) {
        let away = lacking(threads, "INBOX")
        guard !away.isEmpty else { return }
        change(threads: threads, add: ["INBOX"])
        show("Remis dans Inbox") { [weak self] in self?.change(messages: away, remove: ["INBOX"]) }
    }

    /// Met à la corbeille ou en ressort ces messages. Un fil entier se déplace d'un coup, sinon message par message.
    private func move(_ threads: [ThreadSummary], _ messages: [String], _ move: GmailAPI.Move) {
        guard !messages.isEmpty else { return }
        let whole = Set(messages) == Set(threads.flatMap(\.messages).map(\.id))
        perform(Deed(messages: messages, threads: whole ? threads.map(\.id) : [], move))
    }
    /// `exactly` : ces messages-là et pas un de plus, même si le fil en a reçu un autre depuis qu'on l'a lu.
    public func trash(_ threads: [ThreadSummary], of name: String = "", exactly: Bool = false, limit: String = "") {
        // Ce qui y était déjà y restera si on annule.
        let (inbox, moved) = (carrying(threads, "INBOX"), lacking(threads, "TRASH"))
        guard !moved.isEmpty else { return }
        let ends = ending(with: threads), reopen = end(ends), whole = exactly ? [] : threads
        move(whole, moved, .trash)
        show(words(threads, "Mis à la corbeille", "# sujets mis à la corbeille") + of(name) + checked(ends.count) + limit) { [weak self] in
            self?.move(whole, moved, .untrash)
            if !inbox.isEmpty { self?.change(messages: inbox, add: ["INBOX"]) }
            reopen()
        }
    }
    public func untrash(_ threads: [ThreadSummary]) {
        let trashed = carrying(threads, "TRASH")
        guard !trashed.isEmpty else { return }
        move(threads, trashed, .untrash)
        change(messages: trashed, add: ["INBOX"])
        show("Restauré") { [weak self] in self?.move(threads, trashed, .trash) }
    }
    public func spam(_ threads: [ThreadSummary], of name: String = "") {
        let (inbox, moved) = (carrying(threads, "INBOX"), lacking(threads, "SPAM"))
        guard !moved.isEmpty else { return }
        let ends = ending(with: threads), reopen = end(ends)
        change(threads: threads, add: ["SPAM"], remove: ["INBOX"])
        show("Signalé comme spam" + of(name) + checked(ends.count)) { [weak self] in
            self?.change(messages: moved, remove: ["SPAM"])
            if !inbox.isEmpty { self?.change(messages: inbox, add: ["INBOX"]) }
            reopen()
        }
    }
    public func notSpam(_ threads: [ThreadSummary]) {
        let spam = carrying(threads, "SPAM")
        guard !spam.isEmpty else { return }
        change(messages: spam, add: ["INBOX"], remove: ["SPAM"])
        show("Remis dans Inbox") { [weak self] in self?.change(messages: spam, add: ["SPAM"], remove: ["INBOX"]) }
    }

    public func markRead(_ threads: [ThreadSummary], limit: String = "") {
        let ids = unread(threads)
        guard !ids.isEmpty else { return }
        change(messages: ids, remove: ["UNREAD"])
        show((ids.count == 1 ? "Marqué comme lu" : "\(ids.count) messages marqués comme lus") + limit) { [weak self] in
            self?.change(messages: ids, add: ["UNREAD"])
        }
    }
    public func markUnread(_ conversation: Conversation) { markUnread([conversation]) }

    /// Résoudre toute la sélection avant d'y toucher. Fermer la première ligne trop tôt
    /// ferait perdre aux suivantes la liste des sujets visibles au moment du choix.
    public func markUnread(_ list: [Conversation]) {
        let ids = list.compactMap { row -> String? in
            // Dans mes notes, tout vient de moi : c'est aussi ce que j'ai reçu.
            let last = scope(row).flatMap(\.messages).filter { (row.key == "self" || !mine.contains($0.from.email)) && isShown($0, in: "ALL") }.max { $0.date < $1.date }
            guard let last, !last.has("UNREAD") else { return nil }
            return last.id
        }
        guard !ids.isEmpty else { return }
        // Seule une discussion ouverte se relirait aussitôt. Un groupe peut rester sélectionné.
        if let openKey, list.contains(where: { $0.key == openKey }) { close() }
        change(messages: ids, add: ["UNREAD"])
        show(ids.count == 1 ? "Marqué comme non lu" : "\(ids.count) messages marqués comme non lus") { [weak self] in
            self?.change(messages: ids, remove: ["UNREAD"])
        }
    }

    public func toggleRead(_ list: [Conversation]) {
        let threads = list.flatMap(scope)
        if threads.contains(where: \.isUnread) { markRead(threads) }
        else { markUnread(list) }
    }
    public func markUnread(message id: String) {
        close()
        change(messages: [id], add: ["UNREAD"])
    }
    public func star(_ id: String, _ on: Bool) { change(messages: [id], add: on ? ["STARRED"] : [], remove: on ? [] : ["STARRED"]) }

    public func trashMessage(_ id: String, restore: Bool = false) {
        let inInbox = summaries.values.contains { $0.messages.contains { $0.id == id && $0.has("INBOX") } }
        let open = Set(todos.filter { $0.done == nil }.map(\.id))
        perform(Deed(messages: [id], restore ? .untrash : .trash))
        guard !restore else { return }
        // C'était tout ce qui restait d'un e-mail revenu : sa tâche vient de se cocher.
        let ended = todos.filter { $0.done != nil && open.contains($0.id) }.map(\.id)
        show("Message mis à la corbeille") { [weak self] in
            self?.perform(Deed(messages: [id], .untrash))
            // Gmail le retire aussi de la boîte de réception.
            if inInbox { self?.change(messages: [id], add: ["INBOX"]) }
            ended.forEach { self?.edit($0) { $0.done = nil } }
        }
    }

    /// Sans retour possible : toujours précédé d'une confirmation.
    /// Seuls partent les messages de la corbeille ou des spams : le reste du fil, encore dans la boîte, n'y est pour rien.
    public func destroy(_ threads: [ThreadSummary]) {
        guard isElsewhere else { return }
        let ids = carrying(threads, view)
        guard !ids.isEmpty else { return }
        // Rien ne permettrait de revenir en arrière : cela ne se garde pas pour plus tard.
        guard !isOffline else { return show("Supprimer définitivement demande une connexion.", isError: true) }
        close()
        drop(Set(ids))
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            do {
                try await api.destroy(ids)
                await library.remove(messages: Set(ids), mine: mine)
                show(words(threads, "Supprimé définitivement", "# sujets supprimés définitivement"))
            } catch {
                // Rien n'est parti : ces messages existent toujours.
                for thread in threads { summaries[thread.id] = thread }
                place(threads)
                showError(error)
                await refresh()
            }
            scheduleLabels()
        }
    }

    /// Vide la corbeille ou les spams.
    public func emptyFolder() async {
        let folder = view
        guard isElsewhere else { return }
        guard !isOffline else { return show("Supprimer définitivement demande une connexion.", isError: true) }
        // Un message qu'on vient de restaurer est encore dans la corbeille tant que Gmail ne l'a pas su.
        if !deeds.isEmpty { push() }
        await settle()
        guard deeds.isEmpty else { return show("Tes dernières modifications attendent encore Gmail. Réessaie dans un instant.", isError: true) }
        close()
        // Ce qu'on sort de la corbeille pendant ce temps-là n'est plus à jeter, même si Gmail l'a déjà su.
        rescued = []
        defer { rescued = nil }
        undoSteps = []
        refreshUndo()
        show("Suppression en cours…", seconds: 120)
        do {
            // On relit la première page tant qu'il en reste : supprimer décale la pagination.
            for _ in 0..<50 {
                let ids = try await api.contents(folder).filter { rescued?.contains($0) != true }
                if ids.isEmpty { break }
                // Hors de l'écran d'abord : on ne peut plus restaurer ce qui est en train de disparaître.
                drop(Set(ids))
                try await api.destroy(ids)
                await library.remove(messages: Set(ids), mine: mine)
            }
            show("Dossier vidé")
        } catch { showError(error) }
        await refresh()
    }

    /* --- Trier depuis la liste --- */

    public enum Dismissal: Sendable { case archive, trash, spam }

    /// Range puis passe à la suite, comme on trie une pile de courrier. `named` : la ligne n'était pas ouverte, on dit de qui elle était.
    public func dismiss(_ list: [Conversation], _ how: Dismissal, named: Bool = false) {
        let keys = Set(list.map(\.key))
        let threads = list.flatMap { scope($0) }
        guard !threads.isEmpty, how != .archive || threads.contains(where: \.inInbox) else { return }
        let name = named && list.count == 1 ? list[0].title : ""
        leave(keys, as: how == .archive ? .archive : .trash)
        switch how {
        case .archive: archive(threads, of: name)
        case .trash: trash(threads, of: name)
        case .spam: spam(threads, of: name)
        }
    }

    /// Ces lignes s'en vont : on passe à la suivante.
    func leave(_ keys: Set<String>, as move: Sorting.Move = .archive) {
        guard !selection.isDisjoint(with: keys) else { return }
        if let at = sorting?.at, keys.contains(at) { return sorted(at, move) }
        // Ne pas ouvrir (et donc marquer lue) une discussion hors de la sélection. L'accueil, lui, montre ce qui reste.
        if keys.count > 1 || isHome || !opensNext { return close() }
        let last = shown.lastIndex { keys.contains($0.key) } ?? -1
        let next: Conversation? = last < 0 ? nil : shown[(last + 1)...].first ?? shown[..<last].last { !keys.contains($0.key) }
        selection = next.map { [$0.key] } ?? []
    }

    /// Les discussions sélectionnées dans la liste, ou celle qui est ouverte.
    public var selected: [Conversation] {
        guard !selection.isEmpty else { return [] }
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
        labels = LabelColors.spread((labels + [label]).sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending })
        return label
    }
    public func updateLabel(_ label: MailLabel, name: String, color: LabelColor?) async throws {
        let names = renames(label.id, to: name)
        do { try await sendNames(names, names.compactMap { new in labels.first { $0.id == new.id }.map { ($0.id, $0.name) } }, color: color) } catch {
            await loadLabels()
            throw error
        }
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
        if settings.rulesFailure == nil { rules = settings.filters }
        senders = settings.sendAs
        return settings
    }
    /// Relit les règles chez Gmail : elles ont pu changer sur le site ou sur un autre appareil.
    public func loadRules() async throws { rules = try await api.filters() }
    public func save(_ vacation: Vacation) async throws { try await api.saveVacation(vacation) }
    public func saveSignature(_ email: String, _ html: String) async throws { try await api.saveSignature(email, html); senders = nil }
    /// Crée une règle depuis un e-mail et l'applique aussitôt aux sujets donnés. « Annuler » défait les deux.
    public func addRule(_ criteria: FilterCriteria, _ action: FilterAction, title: String, also threads: [ThreadSummary]) async throws {
        let rule = try await api.createFilter(criteria, action)
        rules.append(rule)
        let (add, remove) = ((action.addLabelIds ?? []).filter { $0 != "TRASH" }, action.removeLabelIds ?? [])
        let trashes = action.addLabelIds?.contains("TRASH") == true
        // Dans un groupe, même « Appliquer aussi » ne vise que l’expéditeur choisi.
        let messages = threads.flatMap(\.messages).filter {
            isShown($0, in: "ALL") && !mine.contains($0.from.email) && rule.aims(at: $0.from.email)
        }
        let added = add.map { label in (label, messages.filter { !$0.has(label) }.map(\.id)) }.filter { !$0.1.isEmpty }
        let removed = (remove + (trashes ? ["INBOX"] : [])).map { label in (label, messages.filter { $0.has(label) }.map(\.id)) }.filter { !$0.1.isEmpty }
        let trashed = trashes ? messages.map(\.id) : []
        if trashes { move([], trashed, .trash) } else {
            for (label, ids) in added { change(messages: ids, add: [label]) }
            for (label, ids) in removed { change(messages: ids, remove: [label]) }
        }
        show(title) { [weak self] in
            guard let self else { return }
            move([], trashed, .untrash)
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

extension Mailbox {
    /// Un indésirable, ou quelqu'un qui écrit sous mon adresse : ses images diraient que je l'ai ouvert.
    public func isDoubtful(_ message: Message) -> Bool { view == Folder.spam.rawValue || message.has("SPAM") || mine.usurped(message.meta) }
    /// La même règle sur Mac et sur iPhone, y compris en lecture agrandie.
    public func verificationCode(_ message: Message) -> String? {
        guard !isElsewhere, !isDoubtful(message), !mine.wrote(message.meta) else { return nil }
        return VerificationCode.find(in: message)
    }

    /// Ses images distantes se chargent sans le demander.
    public func loadsImages(of message: Message) -> Bool {
        !isDoubtful(message) && (!preferences.blockImages || preferences.imageSenders.contains(message.from.email))
    }
    /// Montre désormais les images de cet expéditeur.
    public func trustImages(_ sender: String) {
        preferences.imageSenders.insert(sender)
        show("Images toujours affichées pour \(sender)") { [weak self] in self?.preferences.imageSenders.remove(sender) }
    }
}
