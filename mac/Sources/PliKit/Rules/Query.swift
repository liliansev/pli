import Foundation

/// Une recherche écrite avec la syntaxe de Gmail, comprise par ce Mac.
///
/// `nil` quand seul Gmail saurait répondre : mieux vaut l'attendre que répondre à côté.
indirect enum Query: Equatable, Sendable {
    enum Column: String, Sendable { case sender, recipients, copies, subject, body, files }

    case all([Query]), any([Query]), not(Query)
    /// `whole` : ces mots exactement. Sinon le début d'un mot suffit, puisqu'on est peut-être en train de l'écrire.
    case words(String, [Column] = [], whole: Bool = false)
    case label(String)
    case files
    /// Un fichier qui n'est pas une invitation d'agenda.
    case documents
    case since(Date), before(Date)
    case over(Int), under(Int)
    /// Corbeille et spam compris.
    case anywhere

    init?(_ text: String, mine: Set<String> = [], labels: [MailLabel] = [], now: Date = Date()) {
        var scan = Scan(text: Array(text), mine: mine, labels: labels, now: now)
        guard let found = try? scan.list(until: nil, field: nil), !found.isEmpty else { return nil }
        self = found.count == 1 ? found[0] : .all(found)
    }

    /// Les messages d'un dossier de Pli. Rien pour la corbeille et le spam : seul Gmail les connaît en entier.
    init?(folder: String) {
        if folder == "ALL" { self = .all([]); return }
        guard !Folder.isElsewhere(folder), folder != Folder.draft.rawValue else { return nil }
        self = folder == Folder.archive.rawValue ? .all([.not(.label("INBOX")), .not(.label("SENT"))]) : .label(folder)
    }

    /// Une seule lettre désigne presque toute la boîte.
    var isTooShort: Bool { if case .words(let text, _, false) = self { text.count { $0.isLetter || $0.isNumber } < 2 } else { false } }

    /// La recherche parle elle-même de la corbeille ou du spam : on ne les écarte plus d'office.
    var looksElsewhere: Bool {
        switch self {
        case .all(let list), .any(let list): list.contains(where: \.looksElsewhere)
        case .anywhere: true
        case .label(let id): Folder.isElsewhere(id)
        default: false
        }
    }

    /// La même demande pour l'index des mots, quand il n'est question que de mots.
    var match: String? {
        switch self {
        case .words(let text, let columns, let whole):
            let quoted = "\"" + text.replacingOccurrences(of: "\"", with: " ") + "\"" + (whole ? "" : "*")
            return columns.isEmpty ? quoted : "({\(columns.map(\.rawValue).joined(separator: " "))} : \(quoted))"
        case .all(let list): return Self.join(list, " AND ")
        case .any(let list): return Self.join(list, " OR ")
        default: return nil
        }
    }
    private static func join(_ list: [Query], _ link: String) -> String? {
        let parts = list.compactMap(\.match)
        return parts.isEmpty || parts.count < list.count ? nil : "(" + parts.joined(separator: link) + ")"
    }
}

/* --- Lire la syntaxe --- */

private let age = Pattern(#"^(\d{1,5})([hdmy])$"#)
private let weight = Pattern(#"^(\d{1,9})([km]?)b?$"#)

private struct Scan {
    let text: [Character]
    let mine: Set<String>
    let labels: [MailLabel]
    let now: Date
    var at = 0

    /// Gmail connaît cet opérateur, pas ce Mac.
    struct OnlyGmail: Error {}
    private enum Unit { case one(Query), or, nothing }

    private static let known: Set<String> = [
        "from", "to", "cc", "bcc", "subject", "label", "in", "is", "has", "list", "filename", "category", "deliveredto", "size", "larger", "larger_than",
        "smaller", "smaller_than", "older", "older_than", "newer", "newer_than", "before", "after", "rfc822msgid",
    ]

    init(text: [Character], mine: Set<String>, labels: [MailLabel], now: Date) { (self.text, self.mine, self.labels, self.now) = (text, mine, labels, now) }

    /// Des mots côte à côte s'ajoutent ; « OR » ne relie que ses deux voisins.
    mutating func list(until end: Character?, field: String?) throws -> [Query] {
        var found: [Query] = []
        var joins = false
        while at < text.count {
            let next = text[at]
            if next == end { at += 1; return found }
            if next.isWhitespace || next == ")" || next == "}" { at += 1; continue }
            if next == "|" { joins = !found.isEmpty; at += 1; continue }
            switch try unit(field) {
            case .nothing: break
            case .or: joins = !found.isEmpty
            case .one(let query):
                if joins, let last = found.popLast() {
                    if case .any(let list) = last { found.append(.any(list + [query])) } else { found.append(.any([last, query])) }
                } else { found.append(query) }
                joins = false
            }
        }
        return found
    }

    private mutating func unit(_ field: String?) throws -> Unit {
        switch text[at] {
        case "-":
            at += 1
            guard at < text.count, !text[at].isWhitespace, case .one(let query) = try unit(field) else { return .nothing }
            return .one(.not(query))
        case "(":
            at += 1
            let inside = try list(until: ")", field: field)
            return inside.isEmpty ? .nothing : .one(inside.count == 1 ? inside[0] : .all(inside))
        case "{":
            at += 1
            let inside = try list(until: "}", field: field)
            return inside.isEmpty ? .nothing : .one(inside.count == 1 ? inside[0] : .any(inside))
        case "\"":
            at += 1
            let start = at
            while at < text.count, text[at] != "\"" { at += 1 }
            let closed = at < text.count
            defer { if closed { at += 1 } }
            return try leaf(field, String(text[start..<at]), whole: closed)
        default:
            let start = at
            while at < text.count, !text[at].isWhitespace, !"(){}\"".contains(text[at]) {
                if text[at] == ":", field == nil {
                    let name = String(text[start..<at]).lowercased()
                    if Self.known.contains(name) {
                        at += 1
                        guard at < text.count, !text[at].isWhitespace else { return .nothing }
                        return try unit(name)
                    }
                }
                at += 1
            }
            let word = String(text[start..<at])
            if word == "OR" { return .or }
            if word == "AND" { return .nothing }
            if word == "AROUND" { throw OnlyGmail() }
            return try leaf(field, word, whole: false)
        }
    }

    private func leaf(_ field: String?, _ raw: String, whole: Bool) throws -> Unit {
        let exact = whole || raw.hasPrefix("+")
        func words(_ columns: [Query.Column] = []) -> Unit { raw.contains { $0.isLetter || $0.isNumber } ? .one(.words(raw, columns, whole: exact)) : .nothing }
        let value = raw.trimmed.lowercased()
        switch field {
        case nil: return words()
        // Ce que j'ai envoyé, quelle que soit celle de mes adresses.
        case "from": return value == "me" ? .one(.label("SENT")) : words([.sender])
        case "to": return value == "me" ? .one(.any(mine.sorted().map { .words($0, [.recipients, .copies], whole: true) })) : words([.recipients, .copies])
        case "cc": return words([.copies])
        case "subject": return words([.subject])
        case "filename": return words([.files])
        case "has": if value == "attachment" { return .one(.files) }
        case "is":
            if value == "read" { return .one(.not(.label("UNREAD"))) }
            if ["unread", "starred", "important"].contains(value) { return .one(.label(value.uppercased())) }
        case "in", "label": if let place = place(value, raw) { return .one(place) }
        case "category":
            let tabs = ["social", "promotions", "updates", "forums"]
            if tabs.contains(value) { return .one(.label("CATEGORY_\(value.uppercased())")) }
            if value == "primary" { return .one(.not(.any(tabs.map { .label("CATEGORY_\($0.uppercased())") }))) }
        case "after", "newer": if let day = day(value) { return .one(.since(day)) }
        case "before", "older": if let day = day(value) { return .one(.before(day)) }
        case "newer_than": if let past = past(value) { return .one(.since(past)) }
        case "older_than": if let past = past(value) { return .one(.before(past)) }
        case "size", "larger", "larger_than": if let size = size(value) { return .one(.over(size)) }
        case "smaller", "smaller_than": if let size = size(value) { return .one(.under(size)) }
        default: break
        }
        throw OnlyGmail()
    }

    private func place(_ value: String, _ raw: String) -> Query? {
        switch value {
        case "anywhere": return .anywhere
        case "inbox", "sent", "spam", "trash", "starred", "important", "unread": return .label(value.uppercased())
        case "draft", "drafts": return .label("DRAFT")
        case "archive": return .all([.not(.label("INBOX")), .not(.label("SENT"))])
        default:
            // « Clients/Lumen » s'écrit aussi « clients-lumen ».
            let wanted = Criteria.term(label: raw.trimmed).folded
            return labels.first { $0.isUser && Criteria.term(label: $0.name).folded == wanted }.map { .label($0.id) }
        }
    }
    private func past(_ value: String) -> Date? {
        guard let found = age.first(value), let count = Double(found[1]) else { return nil }
        return now.addingTimeInterval(-count * ["h": 3600, "d": 86_400, "m": 30 * 86_400, "y": 365 * 86_400][found[2]]!)
    }
    /// « 2026/12/24 », « 12/24/2026 » ou des secondes depuis 1970.
    private func day(_ value: String) -> Date? {
        if value.count > 8, let seconds = Double(value) { return Date(timeIntervalSince1970: seconds) }
        let parts = value.split { "/-".contains($0) }.compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        let (year, month, day) = parts[0] > 99 ? (parts[0], parts[1], parts[2]) : (parts[2], parts[0], parts[1])
        guard year > 1900, (1...12).contains(month), (1...31).contains(day) else { return nil }
        return Calendar.current.date(from: DateComponents(year: year, month: month, day: day))
    }
    private func size(_ value: String) -> Int? {
        guard let found = weight.first(value), let count = Int(found[1]) else { return nil }
        return count * (["k": 1024, "m": 1_048_576][found[2]] ?? 1)
    }
}
