import Foundation

private let doublePunctuation = Pattern(" ([?!:;»])")
private let betweenTags = Pattern(">[^<]+<")
private let tokens = Pattern(#"-?\w+:"[^"]*"|-?\w+:\S+|-?"[^"]*"|[^\s]+"#)
private let fieldTerm = Pattern(#"^(\w+):(.+)$"#)
private let group = Pattern(#"(-?)\{([^}]*)\}"#)
private let brackets = Pattern(#"(?:(from|to|cc|subject):)?\(([^()]*)\)"#, [.caseInsensitive])
private let elsewhere = Pattern(#"\bin:(anywhere|spam|trash)\b"#)
private let age = Pattern(#"^(\d+)([dmy])$"#)
private let weight = Pattern(#"^(\d+)([km]?)b?$"#)
private let silent = Pattern("notification|billets|repondre|bonjour@|coucou@|^stop@")
private let spaces = Pattern(#"\s+"#)

/// Espaces insécables avant la ponctuation double, comme dans un texte français soigné.
private func french(_ text: String) -> String {
    doublePunctuation.replace(text, "\u{a0}$1").replacingOccurrences(of: "« ", with: "«\u{a0}")
}
private func fold(_ text: String) -> String { text.replacingOccurrences(of: "\u{a0}", with: " ").folded }
private func snippetOf(_ text: String) -> String { String(spaces.replace(text, " ").trimmed.prefix(180)) }

private extension RawMessage {
    var flat: [RawPart] {
        func walk(_ part: RawPart) -> [RawPart] { part.parts?.isEmpty == false ? part.parts!.flatMap(walk) : [part] }
        return payload.map(walk) ?? []
    }
    func has(_ label: String) -> Bool { labelIds?.contains(label) ?? false }
    var date: Double { Double(internalDate ?? "") ?? 0 }
}

/// Une fausse boîte Gmail en mémoire. Elle répond avec les mêmes formes que l'API réelle, sans réseau.
actor DemoServer: GmailTransport {
    nonisolated let isDemo = true
    nonisolated let fallbackName = "Camille Roche"

    private let seed: Seed
    private let latency: Double
    private let answerAfter: Double
    var messages: [RawMessage] = []
    private var files: [String: Data] = [:]
    /// Brouillon → message, dans l'ordre de création.
    private var drafts: [(id: String, message: String)] = []
    private var labels: [RawLabel] = []
    private var filters: [FilterRule] = []
    private var vacation = Vacation()
    private var sendAs: [SendAs] = []
    private var history: [(id: Int, thread: String)] = []
    private var historyId = 1000
    private var nextId = 1
    private var replies = 0
    private var example = 0
    private var codeExample = 0

    /// `latency` : durée d'une lecture. Un vrai réseau n'est jamais instantané, les états de chargement restent honnêtes.
    init(latency: Double = 0.07, answerAfter: Double = 7, presentation: Bool = false) {
        seed = Seed.load(presentation: presentation)
        (self.latency, self.answerAfter) = (latency, answerAfter)
        let me = seed.me
        sendAs = [SendAs(sendAsEmail: me.email, displayName: me.name, signature: "<b>Camille Roche</b><br>Atelier Roche, design et web", isPrimary: true, isDefault: true),
                  SendAs(sendAsEmail: "bonjour@atelier-roche.example", displayName: me.name, signature: "", isPrimary: false, isDefault: false)]
        filters = [FilterRule(id: "filtre_1", criteria: FilterCriteria(from: "billets@railia.example"), action: FilterAction(addLabelIds: ["Label_4"]))]
        labels = seed.labels.map { RawLabel(id: $0.id, name: $0.name, type: "user", color: $0.color) }
            + ["INBOX", "SPAM", "TRASH", "STARRED", "SENT", "DRAFT", "IMPORTANT", "UNREAD"].map { RawLabel(id: $0, name: $0, type: "system") }
        let now = Date()
        var number = 0
        var contents: [String: Data] = [:]
        func make(_ mail: Seed.Mail, _ subject: String, _ thread: String?, _ labels: [String], _ previous: [RawMessage]) -> RawMessage {
            let (message, kept) = Self.write(mail, subject: subject, me: me, thread: thread, labels: labels, previous: previous, number: &number, now: now)
            contents.merge(kept) { $1 }
            return message
        }
        for thread in seed.threads {
            var done: [RawMessage] = []
            let shared = (thread.labels ?? []).filter { $0 != "STARRED" }
            for mail in thread.messages { done.append(make(mail, thread.subject, done.first?.id, shared, done)) }
            messages += done
        }
        for draft in seed.drafts {
            var message = make(Seed.Mail(from: me, to: draft.to, ago: draft.ago, text: draft.text), draft.subject, nil, [], [])
            message.labelIds = ["DRAFT"]
            messages.append(message)
            drafts.append(("r\(message.id)", message.id))
        }
        (nextId, files) = (number + 1, contents)
    }

    /* --- Fabriquer un message --- */

    private static func identifier(_ number: Int) -> String { String(0x19a0000000 + number, radix: 16) }
    private func newId() -> String { defer { nextId += 1 }; return Self.identifier(nextId) }

    /// Une page qui ressemble à un document : un titre, des lignes de texte, un tableau.
    private static func pdf(_ line: String) -> Data {
        func safe(_ text: some StringProtocol) -> String { text.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "(", with: "\\(").replacingOccurrences(of: ")", with: "\\)") }
        func bar(_ x: Int, _ y: Int, _ width: Int, _ height: Int, _ tint: String) -> String { "\(tint) rg \(x) \(y) \(width) \(height) re f" }
        let cut = line.range(of: " - ") ?? line.range(of: ", "), title = cut.map { line[..<$0.lowerBound] } ?? line[...], rest = cut.map { line[$0.upperBound...] } ?? ""
        let (ink, soft, blue) = ("0.12 0.14 0.24", "0.84 0.86 0.91", "0.16 0.24 0.53")
        // Toujours la même page pour le même document.
        let seed = line.utf8.reduce(7) { ($0 * 31 + Int($1)) % 9973 }
        var drawn = [bar(60, 752, 54, 10, blue), "\(ink) rg BT /F1 \(min(38, 860 / max(1, title.count))) Tf 60 696 Td (\(safe(title))) Tj ET", "0.42 0.45 0.55 rg BT /F1 19 Tf 60 664 Td (\(safe(rest))) Tj ET"]
        for row in 0..<7 { drawn.append(bar(60, 616 - row * 22 - (row > 3 ? 18 : 0), row == 3 || row == 6 ? 250 : 400 + (seed >> row) % 76, 9, soft)) }
        drawn.append(bar(60, 402, 475, 26, "0.92 0.93 0.97"))
        for row in 0..<4 { drawn += [bar(74, 374 - row * 34, 120 + (seed >> (row + 3)) % 120, 9, soft), bar(455, 374 - row * 34, 66, 9, soft)] }
        drawn += [bar(330, 226, 205, 34, blue), bar(346, 239, 70, 9, "1 1 1"), bar(455, 239, 66, 9, "1 1 1")]
        let stream = drawn.joined(separator: "\n")
        let out = "%PDF-1.4\n1 0 obj<</Type/Catalog/Pages 2 0 R>>endobj\n2 0 obj<</Type/Pages/Kids[3 0 R]/Count 1>>endobj\n3 0 obj<</Type/Page/Parent 2 0 R/MediaBox[0 0 595 842]/Contents 4 0 R/Resources<</Font<</F1 5 0 R>>>>>>endobj\n4 0 obj<</Length \(stream.count)>>stream\n\(stream)\nendstream endobj\n5 0 obj<</Type/Font/Subtype/Type1/BaseFont/Helvetica-Bold/Encoding/WinAnsiEncoding>>endobj\ntrailer<</Root 1 0 R>>"
        return out.data(using: .isoLatin1, allowLossyConversion: true) ?? Data()
    }

    private static func quoted(_ message: RawMessage) -> String {
        func body(_ type: String) -> String? { message.flat.first { $0.mimeType == type && ($0.filename ?? "").isEmpty }?.body?.data.flatMap(Data.init(base64url:)).map { String(decoding: $0, as: UTF8.self) } }
        let from = message.payload?.headers?.first { $0.name == "From" }?.value ?? ""
        let line = "Le \(Dates.quoted(Date(timeIntervalSince1970: message.date / 1000))), \(from) a écrit :"
        return "<div class=\"gmail_quote\"><div dir=\"ltr\" class=\"gmail_attr\">\(escapeHtml(line))<br></div><blockquote class=\"gmail_quote\">\(body("text/html") ?? Markdown.html(body("text/plain") ?? ""))</blockquote></div>"
    }

    private static func write(_ mail: Seed.Mail, subject: String, me: Address, thread: String?, labels: [String], previous: [RawMessage],
                              number: inout Int, now: Date) -> (RawMessage, [String: Data]) {
        number += 1
        let id = identifier(number)
        let text = french(mail.text)
        var kept: [String: Data] = [:]
        var parts = [RawPart(mimeType: "text/plain", filename: "", body: RawBody(data: Data(text.utf8).base64url))]
        if let emoji = mail.emoji {
            parts.append(RawPart(mimeType: Parse.reactionType, filename: "", body: RawBody(data: Data("{\"version\":1,\"emoji\":\"\(emoji)\"}".utf8).base64url)))
        }
        if var html = mail.html {
            for match in betweenTags.matches(html).reversed() { html.replaceSubrange(match.range, with: french(match[0])) }
            parts.append(RawPart(mimeType: "text/html", filename: "", body: RawBody(data: Data(html.utf8).base64url)))
        }
        // Comme un vrai logiciel de messagerie : une réponse traîne tout ce qui la précède.
        if mail.html == nil, mail.emoji == nil, let last = previous.last(where: { message in !message.flat.contains { $0.mimeType == Parse.reactionType } }) {
            parts.append(RawPart(mimeType: "text/html", filename: "", body: RawBody(data: Data("<div dir=\"ltr\">\(Markdown.html(text))</div><br>\(quoted(last))".utf8).base64url)))
        }
        for file in mail.files ?? [] {
            number += 1
            let content = file.file.map(Seed.data) ?? pdf(file.pdf ?? "")
            kept["att_\(number)"] = content
            var headers = [RawHeader(name: "Content-Disposition", value: "\(file.cid == nil ? "attachment" : "inline"); filename=\"\(file.name)\"")]
            if let cid = file.cid { headers.append(RawHeader(name: "Content-ID", value: "<\(cid)>")) }
            parts.append(RawPart(mimeType: file.mime, filename: file.name, headers: headers, body: RawBody(size: content.count, attachmentId: "att_\(number)")))
        }
        let from = mail.from ?? me
        let title = french(subject)
        var headers = [
            RawHeader(name: "From", value: formatAddress(from)), RawHeader(name: "To", value: (mail.to ?? [me]).map(formatAddress).joined(separator: ", ")),
            RawHeader(name: "Cc", value: (mail.cc ?? []).map(formatAddress).joined(separator: ", ")),
            RawHeader(name: "Subject", value: previous.isEmpty ? title : "Re: \(title)"), RawHeader(name: "Message-ID", value: "<\(id)@pli.demo>"),
        ]
        let target = mail.reactionTo.map { previous[$0] } ?? previous.last
        if let target { headers.append(RawHeader(name: "In-Reply-To", value: "<\(target.id)@pli.demo>")) }
        headers += (mail.headers ?? [:]).map { RawHeader(name: $0.key, value: $0.value) }
        let all = labels + (mail.labels ?? [])
        return (RawMessage(
            id: id, threadId: thread ?? id, labelIds: from.email == me.email ? all.filter { $0 != "INBOX" } + ["SENT"] : all, snippet: snippetOf(text),
            internalDate: String(Int((now.timeIntervalSince1970 - mail.ago * 60) * 1000)), payload: RawPart(mimeType: "multipart/mixed", headers: headers, parts: parts)), kept)
    }

    private func receive(_ envelope: GmailRequest.Envelope, _ labels: [String]) -> RawMessage {
        var payload = MimeReader.read(envelope.raw) { content in
            let id = "att_\(nextId)"
            nextId += 1
            files[id] = content
            return id
        }
        let id = newId()
        payload.headers?.append(RawHeader(name: "Message-ID", value: "<\(id)@pli.demo>"))
        var message = RawMessage(id: id, threadId: envelope.threadId ?? id, labelIds: labels, internalDate: String(Int(Date().timeIntervalSince1970 * 1000)), payload: payload)
        // Comme Gmail : l'aperçu vient de la version mise en forme, sans les signes de la saisie.
        let html = content(message, "text/html")
        message.snippet = snippetOf(html.isEmpty ? text(message) : Reader.plain(html: html))
        messages.append(message)
        return message
    }

    /// Les exemples sont déjà tous ici. La présentation peut les préparer d’un coup,
    /// sans rejouer la latence de Gmail à chaque clic.
    func examples() -> (messages: [Message], files: [String: Data]) {
        (messages.filter { !$0.has("DRAFT") }.map(Parse.message), files)
    }

    /// Le présentateur choisit le moment où un nouvel e-mail arrive. Un nouveau sujet
    /// de la même personne rejoint sa discussion, comme dans la vraie boîte.
    func receiveExample() {
        let examples = [
            ("Karim Benali", "Mise en ligne", "On vient de valider la page d’accueil ! Tu peux me montrer la version mobile avant 16 h ?"),
            ("Léa Marchand", "Trajet vers le lac", "J’ai trouvé deux places dans le train de 8 h 12. Est-ce que ça te va ?"),
            ("Sofia Nunes", "Photos de l’atelier", "Le photographe passe jeudi. Tu préfères des photos sur fond blanc ou dans l’atelier ?")
        ]
        let (name, subject, text) = examples[example % examples.count]
        guard let sender = seed.threads.lazy.flatMap(\.messages).compactMap(\.from).first(where: { $0.name == name }) else { return }
        example += 1
        let mail = Seed.Mail(from: sender, ago: 0, text: text)
        let (message, _) = Self.write(mail, subject: subject, me: seed.me, thread: nil,
                                      labels: ["INBOX", "UNREAD"], previous: [], number: &nextId, now: Date())
        deliverIncoming(message)
    }

    /// Échange fictif déclenché depuis le menu de la démo, sans requête réseau.
    func receiveCodeExample() {
        // Faire essayer les trois formats depuis la même commande de présentation.
        let code: String
        switch codeExample % 3 {
        case 0: code = "R\(Int.random(in: 2...9))K\(Int.random(in: 2...9))P"
        case 1: code = "pL7t-Q\(Int.random(in: 2...9))sN-\(Int.random(in: 1000...9999))-kV4z"
        default: code = String(format: "%06d", Int.random(in: 0...999999))
        }
        codeExample += 1
        let sender = Address(name: "Studio Atlas", email: "connexion@studio-atlas.example")
        let mail = Seed.Mail(from: sender, ago: 0, text: """
        Bonjour Camille,

        Ton code de connexion est \(code). Il est valable 10 minutes.

        Si tu n’es pas à l’origine de cette demande, ignore ce message.
        """)
        let (message, _) = Self.write(mail, subject: "Ton code de connexion", me: seed.me, thread: nil,
                                      labels: ["INBOX", "UNREAD"], previous: [], number: &nextId, now: Date())
        deliverIncoming(message)
    }

    /// Le correspondant répond quelques secondes plus tard, pour voir arriver un message.
    private func answerLater(_ sent: RawMessage) {
        guard let person = Parse.addresses(sent.header("To")).first, person.email != seed.me.email, !silent.test(person.email),
            !sent.flat.contains(where: { $0.mimeType == Parse.reactionType }) else { return }
        Task { [weak self, answerAfter] in
            try? await Task.sleep(for: .seconds(answerAfter))
            await self?.answer(sent, person)
        }
    }
    private func answer(_ sent: RawMessage, _ person: Address) {
        let known = messages.lazy.flatMap { Parse.addresses($0.header("From")) }.first { $0.email == person.email && !$0.name.isEmpty }
        let text = seed.replies[replies % seed.replies.count]
        replies += 1
        let thread = messages.filter { $0.threadId == sent.threadId }
        // On répond à l'adresse d'où c'est parti.
        let me = Parse.addresses(sent.header("From")).first ?? seed.me
        let (message, _) = Self.write(Seed.Mail(from: known ?? person, to: [me], ago: 0, text: text), subject: stripSubjectPrefix(sent.header("Subject")), me: seed.me,
                                      thread: sent.threadId, labels: ["INBOX", "UNREAD"], previous: thread, number: &nextId, now: Date())
        deliverIncoming(message)
    }

    /// La même recherche sert à compter les anciens e-mails et à ranger les nouveaux.
    /// Chaque règle voit le message à son arrivée, avant les actions des autres règles.
    private func deliverIncoming(_ message: RawMessage) {
        nextId += 1
        var assigned = message.labelIds ?? []
        for rule in filters {
            guard let query = rule.criteria.search, matches(message, query: query) else { continue }
            let add = rule.action.addLabelIds ?? []
            let remove = rule.action.removeLabelIds ?? []
            assigned.removeAll { remove.contains($0) }
            if add.contains(where: { $0.hasPrefix("CATEGORY_") }) { assigned.removeAll { $0.hasPrefix("CATEGORY_") } }
            assigned += add.filter { id in labels.contains { $0.id == id } || id.hasPrefix("CATEGORY_") }
        }
        if assigned.contains("TRASH") { assigned.removeAll { $0 == "INBOX" } }
        var delivered = message
        delivered.labelIds = assigned.unique
        messages.append(delivered)
        touch(delivered.threadId)
    }

    /* --- Recherche : le sous-ensemble utile de la syntaxe Gmail --- */

    private func text(_ message: RawMessage) -> String { content(message, "text/plain") }
    private func content(_ message: RawMessage, _ type: String) -> String {
        message.flat.first { $0.mimeType == type }?.body?.data.flatMap(Data.init(base64url:)).map { String(decoding: $0, as: UTF8.self) } ?? ""
    }

    private func matches(_ message: RawMessage, term raw: String) -> Bool {
        if raw.hasPrefix("-"), raw.count > 1 { return !matches(message, term: String(raw.dropFirst())) }
        let match = fieldTerm.first(raw)
        let field = match?[1].lowercased()
        let typed = fold((match?[2] ?? raw).trimmingCharacters(in: CharacterSet(charactersIn: "\"")))
        let value = typed == "me" && (field == "from" || field == "to") ? seed.me.email : typed
        func head(_ name: String) -> String { fold(message.header(name)) }
        func since() -> Double {
            guard let found = age.first(value), let count = Double(found[1]) else { return .nan }
            return (Date().timeIntervalSince1970 - count * ["d": 1, "m": 30, "y": 365][found[2]]! * 86_400) * 1000
        }
        func bytes() -> Double {
            guard let found = weight.first(value), let count = Double(found[1]) else { return .nan }
            return count * (["k": 1024, "m": 1_048_576][found[2]] ?? 1)
        }
        var size: Double { Double(message.flat.reduce(0) { $0 + ($1.body?.size ?? $1.body?.data?.count ?? 0) }) }
        switch field {
        case "from": return head("From").contains(value)
        case "cc": return head("Cc").contains(value)
        case "after": return message.date >= (Double(value) ?? .infinity) * 1000
        case "before": return message.date < (Double(value) ?? -.infinity) * 1000
        case "category": return message.has("CATEGORY_\(value.uppercased())")
        case "to": return "\(head("To")) \(head("Cc"))".contains(value)
        case "subject": return head("Subject").contains(value)
        case "in": return value == "anywhere" || message.has(value == "drafts" ? "DRAFT" : value.uppercased())
        case "is": return value == "read" ? !message.has("UNREAD") : message.has(value.uppercased())
        case "has": return message.flat.contains { $0.filename?.isEmpty == false }
        case "newer_than": return message.date >= since()
        case "older_than": return message.date < since()
        case "larger": return size > bytes()
        case "smaller": return size < bytes()
        case "filename": return message.flat.contains { fold($0.filename ?? "").contains(value) }
        case "label": return (message.labelIds ?? []).contains { id in fold(String(Criteria.term(label: labels.first { $0.id == id }?.name ?? id).dropFirst(6))) == value }
        default: return [head("From"), head("To"), head("Subject"), fold(text(message))].contains { $0.contains(value) }
        }
    }

    private func matches(_ message: RawMessage, query: String) -> Bool {
        func terms(_ text: String) -> [String] { tokens.matches(text).map { $0[0] } }
        // « from:(Léa OR Karim) » devient « {from:Léa from:Karim} ».
        // Sans répéter le champ, un nom cité dans le texte suffirait à déclencher la règle.
        let query = brackets.matches(query).reversed().reduce(into: query) { text, found in
            let field = found[1].isEmpty ? "" : found[1] + ":"
            let words = terms(found[2].replacingOccurrences(of: "|", with: " OR "))
            let joined = words.filter { $0 != "OR" }.map { field + $0 }.joined(separator: " ")
            text.replaceSubrange(found.range, with: words.contains("OR") ? "{\(joined)}" : joined)
        }
        return terms(group.replace(query, " ")).allSatisfy { matches(message, term: $0) }
            && group.matches(query).allSatisfy { found in terms(found[2]).contains { matches(message, term: $0) } != (found[1] == "-") }
    }

    /* --- Répondre comme l'API --- */

    private static let missing = GmailError(status: 404, message: "Requested entity was not found.")

    func touch(_ thread: String) { historyId += 1; history.append((historyId, thread)) }
    /// Comme chez Gmail, le numéro de version d'un fil change à chaque modification.
    private func version(_ thread: String) -> String {
        "\(history.last { $0.thread == thread }?.id ?? 1).\(messages.last { $0.threadId == thread }?.id ?? "0")"
    }

    private func relabel(_ ids: Set<String>, add: [String], remove: [String]) throws {
        guard !ids.isEmpty else { throw Self.missing }
        for i in messages.indices where ids.contains(messages[i].id) {
            messages[i].labelIds = ((messages[i].labelIds ?? []) + add).unique.filter { !remove.contains($0) }
            touch(messages[i].threadId)
        }
    }

    private struct Changes: Decodable { var ids: [String]?; var addLabelIds: [String]?; var removeLabelIds: [String]? }
    private func json(_ value: some Encodable) throws -> Data { try JSONEncoder().encode(value) }
    private func read<T: Decodable>(_ type: T.Type, _ request: GmailRequest) throws -> T { try JSONDecoder().decode(type, from: request.body ?? Data("{}".utf8)) }

    func send(_ request: GmailRequest) async throws -> Data {
        if latency > 0 { try await Task.sleep(for: .seconds(request.method == .get ? Double.random(in: 0.6...1.4) * latency : 2.5 * latency)) }
        let path = request.path
        let id = path.count > 1 ? path[1] : nil
        switch path[0] {
        case "profile": return try json(["emailAddress": seed.me.email, "historyId": String(historyId)])
        case "history":
            struct Ref: Encodable { var threadId: String }
            struct Entry: Encodable { var messages: [Ref] }
            struct Page: Encodable { var historyId: String; var history: [Entry] }
            let since = Int(request.first("startHistoryId") ?? "") ?? 0
            return try json(Page(historyId: String(historyId), history: history.filter { $0.id > since }.map { Entry(messages: [Ref(threadId: $0.thread)]) }))
        case "threads", "messages": return try id == nil ? list(request) : mail(request, id!)
        case "drafts": return try draft(request, id)
        case "labels": return try label(request, id)
        case "settings": return try setting(request, id ?? "")
        default: throw Self.missing
        }
    }

    private func page<T>(_ all: [T], _ request: GmailRequest) -> (items: [T], next: String?) {
        let start = min(Int(request.first("pageToken") ?? "") ?? 0, all.count)
        let end = min(start + (Int(request.first("maxResults") ?? "") ?? 100), all.count)
        return (Array(all[start..<end]), end < all.count ? String(end) : nil)
    }

    private func list(_ request: GmailRequest) throws -> Data {
        struct Ref: Encodable { var id: String; var threadId: String }
        struct Out: Encodable { var threads: [ThreadRef]?; var messages: [Ref]?; var nextPageToken: String? }
        let query = request.first("q") ?? ""
        let label = request.first("labelIds")
        let everywhere = request.first("includeSpamTrash") != nil || elsewhere.test(query)
        let hits = messages.filter { message in
            (everywhere || !(message.has("SPAM") || message.has("TRASH"))) && (label.map(message.has) ?? true) && matches(message, query: query)
        }.sorted { $0.date > $1.date }
        if request.path[0] == "messages" {
            let (items, next) = page(hits, request)
            // Quand rien ne répond aux champs demandés, Gmail renvoie une page vide (204), pas un objet vide.
            if items.isEmpty, request.query.contains(where: { $0.0 == "fields" }) { return Data() }
            return try json(Out(messages: items.map { Ref(id: $0.id, threadId: $0.threadId) }, nextPageToken: next))
        }
        let (ids, next) = page(hits.map(\.threadId).unique, request)
        return try json(Out(threads: ids.map { ThreadRef(id: $0, historyId: version($0)) }, nextPageToken: next))
    }

    private func mail(_ request: GmailRequest, _ id: String) throws -> Data {
        if id == "send" { return try deliver(request) }
        if id == "batchModify" {
            let changes = try read(Changes.self, request)
            try relabel(Set(changes.ids ?? []), add: changes.addLabelIds ?? [], remove: changes.removeLabelIds ?? [])
            return Data()
        }
        if id == "batchDelete" {
            let ids = Set(try read(Changes.self, request).ids ?? [])
            let gone = messages.filter { ids.contains($0.id) }
            messages.removeAll { ids.contains($0.id) }
            gone.map(\.threadId).unique.forEach(touch)
            return Data()
        }
        let threads = request.path[0] == "threads"
        let target = messages.filter { threads ? $0.threadId == id : $0.id == id }
        guard !target.isEmpty else { throw Self.missing }
        let ids = Set(target.map(\.id))
        if request.method == .delete {
            messages.removeAll { ids.contains($0.id) }
            target.map(\.threadId).unique.forEach(touch)
            return Data()
        }
        switch request.path.count > 2 ? request.path[2] : "" {
        case "attachments":
            guard let file = files[request.path[3]] else { throw Self.missing }
            return try json(["data": file.base64url])
        case "modify":
            let changes = try read(Changes.self, request)
            try relabel(ids, add: changes.addLabelIds ?? [], remove: changes.removeLabelIds ?? [])
            return Data()
        case "trash": try relabel(ids, add: ["TRASH"], remove: ["INBOX"]); return Data()
        case "untrash": try relabel(ids, add: [], remove: ["TRASH"]); return Data()
        default:
            let out = request.first("format") == "metadata" ? target.map(Self.strip) : target
            return threads ? try json(RawThread(id: id, historyId: version(id), messages: out)) : try json(out[0])
        }
    }
    private static func strip(_ message: RawMessage) -> RawMessage {
        var out = message
        out.payload = RawPart(headers: message.payload?.headers)
        return out
    }

    private func deliver(_ request: GmailRequest) throws -> Data {
        guard let envelope = request.envelope else { throw Self.missing }
        let sent = receive(envelope, ["SENT"])
        touch(sent.threadId)
        answerLater(sent)
        return try json(["id": sent.id, "threadId": sent.threadId])
    }

    private func draft(_ request: GmailRequest, _ id: String?) throws -> Data {
        struct Ref: Encodable { var id: String; var message: RawMessage? }
        if case .sendDraft(let draft)? = request.envelope?.kind {
            guard let index = drafts.firstIndex(where: { $0.id == draft }) else { throw Self.missing }
            let old = drafts.remove(at: index).message
            messages.removeAll { $0.id == old }
            return try deliver(request)
        }
        guard let id else {
            if let envelope = request.envelope {
                let message = receive(envelope, ["DRAFT"])
                drafts.append(("r\(message.id)", message.id))
                return try json(Ref(id: "r\(message.id)"))
            }
            // Comme Gmail : la version de chaque brouillon, sans son contenu.
            struct Item: Encodable { struct Version: Encodable { var id: String }; var id: String; var message: Version }
            struct Out: Encodable { var drafts: [Item]; var nextPageToken: String? }
            let (items, next) = page(drafts.reversed(), request)
            return try json(Out(drafts: items.map { Item(id: $0.id, message: .init(id: $0.message)) }, nextPageToken: next))
        }
        guard let index = drafts.firstIndex(where: { $0.id == id }) else { throw Self.missing }
        let old = drafts[index].message
        switch request.method {
        case .put:
            guard let envelope = request.envelope else { throw Self.missing }
            messages.removeAll { $0.id == old }
            drafts[index].message = receive(envelope, ["DRAFT"]).id
            return try json(Ref(id: id))
        case .delete:
            drafts.remove(at: index)
            messages.removeAll { $0.id == old }
            return Data()
        default: return try json(Ref(id: id, message: messages.first { $0.id == old }))
        }
    }

    private func label(_ request: GmailRequest, _ id: String?) throws -> Data {
        struct Body: Decodable { var name: String?; var color: LabelColor? }
        guard let id else {
            if request.method == .get { return try json(["labels": labels]) }
            let body = try read(Body.self, request)
            let name = body.name ?? ""
            guard !labels.contains(where: { fold($0.name) == fold(name) }) else { throw GmailError(status: 409, message: "Label name exists or conflicts") }
            let label = RawLabel(id: "Label_\(100 + nextId)", name: name, type: "user", color: body.color)
            nextId += 1
            labels.append(label)
            return try json(label)
        }
        guard let index = labels.firstIndex(where: { $0.id == id }) else { throw Self.missing }
        if request.method == .delete {
            labels.remove(at: index)
            for i in messages.indices { messages[i].labelIds?.removeAll { $0 == id } }
            return Data()
        }
        if request.method == .patch {
            let body = try read(Body.self, request)
            if let name = body.name, labels.contains(where: { $0.id != id && fold($0.name) == fold(name) }) { throw GmailError(status: 409, message: "Label name exists or conflicts") }
            labels[index].name = body.name ?? labels[index].name
            labels[index].color = body.color ?? labels[index].color
        }
        var out = labels[index]
        let all = messages.filter { $0.has(id) }
        out.messagesTotal = all.count
        out.threadsUnread = Set(all.filter { $0.has("UNREAD") }.map(\.threadId)).count
        return try json(out)
    }

    private func setting(_ request: GmailRequest, _ name: String) throws -> Data {
        let target = request.path.count > 2 ? request.path[2] : ""
        switch name {
        case "vacation":
            if request.method == .put { vacation = try read(Vacation.self, request) }
            return try json(vacation)
        case "sendAs":
            if request.method == .patch, let index = sendAs.firstIndex(where: { $0.sendAsEmail == target }) {
                guard sendAs[index].isPrimary == true else { throw GmailError(status: 403, message: "Delegation denied") }
                sendAs[index].signature = try read([String: String].self, request)["signature"]
            }
            return try json(["sendAs": sendAs])
        case "forwardingAddresses":
            struct Forward: Encodable { var forwardingEmail: String; var verificationStatus = "accepted" }
            return try json(["forwardingAddresses": [Forward(forwardingEmail: "compta@atelier-roche.example")]])
        case "filters":
            struct Rule: Decodable { var criteria: FilterCriteria; var action: FilterAction }
            if request.method == .delete { filters.removeAll { $0.id == target } }
            if request.method == .post {
                let rule = try read(Rule.self, request)
                guard !filters.contains(where: { $0.criteria == rule.criteria && $0.action == rule.action }) else { throw GmailError(status: 400, message: "Filter already exists") }
                filters.append(FilterRule(id: "filtre_\(nextId)", criteria: rule.criteria, action: rule.action))
                nextId += 1
                return try json(filters.last)
            }
            #if DEBUG
            // Pour voir ce que disent les réglages quand Gmail rend une règle sans critère, ou autre chose qu'une règle.
            switch UserDefaults.standard.string(forKey: "essaiRegles") {
            case "vide": return Data(#"{"filter":[{"id":"ancienne","action":{"addLabelIds":["STARRED"]}},{"id":"seule"}]}"#.utf8)
            case "illisible": return Data(#"{"filter":[{"criteria":7}]}"#.utf8)
            default: break
            }
            #endif
            return try json(["filter": filters])
        default: throw Self.missing
        }
    }
}
