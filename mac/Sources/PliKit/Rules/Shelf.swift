import Foundation

/// Les catégories de Pli ne modifient aucun libellé chez Gmail.
public enum Shelf: String, CaseIterable, Sendable {
    case people, news, social, promotions, newsletters
    public static let optional: [Shelf] = [.social, .promotions, .newsletters]

    public var title: String {
        switch self {
        case .people: "Inbox"
        case .news: "Notifications"
        case .social: "Réseaux sociaux"
        case .promotions: "Publicités"
        case .newsletters: "Newsletters"
        }
    }

    /// Si une catégorie est masquée, ses messages restent dans Notifications.
    func displayed(in extras: Set<Shelf>) -> Shelf {
        self == .people || extras.contains(self) ? self : .news
    }
}

/// Le début d'une adresse à laquelle personne ne répond.
private let machine = Pattern(#"^(.*[._+-])?(no|not|do-?not|donot|ne-?pas)[._-]?(reply|repl|repondre|respond)|^(.*[._+-])?(notif(y|ication)?s?|alerts?|alertes?|mailer(-daemon)?|newsletters?|automated|automatique|updates?|digest|receipts?|bounces?|postmaster|accounts?|security|securite|verify|verification|billing|facturation|invoices?)([._+-].*)?$"#, .caseInsensitive)

/// Les onglets où Gmail range ce qui n'est pas personnel.
private let sorted: Set<String> = ["CATEGORY_PROMOTIONS", "CATEGORY_SOCIAL", "CATEGORY_UPDATES", "CATEGORY_FORUMS"]
private let newsletter = Pattern(#"(^|[._+-])(newsletters?|lettre|gazette|digest)([._+-]|$)"#, .caseInsensitive)

/// Des boîtes personnelles : même quand Gmail hésite, il y a quelqu'un derrière.
let personalDomains: Set<String> = [
    "gmail.com", "googlemail.com", "outlook.com", "outlook.fr", "hotmail.com", "hotmail.fr", "live.com", "live.fr", "msn.com", "yahoo.com", "yahoo.fr", "icloud.com", "me.com", "mac.com",
    "orange.fr", "wanadoo.fr", "free.fr", "sfr.fr", "neuf.fr", "laposte.net", "bbox.fr", "proton.me", "protonmail.com", "gmx.fr", "gmx.com",
]

extension Shelf {
    /// Classer le sujet avant de le regrouper. Une boutique peut envoyer à la fois
    /// une confirmation de commande et une promotion depuis la même adresse.
    static func of(_ messages: [MessageMeta], who: Conversations.Identity, mine: Set<String>, choices: [String: String]) -> Shelf {
        let name = who.kind == .group ? who.key : who.people.first?.email ?? who.key
        if let choice = choices[name].flatMap(Shelf.init) { return choice }
        guard let last = messages.last(where: { $0.has("INBOX") }) ?? messages.last else { return .people }
        if who.kind != .channel {
            if who.kind == .me || messages.contains(where: { mine.contains($0.from.email) }) { return .people }
            if !messages.allSatisfy(isAutomatic) { return .people }
        }
        if last.has("CATEGORY_SOCIAL") { return .social }
        if last.has("CATEGORY_PROMOTIONS") { return .promotions }
        if last.has("CATEGORY_FORUMS") { return .news }
        let local = String(last.from.email.prefix { $0 != "@" })
        if newsletter.test(local) { return .newsletters }
        if last.has("CATEGORY_UPDATES") || machine.test(local) { return .news }
        // Les anciens résumés n'avaient que le signal "bulk", qui inclut aussi les robots.
        if last.mailingList ?? last.bulk { return .newsletters }
        return .news
    }
    static func isAutomatic(_ message: MessageMeta) -> Bool {
        if message.bulk { return true }
        let parts = message.from.email.split(separator: "@").map(String.init)
        if personalDomains.contains(parts.last?.lowercased() ?? "") { return false }
        return message.labelIds.contains(where: sorted.contains) || machine.test(parts.first ?? "")
    }
    /// Le domaine d'une adresse d'entreprise. Rien pour une messagerie grand public : tout le monde y a son adresse.
    public static func company(_ email: String) -> String? {
        guard let domain = email.split(separator: "@").last?.lowercased(), email.contains("@"), !personalDomains.contains(domain) else { return nil }
        return domain
    }
    /// Un choix vaut pour l'expéditeur, ou pour le groupe entier.
    static func name(_ conversation: Conversation) -> String {
        conversation.kind == .group ? Conversations.key(for: conversation.people) : conversation.people.first?.email ?? conversation.key
    }
}

/// Prépare en une passe les sujets et les compteurs. Une adresse ne compte
/// qu'une fois par catégorie, même avec plusieurs sujets non lus.
struct InboxIndex {
    var categories: [String: Shelf] = [:]
    var counts: [Shelf: Int] = [:]
    /// Lues ou non : les discussions entre personnes, puis toutes. Ce qui est mis de côté n'attend pas.
    var people = 0, all = 0
    /// Les discussions non lues, toutes catégories ensemble.
    var unread = 0
    private var latest: [String: (date: Date, category: Shelf)] = [:]

    func category(for key: String) -> Shelf? { latest[key]?.category }

    init() {}

    init(_ threads: Dictionary<String, ThreadSummary>.Values, mine: Set<String>, grouping: Grouping,
         choices: [String: String], extras: Set<Shelf>, asleep: Set<String> = [], raised: Set<String> = []) {
        var unread: [Shelf: Set<String>] = [:], everyone: Set<String> = [], people: Set<String> = []
        for thread in threads where thread.inInbox {
            let messages = thread.messages.filter { isShown($0, in: "INBOX") }
            guard let last = messages.last(where: { $0.has("INBOX") }) else { continue }
            let who = Conversations.identify(messages, mine: mine)
            let key = grouping == .subject ? "t:\(thread.id)" : who.key
            // Un rappel revient toujours dans Inbox : c'est là qu'on l'attend.
            let category = raised.contains(thread.id) ? .people : Shelf.of(messages, who: who, mine: mine, choices: choices)
            categories[thread.id] = category
            if last.date > (latest[key]?.date ?? .distantPast) { latest[key] = (last.date, category) }
            if asleep.contains(thread.id) { continue }
            everyone.insert(key)
            if category == .people { people.insert(key) }
            if messages.contains(where: { $0.has("UNREAD") }) {
                unread[category.displayed(in: extras), default: []].insert(key)
            }
        }
        (counts, self.people, all, self.unread) = (unread.mapValues(\.count), people.count, everyone.count, unread.values.reduce(into: Set()) { $0.formUnion($1) }.count)
    }
}
