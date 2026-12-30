import Foundation

/// Une personne avec qui j'échange.
public struct Contact: Identifiable, Hashable, Sendable {
    public var address: Address
    /// Notre dernier échange.
    public var last: Date
    /// Combien de sujets nous réunissent, pour ce que ce Mac en connaît.
    public var topics: Int
    /// Combien d'e-mails on s'est écrits, sans compter les envois automatiques.
    public var mails: Int
    /// Combien de ses e-mails attendent d'être lus, pour ce que ce Mac en connaît.
    public var unread = 0
    /// Le plus récent d'entre eux, quand il se cache derrière des sujets plus récents et déjà lus.
    var buried: String?
    /// Le nom tel qu'on le cherche et qu'on le range : préparé une fois, il sert à chaque lettre tapée.
    let key: String
    /// Elle m'a écrit elle-même, ou je lui ai écrit. Sinon, seul un choix fait dans Pli en fait un contact.
    var isReal = true

    public init(address: Address, last: Date, topics: Int, mails: Int = 0) { self.init(address: address, last: last, topics: topics, mails: mails, isReal: true) }
    init(address: Address, last: Date, topics: Int, mails: Int, isReal: Bool) {
        (self.address, self.last, self.topics, self.mails, self.isReal) = (address, last, topics, mails, isReal)
        key = displayName(address).folded
    }

    /// La même clé que notre discussion à deux.
    public var id: String { "p:\(address.email)" }
    public var name: String { displayName(address) }
}

public enum ContactOrder: String, CaseIterable, Sendable {
    case recent, name, email, mails
    public var title: String {
        switch self {
        case .recent: "Récents"
        case .name: "Nom"
        case .email: "E-mail"
        case .mails: "Échanges"
        }
    }
    /// Rangé par ordre alphabétique : la liste se coupe à chaque lettre.
    public var isAlphabetical: Bool { self == .name || self == .email }
}

/// Désabonnements et retours d'erreur : on leur écrit parfois, ce n'est personne.
private let nobody = Pattern(#"^(.*[._+-])?(no|not|do-?not|ne-?pas)[._-]?(reply|repondre)|^(.*[._+-])?(unsub(scribe)?|desabo\w*|desinscri\w*|bounces?|postmaster|mailer-daemon)([._+-]|$)|^.{48,}$"#, .caseInsensitive)

/// L'accueil d'une entreprise : on y écrit, on en reçoit des envois automatiques, mais ce n'est pas quelqu'un.
private let desk = Pattern(#"^(contact|support|info|infos|hello|hi|hey|bonjour|team|equipe|service|services|sav|sales|ventes|commercial|billing|facturation|factures?|invoices?|compta(bilite)?|admin|help|helpdesk|aide|accueil|office|marketing|orders?|commandes?|booking|reservations?|press|presse|jobs|recrutement|feedback|community|client|clients|serviceclient|customer|care)([._+-]|$)"#, .caseInsensitive)

public enum Contacts {
    /// Ce qui lie une personne à un échange.
    enum Tie: Int { case automatic, written, author }
    struct Face: Equatable {
        var person: Address
        var date: Date
        var tie: Tie
        /// Les e-mails écrits par quelqu'un, dans un sens ou dans l'autre.
        var mails = 0
    }

    /// Les personnes d'un échange : celles qui m'écrivent, et celles à qui j'écris. Être en copie d'un inconnu ne fait pas connaissance.
    static func faces(of thread: ThreadSummary, mine: Set<String>) -> [Face] {
        var order: [String] = []
        var faces: [String: Face] = [:]
        func add(_ person: Address, _ date: Date, _ tie: Tie) {
            guard !person.email.isEmpty, !mine.contains(person.email) else { return }
            let mails = tie == .automatic ? 0 : 1
            guard var known = faces[person.email] else {
                order.append(person.email)
                faces[person.email] = Face(person: person, date: date, tie: tie, mails: mails)
                return
            }
            known.mails += mails
            // Le nom qu'une personne se donne vaut mieux que celui de mon carnet d'adresses.
            if !person.name.isEmpty, known.person.name.isEmpty || tie == .author { known.person = person }
            if tie.rawValue > known.tie.rawValue { known.tie = tie }
            known.date = max(known.date, date)
            faces[person.email] = known
        }
        for message in thread.messages where isShown(message, in: "ALL") {
            let isMine = mine.contains(message.from.email)
            for person in isMine ? message.to + message.cc : [message.from] {
                add(person, message.date, !isPerson(person.email, in: message) ? .automatic : isMine ? .written : .author)
            }
        }
        return order.compactMap { faces[$0] }
    }
    private static func isNobody(_ email: String) -> Bool { nobody.test(String(email.prefix { $0 != "@" })) }
    /// Mon envoi n'est jamais automatique : seule l'adresse compte.
    private static func isPerson(_ email: String, in message: MessageMeta) -> Bool {
        !isNobody(email) && (message.from.email != email || !Shelf.isAutomatic(message))
    }
    static func isDesk(_ email: String) -> Bool { desk.test(String(email.prefix { $0 != "@" })) }

    /// Ajoute à celles que je connais les personnes de cet échange : celles qui m'ont écrit elles-mêmes, et celles à qui j'ai écrit.
    static func meet(_ thread: ThreadSummary, mine: Set<String>, known: inout Set<String>) {
        for message in thread.messages where isShown(message, in: "ALL") {
            for person in mine.contains(message.from.email) ? message.to + message.cc : [message.from]
            where !known.contains(person.email) && !mine.contains(person.email) && isPerson(person.email, in: message) { known.insert(person.email) }
        }
    }

    /// Chaque mot tapé commence un des noms de la personne, ou se trouve dans son adresse.
    public static func find(_ text: String, in list: [Contact]) -> [Contact] {
        let words = text.folded.split(whereSeparator: \.isWhitespace).map(String.init)
        guard !words.isEmpty else { return list }
        return list.filter { contact in
            let names = contact.key.split { " -'’.".contains($0) }
            return words.allSatisfy { word in names.contains { $0.hasPrefix(word) } || contact.address.email.contains(word) }
        }
    }

    public static func sorted(_ list: [Contact], _ order: ContactOrder) -> [Contact] {
        switch order {
        case .recent: list.sorted { ($1.last, $0.address.email) < ($0.last, $1.address.email) }
        case .name: alphabetical(list, \.key)
        case .email: alphabetical(list, \.address.email)
        case .mails: list.sorted { ($1.mails, $1.last, $0.address.email) < ($0.mails, $0.last, $1.address.email) }
        }
    }
    /// Ce qui ne commence pas par une lettre va à la fin.
    private static func alphabetical(_ list: [Contact], _ word: (Contact) -> String) -> [Contact] {
        list.map { contact in let word = word(contact); return (last: word.first?.isLetter == true ? 0 : 1, word: word, contact: contact) }
            .sorted { ($0.last, $0.word, $0.contact.address.email) < ($1.last, $1.word, $1.contact.address.email) }.map(\.contact)
    }
    static func letter(_ contact: Contact, _ order: ContactOrder) -> String {
        guard let first = (order == .email ? contact.address.email : contact.key).first, first.isLetter else { return "#" }
        return String(first).uppercased()
    }

    public struct Group: Identifiable, Sendable {
        public var letter: String
        public var contacts: [Contact]
        public var id: String { letter }
    }
    /// Une liste déjà rangée par nom ou par adresse, coupée à chaque lettre.
    public static func groups(_ list: [Contact], _ order: ContactOrder) -> [Group] {
        var groups: [Group] = []
        for contact in list {
            let letter = letter(contact, order)
            if groups.last?.letter == letter { groups[groups.count - 1].contacts.append(contact) } else { groups.append(Group(letter: letter, contacts: [contact])) }
        }
        return groups
    }
}
