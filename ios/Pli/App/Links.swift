import PliKit
import SwiftUI

/// Ce que fait un lien, touché dans un e-mail ou dans une autre app.
extension AppModel {
    /// Ouvre un lien d'e-mail. S'il affiche une adresse et en ouvre une autre, on le dit avant.
    func follow(_ url: URL, shown text: String) {
        guard let safe = safeHref(url.absoluteString), let target = URL(string: safe) else { box?.say("Pli n’ouvre pas ce type de lien."); return }
        if target.scheme?.lowercased() == "mailto" { return receive(target) }
        guard !session.isPresentation else { box?.say("Les liens externes sont désactivés dans la démo."); return }
        guard let lie = LinkCheck.lie(text, target) else { UIApplication.shared.open(target); return }
        ask("Ce lien mène ailleurs", "Il affiche « \(lie.shown) », mais il ouvre « \(lie.real) ». Si tu attends un mot de passe ou un paiement, passe plutôt par le site que tu connais.", "Ouvrir \(lie.real)", destructive: false) { UIApplication.shared.open(target) }
    }

    /// Une adresse « mailto: », touchée dans un e-mail. Ou « pli: », celle d'une tâche, touchée dans Rappels.
    func receive(_ url: URL) {
        if url.scheme?.lowercased() == "pli" { if let id = TodoLink.find(url.absoluteString) { run(.todo(id)) }; return }
        guard url.scheme?.lowercased() == "mailto", box != nil, let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { return }
        func field(_ name: String) -> String { parts.queryItems?.first { $0.name.lowercased() == name }?.value ?? "" }
        let to = readTypedAddresses(parts.path.removingPercentEncoding ?? parts.path).valid, cc = readTypedAddresses(field("cc")).valid, bcc = readTypedAddresses(field("bcc")).valid
        let subject = field("subject"), text = field("body")
        guard reading != nil else { return write(to: to, cc: cc, bcc: bcc, subject: subject, text: text) }
        reading = nil
        Task { try? await Task.sleep(for: .sheet); write(to: to, cc: cc, bcc: bcc, subject: subject, text: text) }
    }
}
