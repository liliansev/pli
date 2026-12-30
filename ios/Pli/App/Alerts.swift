import BackgroundTasks
import Observation
import PliKit
import UIKit
import UserNotifications

/// Ce que Pli annonce quand il n'est pas à l'écran : les messages de personnes, et les tâches à leur heure.
/// Il n'y a aucun serveur derrière. Les tâches datées sont confiées à l'iPhone, qui les annonce à la minute ; pour les messages, c'est lui qui décide quand laisser Pli relever le courrier.
@MainActor final class Alerts: NSObject, UNUserNotificationCenterDelegate {
    private static let sending = "envoi:"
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
    func start() { watchBadge(); watchTodos(); center.setNotificationCategories(AlertAction.categories) }

    /* --- L'accord de l'iPhone --- */

    func allow() async -> Bool { (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false }
    func isRefused() async -> Bool { await center.notificationSettings().authorizationStatus == .denied }

    /* --- Les messages --- */

    /// Tout ce qui était là quand on a quitté Pli est vu : seule la suite s'annonce. L'heure est celle de Gmail : un message arrivé juste avant de quitter, pas encore relevé, s'annonce aussi.
    func left() {
        since = app.box?.lastArrival ?? Date()
        #if DEBUG
        // « -releve 6 » : le réveil que l'iPhone donnerait, six secondes après avoir quitté Pli.
        if let seconds = defaults.string(forKey: "releve").flatMap(Double.init) {
            let hold = UIApplication.shared.beginBackgroundTask()
            Task { try? await Task.sleep(for: .seconds(seconds)); await refresh(); UIApplication.shared.endBackgroundTask(hold) }
        }
        #endif
        if app.box?.me.demo == false, wakes { ask() }
    }
    /// L'iPhone doit réveiller Pli de temps en temps : pour les nouveaux messages, ou pour une tâche notée sur un autre appareil.
    private var wakes: Bool { app.session.preferences.notifications || app.session.preferences.copiesTodos }
    /// Demandé avant d'envoyer : si l'iPhone nous coupe au milieu, il nous réveillera quand même.
    func leaving(_ box: Mailbox) { if !box.me.demo, box.hasUnsent { ask() } }
    /// Ce qui n'a pas pu partir en quittant Pli : l'iPhone le réveillera pour ça aussi, et un envoi raté se dit.
    func stayed(_ box: Mailbox) {
        guard !box.me.demo, box.hasUnsent else { return }
        ask()
        for mail in box.outbox { if case .failed = mail.status { failed(mail) } }
    }
    private func failed(_ mail: Pending) {
        let id = Self.sending + mail.id.uuidString
        guard !told.contains(id) else { return }
        told.append(id)
        let content = UNMutableNotificationContent()
        content.title = "Un message n’est \(mail.isDoubtful ? "peut-être " : "")pas parti"
        content.body = mail.isDoubtful ? "Touche pour vérifier avant de le renvoyer." : "Touche pour l’ouvrir et le renvoyer."
        content.sound = .default
        if mail.key != "none" { content.userInfo = ["key": mail.key] }
        center.add(UNNotificationRequest(identifier: id, content: content, trigger: nil)) { @Sendable _ in }
    }
    func came() {
        center.removeAllDeliveredNotifications()
        // Renvoyé, puis raté encore : c'est à redire.
        told.removeAll { $0.hasPrefix(Self.sending) }
    }

    func announce(_ message: MessageMeta, _ key: String) {
        guard let box = app.box, app.session.preferences.notifications, UIApplication.shared.applicationState != .active,
              message.date > since, box.shouldNotify(message), !told.contains(message.id) else { return }
        told.append(message.id)
        let content = UNMutableNotificationContent()
        content.title = displayName(message.from)
        content.subtitle = stripSubjectPrefix(message.subject)
        content.body = message.snippet
        content.sound = .default
        content.threadIdentifier = key
        content.categoryIdentifier = AlertAction.mail
        content.userInfo = ["key": key, "thread": message.threadId, "mail": message.id]
        center.add(UNNotificationRequest(identifier: message.id, content: content, trigger: nil)) { @Sendable _ in }
    }

    /// Demande à l'iPhone de réveiller Pli. Un quart d'heure au plus tôt ; il choisit le moment selon la batterie et les habitudes.
    private func ask() {
        let request = BGAppRefreshTaskRequest(identifier: Self.task)
        request.earliestBeginDate = Date(timeIntervalSinceNow: 15 * 60)
        // Refusé si l'actualisation en arrière-plan est coupée dans Réglages : les réglages de Pli le disent.
        try? BGTaskScheduler.shared.submit(request)
    }
    /// L'iPhone vient de réveiller Pli. Il reprend la main quand il veut : lui faire attendre la fin d'une lecture lente, ce serait se faire arrêter.
    func refresh() async {
        let (isOver, over) = AsyncStream<Void>.makeStream()
        Task { await catchUp(); over.finish() }
        for await _ in isOver {}
    }
    /// Souvent, Pli n'était plus en mémoire.
    private func catchUp() async {
        if wakes { ask() }
        // Tant que Google n'a pas confirmé le compte, un relevé rend la main sans rien lire : le lancement passe d'abord.
        await app.start()
        await app.box?.sync()
        guard let box = app.box else { return }
        // Pli vient de se relancer : ce qui est arrivé entre-temps est déjà dans sa liste, il ne le voit pas « arriver ». C'est dit d'abord : la suite attend parfois longtemps le réseau.
        for conversation in box.conversations {
            for message in conversation.threads.flatMap(\.messages) where message.has("INBOX") && message.has("UNREAD") { announce(message, conversation.key) }
        }
        // L'iPhone peut nous rendormir juste après : ce qui attendait le réseau part maintenant.
        await box.flush()
        // Une tâche notée sur le Mac s'annonce ici à son heure, même si Pli n'a pas été rouvert.
        await box.matchNow()
        await schedule()
        stayed(box)
        await sweep()
        try? await center.setBadgeCount(badge)
    }
    /// Lu, archivé ou coché sur le Mac ou dans Gmail : l'annonce restée sur l'iPhone s'en va aussi.
    private func sweep() async {
        let shown = await withCheckedContinuation { next in center.getDeliveredNotifications { @Sendable in next.resume(returning: $0.map { Told($0.request) }) } }
        guard let box = app.box else { return }
        center.removeDeliveredNotifications(withIdentifiers: shown.filter { !$0.isWaiting(in: box) }.map(\.id))
    }

    /* --- La pastille de l'icône --- */

    private var badge: Int { app.session.preferences.notifications ? app.box?.alerting ?? 0 : 0 }
    private func watchBadge() {
        let count = withObservationTracking { badge } onChange: { [weak self] in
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
            await schedule()
        }
    }
    /// La démo ne programme pas ses tâches inventées.
    private func announces(_ box: Mailbox) -> Bool {
        #if DEBUG
        if defaults.bool(forKey: "rappels") { return true }
        #endif
        return !box.me.demo
    }
    /// Ce que l'iPhone a déjà promis d'annoncer.
    private func promised() async -> Set<String> {
        await withCheckedContinuation { next in center.getPendingNotificationRequests { @Sendable in next.resume(returning: Set($0.map(\.identifier).filter { $0.hasPrefix("rappel:") })) } }
    }
    func schedule() async {
        let known = await promised()
        // L'état du moment, pas celui de la demande : deux gestes rapprochés ne se défont pas l'un l'autre.
        guard let box = app.box else { return }
        let list = announces(box) ? box.pendingTodos.compactMap { todo in todo.reminder.map { (todo, $0.due) } } : []
        // « 3 » : la forme de l'annonce. Celles qu'une version d'avant a confiées à l'iPhone sont refaites. Venue d'un autre appareil, une tâche s'annonce même si son e-mail n'est pas encore ici ; elle se refait quand il arrive.
        let wanted = Dictionary(list.map { ("rappel:3:\($0.id.uuidString):\(Int($1.timeIntervalSince1970)):\(box.subject(of: $0)?.key ?? ""):\($0.title)", ($0, $1)) }, uniquingKeysWith: { a, _ in a })
        center.removePendingNotificationRequests(withIdentifiers: known.filter { wanted[$0] == nil })
        for (id, (todo, due)) in wanted where !known.contains(id) && due > Date() { program(todo, due, id) }
    }
    private func program(_ todo: Todo, _ due: Date, _ id: String) {
        let conversation = app.box?.subject(of: todo), who = conversation?.title ?? todo.who
        let content = UNMutableNotificationContent()
        content.title = todo.title
        content.sound = .default
        content.categoryIdentifier = AlertAction.task
        content.body = if who.isEmpty { "C’est le moment que tu avais choisi." }
            else if todo.reminder?.unlessAnswered == true { "Regarde si \(who) t’a répondu depuis." }
            // Une tâche qui a gardé l'objet de son e-mail pour titre ne le redit pas.
            else if let conversation, !todo.title.localizedCaseInsensitiveContains(conversation.subject) { "\(who) · \(conversation.subject)" }
            else { who }
        content.userInfo = ["todo": todo.id.uuidString]
        if let conversation {
            content.threadIdentifier = conversation.key
            content.userInfo["key"] = conversation.key
        }
        // À la seconde : annoncée un peu avant l'heure, elle ne se laisserait pas encore cocher. Avec son fuseau : en voyage, l'iPhone la donnerait sinon à la même heure de là-bas.
        let date = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second, .timeZone], from: due)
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
        let told = Told(response.notification.request), action = AlertAction(rawValue: response.actionIdentifier)
        nonisolated(unsafe) let finish = done
        Task { @MainActor in await answer(told, action); finish() }
    }
    /// Sans bouton : l'annonce elle-même a été touchée, elle ouvre ce qu'elle dit.
    private func answer(_ told: Told, _ action: AlertAction?) async {
        switch action {
        case nil: if let key = told.key { app.run(.see(key)) } else if let todo = told.todo { app.run(.todo(todo)) }
        case .reply: if let key = told.key { app.run(.answer(key)) }
        case .archive, .read: await tidy(told, archiving: action == .archive)
        case .done, .tomorrow: await tidy(told, isDone: action == .done)
        }
    }
    private func tidy(_ told: Told, archiving: Bool) async {
        guard let mail = told.mail, let thread = told.thread else { return }
        await act {
            // Pli vient peut-être de se réveiller : le message n'est pas encore dans sa liste.
            $0.held(topic: thread)?.messages.contains { $0.id == mail } == true
        } run: {
            await $0.tidy(announced: mail, in: thread, archiving: archiving)
        } lost: { self.missed(told, archiving ? .archive : .read) }
    }
    private func tidy(_ told: Told, isDone: Bool) async {
        guard let id = told.todo else { return }
        await act { _ in true } run: { box in
            // Son e-mail se relit du disque juste après l'ouverture. Sans lui, la tâche se coche quand même.
            for _ in 0..<20 where box.todos.contains(where: { $0.id == id && !$0.isFree && box.subject(of: $0) == nil }) { try? await Task.sleep(for: .milliseconds(50)) }
            // Reportée ailleurs entre-temps, elle attend un autre jour : le geste n'a rien changé. Déjà cochée, il n'y a rien à dire.
            if !box.tidy(todo: id, isDone: isDone), box.todos.contains(where: { $0.id == id && $0.done == nil }) { self.missed(told, isDone ? .done : .tomorrow) }
        } lost: { self.missed(told, isDone ? .done : .tomorrow) }
    }
    /// Un geste fait depuis une annonce, sans ouvrir Pli. L'iPhone peut nous rendormir juste après : Gmail et Rappels doivent le savoir avant.
    /// Passé son délai, il arrête une app qui ne rend pas la main. Une fois écrit, le geste partira au prochain réveil ; avant, `lost` dit qu'il n'a pas eu lieu.
    private func act(_ isAtHand: @escaping (Mailbox) -> Bool, run: (Mailbox) async -> Void, lost: @escaping () -> Void) async {
        var hold = UIBackgroundTaskIdentifier.invalid, isKept = false, isLost = false
        func lose() { if !isKept, !isLost { isLost = true; lost() } }
        func release() { UIApplication.shared.endBackgroundTask(hold); hold = .invalid }
        func ready() -> Mailbox? { app.box.flatMap { isAtHand($0) ? $0 : nil } }
        hold = UIApplication.shared.beginBackgroundTask { MainActor.assumeIsolated { lose(); release() } }
        defer { release() }
        // La copie locale suffit : inutile d'attendre Google, qui l'apprendra juste après.
        let start = Task { await app.start() }
        for _ in 0..<40 where ready() == nil { try? await Task.sleep(for: .milliseconds(50)) }
        if ready() == nil {
            await start.value
            for _ in 0..<5 where ready() == nil {
                await app.box?.sync()
                if ready() == nil { try? await Task.sleep(for: .seconds(1)) }
            }
        }
        guard !isLost, let box = ready() else { return lose() }
        await run(box)
        isKept = true
        // Remise à demain, elle s'annoncera demain : c'est noté avant d'attendre le réseau.
        await schedule()
        await start.value
        let now = app.box ?? box
        // Coupé au milieu d'un envoi, Pli sera réveillé pour le finir.
        leaving(now)
        async let shared: Void = now.matchNow()
        await now.flush()
        await shared
        await sweep()
        try? await center.setBadgeCount(badge)
        // Tant qu'il n'a pas répondu, l'iPhone n'a peut-être pas encore noté ce qu'on vient de lui confier.
        _ = await promised()
    }
    private func missed(_ told: Told, _ action: AlertAction) {
        let content = UNMutableNotificationContent()
        (content.title, content.subtitle, content.body) = (told.title, told.subtitle, action.missed)
        content.userInfo = ["key": told.key, "thread": told.thread, "mail": told.mail, "todo": told.todo?.uuidString].compactMapValues { $0 }
        center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil)) { @Sendable _ in }
    }
}
