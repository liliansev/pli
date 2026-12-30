import Observation
import PliKit
import SwiftUI
import UIKit

/// Où l'on est : les deux onglets du dock et leurs écrans secondaires.
enum Place: Hashable { case home, inbox, todos, people, search }

/// Ce qu'on demande à Pli depuis l'extérieur : un avis touché, un raccourci de l'icône.
enum Errand: Equatable { case see(String), answer(String), todo(UUID), sort, write, note, search }

/// Ce qui s'ouvre par-dessus une liste ou une discussion.
enum Panel: Identifiable, Hashable {
    case filters, clutter, fresh, info, labels([Conversation]), rule(Address)
    var id: Self { self }
    /// Une feuille en verre : ce qui est derrière se voit.
    var isGlass: Bool { [.filters, .clutter, .fresh].contains(self) }
}

/// Ce que l'écran montre : l'onglet, la discussion ouverte, la feuille posée devant.
@MainActor @Observable final class AppModel {
    let session: Session
    let pages = MailPages()
    private(set) var inboxSwipes = InboxSwipes()

    var place = Place.inbox { didSet {
        guard place != oldValue else { return }
        stopPicking()
        left = oldValue
        if oldValue == .search { sought = box?.searchText ?? "" }
        if !isFollowing { opened = nil; turn() }
    } }
    /// L'onglet qu'on vient de quitter, jusqu'à ce que le dock du nouveau l'ait vu.
    @ObservationIgnored var left: Place?
    @ObservationIgnored private var isFollowing = false
    /// La dernière recherche : elle attend dans son onglet.
    @ObservationIgnored private var sought = ""
    /// La discussion ouverte dans l'onglet affiché.
    var opened: String?
    /// Le message en cours d'écriture.
    var composing: UUID?
    /// La tâche qu'on est en train de noter.
    var planning: TodoSheet.Request?
    #if PLI_PRESENTATION
    @ObservationIgnored var jotting = ""
    private(set) var searches: [String] = []
    #else
    /// Une tâche commencée puis refermée. Gardée sur le disque : l'iPhone peut arrêter Pli au milieu d'une phrase.
    @ObservationIgnored var jotting: String { get { UserDefaults.standard.string(forKey: "noteEnCours") ?? "" } set { UserDefaults.standard.set(newValue.isEmpty ? nil : newValue, forKey: "noteEnCours") } }
    /// Ce qu'on a cherché, le plus récent d'abord. Sur cet iPhone seulement, et effacé avec le compte.
    private(set) var searches = UserDefaults.standard.stringArray(forKey: "recherches") ?? [] { didSet { UserDefaults.standard.set(searches.isEmpty ? nil : searches, forKey: "recherches") } }
    #endif
    func remember(search: String) {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        guard text.count > 1 else { return }
        searches = Array(([text] + searches.filter { $0.caseInsensitiveCompare(text) != .orderedSame }).prefix(6))
    }
    func forgetSearches() { searches = [] }
    /// Ce qu'on avait changé à la tâche d'un e-mail avant de refermer la feuille.
    @ObservationIgnored var plans: [String: Plan] = [:]
    struct Plan { var title: String; var moment: Date?; var onlySilence: Bool }
    /// Le jour choisi du doigt pour la tâche commencée. Sans lui, c'est la phrase qui le dit.
    @ObservationIgnored var jottedDay: (moment: Date?, cadence: Cadence?)?
    /// Le jour où repartent toutes les tâches en retard.
    var postpones = false
    /// L'e-mail lu en grand.
    var reading: Message?
    var isSorting = false
    var showsSettings = false
    /// Bloque un second envoi tant que la demande a déjà été tentée dans cette boîte.
    var subscriptions: [String: SubscriptionState] = [:]
    #if !PLI_PRESENTATION
    private(set) var sharesHandoff = false
    func shareHandoff(_ enabled: Bool, for box: Mailbox) {
        guard self.box === box else { return }
        UserDefaults.standard.set(enabled, forKey: box.handoffKey)
        sharesHandoff = enabled
    }
    #endif
    /// La barre latérale est ouverte.
    var showsSide = false
    /// On tape dans un champ de recherche : le clavier a la place du dock.
    var isSeeking = false
    var panel: Panel?
    /// Les discussions cochées dans la liste, telles qu'on les a vues : un sujet arrivé depuis ne part pas avec elles. `nil` : on ne choisit rien.
    var picked: [String: Conversation]?
    /// Les brouillons cochés, même ceux que la liste n'a pas encore lus. `nil` : on ne choisit rien.
    var pickedDrafts: Set<String>?
    var isPicking: Bool { picked != nil || pickedDrafts != nil }
    /// On prend aussi ce qu'on n'a pas fait défiler : la suite se lit, elle ne vient pas, ou tout est là. `nil` : seulement ce qu'on a coché.
    enum Reach { case reading, failed, whole }
    private(set) var reach: Reach?
    @ObservationIgnored private var reaching: Task<Void, Never>?
    /// Quand la lecture jusqu'au bout a commencé, et les lignes qu'elle a déjà proposées : « Réessayer » la reprend.
    @ObservationIgnored private var reachBegan = Date.distantPast
    @ObservationIgnored private var offered: Set<String> = []
    /// Seule Inbox porte la barre qui agit sur une sélection.
    var canPick: Bool { place == .inbox }
    /// Le sujet, ou le message, que la discussion ouverte doit montrer.
    var jump: Jump?
    struct Jump: Equatable { var thread: String; var message: String?; let id = UUID() }
    var question: Question?
    /// Les e-mails laissés à leurs couleurs d'origine, en sombre.
    var plainMails: Set<String> = []
    /// Les e-mails dont les images sont montrées cette fois, sans faire confiance à l'expéditeur pour la suite.
    var shownImages: Set<String> = []
    /// Chaque incrément ouvre le clavier dans la réponse.
    var focusReply = 0
    /// Les discussions dont une pièce jointe se lit encore. Les quitter et y revenir ne la fait pas oublier : la réponse l'attend.
    var attaching: Set<String> = []

    #if !PLI_PRESENTATION
    @ObservationIgnored private let door = GoogleDoor()
    #endif
    @ObservationIgnored private var starting: Task<Void, Never>?
    @ObservationIgnored private(set) lazy var alerts = Alerts(self)
    /// Pli est à l'écran.
    @ObservationIgnored private(set) var isFront = false
    /// Il l'a été depuis son dernier passage en arrière-plan. L'iPhone le lance parfois sans le montrer, pour relever le courrier.
    @ObservationIgnored private var wasSeen = false
    /// Demandé de l'extérieur avant que la boîte soit ouverte.
    @ObservationIgnored private var waiting: Errand?
    /// La discussion où le clavier doit s'ouvrir dès qu'elle est là.
    var answering: String?
    /// Le clavier s'ouvre dans la recherche.
    var seeks = false
    @ObservationIgnored private var leaving = UIBackgroundTaskIdentifier.invalid
    #if !PLI_PRESENTATION
    /// Le compte de la dernière boîte ouverte. Ce qu'on avait commencé pour lui ne passe pas au suivant.
    @ObservationIgnored private var account: String? { get { UserDefaults.standard.string(forKey: "dernierCompte") } set { UserDefaults.standard.set(newValue, forKey: "dernierCompte") } }

    #endif
    init() {
        #if PLI_PRESENTATION
        session = Session.forPresentation()
        place = .home
        resetPresentationUI()
        #else
        var readsOnly = false
        #if DEBUG
        Self.mark("app")
        // « -lectureSeule YES » : regarder une vraie boîte sans risquer d'y toucher.
        readsOnly = UserDefaults.standard.bool(forKey: "lectureSeule")
        #endif
        session = Session(readsOnly: readsOnly)
        #endif
        // Tous les mails d'abord : un message mal classé ne se perd pas.
        session.preferences.gatherInbox(with: [])
        session.onOpen = { [weak self] in self?.adopt($0) }
        session.onClose = { [weak self] in self?.shut(expired: $0) }
    }

    var box: Mailbox? { session.mailbox }

    /// L'écran et une notification peuvent le demander en même temps : le second attend que le premier ait ouvert la boîte.
    func start() async {
        let task = starting ?? Task { await begin() }
        starting = task
        await task.value
    }
    private func begin() async {
        #if DEBUG && !PLI_PRESENTATION
        // « -demo YES » : la boîte de démonstration, sans passer par l'accueil.
        Logo.admitsExamples = UserDefaults.standard.string(forKey: "logos") != nil
        if UserDefaults.standard.bool(forKey: "demo") { await session.startDemo(); return pose() }
        #endif
        await session.start()
    }
    #if PLI_PRESENTATION
    private func resetPresentationUI() {
        // Ces deux choix d’interface appartiennent au seul conteneur de Démo Pli.
        for key in ["flowStep", "pli.demo.sendHintSeen"] { UserDefaults.standard.removeObject(forKey: key) }
        Look.shared.reset()
    }
    #else
    func connect() async { await session.connect(door.browse) }
    #endif

    private func adopt(_ box: Mailbox) {
        subscriptions.removeAll()
        inboxSwipes = InboxSwipes(scope: session.isPresentation ? nil : box.preferenceScope)
        #if !PLI_PRESENTATION
        sharesHandoff = UserDefaults.standard.object(forKey: box.handoffKey) as? Bool ?? box.me.demo
        #if DEBUG
        Self.mark("boîte")
        #endif
        if let account, account != box.me.email { forget() }
        account = box.me.email
        #endif
        // Google vient de changer les adresses d'envoi : la même boîte revient, neuve. Le message en cours attend dans ses brouillons.
        (composing, isSorting) = (nil, false)
        stopPicking()
        box.onReopen = { [weak self] in self?.composing = $0 }
        box.onGo = { [weak self, weak box] _, _ in self?.followed(box?.openKey) }
        if !session.isPresentation { box.onIncoming = { [weak self] in self?.alerts.announce($0, $1) } }
        box.isActive = isFront
        box.opensNext = false
        if session.preferences.copiesTodos, let mirror = mirror(for: box) { box.mirror(in: mirror) }
        // La démo redonne les mêmes numéros à ses messages : ceux d'hier passeraient pour déjà annoncés.
        if box.me.demo && !session.isPresentation { alerts.forget() }
        // La boîte s'affiche juste après cet appel : jusque-là, seul son nom la désigne.
        turn(box)
        if let opened { box.open(opened) }
        Task { if let waiting { run(waiting) } }
    }
    /// La boîte se ferme, et ses écrans avec elle. Si c'est la connexion Google qui a expiré, on revient au même endroit : la note commencée, les recherches et les tâches à annoncer restent.
    private func shut(expired: Bool) {
        subscriptions.removeAll()
        #if !PLI_PRESENTATION
        sharesHandoff = false
        #endif
        (opened, composing, planning, reading, isSorting, showsSettings, showsSide, panel, question) = (nil, nil, nil, nil, false, false, false, nil, nil)
        stopPicking()
        (waiting, answering, postpones, holds) = (nil, nil, false, [])
        #if PLI_PRESENTATION
        // La boîte est déjà arrêtée. Seule la nouvelle doit charger Aujourd’hui.
        isFollowing = true
        place = .home
        isFollowing = false
        (left, jump, isSeeking, seeks, attaching) = (nil, nil, false, false, [])
        resetPresentationUI()
        #else
        place = .inbox
        #endif
        if !expired { inboxSwipes.reset(); forget() }
    }
    /// Plus rien de ce compte ne reste sur l'iPhone.
    private func forget() {
        (jotting, jottedDay, plans, sought, searches, plainMails, shownImages) = ("", nil, [:], "", [], [], [])
        #if !PLI_PRESENTATION
        account = nil
        alerts.forget()
        #endif
    }
    /// Faux : un message vient d'être gardé, qui serait perdu.
    func signOut(losing: Set<UUID>) async -> Bool { await session.signOut(losing: losing) }

    /// Le moteur tient une seule liste à la fois : elle suit l'onglet.
    func turn(_ opening: Mailbox? = nil) {
        guard let box = opening ?? box else { return }
        switch place {
        case .home: box.goHome()
        case .inbox: box.setView(Folder.inbox.rawValue)
        case .todos: box.setView(Folder.todos.rawValue)
        case .people: box.setView(Folder.contacts.rawValue)
        case .search:
            box.setView("ALL")
            if !sought.isEmpty { box.searchText = sought }
        }
    }

    /* --- Choisir plusieurs lignes --- */

    /// Tout ce que la liste montre est coché.
    var picksAllShown: Bool {
        guard let box else { return false }
        if let pickedDrafts { return box.shownDrafts.allSatisfy { pickedDrafts.contains($0.id) } }
        return picked.map { picked in box.shown.allSatisfy { picked[$0.key] != nil } } ?? false
    }
    /// Et la liste continue plus bas : le reste peut se prendre aussi.
    var canReach: Bool { reach == nil && picksAllShown && (pickedDrafts == nil ? box?.hasMore == true && box?.shown.isEmpty == false : box?.draftsNext != nil) }
    func pickShown() {
        guard let box else { return }
        if let pickedDrafts { self.pickedDrafts = pickedDrafts.union(box.shownDrafts.map(\.id)) }
        else if let picked { self.picked = picked.merging(box.shown.map { ($0.key, $0) }) { old, _ in old } }
    }
    func pickNone() {
        stopReaching()
        if pickedDrafts != nil { pickedDrafts = [] } else if picked != nil { picked = [:] }
    }
    func stopPicking() {
        stopReaching()
        (picked, pickedDrafts) = (nil, nil)
    }
    /// Toute la liste, jusqu'au bout. Ce qu'on a décoché le reste, même en réessayant. Les brouillons se comptent d'un coup ; les discussions se lisent page par page, et se cochent à mesure.
    func reachAll() {
        guard let box, isPicking else { return }
        reaching?.cancel()
        // Une ligne lue entre les deux essais se coche aussi, sauf un message tombé depuis : personne ne l'a choisi.
        if reach == .failed { for row in box.shown where !offered.contains(row.key) && row.last.date <= reachBegan { picked?[row.key] = row } } else { reachBegan = Date() }
        offered = Set(box.shown.map(\.key))
        reach = .reading
        reaching = Task {
            var isWhole = false
            if let before = pickedDrafts {
                let seen = before.union(box.shownDrafts.map(\.id)), all = try? await box.everyDraft()
                guard !Task.isCancelled, let now = pickedDrafts else { return }
                if let all { (pickedDrafts, isWhole) = (all.subtracting(seen.subtracting(now)), true) }
            } else {
                isWhole = await box.readThrough { rows, fresh in
                    guard !Task.isCancelled, var next = picked else { return false }
                    // Une personne déjà cochée peut avoir un sujet plus ancien, qui vient seulement d'être lu.
                    for row in rows where next[row.key] != nil || fresh.contains(row.key) { next[row.key] = row }
                    picked = next
                    offered.formUnion(fresh)
                    return true
                }
            }
            guard !Task.isCancelled else { return }
            reach = isWhole ? .whole : .failed
            let count = pickedDrafts?.count ?? picked?.count ?? 0
            AccessibilityNotification.Announcement(isWhole ? plural(count, pickedDrafts == nil ? "choisie" : "choisi") : "La suite ne vient pas").post()
        }
    }
    func stopReaching() {
        reaching?.cancel()
        (reaching, reach) = (nil, nil)
    }

    /* --- Ouvrir --- */

    func open(_ key: String) {
        box?.open(key)
        opened = key
    }
    /// Le moteur a ouvert une discussion de lui-même : un message envoyé, une tâche, « Voir » dans un avis. L'écran le suit, dans l'onglet où elle se trouve.
    func followed(_ key: String?) {
        guard let box, !isSorting, box.sorting == nil else { return }
        guard let key else { return opened = nil }
        guard key != opened else { return }
        isFollowing = true
        place = shelf(of: box)
        isFollowing = false
        // « Voir » se touche aussi dans la barre latérale : l'écran passe devant.
        (opened, showsSide) = (key, false)
    }
    /// Gmail vient de rendre un brouillon. Partie faire autre chose entre-temps, la personne ne le voit pas surgir : il se referme.
    func resume(_ id: UUID, ifHere isHere: Bool) {
        guard composing != id else { return }
        if isHere, !hasSheet { composing = id } else { Task { await box?.composers[id]?.close() } }
    }
    private var hasSheet: Bool { composing != nil || planning != nil || reading != nil || showsSettings || panel != nil || postpones }
    /// Une notification touchée : sa discussion passe devant tout. Un message en cours d'écriture se range en brouillon.
    func run(_ errand: Errand) {
        guard let box else { return waiting = errand }
        // Le tri est déjà ouvert : on n'y perd pas sa place.
        if errand == .sort, isSorting { return waiting = nil }
        // Un formulaire commencé ne se jette pas : ce qu'on demande vient juste après.
        guard holds.isEmpty else { waiting = errand; return box.say(Self.first) }
        let isCovered = hasSheet || isSorting
        func next(_ run: @escaping @MainActor () -> Void) { if isCovered { after(run) } else { run() } }
        waiting = nil
        clear(box)
        switch errand {
        case .see(let key): reveal(key, in: box)
        case .answer(let key): answering = key; reveal(key, in: box)
        case .todo(let id):
            // N'importe quelle page peut appeler cette adresse : elle ne sait qu'ouvrir une tâche que j'ai déjà.
            (opened, place) = (nil, .todos)
            if let todo = box.todos.first(where: { $0.id == id }) { next { self.show(todo) } } else { box.say("Cette tâche n’est plus dans Pli.") }
        case .write: next { self.write() }
        case .note: (opened, place) = (nil, .todos); next { self.note() }
        case .search: sought = ""; (opened, place, seeks) = (nil, .search, true)
        case .sort:
            (opened, place) = (nil, .inbox)
            Task { if isCovered { try? await Task.sleep(for: .sheet) }; await sortWhenReady(box) }
        }
    }
    /// Tout ce qui couvre l'écran s'en va.
    private func clear(_ box: Mailbox) {
        (composing, planning, reading, question, answering, panel) = (nil, nil, nil, nil, nil, nil)
        (showsSettings, showsSide, isSorting, postpones) = (false, false, false, false)
        stopPicking()
        box.stopSorting()
    }
    /// Pli vient peut-être de s'ouvrir : la liste arrive dans l'instant.
    private func sortWhenReady(_ box: Mailbox) async {
        for _ in 0..<80 where box.toSort.count == 0 && box.status == .loading { try? await Task.sleep(for: .milliseconds(50)) }
        guard self.box === box, place == .inbox, opened == nil, composing == nil else { return }
        if box.toSort.count > 0 { return sort() }
        switch box.status {
        case .ready: box.say("Rien à trier pour le moment")
        case .loading: box.say("Inbox se charge encore : le tri sera là dans un instant.")
        case .failed: box.say("Inbox ne se charge pas : le tri attendra le réseau.")
        }
    }
    @ObservationIgnored private var holds: Set<UUID> = []
    private static let first = "Enregistre ou annule d’abord : Pli t’y emmène juste après."
    /// Un formulaire commencé, ou fini : ce qui attendait derrière lui arrive.
    func hold(_ form: UUID, _ isOn: Bool) {
        guard isOn != holds.contains(form) else { return }
        if isOn { holds.insert(form) } else { holds.remove(form) }
        guard holds.isEmpty, waiting != nil else { return }
        if box?.notice?.text == Self.first { box?.hideNotice() }
        Task { try? await Task.sleep(for: .sheet); if holds.isEmpty, let waiting { run(waiting) } }
    }
    private func reveal(_ key: String, in box: Mailbox) {
        isFollowing = true
        place = .inbox
        isFollowing = false
        box.reveal(key)
        opened = key
        // Une tâche qu'on vient d'annoncer n'attend pas le prochain relevé.
        Task { await box.landReminders() }
    }
    private func shelf(of box: Mailbox) -> Place {
        if box.isHome { return .home }
        if box.isSearching { return .search }
        return switch box.view { case Folder.todos.rawValue: .todos; case Folder.contacts.rawValue: .people; case "ALL": .search; default: .inbox }
    }
    /// L'écran de la discussion a fini de partir : elle se ferme derrière lui.
    func closed(_ key: String) {
        if answering == key, opened != key { answering = nil }
        guard opened == nil, !isSorting, box?.openKey == key else { return }
        box?.close()
    }
    /// Range depuis la discussion ouverte, puis revient à la liste.
    func file(_ conversation: Conversation, _ how: Mailbox.Dismissal) {
        // Fermée d'abord, elle n'aurait plus rien à ranger si sa liste ne la montre plus.
        box?.dismiss([conversation], how)
        opened = nil
        box?.close()
    }

    func write(to people: [Address] = [], cc: [Address] = [], bcc: [Address] = [], forward: Message? = nil, subject: String = "", text: String = "") {
        composing = box?.compose(to: people, cc: cc, bcc: bcc, forward: forward, subject: subject, text: text)
    }
    /// Une feuille n'en ouvre pas une autre tant qu'elle n'est pas partie.
    func after(_ run: @escaping @MainActor () -> Void) {
        panel = nil
        Task { try? await Task.sleep(for: .sheet); run() }
    }
    /// Tout ce qu'on s'est écrit avec cette personne, dans l'onglet de recherche.
    func look(for person: Address) {
        panel = nil
        (opened, place) = (nil, .search)
        box?.searchText = person.email
    }
    /// Un nouveau sujet avec la même personne, dans la discussion ouverte.
    func writeAnew() {
        guard let box, let key = box.openKey else { return }
        var reply = box.reply(key)
        (reply.topic, reply.target) = (.new, nil)
        box.setReply(reply, key)
        focusReply += 1
    }
    /// Une discussion déjà dans À faire n'est pas à noter deux fois : on choisit ce que devient sa tâche.
    func plan(_ conversation: Conversation, message: MessageMeta? = nil) {
        guard let box else { return }
        if message == nil, let todo = box.todos(of: conversation).first { return decide(todo) }
        planning = .init(conversation: conversation, draft: box.draftTodo(conversation, message: message))
    }
    func decide(_ todo: Todo) { planning = .init(todo: todo) }
    /// Une tâche que j'écris moi-même.
    func note() { planning = .init() }
    /// Ouvre l'e-mail d'une tâche. Celle que j'ai écrite n'en a pas : c'est elle qu'on ouvre, pour la corriger.
    func show(_ todo: Todo) {
        guard todo.isFree else { box?.open(todo); return }
        if todo.done == nil { decide(todo) }
    }
    func sort() {
        guard let box else { return }
        opened = nil
        box.startSorting()
        // Vidée entre-temps depuis un autre appareil : il n'y a rien à poser devant.
        guard box.sorting != nil else { return box.say("Rien à trier pour le moment") }
        isSorting = true
    }

    /* --- Les tâches, partagées par Rappels avec les autres appareils --- */

    @ObservationIgnored private lazy var reminders = AppleReminders(session.preferences) { [weak self] in self?.box?.matchSoon() }
    /// La démo n'écrit pas ses tâches inventées dans les vrais Rappels.
    var canShareTodos: Bool {
        #if DEBUG && !PLI_PRESENTATION
        true
        #else
        box?.me.demo == false
        #endif
    }
    private func mirror(for box: Mailbox) -> (any TodoMirror)? {
        guard !session.isPresentation else { return nil }
        guard box.me.demo else { return reminders }
        #if DEBUG
        // « -vraisRappels YES » : la démo dans l'app Rappels du simulateur.
        if UserDefaults.standard.bool(forKey: "vraisRappels") { return reminders }
        DemoReminders.shared.onChange = { [weak self] in self?.box?.matchSoon() }
        return DemoReminders.shared
        #else
        return nil
        #endif
    }
    /// Rend ce qui a empêché de commencer. L'iPhone demande l'accès la première fois.
    func shareTodos(_ on: Bool) async -> MirrorTrouble? {
        guard let box, on, let mirror = mirror(for: box) else {
            session.preferences.copiesTodos = false
            box?.mirror(in: nil)
            return nil
        }
        do {
            if let apple = mirror as? AppleReminders { try await apple.start() }
            #if DEBUG
            if let demo = mirror as? DemoReminders { try demo.start() }
            #endif
        } catch { return error as? MirrorError == .noAccess ? .noAccess : .unwritable }
        // La boîte a pu se fermer pendant que l'iPhone posait sa question.
        guard self.box === box else { return nil }
        session.preferences.copiesTodos = true
        box.mirror(in: mirror, afresh: true)
        return nil
    }

    /* --- Premier plan, arrière-plan --- */

    func turned(_ phase: ScenePhase) {
        isFront = phase == .active
        box?.isActive = isFront
        guard !session.isPresentation else { return }
        // Ce que le Mac a noté ou coché entre-temps.
        if phase == .active, let box, session.preferences.copiesTodos { reminders.refresh(); box.matchSoon() }
        if phase == .active { wasSeen = true; alerts.came(); if let box, box.isConfirmed, box.notice == nil { box.tellDoubts() } }
        if phase == .background { if wasSeen { alerts.left() }; wasSeen = false; leave() }
    }
    /// L'iPhone peut arrêter l'app à tout moment : ce qui attend part tout de suite, le reste est gardé sur le disque.
    private func leave() {
        guard let box, leaving == .invalid else { return }
        alerts.leaving(box)
        leaving = UIApplication.shared.beginBackgroundTask { [weak self] in self?.rest() }
        Task {
            // Le message en cours d'écriture reste ouvert : sa copie sur le disque suffit.
            for model in box.composers.values { model.backUp() }
            async let shared: Void = box.matchNow()
            await box.flush()
            await shared
            await alerts.schedule()
            alerts.stayed(box)
            rest()
        }
    }
    private func rest() {
        guard leaving != .invalid else { return }
        UIApplication.shared.endBackgroundTask(leaving)
        leaving = .invalid
    }
}
