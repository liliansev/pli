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
        app = AppModel(Session(readsOnly: defaults.bool(forKey: "lectureSeule")))
        super.init()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        center?.delegate = self
        QuietMenus.install()
        let session = app.session
        session.onOpen = { [weak self] box in self?.wire(box) }
        session.onClose = { [weak self] in self?.app.closeAll(); self?.badge(0) }
        Task { await session.start(); app.openWaitingMail() }
        watchBadge()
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
        // Boîte séparée : seules les personnes dérangent.
        if let box = app.box, box.preferences.splitsInbox, box.shelf(of: key) == .news { return }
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
            let work = Task {
                for model in Array(box.composers.values) { await model.close() }
                await box.flush()
            }
            // Gmail muet : on n'empêche pas le Mac de s'éteindre pour autant.
            let limit = Task {
                try await Task.sleep(for: .seconds(20))
                sender.reply(toApplicationShouldTerminate: true)
            }
            await work.value
            limit.cancel()
            guard box.outbox.contains(where: { if case .failed = $0.status { true } else { false } }) else { return sender.reply(toApplicationShouldTerminate: true) }
            let alert = NSAlert()
            alert.messageText = "Un message n'est pas parti"
            alert.informativeText = "Si tu quittes maintenant, il sera perdu. Reviens dans la discussion pour réessayer."
            alert.addButton(withTitle: "Rester")
            alert.addButton(withTitle: "Quitter quand même")
            sender.reply(toApplicationShouldTerminate: alert.runModal() == .alertSecondButtonReturn)
        }
        return .terminateLater
    }
}
