import Foundation

/* Formes brutes de l'API Gmail. */

struct RawHeader: Codable, Sendable { var name: String; var value: String }
struct RawBody: Codable, Sendable { var size: Int?; var data: String?; var attachmentId: String? }
struct RawPart: Codable, Sendable {
    var mimeType: String?
    var filename: String?
    var headers: [RawHeader]?
    var body: RawBody?
    var parts: [RawPart]?

    func header(_ name: String) -> String { headers?.first { $0.name.caseInsensitiveCompare(name) == .orderedSame }?.value ?? "" }
}
struct RawMessage: Codable, Sendable {
    var id: String
    var threadId: String
    var labelIds: [String]?
    var snippet: String?
    var internalDate: String?
    var payload: RawPart?
    func header(_ name: String) -> String { payload?.header(name) ?? "" }
}
struct RawThread: Codable, Sendable { var id: String; var historyId: String?; var messages: [RawMessage]? }
struct RawLabel: Codable, Sendable {
    var id: String
    var name: String
    var type: String?
    var color: LabelColor?
    var threadsUnread: Int?
    var messagesTotal: Int?
}

public struct GmailError: LocalizedError, Equatable, Sendable {
    public var status: Int
    public var message: String
    public var errorDescription: String? { message }
    /// La connexion Google n'est plus valable.
    public static let signedOut = GmailError(status: 401, message: "Ta connexion Google a expiré. Reconnecte-toi.")
    /// La demande n'est jamais partie.
    public static let offline = GmailError(status: 0, message: "Pas de connexion. Vérifie ton réseau puis réessaie.")
    /// Rien ne s'écrit chez Gmail avant de savoir à qui est la boîte affichée.
    public static let unconfirmed = GmailError(status: 0, message: "Pli vérifie encore ton compte. Réessaie dans un instant.")
    /// Gmail est tombé en panne pendant l'envoi : il l'a peut-être fait quand même.
    public static let unsure = GmailError(status: 0, message: "Gmail a eu une panne pendant l’envoi. Regarde dans Envoyés avant de réessayer.")
    /// La réponse n'est jamais arrivée : Gmail a peut-être tout reçu.
    public static let cut = GmailError(status: 0, message: "L’envoi a été interrompu. Regarde dans Envoyés avant de réessayer.")
}

extension Data {
    var base64url: String {
        base64EncodedString().replacingOccurrences(of: "+", with: "-").replacingOccurrences(of: "/", with: "_").replacingOccurrences(of: "=", with: "")
    }
    init?(base64url: String) {
        let plain = base64url.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        self.init(base64Encoded: plain + String(repeating: "=", count: (4 - plain.count % 4) % 4), options: .ignoreUnknownCharacters)
    }
}
