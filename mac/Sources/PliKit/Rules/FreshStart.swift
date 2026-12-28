import Foundation

/// « Repartir à neuf » : ce qui dort dans Inbox depuis longtemps part dans Archives, d'un coup. Rien n'est supprimé.
public struct FreshStart: Equatable, Sendable {
    /// Ce qui n'a pas bougé depuis ce temps-là s'en va.
    public enum Age: Int, CaseIterable, Identifiable, Sendable {
        case week = 7, month = 30, season = 90
        public var id: Int { rawValue }
        public var title: String {
            switch self {
            case .week: "1 semaine"
            case .month: "1 mois"
            case .season: "3 mois"
            }
        }
    }
    /// Au-delà, une question sans réponse n'en attend plus.
    static let memory: TimeInterval = 90 * 86_400
    /// Plus de sujets que ça à vérifier : Gmail ferait attendre des minutes. Les suivants restent, sans qu'on les ait lus.
    static let most = 240

    public var age: Age
    /// Exactement les messages qui quitteront Inbox : ce qui arrive ensuite n'est pas concerné.
    public var messages: [String] = []
    /// Parmi eux, ceux qu'on n'avait pas lus : archivés, ils ne sont plus à lire.
    var unseen: [String] = []
    public var topics = 0
    /// Ce qui reste, et pourquoi.
    public var questions = 0
    public var starred = 0
    public var planned = 0
    public var unread = 0
    public var stays: Int { questions + starred + planned + unread }
    public init(age: Age) { self.age = age }
}

/// De quoi tout remettre dans Inbox, même des jours plus tard.
public struct FreshRecord: Codable, Equatable, Sendable {
    public var messages: [String]
    /// Ceux qui redeviendront non lus. Absent des ménages faits avant que Pli marque comme lu ce qu'il archive.
    var unseen: [String]?
    public var topics: Int
    public var at: Date
    /// Passé ce délai, Gmail a vidé sa corbeille : on ne saurait plus ce qu'on en a jeté entre-temps.
    static let life: TimeInterval = 28 * 86_400
}

/// Ce qui n'est pas une conversation, dans Inbox : une ligne par expéditeur.
public struct Clutter: Equatable, Sendable {
    public struct Group: Identifiable, Equatable, Sendable {
        public var shelf: Shelf
        public var rows: [Conversation]
        public var id: Shelf { shelf }
    }
    public var groups: [Group] = []
    /// Inbox contient des discussions plus anciennes qu'on n'a pas encore lues.
    public var more = false
    public var rows: [Conversation] { groups.flatMap(\.rows) }
    public var topics: Int { groups.reduce(0) { $0 + $1.rows.reduce(0) { $0 + $1.threads.count } } }
    public init() {}
}
