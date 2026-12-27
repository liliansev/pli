import Foundation

/// Les derniers fichiers qu'on m'a envoyés. L'accueil les montre : on cherche souvent un document avant de chercher son e-mail.
extension Mailbox {
    static let arrivalDays = 30.0
    /// Plus que ce qu'un grand écran peut en montrer sur une ligne.
    static let arrivalsShown = 12

    /// Les messages reçus depuis un mois, du plus récent au plus ancien.
    private func arrivedMessages(_ threads: some Sequence<ThreadSummary>) -> [MessageMeta] {
        let since = clock().addingTimeInterval(-Self.arrivalDays * 86_400)
        return threads.filter { ($0.messages.last?.date ?? .distantPast) > since }.flatMap(\.messages)
            .filter { $0.date > since && !mine.wrote($0) && isShown($0, in: "ALL") }.sorted { $0.date > $1.date }
    }

    /// Ce que ce Mac connaît déjà. Un message pas encore lu n'a rien à dire, et se redemande au prochain passage.
    func arrangeFiles() {
        let recent = arrivedMessages(summaries.values).prefix(400), messages = recent.map(\.id)
        var taken: Set<String> = []
        let next = Pieces.sort(messages.flatMap { arrivals[$0] ?? [] }, marks: preferences.pieceMarks).shown
            .sorted { ($1.date, $0.place) < ($0.date, $1.place) }
            // Le même devis transféré deux fois n'en fait qu'un. Une invitation va dans l'agenda, elle ne se cherche pas ici.
            .filter { !$0.file.isInvitation && taken.insert("\($0.file.name)/\($0.file.size)").inserted }
        let shown = Array(next.prefix(Self.arrivalsShown))
        if shown != homeFiles { homeFiles = shown }
        let unknown = messages.filter { arrivals[$0] == nil && askedFiles.insert($0).inserted }
        guard !unknown.isEmpty else { return }
        // Arrivé depuis la dernière lecture : ce Mac ne l'a pas encore, Gmail oui.
        let fresh = filesReadAt == .distantPast ? [] : Set(recent.filter { $0.date > filesReadAt }.prefix(10).map(\.id))
        Task {
            var found = await library.pieces(unknown)
            let missing = unknown.filter { fresh.contains($0) && found[$0] == nil }
            if !missing.isEmpty, let read = try? await loader.messages(missing, .background) { for message in read { found[message.id] = Reader.pieces(message) } }
            guard !isClosed, !found.isEmpty else { return }
            arrivals.merge(found) { old, _ in old }
            arrangeFiles()
        }
    }

    /// Ce que Gmail a de plus : une douzaine de sujets, sans rien télécharger de leurs fichiers.
    func readFiles() async {
        guard showsHome, isConfirmed, !isClosed, filesReadAt.timeIntervalSinceNow < -300 else { return }
        let started = epoch
        do {
            let page = try await loader.page(label: nil, q: "has:attachment newer_than:\(Int(Self.arrivalDays))d -from:me", page: nil, max: Self.arrivalsShown, .background)
            guard !isClosed else { return }
            if page.threads.contains(where: { summaries[$0.id] != $0 }) { receive(page.threads, since: started) }
            let wanted = arrivedMessages(page.threads).map(\.id).filter { arrivals[$0] == nil }
            let kept = await library.pieces(wanted)
            // Un long échange ne fait pas tout relire : ses messages les plus récents suffisent.
            for message in try await loader.messages(Array(wanted.filter { kept[$0] == nil }.prefix(30)), .background) { arrivals[message.id] = Reader.pieces(message) }
            guard !isClosed else { return }
            arrivals.merge(kept) { old, _ in old }
            filesReadAt = Date()
            rebuild()
        } catch {
            // Rien à dire à l'écran : l'accueil garde ce que ce Mac connaît, et redemandera à sa prochaine ouverture.
        }
    }
}

extension Attachment {
    var isInvitation: Bool { mime.hasPrefix("text/calendar") || mime == "application/ics" || name.lowercased().hasSuffix(".ics") }
}
