import Foundation

/// Toutes les pièces jointes d'une discussion, sans les logos de signature.
public struct PieceList: Equatable, Sendable {
    /// De la plus récente à la plus ancienne.
    public var shown: [Piece] = []
    /// Les images de signature et les invitations, qu'on peut encore aller voir.
    public var aside: [Piece] = []
    /// On demande à Gmail celles que ce Mac n'a pas.
    public var isReading = false
    /// Gmail a répondu au moins une fois : une liste vide l'est vraiment.
    public var isKnown = false
    /// Gmail en a peut-être de plus anciennes.
    public var hasMore = false
    /// Compte les lectures, pour savoir s'il faut continuer.
    public var round = 0
    /// Des lectures d'affilée qui n'ont rien trouvé à montrer.
    public var barren = 0
    public var failure: String?
}

/// Où en est la lecture des pièces jointes d'une discussion chez Gmail.
struct PieceReading {
    /// Les sujets trouvés, y compris ceux que la discussion ne montre pas encore.
    var threads: [String] = []
    var next: String?
    var readAt = Date.distantPast
    var isBusy = false
}

extension Mailbox {
    /// Recherche dans les noms déjà indexés, sans requête Gmail ni téléchargement.
    public func localFiles(matching text: String) async -> [Piece] {
        let term = text.trimmed
        guard !isClosed, !term.isEmpty, term.utf8.count <= 256 else { return [] }
        let ids = await library.search([.words(term, [.files])], most: 60)?.map(\.id) ?? []
        guard !Task.isCancelled, !ids.isEmpty else { return [] }
        let found = await library.pieces(ids)
        guard !Task.isCancelled, !isClosed else { return [] }
        let items = ids.flatMap { found[$0] ?? [] }
        let visible = Pieces.sort(items, marks: preferences.pieceMarks, skipsInvitations: preferences.ignoresInvitations).shown
        return visible.filter { $0.file.name.localizedStandardContains(term) }
    }

    /// Ce qu'une bulle montre sous son texte. `inPlace` : l'e-mail affiche lui-même les photos glissées dans son texte.
    public func pieces(of message: Message, inPlace: Bool) -> Pieces {
        var found = Pieces()
        for piece in book[message.id] ?? Reader.pieces(message) where verdicts[piece.id] ?? counts(piece) && !(inPlace && piece.role != .joined) {
            if piece.file.isPicture { found.photos.append(piece.file) } else { found.files.append(piece.file) }
        }
        return found
    }

    /// Le premier avis sur un fichier, invitations comprises.
    private func counts(_ piece: Piece) -> Bool { piece.isShown && !isIgnored(piece.file) }
    private func isIgnored(_ file: Attachment) -> Bool { file.isInvitation && preferences.ignoresInvitations }
    /// Ce qu'on dit d'un e-mail sans un mot et sans rien à montrer.
    public func blank(_ message: Message) -> String { message.attachments.contains(where: isIgnored) ? "Invitation d’agenda" : "Message sans texte" }

    /// Les sujets dont le volet liste les fichiers : ceux de la discussion, et ceux que Gmail a trouvés plus loin.
    private var pieceThreads: [ThreadSummary] {
        guard let key = openKey else { return [] }
        let near = current?.threads ?? []
        let known = Set(near.map(\.id))
        return near + (pieceReadings[key]?.threads ?? []).filter { !known.contains($0) }.compactMap { summaries[$0] }.filter { isPart($0, of: key) }
    }
    private func pieceMessages() -> [String] {
        let scope = isElsewhere ? view : "ALL"
        return pieceThreads.flatMap(\.messages).filter { isShown($0, in: scope) }.map(\.id)
    }

    /// La discussion a changé : ses fichiers aussi, peut-être.
    func refreshPieces() {
        guard let key = openKey else { return clearPieces(nil) }
        if bookKey != key { clearPieces(key) }
        let messages = pieceMessages()
        for id in messages where book[id] == nil { if let message = bodies[id] { book[id] = Reader.pieces(message) } }
        sortPieces()
        // Les sujets plus anciens que ceux à l'écran : ce Mac en a noté les fichiers en les lisant.
        let unknown = messages.filter { book[$0] == nil && askedPieces.insert($0).inserted }
        guard !unknown.isEmpty, !isClosed else { return }
        Task {
            let found = await library.pieces(unknown)
            guard bookKey == key, !isClosed, !found.isEmpty else { return }
            book.merge(found) { old, _ in old }
            sortPieces()
        }
    }
    private func clearPieces(_ key: String?) {
        (bookKey, book, askedPieces) = (key, [:], [])
        if !verdicts.isEmpty { verdicts = [:] }
        let reading = key.flatMap { pieceReadings[$0] }
        let start = PieceList(isKnown: isElsewhere || key?.hasPrefix("t:") == true || reading.map { $0.readAt > .distantPast } == true, hasMore: reading?.next != nil)
        if pieces != start { pieces = start }
    }

    /// Sépare ce qui se montre des logos de signature et des invitations, sur toute la discussion.
    func sortPieces() {
        let all = pieceMessages().flatMap { book[$0] ?? [] }
        let (shown, aside) = Pieces.sort(all, marks: preferences.pieceMarks, skipsInvitations: preferences.ignoresInvitations)
        let visible = Set(shown.map(\.id))
        // Seulement ce qui contredit le premier avis : les bulles ne se redessinent pas pour rien.
        let next = Dictionary(all.filter { visible.contains($0.id) != counts($0) }.map { ($0.id, visible.contains($0.id)) }) { first, _ in first }
        if next != verdicts { verdicts = next }
        var list = pieces
        list.shown = shown.sorted { ($1.date, $0.place) < ($0.date, $1.place) }
        list.aside = aside.sorted { ($1.date, $0.place) < ($0.date, $1.place) }
        if list != pieces { pieces = list }
    }

    /// La personne corrige : cette image est une signature, ou n'en est pas une.
    public func mark(_ file: Attachment, asLogo: Bool) {
        let before = preferences.pieceMarks[file.mark]
        preferences.pieceMarks[file.mark] = asLogo
        sortPieces()
        show(asLogo ? "Cette image ne se montrera plus" : "Cette image se montre à nouveau") { [weak self] in
            self?.preferences.pieceMarks[file.mark] = before
            self?.sortPieces()
        }
    }

    /// Le volet est ouvert : Gmail dit ce que ce Mac n'a pas. `more` : la suite, plus ancienne.
    public func readPieces(more: Bool = false) async {
        guard let key = openKey, !isClosed, !isElsewhere, !key.hasPrefix("t:") else { return }
        let known = pieceReadings[key] ?? PieceReading()
        // La suite avait échoué : c'est elle qu'on reprend, pas le début.
        let more = more || (pieces.failure != nil && known.next != nil)
        guard !known.isBusy, more ? known.next != nil : known.readAt.timeIntervalSinceNow < -60 else { return }
        pieceReadings[key, default: PieceReading()].isBusy = true
        (pieces.isReading, pieces.failure) = (true, nil)
        let before = pieces.shown.count
        defer {
            pieceReadings[key]?.isBusy = false
            if bookKey == key {
                pieces.isReading = false
                pieces.hasMore = pieceReadings[key]?.next != nil
            }
        }
        do {
            // En passant vite d'un contact à l'autre, on ne demande rien pour chacun.
            if !more { try await Task.sleep(for: .milliseconds(400)) }
            guard openKey == key else { return }
            let started = epoch
            let who = current.map { ($0.kind, $0.people) } ?? Conversations.fromKey(key)
            let page = try await loader.page(label: nil, q: Conversations.historyQuery(who.0, who.1) + " has:attachment", page: more ? known.next : nil, max: 12, .reading)
            guard openKey == key, !isClosed, !Task.isCancelled else { return }
            let changed = page.threads.contains { summaries[$0.id] != $0 }
            if changed { receive(page.threads, since: started) }
            pieceReadings[key]?.threads = (known.threads + page.threads.map(\.id)).unique
            if changed { rebuild() }
            for from in stride(from: 0, to: page.threads.count, by: 3) {
                try await fill(page.threads[from..<min(from + 3, page.threads.count)].map(\.id), key)
                guard openKey == key, !isClosed else { return }
            }
            // Une première lecture refaite ne ramène pas au début : la suite reste celle qu'on avait.
            if more || known.readAt == .distantPast { pieceReadings[key]?.next = page.next }
            pieceReadings[key]?.readAt = Date()
            pieces.barren = pieces.shown.count > before ? 0 : pieces.barren + 1
            pieces.round += 1
            pieces.isKnown = true
        } catch {
            guard bookKey == key, !Task.isCancelled, !isClosed else { return }
            pieces.failure = note(error)
        }
    }

    /// Lit les messages de ces sujets dont on ne connaît pas encore les fichiers.
    private func fill(_ threads: [String], _ key: String) async throws {
        let wanted = threads.compactMap { summaries[$0] }.map { thread in (thread: thread.id, ids: thread.messages.filter { isShown($0, in: "ALL") && book[$0.id] == nil }.map(\.id)) }
        let kept = await library.pieces(wanted.flatMap(\.ids))
        let steps = wanted.map { (thread: $0.thread, ids: $0.ids.filter { kept[$0] == nil }) }.filter { !$0.ids.isEmpty }
        let read = try await pool(steps, 3) { [loader] in try await loader.missingBodies($0.ids, thread: $0.thread, .reading) }.joined()
        guard bookKey == key else { return }
        book.merge(kept) { old, _ in old }
        for message in read { book[message.id] = Reader.pieces(message) }
        sortPieces()
    }

    /// Le titre d'un sujet du volet, même si la discussion ne le montre pas encore.
    public func subject(of thread: String) -> String { summaries[thread].map(subjectOf) ?? "Sans objet" }

    /// Montre la discussion jusqu'à ce message, même s'il est plus ancien que ce qu'on voit.
    public func reach(message id: String, in thread: String) -> String? {
        if let key = openKey, current?.threads.contains(where: { $0.id == thread }) == false, summaries[thread] != nil { join(thread, to: key) }
        let first = reach(thread)
        return timeline.contains { $0.id == id } ? id : first
    }
}
