import PliKit
import SwiftUI
import UIKit

extension UIApplication {
    /// La fenêtre de Pli à l'écran.
    var window: UIWindow? { connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first }
    /// La page de Pli dans l'app Réglages, ou celle de ses notifications.
    func openSettings(_ page: String = UIApplication.openSettingsURLString) { if let page = URL(string: page) { open(page) } }
}

extension Duration {
    /// Le temps qu'une feuille met à partir : d'ici là, une autre ne s'ouvrirait pas.
    static let sheet = Duration.milliseconds(450)
}

extension Mailbox {
    /// Ce que dit le bouton, et rien d'autre : la liste a pu changer depuis qu'il est à l'écran.
    func mark(_ list: [Conversation], read: Bool) { if read { markRead(list.flatMap(scope)) } else { markUnread(list) } }
    /// Ramener une discussion des indésirables ou de la corbeille : le mot, puis le geste.
    var rescueTitle: String { view == "SPAM" ? "Pas un spam" : "Restaurer" }
    func rescue(_ threads: [ThreadSummary]) { view == "SPAM" ? notSpam(threads) : untrash(threads) }
}
