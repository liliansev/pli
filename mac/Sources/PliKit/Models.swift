import Foundation

public struct Address: Codable, Hashable, Sendable {
    public var name: String
    public var email: String
    public init(name: String = "", email: String) {
        self.name = name
        self.email = email
    }
}

public struct Attachment: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var messageId: String
    public var name: String
    public var mime: String
    public var size: Int
    public var cid: String?
    public var inline: Bool

    /// Une image que ce HTML affiche dans le texte.
    func isShown(in html: String?) -> Bool { inline && cid.map { cid in html.map { calls($0, cid) } == true } == true }
    public var isPicture: Bool { mime.hasPrefix("image/") && !mime.contains("svg") }
    /// Un rendez-vous pour l'agenda : « invite.ics », jointe par Google Agenda ou Outlook.
    public var isInvitation: Bool { mime.hasPrefix("text/calendar") || mime == "application/ics" || name.lowercased().hasSuffix(".ics") }
    /// Gmail change parfois l'identifiant d'une pièce jointe d'une lecture à l'autre : le message, le nom et la taille restent.
    var occurrence: Int?
    public var stableKey: String { "\(messageId)/\(name)/\(size)" + (occurrence.map { "/\($0)" } ?? "") }
    /// La même image, d'un e-mail à l'autre.
    var mark: String { "\(mime)/\(size)" }
}

/// Ce qu'il faut d'un message pour dessiner la liste.
public struct MessageMeta: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var threadId: String
    public var labelIds: [String]
    public var date: Date
    public var from: Address
    public var to: [Address]
    public var cc: [Address]
    public var subject: String
    public var snippet: String
    /// Newsletter, notification ou envoi automatique.
    public var bulk: Bool
    /// Diffusion par liste. Absent des anciens résumés conservés sur le Mac.
    public var mailingList: Bool?

    public func has(_ label: String) -> Bool { labelIds.contains(label) }
    /// Peut-être un emoji posé sur un message : Gmail l'envoie comme un message, dans la langue de son auteur. Seul le contenu le confirme.
    var mayBeReaction: Bool {
        snippet.count < 200 && (Self.reaction.test(snippet) || snippet.unicodeScalars.contains { $0.properties.isEmojiPresentation || $0 == "\u{FE0F}" })
    }
    private static let reaction = Pattern("a réagi|reacted|reagiert|reaccion|reagito|reagiu", .caseInsensitive)
}

public struct Unsubscribe: Codable, Hashable, Sendable {
    public var url: String?
    public var mailto: String?
}

@dynamicMemberLookup
public struct Message: Codable, Hashable, Sendable, Identifiable {
    public var meta: MessageMeta
    public var bcc: [Address] = []
    public var replyTo: [Address] = []
    public var rfcId = ""
    public var inReplyTo = ""
    public var references = ""
    public var text = ""
    public var html = ""
    @MessageFiles public var attachments: [Attachment] = []
    public var reaction: String?
    public var unsubscribe: Unsubscribe?

    public var id: String { meta.id }
    public func has(_ label: String) -> Bool { meta.has(label) }
    public subscript<T>(dynamicMember path: KeyPath<MessageMeta, T>) -> T { meta[keyPath: path] }
}

/// À nom et taille identiques, seule la place dans le message distingue les fichiers.
/// Le format du cache reste un tableau, y compris pour les messages reçus avant cette version.
@propertyWrapper public struct MessageFiles: Codable, Hashable, Sendable {
    private var files: [Attachment]
    public var wrappedValue: [Attachment] {
        get { files }
        set { self = Self(wrappedValue: newValue) }
    }
    public init(wrappedValue: [Attachment]) {
        files = wrappedValue
        guard files.count > 1 else { return }
        var occurrences: [String: [Int]] = [:]
        for (i, file) in files.enumerated() {
            occurrences["\(file.name)/\(file.size)", default: []].append(i)
        }
        for group in occurrences.values where group.count > 1 {
            for (position, index) in group.enumerated() { files[index].occurrence = position }
        }
    }
    public init(from decoder: any Decoder) throws { self.init(wrappedValue: try [Attachment](from: decoder)) }
    public func encode(to encoder: any Encoder) throws { try files.encode(to: encoder) }
}

/// `historyId` change à chaque modification du fil : c'est lui qui dit si la copie locale est à jour.
public struct ThreadRef: Codable, Hashable, Sendable {
    public var id: String
    public var historyId: String?
}

public struct ThreadSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var historyId: String?
    public var messages: [MessageMeta]
    public var inInbox: Bool { messages.contains { $0.has("INBOX") } }
    public var isUnread: Bool { messages.contains { $0.has("UNREAD") } }
}

public struct LabelColor: Codable, Hashable, Sendable {
    public var textColor: String
    public var backgroundColor: String
}

public struct MailLabel: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    public var isUser: Bool
    public var color: LabelColor?
    /// La couleur que Pli lui prête quand Gmail n'en donne pas.
    var tint: LabelColor?
    public var unread = 0
    /// Nombre de messages, seulement pour les brouillons.
    public var total = 0
}

public struct Draft: Sendable, Identifiable {
    public var id: String
    public var message: Message
}

/// Un brouillon dans la liste : sa ligne, sans son texte ni ses fichiers.
public struct DraftSummary: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var message: MessageMeta
}

public struct SendAs: Codable, Hashable, Sendable {
    public var sendAsEmail: String
    public var displayName: String?
    public var signature: String?
    public var isPrimary: Bool?
    public var isDefault: Bool?
}

extension [SendAs] {
    /// L'adresse demandée si elle est à moi, sinon celle par défaut.
    func sending(from email: String?) -> SendAs? {
        first { $0.sendAsEmail.lowercased() == email } ?? first { $0.isDefault == true } ?? first
    }
}

public struct Vacation: Codable, Hashable, Sendable {
    public var enableAutoReply = false
    public var responseSubject = ""
    public var responseBodyPlainText = ""
    public var restrictToContacts = false
    public var startTime: String?
    public var endTime: String?
    public init() {}
}

public struct FilterCriteria: Codable, Hashable, Sendable {
    public var from: String?
    public var to: String?
    public var subject: String?
    public var query: String?
    public var negatedQuery: String?
    public var hasAttachment: Bool?
    public var excludeChats: Bool?
    public var size: Int?
    public var sizeComparison: String?
    public init(from: String? = nil, to: String? = nil, subject: String? = nil, query: String? = nil, hasAttachment: Bool? = nil) {
        (self.from, self.to, self.subject, self.query, self.hasAttachment) = (from, to, subject, query, hasAttachment)
    }
}

public struct FilterAction: Codable, Hashable, Sendable {
    public var addLabelIds: [String]?
    public var removeLabelIds: [String]?
    public var forward: String?
    public init(addLabelIds: [String]? = nil, removeLabelIds: [String]? = nil, forward: String? = nil) {
        (self.addLabelIds, self.removeLabelIds, self.forward) = (addLabelIds, removeLabelIds, forward)
    }
}

public struct FilterRule: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var criteria: FilterCriteria
    public var action: FilterAction
}
extension FilterRule {
    /// Gmail tait ce qui est vide : une règle ancienne, ou dont le libellé a disparu, arrive sans critère ou sans action.
    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try values.decode(String.self, forKey: .id), criteria: try values.decodeIfPresent(FilterCriteria.self, forKey: .criteria) ?? FilterCriteria(),
            action: try values.decodeIfPresent(FilterAction.self, forKey: .action) ?? FilterAction())
    }
}

public struct MailSettings: Sendable {
    public var vacation: Vacation
    public var sendAs: [SendAs]
    public var filters: [FilterRule]
    /// Les adresses de transfert déjà validées dans Gmail.
    public var forwards: [String] = []
    /// Les règles n'ont pas pu être lues : `filters` est vide sans que ce soit vrai. La signature et l'absence, elles, sont là.
    public var rulesFailure: (any Error)?
}

public struct Me: Codable, Hashable, Sendable {
    public var email: String
    public var name: String
    public var historyId: String
    public var aliases: [String]
    public var demo: Bool
    /// Celle d'où Gmail écrit quand on ne lui en demande pas d'autre.
    public var usual: String?
}

public struct SyncResult: Sendable {
    public var historyId: String
    public var changed: [String]
    public var reset: Bool
}

/// Un fichier choisi sur le Mac, gardé en mémoire jusqu'à l'envoi.
public struct LocalFile: Codable, Hashable, Sendable, Identifiable {
    public let id: UUID
    public var name: String
    public var mime: String
    public var data: Data
    public init(name: String, mime: String, data: Data) {
        id = UUID()
        (self.name, self.mime, self.data) = (name, mime, data)
    }
    /// Limite de Gmail pour un message entier.
    public static let maxTotal = 25 * 1024 * 1024
}

/// Ce que la personne a écrit, avant d'en faire un e-mail.
public struct Outgoing: Codable, Hashable, Sendable {
    public var to: [Address] = []
    public var cc: [Address] = []
    public var bcc: [Address] = []
    public var subject = ""
    public var text = ""
    /// Message auquel on répond : garde le fil côté destinataire.
    public var replyToId: String?
    /// Recopie le message d'origine sous la réponse.
    public var quote = false
    public var forwardId: String?
    /// Le message transmis ou cité d'un brouillon rouvert, en HTML : il repart tel quel.
    public var below: String?
    public var signature = false
    public var reaction: String?
    public var draftId: String?
    /// Une autre de mes adresses que celle par défaut.
    public var from: String?
    public init() {}
}
