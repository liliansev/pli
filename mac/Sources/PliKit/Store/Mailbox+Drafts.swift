import Foundation

/// Le brouillon ouvert à droite de sa liste.
public struct OpenDraft {
    public enum State {
        case loading, failed(String)
        /// Ce qu'on vient d'y écrire finit d'arriver chez Gmail : on le relit déjà, sans pouvoir y toucher.
        case saving(ComposeModel)
        case ready(ComposeModel)
        /// Il s'écrit dans sa propre fenêtre.
        case elsewhere(ComposeModel)
    }
    /// Sa ligne, telle qu'on l'a choisie : elle reste à sa place pendant qu'on écrit.
    public var row: DraftSummary
    public var state = State.loading
    var at = 0
    /// La version lue dans Gmail, qui en change à chaque enregistrement.
    var version: String?
    public var id: String { row.id }
    public var model: ComposeModel? { switch state { case .ready(let model), .elsewhere(let model): model; default: nil } }
}

/// Les brouillons : leur liste, celui qu'on écrit à côté, et ceux qu'on supprime d'un coup.
extension Mailbox {
    public var isDraftList: Bool { view == Folder.draft.rawValue && !isSearching }
    /// Une discussion ou un brouillon est ouvert.
    public var showsOne: Bool { openKey != nil || openDraft != nil }

    /// Gmail donne le compte sans qu'on ait à lire les brouillons.
    public var draftCount: Int {
        let isKeptOpen = openDraft?.model != nil && openDraft?.id.hasPrefix(Unsaved.mark) == true
        // Supprimés ou envoyés, pour qui les attend ils ne sont déjà plus là.
        let leaving = discarding.count + outbox.count { $0.input.draftId != nil }
        return max(0, (labels.first { $0.id == "DRAFT" }?.total ?? 0) - leaving) + unsaved.count { $0.input.draftId == nil } + (isKeptOpen ? 1 : 0)
    }

    /// Les brouillons, sans ceux dont l'envoi est en cours. Ceux que Gmail n'a jamais eus viennent en tête ; les autres, récrits, gardent leur place.
    public var shownDrafts: [DraftSummary] {
        let leaving = Set(outbox.compactMap(\.input.draftId))
        let me = Address(name: me.name, email: me.email)
        var rows = drafts
        if !leaving.isEmpty { rows.removeAll { leaving.contains($0.id) } }
        if !unsaved.isEmpty {
            let mine = Dictionary(unsaved.map { ($0.row, $0.summary(me)) }) { $1 }, listed = Set(rows.map(\.id))
            rows = unsaved.reversed().filter { !listed.contains($0.row) }.map { $0.summary(me) } + rows.map { mine[$0.id] ?? $0 }
        }
        // Celui qu'on écrit ne bouge pas : ni pris à ce Mac, ni supprimé ailleurs pendant ce temps.
        if let openDraft, openDraft.model != nil, openDraft.row.isKept || !rows.contains(where: { $0.id == openDraft.id }) {
            rows.removeAll { $0.id == openDraft.id }
            rows.insert(openDraft.row, at: min(openDraft.at, rows.count))
        }
        return rows
    }
    /// Les brouillons choisis, dans l'ordre de la liste.
    public var pickedRows: [DraftSummary] { pickedDrafts.isEmpty ? [] : shownDrafts.filter { pickedDrafts.contains($0.id) } }

    /// On arrive dans le dossier : les plus récents en tête, tout de suite et non au retour de Gmail. Les lignes ne changent pas de place sous la souris.
    func arriveInDrafts() {
        drafts.sort { $0.message.date > $1.message.date }
        Task { await loadDrafts(afresh: true) }
    }
    /// `afresh` : la liste repart de sa première page, la plus récente en tête.
    func loadDrafts(more: Bool = false, afresh: Bool = false) async {
        if drafts.isEmpty { draftsStatus = .loading }
        if !more { draftsTurn += 1 }
        let turn = draftsTurn, asked = more ? draftsNext : nil
        do {
            let page = try await api.drafts(page: asked, known: readDrafts)
            page.drafts.forEach(remember)
            let fresh = page.drafts.filter { discarding[$0.id] == nil }.map { DraftSummary(id: $0.id, message: $0.message.meta) }
            if more {
                // La suite s'ajoute, elle ne récrit rien de ce qui est déjà là.
                let listed = Set(drafts.map(\.id))
                if draftsNext == asked { (drafts, draftsNext) = (drafts + fresh.filter { !listed.contains($0.id) }, page.next) }
            } else {
                // Partie avant un enregistrement, cette liste ramènerait l'ancien texte. La relecture qui le suit fait foi.
                guard turn == draftsTurn else { return }
                let known = Set(fresh.map(\.id))
                // Enregistrer un brouillon relit la première page : les suivantes, déjà dépliées, restent.
                let last = fresh.last?.message.date, rest = afresh || page.next == nil ? [] : drafts.filter { row in !known.contains(row.id) && last.map { row.message.date <= $0 } == true }
                let now = fresh + rest, places = Dictionary(drafts.enumerated().map { ($1.id, $0) }) { first, _ in first }
                // Tant qu'on est là, un brouillon récrit ne remonte pas : un double clic tomberait sur son voisin.
                let ordered = afresh ? now : now.filter { places[$0.id] == nil } + now.filter { places[$0.id] != nil }.sorted { places[$0.id]! < places[$1.id]! }
                (drafts, draftsNext) = (ordered, rest.isEmpty ? page.next : draftsNext)
            }
            draftsStatus = .ready
            matchOpenDraft()
        } catch { if more || turn == draftsTurn { draftsStatus = drafts.isEmpty ? .failed(explain(error)) : .ready }; if more { showError(error) } }
    }
    public func loadMoreDrafts() async { if draftsNext != nil { await loadDrafts(more: true) } }

    /// Le brouillon Gmail qui attend dans cette discussion : par fil si c'est une réponse, sinon par destinataires.
    public func draft(for conversation: Conversation) -> DraftSummary? {
        let threads = Set(conversation.threads.map(\.id))
        return shownDrafts.filter { threads.contains($0.message.threadId) }.max { $0.message.date < $1.message.date } ?? draft(key: conversation.key)
    }
    public func draft(key: String) -> DraftSummary? {
        shownDrafts.filter { draft in
            let people = (draft.message.to + draft.message.cc).filter { !mine.contains($0.email) }
            return !people.isEmpty && Conversations.key(for: people.reduce(into: [Address]()) { list, person in
                if !list.contains(where: { $0.email == person.email }) { list.append(person) }
            }) == key
        }.max { $0.message.date < $1.message.date }
    }

    /* --- Celui qu'on ouvre --- */

    /// Un seul brouillon choisi s'ouvre à droite. Le précédent se range, enregistré s'il a changé.
    func draftsPicked() {
        if !pickedDrafts.isEmpty, !selection.isEmpty { selection = [] }
        let next = pickedDrafts.count == 1 ? pickedDrafts.first : nil
        guard next != openDraft?.id else { return }
        putDown()
        if let next { pickUp(next) }
    }
    private func putDown() {
        draftTask?.cancel()
        guard let left = openDraft else { return }
        openDraft = nil
        if case .ready(let model) = left.state, let kept = model.setAside() { Task { await model.store(kept) } }
    }
    private func pickUp(_ id: String) {
        let rows = shownDrafts
        guard let at = rows.firstIndex(where: { $0.id == id }) else { return pickedDrafts = [] }
        var next = OpenDraft(row: rows[at], at: at)
        if let model = composer(of: id) {
            // Encore là, il finissait de préparer son envoi.
            if model.isBesideList { model.stay() }
            next.state = model.isBesideList ? .ready(model) : .elsewhere(model)
            return openDraft = next
        }
        if let item = kept(id) {
            guard storing.contains(item.id) else { next.state = .ready(seat(take(item))); return openDraft = next }
            next.state = .saving(ComposeModel(self, item, at: at))
        }
        if let known = readDrafts[rows[at].message.id] { (next.state, next.version) = (.ready(seat(known)), known.message.id); return openDraft = next }
        openDraft = next
        readOpenDraft()
    }
    /// Va chercher le texte dans Gmail, une fois fini d'y enregistrer la version d'avant.
    public func readOpenDraft() {
        guard let open = openDraft, open.model == nil else { return }
        if case .failed = open.state { openDraft?.state = .loading }
        draftTask?.cancel()
        draftTask = Task {
            var isStale: Bool { Task.isCancelled || isClosed || openDraft?.id != open.id }
            while let item = kept(open.id), storing.contains(item.id), !isStale { try? await Task.sleep(for: .milliseconds(50)) }
            guard !isStale else { return }
            if let item = kept(open.id) { openDraft?.state = .ready(seat(take(item))); return }
            do {
                let draft = try await read(drafts.first { $0.id == open.id } ?? open.row)
                guard !isStale else { return }
                if let model = composer(of: open.id) { openDraft?.state = .elsewhere(model); return }
                // Il est chez Gmail : sa ligne ne dit plus « Gardé sur ce Mac ».
                openDraft?.row.message = draft.message.meta
                openDraft?.version = draft.message.id
                openDraft?.state = .ready(seat(draft))
            } catch {
                guard !isStale else { return }
                guard (error as? GmailError)?.status == 404 else { if let text = note(error) { openDraft?.state = .failed(text) }; return }
                drafts.removeAll { $0.id == open.id }
                pickedDrafts = []
                say("Ce brouillon n’est plus dans Gmail.")
            }
        }
    }
    private func seat(_ draft: Draft) -> ComposeModel {
        let model = ComposeModel(self, draft: draft)
        composers[model.id] = model
        return seat(model)
    }
    private func seat(_ model: ComposeModel) -> ComposeModel { model.isBesideList = true; return model }

    /// Un brouillon change de version chaque fois qu'on l'enregistre : une version déjà lue reste juste, et s'ouvre d'un coup.
    private func read(_ row: DraftSummary) async throws -> Draft {
        if let known = readDrafts[row.message.id] { return known }
        let task = draftReads[row.id] ?? Task { [api] in try await api.draft(row.id) }
        draftReads[row.id] = task
        defer { draftReads[row.id] = nil }
        let draft = try await task.value
        remember(draft)
        return draft
    }
    private func remember(_ draft: Draft) {
        if readDrafts.count >= 200 { readDrafts = [:] }
        readDrafts[draft.message.id] = draft
    }
    /// Récrit ailleurs pendant qu'on le regardait ici, sans y avoir touché : on montre la nouvelle version.
    private func matchOpenDraft() {
        guard let open = openDraft, let version = open.version, case .ready(let model) = open.state, model.isUnchanged, !model.isBusy,
              let row = drafts.first(where: { $0.id == open.id }), row.message.id != version, !row.isKept else { return }
        putDown()
        pickUp(open.id)
    }

    /// Sa fenêtre à lui, pour écrire en gardant une autre discussion sous les yeux.
    public func detachDraft() -> UUID? {
        guard case .ready(let model)? = openDraft?.state else { return nil }
        model.isBesideList = false
        openDraft?.state = .elsewhere(model)
        return model.id
    }
    /// Envoyé, supprimé ou refermé.
    func finished(_ model: ComposeModel) {
        guard let open = openDraft, open.model === model else { return }
        openDraft = nil
        guard case .elsewhere = open.state else { return pickedDrafts = [] }
        // Sa fenêtre s'est refermée : il revient ici, s'il existe encore.
        Task { if openDraft == nil, pickedDrafts == [open.id] { pickUp(open.id) } }
    }
    /// Un envoi ou une suppression annulés : le brouillon retrouve sa place à côté de la liste.
    func seatAgain(_ model: ComposeModel) {
        putDown()
        let rows = shownDrafts, id = model.draftId ?? Unsaved.mark + model.id.uuidString, at = rows.firstIndex { $0.id == id }
        openDraft = OpenDraft(row: at.map { rows[$0] } ?? model.row, state: .ready(seat(model)), at: at ?? 0)
        pickedDrafts = [id]
    }

    func composer(of id: String) -> ComposeModel? { composers.values.first { ($0.draftId ?? Unsaved.mark + $0.id.uuidString) == id } }
    func kept(_ id: String) -> Unsaved? { unsaved.first { $0.row == id } }

    func stepDraft(_ offset: Int, extending: Bool) {
        let rows = shownDrafts.map(\.id)
        let at = offset < 0 ? rows.firstIndex(where: pickedDrafts.contains) : rows.lastIndex(where: pickedDrafts.contains)
        let next = at.map { $0 + offset } ?? 0
        guard rows.indices.contains(next) else { return }
        if extending, at != nil { pickedDrafts.insert(rows[next]) } else { pickedDrafts = [rows[next]] }
    }

    /* --- Supprimer --- */

    /// Tous les brouillons, même ceux que la liste n'a pas encore lus. Pour tout choisir sans attendre leur texte.
    public func everyDraft() async throws -> Set<String> {
        let gmail = try await api.draftIds()
        // En train de partir, d'une façon ou d'une autre : ils ne sont déjà plus dans la liste.
        return Set(gmail).subtracting(discarding.keys).subtracting(outbox.compactMap(\.input.draftId)).union(shownDrafts.map(\.id))
    }
    /// Le nom d'aujourd'hui : un texte gardé ici en change quand Gmail le reçoit.
    public func draftName(_ id: String) -> String { storedAs[id] ?? id }
    /// Supprime ces brouillons, que la liste les ait lus ou non.
    public func deleteDrafts(_ ids: Set<String>) {
        let ids = Set(ids.map(draftName)), rows = shownDrafts.filter { ids.contains($0.id) }
        // Ouvert dans sa fenêtre : il y reste.
        delete(rows, unread: ids.subtracting(rows.map(\.id)).filter { !$0.hasPrefix(Unsaved.mark) && composer(of: $0) == nil })
    }
    /// Supprime des brouillons d'un coup, avec de quoi changer d'avis.
    public func delete(_ list: [DraftSummary]) { delete(list, unread: []) }
    /// `unread` : ceux dont on ne connaît que le numéro.
    private func delete(_ list: [DraftSummary], unread: Set<String>) {
        let rows = list.filter { row in composer(of: row.id).map(\.isBesideList) != false }, isMany = rows.count + unread.count > 1
        guard !rows.isEmpty || !unread.isEmpty else { return say("Ce brouillon est ouvert. Ferme d’abord sa fenêtre.") }
        // En route vers Gmail : on attend de savoir sous quel nom il y arrive.
        guard !rows.contains(where: { kept($0.id).map { storing.contains($0.id) } == true }) else {
            Task {
                while !isClosed, rows.contains(where: { kept($0.id).map { storing.contains($0.id) } == true }) { try? await Task.sleep(for: .milliseconds(50)) }
                let ids = Set(rows.map { storedAs[$0.id] ?? $0.id }), left = shownDrafts.filter { ids.contains($0.id) }
                if !isClosed, !left.isEmpty || !unread.isEmpty { delete(left, unread: unread) }
            }
            return
        }
        let gone = Set(rows.map(\.id)), all = shownDrafts.map(\.id), last = all.lastIndex(where: gone.contains) ?? -1
        // La ligne suivante prend la place, comme dans Inbox. Après plusieurs, rien ne s'ouvre.
        let next = isMany || last < 0 ? nil : all[(last + 1)...].first ?? all[..<last].last
        let moves = !pickedDrafts.isDisjoint(with: gone)
        if let open = openDraft, gone.contains(open.id) {
            openDraft = nil
            draftTask?.cancel()
            // Avec d'autres, il part comme eux. Ce qu'on y avait changé se garde ici, le temps d'annuler.
            if isMany { open.model?.park() } else if let model = open.model { model.discard(); return pickedDrafts = next.map { [$0] } ?? [] }
        }
        let items = rows.compactMap { kept($0.id) }
        // Quitté pendant « Envoi… » : supprimé, il ne part plus.
        for row in rows { composer(of: row.id)?.halt() }
        for item in items { unshelve(item.id) }
        // Un texte gardé ici peut remplacer un brouillon que Gmail a encore. Les deux partent ensemble, sinon l'ancienne version reviendrait.
        discardDrafts(gone.filter { !$0.hasPrefix(Unsaved.mark) }.union(unread), count: rows.count + unread.count, endsList: !unread.isEmpty) { [weak self] in for item in items { self?.shelve(item) } }
        if moves { pickedDrafts = next.map { [$0] } ?? [] }
    }
    func discardDraft(_ id: String, restore: @escaping () -> Void) { discardDrafts([id], count: 1, restore: restore) }

    /// Les brouillons Gmail ne sont effacés qu'une fois le délai d'annulation passé. `endsList` : la suite de la liste part avec eux.
    private func discardDrafts(_ ids: Set<String>, count: Int, endsList: Bool = false, restore: @escaping () -> Void) {
        let removed = drafts.enumerated().filter { ids.contains($0.element.id) }, following = draftsNext
        drafts.removeAll { ids.contains($0.id) }
        if endsList { draftsNext = nil }
        show(count > 1 ? "\(count) brouillons supprimés" : "Brouillon supprimé", seconds: 8) { [weak self] in
            guard let self else { return }
            for id in ids { discarding[id]?.cancel() }
            discarding = discarding.filter { !ids.contains($0.key) }
            for (at, row) in removed where !drafts.contains(where: { $0.id == row.id }) { drafts.insert(row, at: min(at, drafts.count)) }
            if endsList, draftsNext == nil { draftsNext = following }
            restore()
        }
        guard !ids.isEmpty else { return }
        // Son annulation, pas celle de l'action qui aura suivi.
        let own = notice?.id
        let task = Task {
            try? await Task.sleep(for: discardDelay)
            guard !Task.isCancelled else { return }
            dropUndo(own)
            // Un par un, deux cents brouillons prendraient une minute.
            let list = ids.sorted(), hands = min(8, list.count)
            await withTaskGroup(of: Void.self) { group in
                for hand in 0..<hands { group.addTask { for i in stride(from: hand, to: list.count, by: hands) { await self.erase(list[i]) } } }
            }
            guard !Task.isCancelled else { return }
            await loadLabels()
            discarding = discarding.filter { !ids.contains($0.key) }
            await loadDrafts()
        }
        discarding.merge(ids.map { ($0, task) }) { $1 }
    }
    /// Supprimés avant que Gmail ait pu l'apprendre : ils n'attendent plus que lui.
    func eraseLater(_ ids: [String]) {
        for id in ids where discarding[id] == nil {
            discarding[id] = Task {
                await erase(id)
                if !Task.isCancelled { discarding[id] = nil }
            }
        }
    }
    private func erase(_ id: String) async {
        while !Task.isCancelled {
            do { return try await api.deleteDraft(id) } catch {
                guard !Task.isCancelled else { return }
                let status = (error as? GmailError)?.status
                // Sans réseau, la suppression attend son retour : le brouillon ne réapparaît pas entre-temps. Déjà parti, il n'y a rien à faire.
                guard status == 0 || error is SignInError, !isClosed else { return status == 404 ? () : showError(error) }
            }
            repeat { try? await Task.sleep(for: .seconds(1)) } while isOffline && !isClosed && !Task.isCancelled
        }
    }
}

extension DraftSummary {
    /// Un texte que ce Mac garde, pas encore la version de Gmail.
    public var isKept: Bool { message.id.hasPrefix(Unsaved.mark) }
}
