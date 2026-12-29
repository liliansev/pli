import Foundation

/// Exécute des tâches avec un parallélisme borné, pour rester sous le quota Gmail. L'ordre est gardé.
func pool<T: Sendable, R: Sendable>(_ items: [T], _ size: Int, _ task: @escaping @Sendable (T) async throws -> R) async throws -> [R] {
    try await withThrowingTaskGroup(of: (Int, R).self) { group in
        var results = [R?](repeating: nil, count: items.count)
        var next = 0
        func add() {
            guard next < items.count else { return }
            let (index, item) = (next, items[next])
            next += 1
            group.addTask { (index, try await task(item)) }
        }
        for _ in 0..<min(size, items.count) { add() }
        while let (index, result) = try await group.next() { results[index] = result; add() }
        return results.compactMap { $0 }
    }
}

struct ThreadList: Sendable { var threads: [ThreadRef]; var next: String? }

/// Tout ce que Pli demande à Gmail, au rythme que Gmail accepte.
struct GmailAPI: Sendable {
    let transport: any GmailTransport
    let pace: Pace

    /// Toute demande passe ici : un refus de débit se retente tout seul, car Gmail n'a alors rien traité.
    private func paced<T: Sendable>(_ units: Int, _ priority: Pace.Priority = .action, _ work: @Sendable () async throws -> T) async throws -> T {
        for attempt in 0... {
            try await pace.reserve(units, priority)
            do { return try await work() }
            catch let error as GmailError where error.status == 429 && attempt < 3 { await pace.coolDown(attempt) }
        }
        throw GmailError.offline
    }
    /// Prévient quand Gmail ne répond plus, et quand il répond de nouveau.
    func watched(_ link: Link) -> GmailAPI { GmailAPI(transport: WatchedTransport(inner: transport, link: link), pace: pace) }
    private func fetch<T: Decodable>(_ type: T.Type, _ request: GmailRequest) async throws -> T {
        let data = try await transport.send(request)
        // Rien à dire, et Gmail renvoie une page vide : ce n'est pas une panne.
        return try JSONDecoder().decode(T.self, from: data.isEmpty ? Data("{}".utf8) : data)
    }
    private func fetch<T: Decodable>(_ request: GmailRequest) async throws -> T { try await fetch(T.self, request) }

    /* --- Lire --- */

    func me() async throws -> Me {
        struct Profile: Decodable { var emailAddress: String; var historyId: String }
        return try await paced(10) {
            async let profile = fetch(Profile.self, GmailRequest(.get, "profile"))
            async let senders = sendAs()
            let (who, aliases) = try await (profile, senders)
            let email = who.emailAddress.lowercased()
            let name = aliases.first { $0.isPrimary == true }?.displayName ?? ""
            return Me(email: email, name: name.isEmpty ? transport.fallbackName : name, historyId: who.historyId,
                      aliases: ([email] + aliases.map { $0.sendAsEmail.lowercased() }).unique, demo: transport.isDemo, usual: aliases.sending(from: nil)?.sendAsEmail.lowercased())
        }
    }

    /// Mes adresses et leurs signatures, sans rien demander d'autre.
    func senders() async throws -> [SendAs] { try await paced(5) { try await sendAs() } }
    private func sendAs() async throws -> [SendAs] {
        struct List: Decodable { var sendAs: [SendAs] }
        return try await fetch(List.self, GmailRequest(.get, "settings", "sendAs")).sendAs
    }

    /// Seulement quels fils, et leur version : on ne redemande que ceux qu'on ne connaît pas.
    func threads(label: String? = nil, q: String? = nil, page: String? = nil, max: Int = 25, priority: Pace.Priority) async throws -> ThreadList {
        struct List: Decodable { var threads: [ThreadRef]?; var nextPageToken: String? }
        let hidden = label.map(Folder.isElsewhere) ?? false
        return try await paced(10, priority) {
            let list = try await fetch(List.self, GmailRequest(.get, "threads", query: [
                ("maxResults", String(max)), ("labelIds", label), ("q", q), ("pageToken", page), ("includeSpamTrash", hidden ? "true" : nil),
            ]))
            return ThreadList(threads: list.threads ?? [], next: list.nextPageToken)
        }
    }

    /// Les messages précis qui répondent à une recherche.
    func matches(_ q: String) async throws -> [String] {
        struct List: Decodable { struct Ref: Decodable { var id: String }; var messages: [Ref]? }
        return try await paced(5, .reading) {
            try await fetch(List.self, GmailRequest(.get, "messages", query: [("q", q), ("maxResults", "100")])).messages?.map(\.id) ?? []
        }
    }

    /// Tous les messages qui répondent à une recherche, page après page. `more` : il en restait encore.
    func found(_ q: String, label: String? = nil, pages: Int = 20) async throws -> (ids: [String], more: Bool) {
        struct List: Decodable { struct Ref: Decodable { var id: String }; var messages: [Ref]?; var nextPageToken: String? }
        var (ids, next): ([String], String?) = ([], nil)
        for _ in 0..<pages {
            let token = next
            let list = try await paced(5) { try await fetch(List.self, GmailRequest(.get, "messages", query: [("q", q), ("labelIds", label), ("maxResults", "500"), ("pageToken", token)])) }
            ids += list.messages?.map(\.id) ?? []
            next = list.nextPageToken
            if next == nil { return (ids, false) }
        }
        return (ids, true)
    }

    /// Tous les messages d'une période avec leur fil, du plus récent au plus ancien : seulement de quoi savoir ce qui manque.
    func index(_ q: String, priority: Pace.Priority) async throws -> [(id: String, thread: String)] {
        struct List: Decodable { struct Ref: Decodable { var id: String; var threadId: String }; var messages: [Ref]?; var nextPageToken: String? }
        var (found, next): ([(id: String, thread: String)], String?) = ([], nil)
        repeat {
            let token = next
            let list = try await paced(5, priority) { try await fetch(List.self, GmailRequest(.get, "messages", query: [("q", q), ("maxResults", "500"), ("pageToken", token)])) }
            found += (list.messages ?? []).map { ($0.id, $0.threadId) }
            next = list.nextPageToken
        } while next != nil
        return found
    }

    /// Combien de messages répondent à une recherche. L'estimation que Gmail donne est trop fausse pour se montrer.
    func count(_ q: String, everywhere: Bool = false, priority: Pace.Priority) async throws -> Int {
        struct List: Decodable { struct Ref: Decodable {}; var messages: [Ref]?; var nextPageToken: String? }
        var (total, next): (Int, String?) = (0, nil)
        repeat {
            let token = next
            let list = try await paced(5, priority) {
                try await fetch(List.self, GmailRequest(.get, "messages", query: [("q", q), ("maxResults", "500"), ("pageToken", token), ("includeSpamTrash", everywhere ? "true" : nil), ("fields", "messages/id,nextPageToken")]))
            }
            total += list.messages?.count ?? 0
            next = list.nextPageToken
        } while next != nil
        return total
    }

    /// Lit une série d'éléments. Un élément supprimé entre-temps est ignoré.
    private func each<T: Sendable>(_ ids: [String], cost: Int, _ priority: Pace.Priority, _ read: @escaping @Sendable (String) async throws -> T) async throws -> [T] {
        try await pool(ids, 10) { id in
            do { return try await paced(cost, priority) { try await read(id) } }
            catch let error as GmailError where error.status == 404 { return nil }
        }.compactMap { (item: T?) in item }
    }

    func summaries(_ ids: [String], priority: Pace.Priority) async throws -> [ThreadSummary] {
        try await each(ids, cost: 40, priority) { id in
            let query = [("format", "metadata" as String?)] + Parse.metaHeaders.map { ("metadataHeaders", $0) }
            return Parse.summary(try await fetch(RawThread.self, GmailRequest(.get, "threads", id, query: query)))
        }.filter { !$0.messages.isEmpty }
    }
    private static let messageCost = 60
    func messages(_ ids: [String], priority: Pace.Priority) async throws -> [Message] {
        try await each(ids, cost: Self.messageCost, priority) { Parse.message(try await rawMessage($0)) }
    }

    /// Une seule tentative, sans charger les fichiers ni appeler les serveurs d'images.
    func preview(_ id: String) async -> Message? {
        guard await pace.reservePreview(Self.messageCost) else { return nil }
        do { return Parse.message(try await rawMessage(id)) }
        catch let error as GmailError where error.status == 429 { await pace.coolDown(0); return nil }
        catch { return nil }
    }
    func thread(_ id: String, priority: Pace.Priority) async throws -> [Message] { try await whole(id, priority: priority).messages }
    /// Un fil entier : son résumé vient avec, sans rien coûter de plus.
    func whole(_ id: String, priority: Pace.Priority) async throws -> (summary: ThreadSummary, messages: [Message]) {
        try await paced(120, priority) {
            let raw = try await fetch(RawThread.self, GmailRequest(.get, "threads", id, query: [("format", "full")]))
            return (Parse.summary(raw), (raw.messages ?? []).map(Parse.message))
        }
    }
    private func rawMessage(_ id: String) async throws -> RawMessage { try await fetch(GmailRequest(.get, "messages", id, query: [("format", "full")])) }

    func attachment(_ file: Attachment) async throws -> Data {
        struct Content: Decodable { var data: String }
        return try await paced(20) {
            guard let data = Data(base64url: try await fetch(Content.self, GmailRequest(.get, "messages", file.messageId, "attachments", file.id)).data) else {
                throw GmailError(status: 500, message: "« \(file.name) » est illisible.")
            }
            return data
        }
    }

    func labels() async throws -> [MailLabel] {
        struct List: Decodable { var labels: [RawLabel] }
        let counted: Set = ["INBOX", "SPAM", "DRAFT"]
        return try await paced(20) {
            let wanted = try await fetch(List.self, GmailRequest(.get, "labels")).labels.filter { $0.type == "user" || counted.contains($0.id) }
            // La liste ne donne ni compteur ni couleur : il faut relire chaque libellé.
            return try await pool(wanted, 10) { try await fetch(RawLabel.self, GmailRequest(.get, "labels", $0.id)) }
                .map { MailLabel(id: $0.id, name: $0.name, isUser: $0.type == "user", color: $0.color, unread: $0.threadsUnread ?? 0, total: $0.id == "DRAFT" ? $0.messagesTotal ?? 0 : 0) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
    }

    /// Ce qui a changé dans la boîte depuis le dernier passage. Au-delà de `most` fils, mieux vaut tout relire.
    func sync(since: String, most: Int = 40) async throws -> SyncResult {
        struct Page: Decodable {
            struct Entry: Decodable { struct Ref: Decodable { var threadId: String }; var messages: [Ref]? }
            var history: [Entry]?
            var historyId: String
            var nextPageToken: String?
        }
        struct Profile: Decodable { var historyId: String }
        return try await paced(5) {
            var ids: [String] = []
            var latest = since
            var token: String?
            do {
                repeat {
                    let page = try await fetch(Page.self, GmailRequest(.get, "history", query: [("startHistoryId", since), ("maxResults", "500"), ("pageToken", token)]))
                    (latest, token) = (page.historyId, page.nextPageToken)
                    ids = (ids + (page.history ?? []).flatMap { ($0.messages ?? []).map(\.threadId) }).unique
                } while token != nil && ids.count <= most
            } catch let error as GmailError where error.status == 404 { token = "expiré" } // Historique trop ancien : Gmail demande de tout relire.
            guard token == nil, ids.count <= most else {
                return SyncResult(historyId: try await fetch(Profile.self, GmailRequest(.get, "profile")).historyId, changed: [], reset: true)
            }
            return SyncResult(historyId: latest, changed: ids, reset: false)
        }
    }

    /* --- Ranger --- */

    private struct Relabel: Encodable { var ids: [String]?; var addLabelIds: [String]; var removeLabelIds: [String] }

    /// L'attente a trop duré : ces fils ont pu recevoir une réponse que personne n'a vue.
    struct TooLate: Error {}
    private static func check(_ limit: Date?) throws { if let limit, limit < Date() { throw TooLate() } }

    /// `limit` : après cette date, un fil entier ne part plus.
    func modify(threads: [String] = [], messages: [String] = [], add: [String], remove: [String], before limit: Date? = nil) async throws {
        if !threads.isEmpty { try await paced(10 * threads.count) {
            _ = try await pool(threads, 8) {
                try Self.check(limit)
                do { _ = try await transport.send(GmailRequest(.post, "threads", $0, "modify").with(Relabel(addLabelIds: add, removeLabelIds: remove))) }
                catch let error as GmailError where error.status == 404 {}
            }
        } }
        // Mille messages au plus par demande.
        for start in stride(from: 0, to: messages.count, by: 1000) {
            let ids = Array(messages[start..<min(start + 1000, messages.count)])
            try await paced(50) { _ = try await transport.send(GmailRequest(.post, "messages", "batchModify").with(Relabel(ids: ids, addLabelIds: add, removeLabelIds: remove))) }
        }
    }

    /// Les messages d'un dossier, cinq cents au plus. Pour la corbeille et les spams.
    func contents(_ folder: String) async throws -> [String] {
        struct List: Decodable { struct Ref: Decodable { var id: String }; var messages: [Ref]? }
        return try await paced(5) {
            try await fetch(List.self, GmailRequest(.get, "messages", query: [("labelIds", folder), ("includeSpamTrash", "true"), ("maxResults", "500")])).messages?.map(\.id) ?? []
        }
    }
    /// Efface pour de bon, message par message : effacer un fil emporterait aussi ce qui est resté dans la boîte.
    func destroy(_ messages: [String]) async throws {
        struct Ids: Encodable { var ids: [String] }
        for start in stride(from: 0, to: messages.count, by: 1000) {
            let ids = Array(messages[start..<min(start + 1000, messages.count)])
            try await paced(50) { _ = try await transport.send(GmailRequest(.post, "messages", "batchDelete").with(Ids(ids: ids))) }
        }
    }

    enum Move: String, Codable, Sendable { case trash, untrash }
    func move(_ move: Move, _ ids: [String], messages: Bool = false, before limit: Date? = nil) async throws {
        let root = messages ? "messages" : "threads"
        // Par paquets : une minute de quota ne suffirait pas à une grosse sélection.
        for start in stride(from: 0, to: ids.count, by: 100) {
            let batch = Array(ids[start..<min(start + 100, ids.count)])
            try await paced(20 * batch.count) {
                _ = try await pool(batch, 8) { id in
                    try Self.check(limit)
                    do { _ = try await transport.send(GmailRequest(.post, root, id, move.rawValue)) }
                    // Effacé ailleurs entre-temps, il n'a plus à bouger, et ne retient pas les autres.
                    catch let error as GmailError where error.status == 404 {}
                }
            }
        }
    }

    /* --- Écrire --- */

    struct Sent: Decodable, Sendable { var id: String; var threadId: String }

    func send(_ input: Outgoing, files: [LocalFile]) async throws -> Sent {
        guard !(input.to + input.cc + input.bcc).isEmpty else { throw GmailError(status: 400, message: "Ajoute au moins un destinataire.") }
        return try await paced(160) {
            var envelope = try await compose(input, files)
            if let draft = input.draftId {
                envelope.kind = .sendDraft(draft)
                return try await fetch(GmailRequest(.post, "drafts", "send").with(envelope))
            }
            return try await fetch(GmailRequest(.post, "messages", "send").with(envelope))
        }
    }

    func saveDraft(_ input: Outgoing, files: [LocalFile], id: String?) async throws -> String {
        struct Saved: Decodable { var id: String }
        return try await paced(20) {
            var envelope = try await compose(input, files)
            envelope.kind = .draft
            let request = id.map { GmailRequest(.put, "drafts", $0) } ?? GmailRequest(.post, "drafts")
            return try await fetch(Saved.self, request.with(envelope)).id
        }
    }
    func deleteDraft(_ id: String) async throws { try await paced(10) { _ = try await transport.send(GmailRequest(.delete, "drafts", id)) } }

    private struct RawDraft: Decodable, Sendable { var id: String; var message: RawMessage }
    func draft(_ id: String) async throws -> Draft { try await paced(60) { try await whole(draft: id) } }
    private func whole(draft id: String) async throws -> Draft {
        let raw = try await fetch(RawDraft.self, GmailRequest(.get, "drafts", id, query: [("format", "full")]))
        return Draft(id: raw.id, message: Parse.message(raw.message))
    }
    /// Les numéros de tous les brouillons, sans en lire un seul : une demande en donne cinq cents.
    func draftIds() async throws -> [String] {
        struct List: Decodable { struct Ref: Decodable { var id: String }; var drafts: [Ref]?; var nextPageToken: String? }
        var (found, next): ([String], String?) = ([], nil)
        repeat {
            let token = next
            let list = try await paced(5) { try await fetch(List.self, GmailRequest(.get, "drafts", query: [("maxResults", "500"), ("pageToken", token)])) }
            found += (list.drafts ?? []).map(\.id)
            next = list.nextPageToken
        } while next != nil
        return found
    }
    /// Une page de brouillons, texte compris : les lire en entier ne demande rien de plus à Gmail. `known` : les versions déjà lues, qu'on ne redemande pas.
    func drafts(page: String?, known: [String: Draft] = [:]) async throws -> (drafts: [Draft], next: String?) {
        struct Ref: Decodable, Sendable { struct Version: Decodable, Sendable { var id: String }; var id: String; var message: Version? }
        struct List: Decodable { var drafts: [Ref]?; var nextPageToken: String? }
        let list = try await paced(5, .reading) { try await fetch(List.self, GmailRequest(.get, "drafts", query: [("maxResults", "20"), ("pageToken", page)])) }
        let refs = list.drafts ?? [], had = refs.compactMap { $0.message.flatMap { known[$0.id] } }, seen = Set(had.map(\.id))
        let found = try await each(refs.map(\.id).filter { !seen.contains($0) }, cost: 20, .reading) { try await whole(draft: $0) }
        return ((had + found).sorted { $0.message.meta.date > $1.message.meta.date }, list.nextPageToken)
    }

    private func compose(_ input: Outgoing, _ files: [LocalFile]) async throws -> GmailRequest.Envelope {
        async let origin = input.replyToId == nil ? nil : Parse.message(rawMessage(input.replyToId!))
        async let forward = input.forwardId == nil ? nil : Parse.message(rawMessage(input.forwardId!))
        async let current = unsent(input.draftId)
        async let senders = sendAs()
        let (answered, forwarded, draft) = try await (origin, forward, current)
        // Les images du message transmis ou cité repartent avec lui. Trop lourdes, celles d'une citation n'empêchent pas la réponse de partir.
        var room = 5_000_000
        let quoted = input.quote ? (answered?.attachments ?? []).filter { file in
            guard file.isShown(in: answered?.html), file.size <= room else { return false }
            room -= file.size
            return true
        } : []
        let pictures = quoted + (draft?.attachments ?? []).filter { $0.isShown(in: input.below) }
        let carried = try await pool((forwarded?.attachments ?? []) + pictures, 4) { file in
            Compose.Carried(file: LocalFile(name: file.name, mime: file.mime, data: try await attachment(file)), cid: file.inline ? file.cid : nil)
        }
        let list = try await senders
        return Compose.build(input, files: files, sender: list.sending(from: input.from), fallbackName: transport.fallbackName,
                             origin: answered, forward: forwarded, draft: draft, carried: carried)
    }
    /// Le brouillon tel que Gmail le garde, avant qu'il soit remplacé ou envoyé. `nil` : il n'y est plus.
    private func unsent(_ id: String?) async throws -> Message? {
        guard let id else { return nil }
        do { return Parse.message(try await fetch(RawDraft.self, GmailRequest(.get, "drafts", id, query: [("format", "full")])).message) }
        catch let error as GmailError where error.status == 404 { return nil }
    }

    /* --- Réglages --- */

    private struct LabelBody: Encodable { var name: String; var color: LabelColor?; var labelListVisibility: String?; var messageListVisibility: String? }
    func createLabel(_ name: String, _ color: LabelColor?) async throws -> MailLabel {
        try await paced(5) {
            let raw = try await fetch(RawLabel.self, GmailRequest(.post, "labels").with(LabelBody(name: name, color: color, labelListVisibility: "labelShow", messageListVisibility: "show")))
            return MailLabel(id: raw.id, name: raw.name, isUser: true, color: raw.color ?? color)
        }
    }
    func updateLabel(_ id: String, _ name: String, _ color: LabelColor?) async throws {
        try await paced(5) { _ = try await transport.send(GmailRequest(.patch, "labels", id).with(LabelBody(name: name, color: color))) }
    }
    func deleteLabel(_ id: String) async throws { try await paced(5) { _ = try await transport.send(GmailRequest(.delete, "labels", id)) } }

    func settings() async throws -> MailSettings {
        struct Away: Decodable {
            var enableAutoReply: Bool?, responseSubject: String?, responseBodyPlainText: String?, responseBodyHtml: String?
            var restrictToContacts: Bool?, startTime: String?, endTime: String?
        }
        return try await paced(10) {
            async let away = fetch(Away.self, GmailRequest(.get, "settings", "vacation"))
            struct Forwards: Decodable { struct One: Decodable { var forwardingEmail: String; var verificationStatus: String? }; var forwardingAddresses: [One]? }
            // Ni une règle illisible, ni un transfert indisponible ne doivent empêcher d'ouvrir les réglages.
            async let rules = Result { () async throws -> [FilterRule] in try await fetch(Filters.self, GmailRequest(.get, "settings", "filters")).filter ?? [] }
            async let forwards = try? fetch(Forwards.self, GmailRequest(.get, "settings", "forwardingAddresses"))
            async let senders = sendAs()
            let raw = try await away
            var vacation = Vacation()
            vacation.enableAutoReply = raw.enableAutoReply ?? false
            vacation.responseSubject = raw.responseSubject ?? ""
            vacation.responseBodyPlainText = raw.responseBodyPlainText ?? Reader.plain(html: raw.responseBodyHtml ?? "")
            vacation.restrictToContacts = raw.restrictToContacts ?? false
            (vacation.startTime, vacation.endTime) = (raw.startTime, raw.endTime)
            var settings = MailSettings(vacation: vacation, sendAs: try await senders, filters: [], forwards: await forwards?.forwardingAddresses?.filter { $0.verificationStatus == "accepted" }.map(\.forwardingEmail) ?? [])
            switch await rules { case .success(let list): settings.filters = list; case .failure(let error): settings.rulesFailure = error }
            return settings
        }
    }
    private struct Filters: Decodable { var filter: [FilterRule]? }
    func filters() async throws -> [FilterRule] { try await paced(5) { try await fetch(Filters.self, GmailRequest(.get, "settings", "filters")).filter ?? [] } }
    func saveVacation(_ vacation: Vacation) async throws {
        try await paced(5) { _ = try await transport.send(GmailRequest(.put, "settings", "vacation").with(vacation)) }
    }
    func saveSignature(_ email: String, _ html: String) async throws {
        try await paced(5) { _ = try await transport.send(GmailRequest(.patch, "settings", "sendAs", email).with(["signature": html])) }
    }
    func createFilter(_ criteria: FilterCriteria, _ action: FilterAction) async throws -> FilterRule {
        struct Rule: Encodable { var criteria: FilterCriteria; var action: FilterAction }
        return try await paced(5) { try await fetch(FilterRule.self, GmailRequest(.post, "settings", "filters").with(Rule(criteria: criteria, action: action))) }
    }
    func deleteFilter(_ id: String) async throws { try await paced(5) { _ = try await transport.send(GmailRequest(.delete, "settings", "filters", id)) } }
}
