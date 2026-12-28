import Foundation

/// Un même geste sur tous nos échanges avec une personne, même ceux que ce Mac n'a jamais lus.
extension Mailbox {
    /// Tous nos échanges avec une personne, du plus récent au plus ancien.
    public struct Exchanges: Sendable {
        public var threads: [ThreadSummary]
        /// Faux : Gmail n'a pas répondu, ce sont ceux que ce Mac connaît.
        public var isWhole: Bool
        /// À dire quand un geste n'a peut-être pas tout touché.
        public var limit: String { isWhole ? "" : ", parmi ceux que \(Device.this) connaît" }
    }

    /// Lit tout ce qui nous réunit. Ne change rien. `filter` restreint la question posée à Gmail : « in:inbox », « is:unread ».
    /// Rien si la boîte s'est fermée, ou si un autre geste de ce genre est en cours : on le dit.
    public func exchanges(with contact: Contact, filter: String = "") async -> Exchanges? {
        guard !isClosed else { return nil }
        guard !isGathering else { say("Une recherche est déjà en cours. Réessaie dans un instant."); return nil }
        isGathering = true
        // Une réponse rapide n'a rien à annoncer.
        let words = "Recherche de tous tes échanges avec \(contact.name)…"
        let wait = Task { try await Task.sleep(for: .milliseconds(400)); show(words, seconds: 120) }
        defer {
            isGathering = false
            wait.cancel()
            if notice?.text == words { notice = nil }
        }
        let email = contact.address.email
        var (ids, isWhole): (Set<String>, Bool) = ([], false)
        if isConfirmed, !isOffline {
            do {
                var page: String?
                repeat {
                    let started = epoch
                    let found = try await loader.page(label: nil, q: "\(filter) {from:\(email) to:\(email)}".trimmed, page: page, max: 100, .action)
                    guard !isClosed else { return nil }
                    receive(found.threads, since: started)
                    ids.formUnion(found.threads.map(\.id))
                    page = found.next
                } while page != nil
                isWhole = true
            } catch { _ = note(error) }
        }
        // Ce qu'on vient de faire ici, Gmail ne le sait peut-être pas encore : la mémoire complète sa réponse.
        ids.formUnion(summaries.values.lazy.filter { Conversations.involves($0, email) }.map(\.id))
        if !isWhole {
            let here = await library.exchanges(with: email, most: 5000).threads
            guard !isClosed else { return nil }
            meet(here)
            ids.formUnion(here.map(\.id))
        }
        // Gmail cherche des mots : « lea@b.example » peut lui rappeler « marie.lea@b.example ».
        let threads = ids.compactMap { summaries[$0] }.filter { Conversations.involves($0, email) }
        return Exchanges(threads: threads.sorted { ($0.messages.last?.date ?? .distantPast, $0.id) > ($1.messages.last?.date ?? .distantPast, $1.id) }, isWhole: isWhole)
    }

    /// Range tous nos échanges encore dans Inbox, d'un seul geste qui s'annule.
    public func archiveAll(_ contact: Contact) async {
        guard let found = await exchanges(with: contact, filter: "{in:inbox is:unread}") else { return }
        guard found.threads.contains(where: \.inInbox) else {
            // Tout est déjà archivé : il reste à le marquer comme lu.
            let left = found.threads.filter { !returning.contains($0.id) }
            return left.contains(where: \.isUnread) ? markRead(left, limit: found.limit) : say("Aucun échange avec \(contact.name) dans Inbox" + found.limit)
        }
        archive(found.threads, limit: found.limit)
    }

    public func markAllRead(_ contact: Contact) async {
        guard let found = await exchanges(with: contact, filter: "is:unread") else { return }
        guard found.threads.contains(where: { $0.messages.contains { $0.has("UNREAD") && isShown($0, in: "ALL") } }) else { return say("Tout est déjà lu" + found.limit) }
        markRead(found.threads, limit: found.limit)
    }

    /// Les e-mails archivés sans avoir été lus, dans toute la boîte. Ne change rien. Rien si Gmail n'a pas répondu : on l'a dit.
    public func unreadArchives() async -> [String]? {
        guard !isClosed, isConfirmed else { return nil }
        guard !isOffline else { say("Les retrouver tous demande une connexion."); return nil }
        // Ce qu'on vient de ranger ici doit être chez Gmail avant qu'on l'interroge.
        if !deeds.isEmpty { push() }
        await settle()
        do {
            let found = try await api.index("is:unread -in:inbox -in:draft", priority: .action)
            return isClosed ? nil : found.filter { !returning.contains($0.thread) }.map(\.id)
        } catch { showError(error); return nil }
    }
    /// Ces e-mails-là et pas un de plus. Ils restent où ils sont.
    public func readArchives(_ ids: [String]) {
        guard !ids.isEmpty, !isClosed else { return }
        change(messages: ids, remove: ["UNREAD"])
        show(ids.count == 1 ? "Marqué comme lu" : "\(ids.count) e-mails marqués comme lus", seconds: 12) { [weak self] in self?.change(messages: ids, add: ["UNREAD"]) }
    }

    /// Son dernier e-mail redevient non lu : on y reviendra.
    public func markUnread(_ contact: Contact) async {
        let email = contact.address.email, started = epoch
        // Gmail d'abord : son dernier e-mail n'est peut-être plus sur ce Mac, ou pas encore.
        let page = isConfirmed && !isOffline ? try? await loader.page(label: nil, q: "from:\(email)", page: nil, max: 5, .action) : nil
        let here = await library.exchanges(with: email).threads
        guard !isClosed else { return }
        receive(page?.threads ?? [], since: started)
        meet(here)
        let last = summaries.values.lazy.flatMap(\.messages).filter { $0.from.email == email && isShown($0, in: "ALL") }.max { $0.date < $1.date }
        guard let last else { return say(page == nil ? "Aucun e-mail de \(contact.name) sur \(Device.this)" : "\(contact.name) ne t’a pas encore écrit") }
        guard !last.has("UNREAD") else { return say("Déjà non lu") }
        // Ouverte, la discussion se relirait aussitôt.
        if openKey == contact.id { close() }
        change(messages: [last.id], add: ["UNREAD"])
        show("Marqué comme non lu") { [weak self] in self?.change(messages: [last.id], remove: ["UNREAD"]) }
    }

    /// Jette ces échanges, tels que la question les a comptés : une réponse arrivée entre-temps reste. Ouverte, la discussion n'aurait plus rien à montrer.
    public func trashAll(_ contact: Contact, _ found: Exchanges) {
        if openKey == contact.id { close() }
        trash(found.threads, exactly: true, limit: found.limit)
    }
}
