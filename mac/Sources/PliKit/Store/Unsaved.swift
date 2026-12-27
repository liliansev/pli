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
    var at = Date()

    /// Le même message dans la liste des brouillons.
    static let mark = "mac:"
    func summary(_ me: Address) -> DraftSummary {
        let meta = MessageMeta(id: Self.mark + id.uuidString, threadId: "", labelIds: ["DRAFT"], date: at, from: me, to: input.to, cc: input.cc, subject: input.subject, snippet: Reader.start(input.text), bulk: false)
        return DraftSummary(id: meta.id, message: meta)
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
    func shelve(_ item: Unsaved) {
        unsaved.removeAll { $0.id == item.id }
        unsaved.append(item)
        save { await $0.keep(item) }
    }
    func unshelve(_ id: UUID) {
        guard unsaved.contains(where: { $0.id == id }) || reopened.remove(id) != nil else { return }
        unsaved.removeAll { $0.id == id }
        save { await $0.forget(unsaved: id) }
    }
    /// La boîte se ferme sans prévenir : ce qui était en train de s'écrire l'attendra.
    public func park() { for model in composers.values { model.park() } }

    /// En fait un brouillon Gmail, et rend son identifiant.
    func store(_ item: Unsaved) async throws -> String {
        storing.insert(item.id)
        defer { storing.remove(item.id) }
        var files: [LocalFile] = []
        // Gmail remplace le brouillon entier à chaque enregistrement : ses fichiers sont relus d'abord.
        for file in item.kept { files.append(LocalFile(name: file.name, mime: file.mime, data: try await content(file))) }
        files += item.files
        let id: String
        do { id = try await api.saveDraft(item.input, files: files, id: item.input.draftId) }
        catch let error as GmailError where error.status == 404 && item.input.draftId != nil {
            // Le brouillon a été supprimé ailleurs entre-temps : ce texte en devient un nouveau.
            var input = item.input
            input.draftId = nil
            id = try await api.saveDraft(input, files: files, id: nil)
        }
        unshelve(item.id)
        return id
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
            guard done > 0, !isClosed else { return }
            await loadLabels()
            await loadDrafts()
            show(done > 1 ? "\(done) brouillons enregistrés" : "Brouillon enregistré")
        }
    }

    /// Supprime un brouillon depuis la liste, avec de quoi changer d'avis.
    public func delete(_ draft: DraftSummary) {
        if composers.values.contains(where: { $0.draftId == draft.id }) { return say("Ce brouillon est ouvert. Ferme d’abord sa fenêtre.") }
        guard draft.id.hasPrefix(Unsaved.mark) else { return discardDraft(draft.id) {} }
        // En route vers Gmail : la liste va le montrer sous son nouveau nom.
        guard let item = unsaved.first(where: { Unsaved.mark + $0.id.uuidString == draft.id }), !storing.contains(item.id) else { return }
        unshelve(item.id)
        // Ce texte remplaçait un brouillon que Gmail a encore. Les deux partent ensemble, sinon l'ancienne version reviendrait.
        if let older = item.input.draftId { return discardDraft(older) { [weak self] in self?.shelve(item) } }
        show("Brouillon supprimé") { [weak self] in self?.shelve(item) }
    }

    /// Rouvre un message que ce Mac gardait. Rien, s'il vient de devenir un brouillon Gmail.
    func reopenUnsaved(_ id: String) async -> UUID? {
        guard let id = UUID(uuidString: String(id.dropFirst(Unsaved.mark.count))) else { return nil }
        while storing.contains(id) { try? await Task.sleep(for: .milliseconds(50)) }
        guard let item = unsaved.first(where: { $0.id == id }) else { await loadDrafts(); return nil }
        return take(item).id
    }
    /// Il reste sur le disque tant que sa fenêtre n'a pas dit ce qu'il devient.
    func take(_ item: Unsaved) -> ComposeModel {
        unsaved.removeAll { $0.id == item.id }
        reopened.insert(item.id)
        let model = ComposeModel(self, item)
        composers[model.id] = model
        return model
    }
    /// L'envoi est annulé : le message retrouve sa fenêtre, avec tout ce qu'il portait.
    func reopen(_ pending: Pending) {
        let item = Unsaved(input: pending.input, files: pending.files)
        shelve(item)
        Task {
            var item = item
            if let id = pending.input.forwardId { item.forward = if let known = bodies[id] { known } else { try? await loader.messages([id], .action).first } }
            guard !isClosed else { return }
            onReopen?(take(item).id)
        }
    }
}
