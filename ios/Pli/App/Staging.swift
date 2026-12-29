#if DEBUG
import Foundation
import PliKit

/// Les essais et les captures : poser l'écran voulu dès l'ouverture, sur la boîte de démonstration.
extension AppModel {
    /// Le temps écoulé depuis le lancement, lu avec `agent-device open --launch-console`.
    static func mark(_ step: String) {
        var info = kinfo_proc(), size = MemoryLayout<kinfo_proc>.stride, name = [CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()]
        guard sysctl(&name, 4, &info, &size, nil, 0) == 0 else { return }
        let born = info.kp_proc.p_starttime
        print("démarrage \(step) : \(Int((Date().timeIntervalSince1970 - Double(born.tv_sec) - Double(born.tv_usec) / 1e6) * 1000)) ms")
    }
    private func poseFollowed(_ box: Mailbox) async {
        for _ in 0..<80 where box.status == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        guard let row = box.conversations.first(where: { box.isWaiting($0) && !$0.last.snippet.contains("réagi") }) else { return box.say("Aucun message sans réponse ici") }
        let draft = box.draftTodo(row)
        box.addTodo(draft, title: draft.title, due: Date().addingTimeInterval(1), unlessAnswered: true)
        try? await Task.sleep(for: .seconds(1.2))
        await box.landReminders()
        box.hideNotice()
    }
    /// « -taches YES » : une liste comme après quelques semaines. En retard, aujourd'hui, les jours qui viennent, plus tard, et des tâches faites.
    private func poseTodos(_ box: Mailbox) async {
        for _ in 0..<80 where box.conversations.count < 4 { try? await Task.sleep(for: .milliseconds(50)) }
        func at(_ days: Int, _ hour: Int, _ minute: Int = 0) -> Date? { Calendar.current.date(byAdding: .day, value: days, to: Date()).flatMap { Calendar.current.date(bySettingHour: hour, minute: minute, second: 0, of: $0) } }
        for (row, day) in zip(box.conversations.filter { $0.kind == .person && !$0.isService }.prefix(4), [-1, 0, 1, 9]) {
            let draft = box.draftTodo(row)
            box.addTodo(draft, title: draft.title, due: day == 0 ? at(0, 23, 45) : at(day, 9), archives: false)
        }
        for (title, date) in [("Renouveler la carte de transport", at(-3, 9)), ("Racheter du café", nil), ("Appeler le garage pour la révision", at(0, 23, 30)), ("Préparer les étiquettes pour le marché de samedi, sans oublier les prix", at(1, 14, 30)), ("Déposer les affiches", at(3, 9)), ("Réserver le stand de printemps", at(20, 10)), ("Payer l’atelier", at(-1, 9)), ("Arroser les plantes", nil)] { box.writeTodo(title: title, due: date) }
        if let date = at(0, 23, 50) { box.writeTodo(title: "Sauvegarder les photos", due: date, repeats: Cadence(.day, from: date)) }
        if let date = at(-1, 8) { box.writeTodo(title: "Arroser les semis", due: date, repeats: Cadence(.day, every: 2, from: date)) }
        if let date = at(3, 9) { box.writeTodo(title: "Envoyer les factures du mois", due: date, repeats: Cadence(.month, from: date)) }
        for one in box.openTodos where ["Payer l’atelier", "Arroser les plantes"].contains(one.title) { box.check(one) }
        // « -taches fini » : tout est coché.
        if UserDefaults.standard.string(forKey: "taches") == "fini" { box.openTodos.forEach { box.check($0) } }
        box.hideNotice()
        place = .todos
    }
    /// « -annonce 12 » : une tâche écrite, et six secondes après une tâche tirée d'un e-mail, qui s'annoncent sans attendre la minute. Avec « -rappels YES ».
    private func poseAlerts(_ box: Mailbox, in seconds: Double) async {
        for _ in 0..<80 where box.conversations.count < 4 { try? await Task.sleep(for: .milliseconds(50)) }
        box.writeTodo(title: "Appeler le garage", due: Date().addingTimeInterval(seconds))
        guard let row = box.conversations.first(where: { $0.kind == .person && !$0.isService }) else { return }
        let draft = box.draftTodo(row)
        box.addTodo(draft, title: draft.title, due: Date().addingTimeInterval(seconds + 6), archives: false)
        box.hideNotice()
    }
    /// « -logos marque.fr,autre.com » : de vrais logos publics à la place de ceux des services de la démo, dans l'ordre de la liste.
    private func poseLogos(_ box: Mailbox, _ sites: String) async {
        for _ in 0..<80 where box.conversations.count < 4 { try? await Task.sleep(for: .milliseconds(50)) }
        let firms = box.conversations.compactMap { row in row.people.first.flatMap { Faces.shared.firm($0, isService: row.isService) } }
        for (site, firm) in zip(sites.split(separator: ",").map(String.init), firms) { NSLog("Pli : logo %@ : %@", site, await Faces.shared.borrow(site, for: firm)) }
    }
    /// « -onglet inbox », « -ouvre p:adresse », « -dossier TRASH », « -tri YES » : poser l'écran voulu pour une capture.
    func pose() {
        let defaults = UserDefaults.standard
        switch defaults.string(forKey: "onglet") {
        case "accueil": place = .home
        case "taches": place = .todos
        case "contacts": place = .people
        case "recherche": place = .search
        default: break
        }
        if let folder = defaults.string(forKey: "dossier") { box?.setView(folder) }
        if let key = defaults.string(forKey: "ouvre") { open(key) }
        // « -suivi YES » : un message suivi dont le jour arrive aussitôt, sans réponse.
        if defaults.bool(forKey: "suivi"), let box { Task { await poseFollowed(box) } }
        if defaults.string(forKey: "taches") != nil, let box { Task { await poseTodos(box) } }
        if let sites = defaults.string(forKey: "logos"), let box { Task { await poseLogos(box, sites) } }
        if let seconds = defaults.string(forKey: "annonce").flatMap(Double.init), let box { Task { await poseAlerts(box, in: seconds) } }
        // « -lache YES » : le réseau coupe en plein envoi, personne ne sait si Gmail a reçu le message.
        CutTransport.dropsSending = defaults.bool(forKey: "lache")
        // « -mesure p:adresse » : compte ce que coûte chaque image, voir `Meter`.
        if let key = defaults.string(forKey: "mesure"), let box { Task { await Meter().run(box, self, key) } }
        if defaults.bool(forKey: "tri") { sort() }
        if defaults.bool(forKey: "reglages") { showsSettings = true }
        if defaults.bool(forKey: "dossiers") { showsSide = true }
        switch defaults.string(forKey: "panneau") { case "filtres": panel = .filters; case "menage": panel = .clutter; case "neuf": panel = .fresh; case "infos": panel = .info; default: break }
    }
}
#endif
