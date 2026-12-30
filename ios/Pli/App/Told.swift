import PliKit
import UserNotifications

/// Les boutons d'une annonce, avec les mots du Mac : traiter un e-mail ou une tâche sans ouvrir Pli.
enum AlertAction: String {
    case reply = "repondre", archive = "archiver", read = "lu", done = "fait", tomorrow = "demain"
    static let mail = "message", task = "tache"

    static var categories: Set<UNNotificationCategory> {
        func category(_ id: String, _ actions: [(AlertAction, String, String)]) -> UNNotificationCategory {
            // Seul « Répondre » ouvre Pli : il faut y écrire.
            UNNotificationCategory(identifier: id, actions: actions.map { UNNotificationAction(identifier: $0.rawValue, title: $1, options: $0 == .reply ? .foreground : [], icon: .init(systemImageName: $2)) }, intentIdentifiers: [])
        }
        return [
            category(mail, [(.reply, "Répondre", "arrowshape.turn.up.left"), (.archive, "Archiver", "archivebox"), (.read, "Marquer comme lu", "envelope.open")]),
            category(task, [(.done, "C’est fait", "checkmark.circle"), (.tomorrow, "Demain", "sun.max")]),
        ]
    }

    /// Le geste n'a pas eu lieu, et l'annonce a disparu en le touchant : sans ce mot, on le croirait fait.
    var missed: String {
        switch self {
        case .reply, .archive: "Pas encore archivé : Pli n’a pas pu le retrouver. Touche pour l’ouvrir."
        case .read: "Pas encore marqué comme lu : Pli n’a pas pu le retrouver. Touche pour l’ouvrir."
        case .done: "Pas encore cochée : Pli n’a pas pu la retrouver. Touche pour l’ouvrir."
        case .tomorrow: "Pas encore remise à demain : Pli n’a pas pu la retrouver. Touche pour l’ouvrir."
        }
    }
}

/// Ce dont parle une annonce.
struct Told: Sendable {
    let id: String, title: String, subtitle: String
    let key: String?, thread: String?, mail: String?, todo: UUID?

    init(_ request: UNNotificationRequest) {
        let content = request.content, info = content.userInfo
        (id, title, subtitle) = (request.identifier, content.title, content.subtitle)
        (key, thread, todo) = (info["key"] as? String, info["thread"] as? String, (info["todo"] as? String).flatMap(UUID.init))
        // Celles d'une version d'avant ne portent le numéro de leur e-mail que dans le leur.
        mail = info["mail"] as? String ?? (content.categoryIdentifier == AlertAction.mail ? request.identifier : nil)
    }
    /// Lu, archivé ou coché ailleurs, elle ne vaut plus rien.
    @MainActor func isWaiting(in box: Mailbox) -> Bool {
        if let todo { return box.isWaiting(todo: todo) }
        guard let mail, let thread else { return true }
        return box.isWaiting(announced: mail, in: thread)
    }
}
