import Foundation

extension Mailbox {
    /// L'action secondaire du tri laisse la discussion dans Inbox, même si sa réponse est partie.
    public func sendKeepingDuringSort(_ key: String) async {
        guard sorting?.at == key, canSend(key), let id = await launch(key, in: topic(key)) else { return }
        guard sorting?.at == key else { return }
        if !staysAfterReply { passSorting() }
        show(isOffline ? "Envoi au retour du réseau" : "Réponse envoyée, discussion conservée", seconds: max(6, Double(preferences.undoSeconds))) { [weak self] in
            guard let self else { return }
            if recallToReply(id) { unpassSorting(key) }
            else { show("Ta réponse était déjà partie.") }
        }
    }
}
