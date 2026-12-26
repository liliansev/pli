import Foundation

/// Un dossier de Gmail, ou l'un des trois que Pli tient lui-même : les choses à faire, les rappels et le carnet. Partout ailleurs, une vue est son identifiant, ou celui d'un libellé.
public enum Folder: String, CaseIterable, Sendable {
    case inbox = "INBOX", todos = "TODOS", reminders = "REMINDERS", contacts = "CONTACTS", starred = "STARRED", sent = "SENT", draft = "DRAFT", archive = "ARCHIVE", spam = "SPAM", trash = "TRASH"

    public var title: String {
        switch self {
        case .inbox: "Inbox"
        case .todos: "À faire"
        case .reminders: "Rappels"
        case .contacts: "Contacts"
        case .starred: "Favoris"
        case .sent: "Envoyés"
        case .draft: "Brouillons"
        case .archive: "Archives"
        case .spam: "Spam"
        case .trash: "Corbeille"
        }
    }

    public static func title(of view: String, labels: [MailLabel]) -> String {
        Folder(rawValue: view)?.title ?? labels.first { $0.id == view }?.shortName ?? "Libellé"
    }

    static func query(_ view: String) -> (label: String?, q: String?) {
        if view == "ALL" { return (nil, nil) }
        return view == Folder.archive.rawValue ? (nil, "-in:inbox -in:sent -in:draft") : (view, nil)
    }

    /// La corbeille et le spam : on y restaure ou on y supprime, on n'y écrit pas.
    public static func isElsewhere(_ view: String) -> Bool { view == "TRASH" || view == "SPAM" }
}

/// Messages à montrer dans un dossier : la corbeille et le spam ne débordent jamais ailleurs.
public func isShown(_ message: MessageMeta, in view: String) -> Bool {
    if message.has("DRAFT") { return false }
    return Folder.isElsewhere(view) ? message.has(view) : !message.has("TRASH") && !message.has("SPAM")
}

public func belongs(_ thread: ThreadSummary, to view: String, searching: Bool = false) -> Bool {
    let messages = thread.messages.filter { isShown($0, in: view) }
    if messages.isEmpty { return false }
    if searching || view == "ALL" || Folder.isElsewhere(view) { return true }
    if view == "ARCHIVE" { return !messages.contains { $0.has("INBOX") } && messages.contains { !$0.has("SENT") } }
    return messages.contains { $0.has(view) }
}

/* --- Regroupement : une discussion = un correspondant --- */

public enum ConversationKind: String, Codable, Sendable { case person, group, channel, me }

public enum Grouping: String, Codable, Sendable { case person, subject }

public struct Conversation: Identifiable, Hashable, Sendable {
    public var key: String
    public var kind: ConversationKind
    public var title: String
    public var people: [Address]
    public var threads: [ThreadSummary]
    public var last: MessageMeta
    public var subject: String
    public var unread: Int
    public var starred: Bool
    public var labelIds: Set<String>
    /// Personne derrière : des envois automatiques, d'un expéditeur que je ne connais pas. Son avatar est carré.
    public var isService = false
    /// Pendant une recherche : le message trouvé, qui n'est pas forcément le dernier.
    public var hit: MessageMeta?
    public var id: String { key }
    public var inInbox: Bool { labelIds.contains("INBOX") }
}

public enum Conversations {
    struct Identity { var key: String; var kind: ConversationKind; var people: [Address] }

    static func identify(_ messages: [MessageMeta], mine: Set<String>) -> Identity {
        var order: [String] = []
        var people: [String: Address] = [:]
        var wrote = false
        var bulkSender: Address?
        for message in messages {
            if mine.contains(message.from.email) { wrote = true } else if message.bulk { bulkSender = message.from }
            for address in [message.from] + message.to + message.cc where !mine.contains(address.email) {
                if people[address.email] == nil { order.append(address.email) }
                if people[address.email]?.name.isEmpty ?? true { people[address.email] = address }
            }
        }
        if let bulkSender, !wrote { return Identity(key: "c:\(bulkSender.email)", kind: .channel, people: [bulkSender]) }
        let list = order.compactMap { people[$0] }
        return Identity(key: key(for: list), kind: list.isEmpty ? .me : list.count == 1 ? .person : .group, people: list)
    }

    /// La discussion qui correspond à ces destinataires.
    public static func key(for people: [Address]) -> String {
        switch people.count {
        case 0: "self"
        case 1: "p:\(people[0].email)"
        default: "g:" + people.map(\.email).sorted().joined(separator: "+")
        }
    }

    public static func key(of thread: ThreadSummary, mine: Set<String>, grouping: Grouping) -> String {
        grouping == .subject ? "t:\(thread.id)" : identify(thread.messages, mine: mine).key
    }

    public static func title(_ kind: ConversationKind, _ people: [Address]) -> String {
        switch kind {
        case .me: return "Mes notes"
        case .group:
            let names = people.map(firstName)
            return names.count > 3 ? names.prefix(3).joined(separator: ", ") + " +\(names.count - 3)" : names.joined(separator: ", ")
        default: return people.first.map(displayName) ?? "?"
        }
    }

    /// `whole` : tous ces fils ne font qu'une discussion, avec cette personne.
    /// `knows` : cette adresse est celle de quelqu'un que je connais.
    static func group(_ threads: [ThreadSummary], mine: Set<String>, grouping: Grouping, view: String, whole: Identity? = nil,
                      knows: (String) -> Bool = { _ in false }) -> [Conversation] {
        var order: [String] = []
        var groups: [String: Conversation] = [:]
        for thread in threads {
            let messages = thread.messages.filter { isShown($0, in: view) }
            // « Envoyés » montre ce que j'ai écrit, pas la réponse reçue depuis.
            guard let last = messages.last(where: { view != "SENT" || $0.has("SENT") }) else { continue }
            let who = whole ?? identify(messages, mine: mine)
            let key = grouping == .subject ? "t:\(thread.id)" : who.key
            let bare = stripSubjectPrefix(last.subject)
            let subject = bare.isEmpty ? "Sans objet" : bare
            let unread = view == "SENT" ? 0 : messages.count { $0.has("UNREAD") }
            let starred = messages.contains { $0.has("STARRED") }
            let labelIds = Set(messages.flatMap(\.labelIds))
            guard var group = groups[key] else {
                order.append(key)
                groups[key] = Conversation(
                    key: key, kind: who.kind, title: grouping == .subject ? subject : title(who.kind, who.people), people: who.people,
                    threads: [thread], last: last, subject: subject, unread: unread, starred: starred, labelIds: labelIds)
                continue
            }
            group.threads.append(thread)
            group.unread += unread
            group.starred = group.starred || starred
            group.labelIds.formUnion(labelIds)
            if last.date > group.last.date { (group.last, group.subject) = (last, subject) }
            if group.people.first?.name.isEmpty == true, who.people.first?.name.isEmpty == false {
                (group.people, group.title) = (who.people, title(who.kind, who.people))
            }
            groups[key] = group
        }
        return order.compactMap { key in
            guard var group = groups[key] else { return nil }
            group.isService = whole == nil && isService(group, mine: mine, view: view, knows: knows)
            return group
        }.sorted { $0.last.date > $1.last.date }
    }

    /// La même question que pour le tri : ce qui va dans Inbox vient toujours de quelqu'un. Ailleurs, une personne
    /// que je connais le reste, même quand c'est sa messagerie qui répond à sa place.
    private static func isService(_ group: Conversation, mine: Set<String>, view: String, knows: (String) -> Bool) -> Bool {
        guard group.kind == .channel || group.kind == .person, let email = group.people.first?.email, !knows(email) else { return false }
        return group.kind == .channel || group.threads.allSatisfy { thread in
            thread.messages.allSatisfy { !isShown($0, in: view) || (!mine.contains($0.from.email) && Shelf.isAutomatic($0)) }
        }
    }

    /// Cette personne a écrit ou reçu un message de ce fil, seule ou avec d'autres.
    static func involves(_ thread: ThreadSummary, _ email: String) -> Bool {
        thread.messages.contains { message in
            isShown(message, in: "ALL") && (message.from.email == email || message.to.contains { $0.email == email } || message.cc.contains { $0.email == email })
        }
    }

    /// Requête Gmail qui retrouve tous les échanges avec ces personnes.
    public static func historyQuery(_ kind: ConversationKind, _ people: [Address]) -> String {
        switch kind {
        case .me: "from:me to:me"
        case .channel: "from:\(people.first?.email ?? "")"
        default: people.map { "{from:\($0.email) to:\($0.email)}" }.joined(separator: " ")
        }
    }

    /// Une discussion sortie du dossier affiché : sa clé suffit pour savoir de qui il s'agit.
    public static func fromKey(_ key: String) -> (kind: ConversationKind, people: [Address]) {
        let rest = String(key.dropFirst(2))
        switch key.prefix(2) {
        case "p:": return (.person, [Address(email: rest)])
        case "c:": return (.channel, [Address(email: rest)])
        case "g:":
            // « jean+pro@x.fr » contient lui aussi un « + » : ce qui n'a pas d'arobase est le début de l'adresse suivante.
            var people: [Address] = [], start = ""
            for part in rest.split(separator: "+") {
                start += start.isEmpty ? part : "+" + part
                if part.contains("@") { people.append(Address(email: start)); start = "" }
            }
            return (.group, people)
        default: return (.me, [])
        }
    }
}
