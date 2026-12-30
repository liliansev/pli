import Foundation

/// Un message dont la fenêtre s'est refermée et que Gmail n'a pas encore. Ce Mac le garde, et en fait un brouillon dès que Gmail répond.
public struct Unsaved: Codable, Identifiable, Sendable {
    public var id = UUID()
    var input: Outgoing
    /// Ce qui était tapé dans les champs d'adresses sans être une adresse.
    var typed: [String] = ["", "", ""]
    var files: [LocalFile]
    /// Les fichiers que le brouillon Gmail a déjà.
    var kept: [Attachment] = []
    var forward: Message?
    var follow: Date?
    var at = Date()
    var draftVersion: String?

    /// Le même message dans la liste des brouillons.
    static let mark = "mac:"
    /// Récrit ici, un brouillon Gmail garde sa ligne.
    var row: String { input.draftId ?? Self.mark + id.uuidString }
    func summary(_ me: Address) -> DraftSummary {
        let meta = MessageMeta(id: Self.mark + id.uuidString, threadId: "", labelIds: ["DRAFT"], date: at, from: me, to: input.to, cc: input.cc, subject: input.subject, snippet: Reader.start(input.text), bulk: false)
        return DraftSummary(id: row, message: meta)
    }
}

extension Library {
    func unsaved() -> [Unsaved] { rows("SELECT data FROM unsaved ORDER BY at") { row in Self.data(row, 0).flatMap { try? PropertyListDecoder().decode(Unsaved.self, from: $0) } } }
    func keep(_ item: Unsaved) {
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(item) else { return }
        write("INSERT OR REPLACE INTO unsaved (id, data, at) VALUES (?, ?, ?)", [[.text(item.id.uuidString), .blob(data), .real(item.at.timeIntervalSince1970)]])
    }
    func forget(unsaved id: UUID) { write("DELETE FROM unsaved WHERE id = ?", [[.text(id.uuidString)]]) }
}

extension Mailbox {
    /// Sur le disque d'abord : quoi qu'il arrive ensuite, le texte existe.
    func shelve(_ item: Unsaved, at: Int? = nil) {
        unsaved.removeAll { $0.id == item.id }
        unsaved.insert(item, at: min(at ?? unsaved.count, unsaved.count))
        save { await $0.keep(item) }
    }
    func unshelve(_ id: UUID) {
        guard unsaved.contains(where: { $0.id == id }) || reopened.remove(id) != nil else { return }
        unsaved.removeAll { $0.id == id }
        save { await $0.forget(unsaved: id) }
    }
    /// Il est de nouveau à l'écran : seul le disque en garde la copie, jusqu'à ce qu'on sache ce qu'il devient.
    func hold(_ id: UUID) {
        guard unsaved.contains(where: { $0.id == id }) else { return }
        unsaved.removeAll { $0.id == id }
        reopened.insert(id)
    }
    func backUp(_ item: Unsaved) {
        reopened.insert(item.id)
        save { await $0.keep(item) }
    }
    /// La boîte se ferme sans prévenir : ce qui était en train de s'écrire l'attendra.
    public func park() { for model in composers.values { model.park() } }

    /// Le numéro du brouillon ne change pas quand on le réécrit. Celui du message, si.
    /// Relire sans le cache, y compris au retour du réseau. Une copie sans version ne fait jamais foi.
    func draftChanged(_ id: String, since version: String?) async throws -> Bool {
        guard let version else { return true }
        do { return try await api.draft(id).message.id != version }
        catch let error as GmailError where error.status == 404 { return true }
    }

    /// En fait un brouillon Gmail, et rend son identifiant.
    func store(_ item: Unsaved) async throws -> String {
        storing.insert(item.id)
        defer { storing.remove(item.id) }
        var files: [LocalFile] = []
        // Gmail remplace le brouillon entier à chaque enregistrement : ses fichiers sont relus d'abord.
        for file in item.kept { files.append(LocalFile(name: file.name, mime: file.mime, data: try await content(file))) }
        files += item.files
        let id: String
        var input = item.input
        if let source = input.draftId, try await draftChanged(source, since: item.draftVersion) {
            input.draftId = nil
        }
        do { id = try await api.saveDraft(input, files: files, id: input.draftId) }
        catch let error as GmailError where error.status == 404 && input.draftId != nil {
            // Le brouillon a été supprimé ailleurs entre-temps : ce texte en devient un nouveau.
            input.draftId = nil
            id = try await api.saveDraft(input, files: files, id: nil)
        }
        settle(item, as: id)
        let old = clock().addingTimeInterval(-30 * 86_400)
        preferences.followed = preferences.followed.filter { $0.value > old }.merging([id: item.follow].compactMapValues(\.self)) { $1 }
        unshelve(item.id)
        return id
    }
    /// Sa ligne garde sa place et son nouveau texte, sans attendre que Gmail relise la liste. Choisie, elle le reste sous son nouveau nom.
    private func settle(_ item: Unsaved, as id: String) {
        var row = item.summary(Address(name: me.name, email: me.email))
        let forked = item.input.draftId != nil && id != item.row
        let at = forked ? nil : drafts.firstIndex { $0.id == item.row }
        (row.id, row.message.threadId) = (id, at.map { drafts[$0].message.threadId } ?? "")
        drafts.removeAll { $0.id == id || !forked && $0.id == item.row }
        drafts.insert(row, at: at ?? 0)
        draftsTurn += 1
        guard id != item.row else { return }
        if !forked { storedAs[item.row] = id }
        if case .saving? = openDraft?.state, openDraft?.id == item.row {
            // On l'a sous les yeux : il change de nom sans quitter l'écran.
            openDraft?.row = row
            pickedDrafts = [id]
            return readOpenDraft()
        }
        if pickedDrafts.contains(item.row) { pickedDrafts = Set(pickedDrafts.map { $0 == item.row ? id : $0 }) }
    }
    /// Gmail répond de nouveau : ce que ce Mac gardait devient des brouillons.
    func storeUnsaved() {
        let waiting = unsaved.map(\.id)
        guard !waiting.isEmpty else { return }
        Task {
            var done = 0
            for id in waiting {
                // Relu à chaque tour : pendant qu'un autre partait, celui-ci a pu être rouvert, complété et refermé.
                guard !isClosed, !storing.contains(id), let item = unsaved.first(where: { $0.id == id }) else { continue }
                if (try? await store(item)) != nil { done += 1 }
            }
            guard !isClosed else { return }
            let left = unsaved.contains { waiting.contains($0.id) }
            storePause = left ? (clock().addingTimeInterval(storePause.wait), min(3600, storePause.wait * 2)) : (.distantPast, 60)
            guard done > 0 else { return }
            await loadLabels()
            await loadDrafts()
            show(done > 1 ? "\(done) brouillons enregistrés" : "Brouillon enregistré")
        }
    }

    /// Il reste sur le disque tant que sa fenêtre n'a pas dit ce qu'il devient.
    func take(_ item: Unsaved) -> ComposeModel {
        let at = unsaved.firstIndex { $0.id == item.id } ?? unsaved.count
        unsaved.removeAll { $0.id == item.id }
        reopened.insert(item.id)
        let model = ComposeModel(self, item, at: at)
        composers[model.id] = model
        return model
    }
    /// L'envoi est annulé : le message retrouve sa fenêtre, avec tout ce qu'il portait.
    func reopen(_ pending: Pending) {
        let item = Unsaved(input: pending.input, files: pending.files, follow: pending.follow, draftVersion: pending.draftVersion)
        shelve(item)
        Task {
            var item = item
            if let id = pending.input.forwardId { item.forward = if let known = bodies[id] { known } else { try? await loader.messages([id], .action).first } }
            guard !isClosed else { return }
            onReopen?(take(item).id)
        }
    }
}
