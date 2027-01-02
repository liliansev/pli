import AppKit
import PliKit
import UserNotifications

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, UNUserNotificationCenterDelegate {
    /// SwiftUI garde pour lui la place de `NSApp.delegate` et ne fait que nous transmettre ses messages : y chercher cette classe ne donne rien.
    private(set) static weak var shared: AppDelegate?
    let app: AppModel
    /// Hors d'une app assemblée, le centre de notifications n'existe pas.
    private let center: UNUserNotificationCenter?
    /// Là où passent les demandes d'une IA. Fermée, il n'y a rien à trouver.
    private var door: AIDoor?

    override init() {
        let defaults = UserDefaults.standard
        // Quitter fenêtre fermée ne doit pas rouvrir Pli sans fenêtre. Sa taille et sa place sont gardées à part.
        defaults.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
        center = Start.isPresentation || Bundle.main.bundleIdentifier == nil ? nil : UNUserNotificationCenter.current()
        app = AppModel(Start.isPresentation ? .forPresentation() : Session(readsOnly: defaults.bool(forKey: "lectureSeule")))
        super.init()
        Self.shared = self
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        center?.delegate = self
        center?.setNotificationCategories(NoticeAction.categories)
        QuietMenus.install()
        TabKey.install(app)
        SideButtons.install(app)
        RowKeys.install(app)
        let session = app.session
        if !session.isPresentation { Updates.shared.start() }
        session.onOpen = { [weak self] box in self?.wire(box) }
        session.onClose = { [weak self] _ in
            self?.app.closeAll()
            self?.badge(0)
            // Après une déconnexion, plus rien de cette boîte ne doit s'annoncer.
            self?.center?.removeAllDeliveredNotifications()
            Task { self?.schedule() }
        }
        #if DEBUG
        // « -notification clé » : comme un clic sur une notification quand Pli est fermé.
        if let key = UserDefaults.standard.string(forKey: "notification") { app.reveal(key) }
        #endif
        Task { await session.start(); app.openWaitingMail() }
        if !session.isPresentation {
            watchBadge()
            watchReminders()
            watchDoor()
        }
        #if DEBUG
        Pilot.shared.start(app)
        #endif
    }

    private func wire(_ box: Mailbox) {
        box.isActive = app.isFront
        box.onReopen = { [weak self] id in self?.app.open(id) }
        box.onGo = { [weak self] thread, message in self?.app.go(to: thread, message: message) }
        box.onIncoming = { [weak self] message, key in self?.announce(message, key) }
        app.resumeCopy(box)
        // La boîte s'affiche juste après cet appel.
        Task { app.openWaitingKey(); app.openWaitingMail() }
    }

    /* --- Mon IA --- */

    private func watchDoor() {
        let opens = withObservationTracking { app.session.preferences.opensToAI } onChange: { [weak self] in Task { @MainActor in self?.watchDoor() } }
        guard opens != (door != nil) else { return }
        door?.shut()
        let session = app.session
        door = opens ? AIDoor { await session.serve($0) } : nil
    }

    /* --- Pastille du Dock --- */

    private func watchBadge() {
        let unread = withObservationTracking { app.box?.alerting ?? 0 } onChange: { [weak self] in
            Task { @MainActor in self?.watchBadge() }
        }
        badge(unread)
        tidyNotices()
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
        content.userInfo = ["key": key, "thread": message.threadId]
        content.categoryIdentifier = NoticeAction.mail
        center.add(UNNotificationRequest(identifier: message.id, content: content, trigger: nil)) { @Sendable _ in }
    }

    /// Lu, archivé ou coché ailleurs : le centre de notifications n'en parle plus.
    private func tidyNotices() {
        center?.getDeliveredNotifications { @Sendable [weak self] shown in
            let told = shown.map { NoticeTarget($0.request) }
            Task { @MainActor in
                guard let self, let box = self.app.box else { return }
                self.center?.removeDeliveredNotifications(withIdentifiers: told.filter { !$0.isWaiting(in: box) }.map(\.id))
            }
        }
    }

    /* --- Les tâches datées --- */

    /// Le Mac les annonce à l'heure dite, même si Pli est fermé.
    private func watchReminders() {
        let list = withObservationTracking { app.box.flatMap { $0.me.demo ? nil : $0.pendingTodos } } onChange: { [weak self] in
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
        let list = box.me.demo ? [] : box.pendingTodos.compactMap { todo in todo.reminder.map { (todo, $0.due) } }
        let wanted = Dictionary(list.map { ("rappel:\($0.id.uuidString):\(Int($1.timeIntervalSince1970)):\($0.title)", ($0, $1)) }, uniquingKeysWith: { a, _ in a })
        center?.removePendingNotificationRequests(withIdentifiers: known.filter { wanted[$0] == nil })
        for (id, (todo, due)) in wanted where !known.contains(id) && due > Date() { program(todo, due, id) }
    }
    private func program(_ todo: Todo, _ due: Date, _ id: String) {
        let conversation = app.box?.subject(of: todo)
        guard let center, conversation != nil || todo.isFree else { return }
        let content = UNMutableNotificationContent()
        content.title = todo.title
        content.sound = .default
        content.categoryIdentifier = NoticeAction.task
        if let conversation {
            content.body = todo.reminder?.unlessAnswered == true ? "Toujours pas de réponse de \(conversation.title) ?" : "\(conversation.title) · \(conversation.subject)"
            content.threadIdentifier = conversation.key
            content.userInfo = ["key": conversation.key, "todo": todo.id.uuidString]
        } else {
            content.body = "C’est le moment que tu avais choisi."
            content.userInfo = ["todo": todo.id.uuidString]
        }
        let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))) { @Sendable _ in }
    }

    /// Demande l'accord du Mac. Faux : c'est refusé dans les réglages du système.
    func allowNotifications() async -> Bool { (try? await center?.requestAuthorization(options: [.alert, .sound, .badge])) ?? false }

    /// On a déjà répondu non : demander encore ne montrerait plus rien.
    func notificationsAreRefused() async -> Bool {
        #if DEBUG
        if UserDefaults.standard.bool(forKey: "refuse") { return true }
        #endif
        return await center?.notificationSettings().authorizationStatus == .denied
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done([.banner, .list, .sound])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let target = NoticeTarget(response.notification.request), action = NoticeAction(rawValue: response.actionIdentifier)
        Task { @MainActor in await app.answer(target, action) }
        done()
    }

    /* --- Vie de l'app --- */

    /// La fenêtre se rouvre à la taille et à la place où on l'a laissée.
    func applicationWillTerminate(_ notification: Notification) {
        CodeClipboard.shared.clearIfUnchanged()
        // « main » : le nom sous lequel SwiftUI relit la fenêtre principale à l'ouverture.
        NSApp.windows.first { $0.identifier?.rawValue == "main" }?.saveFrame(usingName: "main")
    }

    func applicationDidBecomeActive(_ notification: Notification) { app.catchUpCopy(); tidyNotices() }

    // Fenêtre fermée, Pli continue de relever le courrier.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        if !hasVisibleWindows { app.showMain() }
        return true
    }
    func application(_ application: NSApplication, open urls: [URL]) { if !app.session.isPresentation { app.open(urls) } }

    func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        guard app.box != nil else { return nil }
        let menu = NSMenu()
        menu.addItem(EntryItem(Entry("Nouveau message", "square.and.pencil") { [weak self] in NSApp.activate(); self?.app.compose() }))
        return menu
    }

    /// Quitter ne perd rien : ce qui attend part, ce qui est commencé devient un brouillon, l'iPhone sait ce qui vient d'être coché.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        guard !app.session.isPresentation, let box = app.box, box.hasUnsent || !box.composers.isEmpty || app.session.preferences.copiesTodos else { return .terminateNow }
        Task {
            var (isOver, isMatched) = (false, false)
            Task { await box.matchNow(); isMatched = true }
            Task {
                for model in Array(box.composers.values) { await model.close() }
                await box.flush()
                isOver = true
            }
            // Gmail muet : on n'empêche pas le Mac de s'éteindre pour autant.
            let start = Date()
            while !isOver && start.timeIntervalSinceNow > -20 || !isMatched && start.timeIntervalSinceNow > -3 { try? await Task.sleep(for: .milliseconds(50)) }
            // Les fenêtres se ferment l'une après l'autre : celles qui attendaient leur tour sont gardées sur ce Mac.
            if !isOver { box.park(); await box.saved() }
            let kept = box.outbox.count
            guard isOver, kept > 0 else { return sender.reply(toApplicationShouldTerminate: true) }
            let alert = NSAlert()
            alert.messageText = kept > 1 ? "\(kept) messages ne sont pas encore partis" : "Un message n’est pas encore parti"
            alert.informativeText = kept > 1 ? "Ils sont gardés sur ce Mac. Rouvre Pli avec une connexion pour les envoyer." : "Il est gardé sur ce Mac. Rouvre Pli avec une connexion pour l’envoyer."
            alert.addButton(withTitle: "Rester")
            alert.addButton(withTitle: "Quitter")
            sender.reply(toApplicationShouldTerminate: alert.runModal() == .alertSecondButtonReturn)
        }
        return .terminateLater
    }
}
