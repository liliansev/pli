import PliKit
import UserNotifications

/// Les boutons des notifications : traiter un e-mail ou une tâche sans quitter ce qu'on fait.
enum NoticeAction: String {
    case reply = "repondre", archive = "archiver", read = "lu", done = "fait", tomorrow = "demain"
    static let mail = "e-mail", task = "tâche"

    static var categories: Set<UNNotificationCategory> {
        func category(_ id: String, _ actions: [(NoticeAction, String)]) -> UNNotificationCategory {
            // Seul « Répondre » amène Pli devant : il faut y écrire.
            UNNotificationCategory(identifier: id, actions: actions.map { UNNotificationAction(identifier: $0.rawValue, title: $1, options: $0 == .reply ? .foreground : []) }, intentIdentifiers: [])
        }
        return [category(mail, [(.archive, "Archiver"), (.reply, "Répondre"), (.read, "Marquer comme lu")]), category(task, [(.done, "C’est fait"), (.tomorrow, "Demain")])]
    }
}

/// Ce dont parle une notification.
struct NoticeTarget: Sendable {
    var id: String
    var key: String?
    var thread: String?
    var todo: UUID?
    init(id: String, key: String? = nil, thread: String? = nil, todo: UUID? = nil) { (self.id, self.key, self.thread, self.todo) = (id, key, thread, todo) }
    init(_ request: UNNotificationRequest) {
        let info = request.content.userInfo
        self.init(id: request.identifier, key: info["key"] as? String, thread: info["thread"] as? String, todo: (info["todo"] as? String).flatMap(UUID.init))
    }
    @MainActor func isWaiting(in box: Mailbox) -> Bool {
        if let todo { return box.isWaiting(todo: todo) }
        return thread.map { box.isWaiting(announced: id, in: $0) } ?? true
    }
}

extension AppModel {
    /// `nil` : on a cliqué sur la notification elle-même, elle ouvre ce qu'elle annonce.
    func answer(_ target: NoticeTarget, _ action: NoticeAction?) async {
        guard let action else {
            if let key = target.key { reveal(key) } else if let todo = target.todo { reveal(todo: todo) }
            return
        }
        // Pli était fermé : la boîte s'ouvre d'abord.
        for _ in 0..<300 { if box != nil { break }; if case .welcome = session.phase { break }; try? await Task.sleep(for: .milliseconds(100)) }
        guard let box else { return }
        switch action {
        case .reply: if let key = target.key { answer { reveal(key) } }
        case .archive, .read: if let thread = target.thread { await box.tidy(announced: target.id, in: thread, archiving: action == .archive) }
        case .done, .tomorrow: if let todo = target.todo { box.tidy(todo: todo, isDone: action == .done) }
        }
    }
}
