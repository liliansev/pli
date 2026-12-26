import AppKit
import PliKit
import UserNotifications

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    let app: AppModel
    /// Hors d'une app assemblée, le centre de notifications n'existe pas.
    private let center = Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()

    override init() {
        Typeface.register()
        let defaults = UserDefaults.standard
        // Quitter fenêtre fermée ne doit pas rouvrir Pli sans fenêtre. Sa taille et sa place sont gardées à part.
        defaults.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        app = AppModel(Session(readsOnly: defaults.bool(forKey: "lectureSeule")))
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        center?.delegate = self
        QuietMenus.install()
        let session = app.session
        session.onOpen = { [weak self] box in self?.wire(box) }
        session.onClose = { [weak self] in
            self?.app.closeAll()
            self?.badge(0)
            // Après une déconnexion, plus rien de cette boîte ne doit s'annoncer.
            Task { self?.schedule() }
        }
        Task { await session.start(); app.openWaitingMail() }
        watchBadge()
        watchReminders()
        #if DEBUG
        Pilot.shared.start(app)
        #endif
    }

    private func wire(_ box: Mailbox) {
        box.isActive = app.isFront
        box.onReopen = { [weak self] id in self?.app.open(id) }
        box.onIncoming = { [weak self] message, key in self?.announce(message, key) }
    }

    /* --- Pastille du Dock --- */

    private func watchBadge() {
        let unread = withObservationTracking { app.box?.alerting ?? 0 } onChange: { [weak self] in
            Task { @MainActor in self?.watchBadge() }
        }
        badge(unread)
    }
    private func badge(_ count: Int) { NSApp.dockTile.badgeLabel = count > 0 ? String(count) : nil }

    /* --- Notifications --- */

    private func announce(_ message: MessageMeta, _ key: String) {
        if let box = app.box, !box.shouldNotify(message) { return }
        // Ce qui est déjà sous les yeux ne s'annonce pas.
        guard let center, app.session.preferences.notifications, !(NSApp.isActive && app.isFront && app.box?.openKey == key) else { return }
        let content = UNMutableNotificationContent()
        content.title = displayName(message.from)
        content.subtitle = stripSubjectPrefix(message.subject)
        content.body = message.snippet
        content.sound = .default
        content.threadIdentifier = key
        content.userInfo = ["key": key]
        center.add(UNNotificationRequest(identifier: message.id, content: content, trigger: nil)) { @Sendable _ in }
    }

    /* --- Rappels --- */

    /// Le Mac les annonce à l'heure dite, même si Pli est fermé.
    private func watchReminders() {
        let list = withObservationTracking { app.box.flatMap { $0.me.demo ? nil : $0.pendingReminders } } onChange: { [weak self] in
            Task { @MainActor in self?.watchReminders() }
        }
        guard let list else { return }
        Task {
            if !list.isEmpty { _ = await allowNotifications() }
            schedule()
        }
    }
    private func schedule() {
        center?.getPendingNotificationRequests { @Sendable [weak self] pending in
            let known = Set(pending.map(\.identifier).filter { $0.hasPrefix("rappel:") })
            Task { @MainActor in self?.schedule(over: known) }
        }
    }
    /// L'état du moment, pas celui de la demande : deux gestes rapprochés ne se défont pas l'un l'autre.
    private func schedule(over known: Set<String>) {
        // Pas de boîte ouverte, au lancement par exemple : ce qui est programmé le reste. Une déconnexion a déjà effacé les siens.
        guard let box = app.box else {
            let kept = app.session.preferences.reminderIDs
            return center?.removePendingNotificationRequests(withIdentifiers: known.filter { !kept.contains($0.split(separator: ":").dropFirst().first.map(String.init) ?? "") }) ?? ()
        }
        let list = box.me.demo ? [] : box.pendingReminders
        let wanted = Dictionary(list.map { ("rappel:\($0.id.uuidString):\(Int($0.due.timeIntervalSince1970))", $0) }, uniquingKeysWith: { a, _ in a })
        center?.removePendingNotificationRequests(withIdentifiers: known.filter { wanted[$0] == nil })
        for (id, reminder) in wanted where !known.contains(id) && reminder.due > Date() { program(reminder, id) }
    }
    private func program(_ reminder: Reminder, _ id: String) {
        guard let center, let conversation = app.box?.subject(of: reminder) else { return }
        let content = UNMutableNotificationContent()
        content.title = "\(reminder.unlessAnswered ? "Relance" : "Rappel") : \(conversation.title)"
        content.body = reminder.unlessAnswered ? "Toujours rien sur « \(conversation.subject) » ?" : conversation.subject
        content.sound = .default
        content.threadIdentifier = conversation.key
        content.userInfo = ["key": conversation.key]
        let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: reminder.due)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))) { @Sendable _ in }
    }

    /// Demande l'accord du Mac. Faux : c'est refusé dans les réglages du système.
    func allowNotifications() async -> Bool { (try? await center?.requestAuthorization(options: [.alert, .sound, .badge])) ?? false }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let key = response.notification.request.content.userInfo["key"] as? String
        Task { @MainActor in if let key { openFromNotification(key) } }
        done()
    }
    private func openFromNotification(_ key: String) {
        guard let box = app.box else { return }
        app.showMain()
        box.reveal(key)
        // Un rappel qu'on vient d'annoncer n'attend pas le prochain relevé.
        Task { await box.landReminders() }
    }

    /* --- Vie de l'app --- */

    /// La fenêtre se rouvre à la taille et à la place où on l'a laissée.
    func applicationWillTerminate(_ notification: Notification) {
        // « main » : le nom sous lequel SwiftUI relit la fenêtre principale à l'ouverture.
        NSApp.windows.first { $0.identifier?.rawValue == "main" }?.saveFrame(usingName: "main")
    }

    // Fenêtre fermée, Pli continue de relever le courrier.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { app.showMain() }
        return true
    }
    func application(_ application: NSApplication, open urls: [URL]) { app.open(urls) }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard app.box != nil else { return nil }
        let menu = NSMenu()
        menu.addItem(EntryItem(Entry("Nouveau message", "square.and.pencil") { [weak self] in NSApp.activate(); self?.app.compose() }))
        return menu
    }

    /// Quitter ne perd rien : ce qui attend part, ce qui est commencé devient un brouillon.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard let box = app.box, box.hasUnsent || !box.composers.isEmpty else { return .terminateNow }
        Task {
            let models = Array(box.composers.values)
            let work = Task {
                for model in models { await model.close() }
                await box.flush()
            }
            // Gmail muet : on n'empêche pas le Mac de s'éteindre pour autant.
            let limit = Task {
                try await Task.sleep(for: .seconds(20))
                sender.reply(toApplicationShouldTerminate: true)
            }
            await work.value
            limit.cancel()
            let lost = models.filter(\.isLost), kept = box.outbox.count
            guard !lost.isEmpty || kept > 0 else { return sender.reply(toApplicationShouldTerminate: true) }
            let alert = NSAlert()
            if !lost.isEmpty {
                alert.messageText = "Ton brouillon n'est pas enregistré"
                alert.informativeText = "Gmail ne répond pas. Si tu quittes maintenant, ce que tu as écrit sera perdu."
            } else {
                alert.messageText = kept > 1 ? "\(kept) messages ne sont pas encore partis" : "Un message n'est pas encore parti"
                alert.informativeText = kept > 1 ? "Ils sont gardés sur ce Mac. Rouvre Pli avec une connexion pour les envoyer." : "Il est gardé sur ce Mac. Rouvre Pli avec une connexion pour l'envoyer."
            }
            alert.addButton(withTitle: "Rester")
            alert.addButton(withTitle: lost.isEmpty ? "Quitter" : "Quitter quand même")
            let leaves = alert.runModal() == .alertSecondButtonReturn
            if !leaves { lost.forEach { $0.reopen() } }
            sender.reply(toApplicationShouldTerminate: leaves)
        }
        return .terminateLater
    }
}
