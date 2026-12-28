import BackgroundTasks
import Observation
import PliKit
import UIKit
import UserNotifications

/// Ce que Pli annonce quand il n'est pas à l'écran : les messages de personnes, et les tâches à leur heure.
/// Il n'y a aucun serveur derrière. Les tâches datées sont confiées à l'iPhone, qui les annonce à la minute ; pour les messages, c'est lui qui décide quand laisser Pli relever le courrier.
@MainActor final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    static let task = (Bundle.main.bundleIdentifier ?? "app.pli.ios") + ".releve"
    private unowned let app: AppModel
    private let center = UNUserNotificationCenter.current()
    private var defaults: UserDefaults { .standard }
    /// Une déconnexion efface ce qu'on savait ; la boîte suivante n'annonce pas son passé.
    private var since: Date {
        get { defaults.object(forKey: "annonceDepuis") as? Date ?? Date() }
        set { defaults.set(newValue, forKey: "annonceDepuis") }
    }
    private var told: [String] {
        get { defaults.stringArray(forKey: "annonces") ?? [] }
        set { defaults.set(Array(newValue.suffix(200)), forKey: "annonces") }
    }

    init(_ app: AppModel) {
        self.app = app
        super.init()
        center.delegate = self
    }
    /// Une fois la première boîte prête à s'ouvrir.
    func start() { watchBadge(); watchTodos(); center.setNotificationCategories([Self.mail]) }

    /// Appui long sur l'annonce d'un message : le ranger sans ouvrir Pli, ou y répondre, clavier prêt.
    private static let mail = UNNotificationCategory(identifier: "message", actions: [
        UNNotificationAction(identifier: "repondre", title: "Répondre", options: .foreground, icon: .init(systemImageName: "arrowshape.turn.up.left")),
        UNNotificationAction(identifier: "archiver", title: "Archiver", options: [], icon: .init(systemImageName: "archivebox")),
    ], intentIdentifiers: [])

    /* --- L'accord de l'iPhone --- */

    func allow() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false }
    func isRefused() async -> Bool { await center.notificationSettings().authorizationStatus == .denied }

    /* --- Les messages --- */

    /// Tout ce qui était là quand on a quitté Pli est vu : seule la suite s'annonce.
    func left() {
        since = Date()
        #if DEBUG
        // « -releve 6 » : le réveil que l'iPhone donnerait, six secondes après avoir quitté Pli.
        if let seconds = defaults.string(forKey: "releve").flatMap(Double.init) {
            let hold = UIApplication.shared.beginBackgroundTask()
            Task { try? await Task.sleep(for: .seconds(seconds)); await refresh(); UIApplication.shared.endBackgroundTask(hold) }
        }
        #endif
        guard app.session.preferences.notifications, app.box?.me.demo == false else { return }
        ask()
    }
    /// Demandé avant d'envoyer : si l'iPhone nous coupe au milieu, il nous réveillera quand même.
    func leaving(_ box: Mailbox) { if !box.me.demo, box.hasUnsent { ask() } }
    /// Ce qui n'a pas pu partir en quittant Pli : l'iPhone le réveillera pour ça aussi, et un envoi raté se dit.
    func stayed(_ box: Mailbox) {
        guard !box.me.demo, box.hasUnsent else { return }
        ask()
        for mail in box.outbox { if case .failed = mail.status { failed(mail) } }
    }
    private func failed(_ mail: Pending) {
        let id = "envoi:\(mail.id.uuidString)"
        guard !told.contains(id) else { return }
        told.append(id)
        let content = UNMutableNotificationContent()
        content.title = "Un message n’est peut-être pas parti"
        content.body = "Touche pour l’ouvrir et le renvoyer."
        content.sound = .default
        if mail.key != "none" { content.userInfo = ["key": mail.key] }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { @Sendable _ in }
    }
    func came() { center.removeAllDeliveredNotifications() }

    func announce(_ message: MessageMeta, _ key: String) {
        guard let box = app.box, app.session.preferences.notifications, UIApplication.shared.applicationState != .active,
              message.date >= since, box.shouldNotify(message), !told.contains(message.id) else { return }
        told.append(message.id)
        let content = UNMutableNotificationContent()
        content.title = displayName(message.from)
        content.subtitle = stripSubjectPrefix(message.subject)
        content.body = message.snippet
        content.sound = .default
        content.threadIdentifier = key
        content.categoryIdentifier = Self.mail.identifier
        content.userInfo = ["key": key, "thread": message.threadId]
        center.add(UNNotificationRequest(identifier: message.id, content: content, trigger: nil)) { @Sendable _ in }
    }

    /// Demande à l'iPhone de réveiller Pli. Un quart d'heure au plus tôt ; il choisit le moment selon la batterie et les habitudes.
    private func ask() {
        let request = BGAppRefreshTaskRequest(identifier: Self.task)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        // Refusé si l'actualisation en arrière-plan est coupée dans Réglages : les réglages de Pli le disent.
        try? BGTaskScheduler.shared.submit(request)
    }
    /// L'iPhone vient de réveiller Pli, souvent sans l'avoir gardé en mémoire.
    func refresh() async {
        if app.session.preferences.notifications { ask() }
        // Tant que Google n'a pas confirmé le compte, un relevé rend la main sans rien lire : le lancement passe d'abord.
        await app.start()
        await app.box?.sync()
        guard let box = app.box else { return }
        // L'iPhone peut nous rendormir juste après : ce qui attendait le réseau part maintenant.
        await box.flush()
        // Une tâche notée sur le Mac s'annonce ici à son heure, même si Pli n'a pas été rouvert.
        await box.matchNow()
        stayed(box)
        guard app.session.preferences.notifications else { return }
        // Pli vient de se relancer : ce qui est arrivé entre-temps est déjà dans sa liste, il ne le voit pas « arriver ».
        for conversation in box.conversations {
            for message in conversation.threads.flatMap(\.messages) where message.has("INBOX") && message.has("UNREAD") { announce(message, conversation.key) }
        }
        try? await center.setBadgeCount(box.alerting)
    }

    /* --- La pastille de l'icône --- */

    private func watchBadge() {
        let count = withObservationTracking { app.session.preferences.notifications ? app.box?.alerting ?? 0 : 0 } onChange: { [weak self] in
            Task { @MainActor in self?.watchBadge() }
        }
        center.setBadgeCount(count) { @Sendable _ in }
    }

    /* --- Les tâches datées --- */

    private func watchTodos() {
        let list = withObservationTracking { app.box.flatMap { announces($0) ? $0.pendingTodos : nil } } onChange: { [weak self] in
            Task { @MainActor in self?.watchTodos() }
        }
        guard let list else { return }
        Task {
            // Une date vient d'être choisie : c'est le moment où l'accord se comprend. Il n'est demandé qu'une fois.
            if !list.isEmpty, app.isFront { _ = await allow() }
            schedule()
        }
    }
    /// La démo ne programme pas ses tâches inventées.
    private func announces(_ box: Mailbox) -> Bool {
        #if DEBUG
        if defaults.bool(forKey: "rappels") { return true }
        #endif
        return !box.me.demo
    }
    private func schedule() {
        center.getPendingNotificationRequests { @Sendable [weak self] pending in
            let known = Set(pending.map(\.identifier).filter { $0.hasPrefix("rappel:") })
            Task { @MainActor in self?.schedule(over: known) }
        }
    }
    /// L'état du moment, pas celui de la demande : deux gestes rapprochés ne se défont pas l'un l'autre.
    private func schedule(over known: Set<String>) {
        guard let box = app.box else { return }
        let list = announces(box) ? box.pendingTodos.compactMap { todo in todo.reminder.map { (todo, $0.due) } } : []
        let wanted = Dictionary(list.map { ("rappel:\($0.id.uuidString):\(Int($1.timeIntervalSince1970)):\($0.title)", ($0, $1)) }, uniquingKeysWith: { a, _ in a })
        center.removePendingNotificationRequests(withIdentifiers: known.filter { wanted[$0] == nil })
        for (id, (todo, due)) in wanted where !known.contains(id) && due > Date() { program(todo, due, id) }
    }
    private func program(_ todo: Todo, _ due: Date, _ id: String) {
        let conversation = app.box?.subject(of: todo)
        guard conversation != nil || todo.isFree else { return }
        let content = UNMutableNotificationContent()
        content.title = todo.title
        content.sound = .default
        if let conversation {
            content.body = todo.reminder?.unlessAnswered == true ? "Regarde si \(conversation.title) t’a répondu depuis." : "\(conversation.title) · \(conversation.subject)"
            content.threadIdentifier = conversation.key
            content.userInfo = ["key": conversation.key]
        } else {
            content.body = "C’est le moment que tu avais choisi."
            content.userInfo = ["todo": todo.id.uuidString]
        }
        let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: due)
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: UNCalendarNotificationTrigger(dateMatching: date, repeats: false))) { @Sendable _ in }
    }

    /// Après une déconnexion, plus rien de cette boîte ne doit s'annoncer.
    func forget() {
        center.removeAllDeliveredNotifications()
        center.removeAllPendingNotificationRequests()
        center.setBadgeCount(0) { @Sendable _ in }
        BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.task)
        defaults.removeObject(forKey: "annonces")
        since = Date()
    }

    /* --- Ce que le système nous dit --- */

    /// Pli ouvert, seule une tâche qui arrive à son heure se montre : un nouveau message se voit déjà dans la liste.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification, withCompletionHandler done: @escaping (UNNotificationPresentationOptions) -> Void) {
        done(notification.request.identifier.hasPrefix("rappel:") ? [.banner, .list, .sound] : [])
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse, withCompletionHandler done: @escaping () -> Void) {
        let content = response.notification.request.content, info = content.userInfo, action = response.actionIdentifier
        let title = content.title, subtitle = content.subtitle
        let key = info["key"] as? String, todo = (info["todo"] as? String).flatMap(UUID.init), thread = info["thread"] as? String
        nonisolated(unsafe) let finish = done
        Task { @MainActor in
            switch action {
            case "archiver": if let thread { await archive(thread) { self.missed(title, subtitle, key, thread) } }
            case "repondre": if let key { app.run(.answer(key)) }
            default: if let key { app.run(.see(key)) } else if let todo { app.run(.todo(todo)) }
            }
            finish()
        }
    }
    /// Rangé depuis l'annonce, sans ouvrir Pli : l'iPhone peut nous rendormir juste après, donc Gmail doit le savoir avant.
    private func archive(_ thread: String, lost: @escaping () -> Void) async {
        // Passé son délai, l'iPhone arrête une app qui ne rend pas la main. Une fois écrit, le geste partira au prochain réveil ; avant, il faut dire qu'il n'a pas eu lieu.
        var hold = UIBackgroundTaskIdentifier.invalid, isKept = false, isLost = false
        func lose() { if !isKept, !isLost { isLost = true; lost() } }
        func release() { UIApplication.shared.endBackgroundTask(hold); hold = .invalid }
        hold = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { lose(); release() } }
        defer { release() }
        // La copie locale suffit pour ranger : inutile d'attendre Google, qui l'apprendra juste après.
        let start = Task { await app.start() }
        for _ in 0..<40 where app.box?.held(topic: thread) == nil { try? await Task.sleep(for: .milliseconds(50)) }
        if let box = app.box, let topic = box.held(topic: thread) {
            box.archive([topic])
            isKept = true
            await start.value
            await (app.box ?? box).flush()
            try? await center.setBadgeCount((app.box ?? box).alerting)
            return
        }
        await start.value
        guard let box = app.box else { return lose() }
        // Pli vient peut-être de se réveiller : le message n'est pas encore dans sa liste.
        for _ in 0..<5 where box.held(topic: thread) == nil {
            await box.sync()
            if box.held(topic: thread) == nil { try? await Task.sleep(for: .seconds(1)) }
        }
        guard !isLost, let topic = box.held(topic: thread) else { return lose() }
        box.archive([topic])
        isKept = true
        await box.flush()
        try? await center.setBadgeCount(box.alerting)
    }
    /// L'annonce a disparu en touchant « Archiver » : sans ce mot, on croirait le message rangé.
    private func missed(_ title: String, _ subtitle: String, _ key: String?, _ thread: String) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.subtitle = subtitle
        content.body = "Pas encore archivé : Pli n’a pas pu le retrouver. Touche pour l’ouvrir."
        content.userInfo = ["key": key, "thread": thread].compactMapValues { $0 }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { @Sendable _ in }
    }
}
