import Foundation

/// Les deux moitiés de la boîte : ceux à qui on parle, et tout ce qui est envoyé par une machine.
public enum Shelf: String, CaseIterable, Sendable {
    case people, news
    public var title: String { self == .people ? "Personnes" : "Notifications" }
    public var other: Shelf { self == .people ? .news : .people }
}

/// Le début d'une adresse à laquelle personne ne répond.
private let machine = Pattern(#"^(.*[._+-])?(no|not|do-?not|donot|ne-?pas)[._-]?(reply|repl|repondre|respond)|^(.*[._+-])?(notif(y|ication)?s?|alerts?|alertes?|mailer(-daemon)?|newsletters?|automated|automatique|updates?|digest|receipts?|bounces?|postmaster|accounts?|security|securite|verify|verification|billing|facturation|invoices?)([._+-].*)?$"#, .caseInsensitive)

/// Les onglets où Gmail range ce qui n'est pas personnel.
private let sorted: Set<String> = ["CATEGORY_PROMOTIONS", "CATEGORY_SOCIAL", "CATEGORY_UPDATES", "CATEGORY_FORUMS"]

/// Des boîtes personnelles : même quand Gmail hésite, il y a quelqu'un derrière.
private let personal: Set<String> = [
    "gmail.com", "googlemail.com", "outlook.com", "outlook.fr", "hotmail.com", "hotmail.fr", "live.com", "live.fr", "msn.com", "yahoo.com", "yahoo.fr", "icloud.com", "me.com", "mac.com",
    "orange.fr", "wanadoo.fr", "free.fr", "sfr.fr", "neuf.fr", "laposte.net", "bbox.fr", "proton.me", "protonmail.com", "gmx.fr", "gmx.com",
]

extension Shelf {
    /// Où va cette discussion. Le choix de la personne passe avant tout ; ensuite, quelqu'un à qui elle a écrit reste une personne.
    static func of(_ conversation: Conversation, mine: Set<String>, choices: [String: String]) -> Shelf {
        if let choice = choices[name(conversation)].flatMap(Shelf.init) { return choice }
        if conversation.kind == .channel { return .news }
        let messages = conversation.threads.flatMap(\.messages)
        if conversation.kind == .me || messages.contains(where: { mine.contains($0.from.email) }) { return .people }
        return !messages.isEmpty && messages.allSatisfy(isAutomatic) ? .news : .people
    }
    static func isAutomatic(_ message: MessageMeta) -> Bool {
        if message.bulk { return true }
        let parts = message.from.email.split(separator: "@").map(String.init)
        if personal.contains(parts.last?.lowercased() ?? "") { return false }
        return message.labelIds.contains(where: sorted.contains) || machine.test(parts.first ?? "")
    }
    /// Le domaine d'une adresse d'entreprise. Rien pour une messagerie grand public : tout le monde y a son adresse.
    public static func company(_ email: String) -> String? {
        guard let domain = email.split(separator: "@").last?.lowercased(), email.contains("@"), !personal.contains(domain) else { return nil }
        return domain
    }
    /// Un choix vaut pour l'expéditeur, ou pour le groupe entier.
    static func name(_ conversation: Conversation) -> String {
        conversation.kind == .group ? Conversations.key(for: conversation.people) : conversation.people.first?.email ?? conversation.key
    }
}
