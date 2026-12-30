import PliKit
import SwiftUI

/// Une question à poser avant d'agir.
struct Question: Identifiable {
    let id = UUID()
    var title, text, action: String
    var destructive = true
    var run: @MainActor () -> Void
}

extension AppModel {
    /// On compte d'abord : la question dit exactement ce qui partira.
    func askTrash(_ contact: Contact) {
        guard let box else { return }
        Task {
            guard let found = await box.exchanges(with: contact), self.box === box else { return }
            let count = found.threads.count, shared = found.threads.count { !box.others(than: contact, in: $0).isEmpty }
            guard count > 0 else { return box.say("Aucun échange avec \(contact.name)" + found.limit) }
            let what = count == 1 ? "ton seul sujet" : "tes \(count) sujets"
            let many = shared == 0 ? "" : count == 1 ? " D’autres personnes y participent." : " \(shared) \(shared == 1 ? "réunit" : "réunissent") aussi d’autres personnes."
            ask("Mettre \(what) avec \(contact.name) à la corbeille ?",
                session.isPresentation ? "Reçus, envoyés et archivés.\(many)" : "Reçus, envoyés et archivés.\(many)\(found.isWhole ? "" : " Gmail ne répond pas : seuls ceux que cet iPhone connaît partiront.") Gmail les efface pour de bon au bout de 30 jours.",
                "Mettre à la corbeille") { box.trashAll(contact, found) }
        }
    }
    /// On compte d'abord : la question dit exactement ce qui changera.
    func askReadArchives() {
        guard let box else { return }
        Task {
            let words = "Recherche de tes e-mails archivés non lus…"
            // Une réponse rapide n'a rien à annoncer.
            let wait = Task { try await Task.sleep(for: .milliseconds(400)); box.say(words) }
            defer { wait.cancel(); if box.notice?.text == words { box.hideNotice() } }
            guard let ids = await box.unreadArchives(), self.box === box else { return }
            guard !ids.isEmpty else { return box.say("Tout ce qui est archivé est déjà lu") }
            ask(ids.count == 1 ? "Marquer comme lu ton e-mail archivé ?" : "Marquer comme lus tes \(ids.count.formatted(.number.locale(Locale(identifier: "fr_FR")))) e-mails archivés ?",
                session.isPresentation ? "Tous les messages resteront à leur place." : "Dans toute ta boîte Gmail, avec ceux que tes règles rangent sans passer par Inbox. Aucun ne change de place.", ids.count == 1 ? "Marquer comme lu" : "Marquer comme lus", destructive: false) { box.readArchives(ids) }
        }
    }

    func ask(_ title: String, _ text: String, _ action: String, destructive: Bool = true, _ run: @escaping @MainActor () -> Void) {
        // Le trait d'union insécable : « e- » ne reste pas seul en bout de ligne.
        func whole(_ text: String) -> String { text.replacing("e-mail", with: "e\u{2011}mail") }
        question = Question(title: whole(title), text: whole(text), action: action, destructive: destructive, run: run)
    }

    func askLeave(_ leave: Unsubscribe, _ name: String, from: String? = nil, done: @escaping @MainActor (String) -> Void = { _ in }) {
        guard let box else { return }
        if !box.me.demo, let url = leave.url.flatMap(URL.init(string:)), url.scheme?.lowercased() == "https",
           url.user == nil, url.password == nil, let host = url.host(), !host.isEmpty {
            ask("Se désabonner de \(name) ?", "La page de l’expéditeur va s’ouvrir dans ton navigateur (\(host)).", "Ouvrir la page", destructive: false) {
                guard self.box === box else { return }
                UIApplication.shared.open(url) { opened in
                    guard self.box === box else { return }
                    if opened { done("Page de désabonnement ouverte.") }
                    else { box.say("Cette page n’a pas pu être ouverte.") }
                }
            }
            return
        }
        guard let link = leave.mailto, let request = SubscriptionRequest(link, title: name, from: from, box: box) else {
            return box.say("Cet expéditeur ne propose pas de demande par e-mail compatible.")
        }
        if let status = subscriptions[request.id] { return box.say(status.label(demo: box.me.demo)) }
        let action = box.me.demo ? "Simuler" : "Envoyer"
        let warning = box.me.demo ? "La démo n’enverra rien." : "Cet e-mail partira immédiatement."
        let details = "\(warning)\nDe \(request.from)\nÀ \(request.id)\n\nObjet : \(request.subject)\nTexte : \(request.text)"
        question = Question(title: "Se désabonner de \(name) ?", text: details, action: action, destructive: true) {
            Task {
                guard let status = await self.submitSubscription(request, in: box) else {
                    if self.box === box { box.say("Demande non lancée.") }
                    return
                }
                let message = status.label(demo: box.me.demo)
                box.say(message)
                done(message)
            }
        }
    }
}
