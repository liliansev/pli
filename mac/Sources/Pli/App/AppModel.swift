import AppKit
import AuthenticationServices
import Observation
import PliKit
import SwiftUI

/// Une question posée avant un geste sans retour.
struct Question: Identifiable {
    let id = UUID()
    var title: String
    var text: String
    var action: String
    var destructive = true
    var run: @MainActor () -> Void
}

struct LabelRequest: Identifiable {
    let id = UUID()
    var threads: [ThreadSummary]
}

enum SettingsTab: Hashable { case general, look, signature, vacation, filters, labels, account }

/// Ce que montre le volet à droite de la discussion. Un seul à la fois : deux colonnes de plus l'écraseraient.
enum SidePanel: Hashable {
    case info, files
    var keys: String { self == .info ? "⌘I" : "⇧⌘I" }
}

/// La règle à ouvrir dans les réglages.
enum RuleAsked: Equatable { case sender(String), edit(FilterRule) }

/// Ce que les fenêtres partagent : la séance, les feuilles ouvertes et les demandes de focus.
@MainActor @Observable final class AppModel {
    let session: Session
    var question: Question?
    var labelling: LabelRequest?
    var reminding: ReminderRequest?
    var planning: TodoRequest?
    /// La carte de ménage ouverte.
    var cleaning: Cleaning?
    var ruling: RuleRequest?
    /// Mes records, ou la carte à partager.
    var recording: RecordRequest?
    /// La vue en cours de réglage.
    var viewing: ViewRequest?
    var showsFilters = false
    /// Fenêtre étroite : la barre latérale n'a plus sa colonne, elle s'ouvre par-dessus.
    var isNarrow = false
    /// La barre latérale est à l'écran, dans sa colonne.
    var hasSidebar = true
    /// Une seule colonne : la discussion passe sous les boutons de la fenêtre.
    var isSingle = false
    var showsDrawer = false
    /// La hauteur de ce qui borde la discussion en bas : le message bref se pose au-dessus.
    var footing: CGFloat = 0
    func toggleSidebar() {
        if isNarrow { showsFilters = false; return showsDrawer.toggle() }
        UserDefaults.standard.set(UserDefaults.standard.object(forKey: "showsSidebar") as? Bool == false, forKey: "showsSidebar")
    }
    func newView(_ view: SavedView = SavedView()) { showsDrawer = false; viewing = ViewRequest(view: view, isNew: true) }
    func edit(_ view: SavedView) { showsDrawer = false; viewing = ViewRequest(view: view, isNew: false) }
    /// L'e-mail ouvert en grand par-dessus la discussion.
    var reading: Message?
    /// Le volet qu'on a ouvert soi-même.
    private var side: SidePanel?
    /// La discussion est assez large pour qu'un volet s'ouvre à côté d'elle sans qu'on le demande.
    var fitsSide = false
    /// Dans Contacts, on vient souvent chercher un fichier : le volet y est ouvert, tant qu'on ne l'a pas fermé.
    private var opensInContacts = UserDefaults.standard.object(forKey: "contactFiles") as? Bool ?? true { didSet { UserDefaults.standard.set(opensInContacts, forKey: "contactFiles") } }
    /// Le seul sujet dont le volet montre les fichiers.
    var filesTopic: String?
    var panel: SidePanel? { side ?? (box?.isDirectory == true && fitsSide && opensInContacts ? .files : nil) }
    func show(_ next: SidePanel, topic: String? = nil) {
        let inContacts = box?.isDirectory == true
        if inContacts { opensInContacts = true }
        // Ouvert d'office dans Contacts, il ne suit pas quand on revient à Inbox.
        (side, filesTopic) = (inContacts && fitsSide && next == .files ? nil : next, topic)
    }
    func toggle(_ next: SidePanel) { if panel == next { closePanel() } else { show(next) } }
    /// Le bouton de la barre : il ferme le volet, quel que soit son contenu, et l'ouvre sur les infos.
    func togglePanel() { if panel == nil { show(.info) } else { closePanel() } }
    /// `remember` : on ne le veut plus dans Contacts. Faux quand il s'efface seul pour laisser voir un message.
    func closePanel(remember: Bool = true) {
        (side, filesTopic) = (nil, nil)
        if remember, box?.isDirectory == true { opensInContacts = false }
    }
    var showsShortcuts = false
    /// Une carte est posée sur la fenêtre.
    var showsCard: Bool { reading != nil || labelling != nil || reminding != nil || planning != nil || cleaning != nil || ruling != nil || viewing != nil || recording != nil || showsShortcuts }
    /// Une carte ou le tiroir : rien derrière ne doit réagir.
    var isCovered: Bool { showsCard || showsDrawer }
    func uncover() { (reading, labelling, reminding, planning, cleaning, ruling, viewing, recording) = (nil, nil, nil, nil, nil, nil, nil, nil); (showsShortcuts, showsFilters, showsDrawer) = (false, false, false) }
    /// Ce que « retour » referme avant de changer d'écran, le dernier ouvert à la fin.
    @ObservationIgnored var layers: [(id: UUID, close: @MainActor () -> Void)] = []
    /// Les écrans vus dans cette boîte.
    @ObservationIgnored var trail = Trail()
    var settingsTab = SettingsTab.general
    var ruleAsked: RuleAsked?
    /// E-mails dont on a demandé les couleurs d'origine.
    var plainMails: Set<String> = []
    func toggleColors(_ id: String) { if plainMails.remove(id) == nil { plainMails.insert(id) } }
    /// La fenêtre principale est devant.
    var isFront = false
    /// Chaque incrément demande le focus.
    var focusSearch = 0
    var focusReply = 0
    /// Le sujet que la discussion ouverte doit montrer, ou un de ses messages.
    private(set) var placeShown: (thread: String, message: String?, count: Int) = ("", nil, 0)
    func go(to thread: String, message: String? = nil) { placeShown = (thread, message, placeShown.count + 1) }
    var focusList = 0
    @ObservationIgnored var searchWhenVisible = false

    /// En une colonne, le champ n'existe pas tant que la discussion est devant.
    func search() {
        showsFilters = false
        if let box, box.isHome {
            // L'accueil n'a pas de champ : on cherche depuis la liste.
            searchWhenVisible = true
            box.setView(Folder.inbox.rawValue)
        } else if isSingle, let box, !box.selection.isEmpty {
            searchWhenVisible = true
            box.close()
        } else { focusSearch += 1 }
    }

    @ObservationIgnored var openWindow: OpenWindowAction?
    @ObservationIgnored var dismissWindow: DismissWindowAction?
    @ObservationIgnored var openSettings: OpenSettingsAction?
    @ObservationIgnored private var openedComposers: Set<UUID> = []
    @ObservationIgnored private var web: ASWebAuthenticationSession?
    @ObservationIgnored private let anchor = Anchor()
    @ObservationIgnored private var waitingMail: [URL] = []
    @ObservationIgnored private var waitingTodo: UUID?
    /// Une notification a ouvert Pli : sa discussion attend que la boîte soit là.
    @ObservationIgnored private var waitingKey: String?

    init(_ session: Session) {
        self.session = session
        KeyReturn.toList = { [weak self] in
            guard let self, !isCovered, question == nil else { return false }
            focusList += 1
            return true
        }
    }
    var box: Mailbox? { session.mailbox }

    func ask(_ title: String, _ text: String, _ action: String, destructive: Bool = true, _ run: @escaping @MainActor () -> Void) {
        question = Question(title: title, text: text, action: action, destructive: destructive, run: run)
    }

    /// Ouvre un lien d'e-mail. S'il affiche une adresse et en ouvre une autre, on le dit avant.
    func follow(_ url: URL, shown text: String) {
        guard let safe = safeHref(url.absoluteString), let target = URL(string: safe) else { return }
        guard let lie = LinkCheck.lie(text, target) else { NSWorkspace.shared.open(target); return }
        ask("Ce lien mène ailleurs", "Il affiche « \(lie.shown) », mais il ouvre « \(lie.real) ». Si tu attends un mot de passe ou un paiement, passe plutôt par le site que tu connais.", "Ouvrir \(lie.real)", destructive: false) { NSWorkspace.shared.open(target) }
    }

    /// Inbox, une discussion à la fois. `only` : seulement celles-ci. `paced` : deux minutes chacune.
    func sort(only: [String]? = nil, paced: Bool = false) {
        guard let box else { return }
        uncover()
        closePanel(remember: false)
        box.startSorting(only: only, paced: paced)
        guard box.sorting == nil else { return }
        box.say(box.status == .loading ? "Inbox se charge encore. Réessaie dans un instant." : only == nil ? "Inbox est vide : il n’y a rien à trier." : "Cette discussion n’est plus dans Inbox.")
    }
    /// Deux minutes pour cette discussion : pendant le tri, le compteur part tout de suite ; ailleurs, elle prend toute la fenêtre.
    /// `starts` : un compteur déjà parti continue, au lieu de s'arrêter.
    func sprint(_ conversation: Conversation?, starts: Bool = false) {
        guard let box else { return }
        if let sorting = box.sorting { return starts && sorting.sprint?.isOver == false ? () : box.sprint() }
        guard let conversation else { return }
        if box.isSortable(conversation) { sort(only: [conversation.key], paced: true) } else { box.say("Les 2 minutes servent à régler ce qui est dans Inbox.") }
    }

    /// Les envois automatiques d'Inbox, ou tout ce qui y dort depuis longtemps.
    func clean(_ what: Cleaning) {
        guard box != nil else { return }
        uncover()
        cleaning = what
    }
    func showRecords(_ sitting: Journal.Sitting? = nil) {
        guard box != nil else { return }
        uncover()
        recording = RecordRequest(sitting: sitting)
    }
    /// Rien ne part et rien ne s'ouvre avant d'avoir dit à qui et où. `done` : la personne a accepté.
    func askLeave(_ leave: Unsubscribe, _ name: String, done: @escaping @MainActor () -> Void = {}) {
        guard let box else { return }
        if let url = leave.url.flatMap(URL.init(string:)) {
            ask("Se désabonner de \(name) ?", "La page de désabonnement de l’expéditeur va s’ouvrir dans ton navigateur (\(url.host() ?? "")).", "Ouvrir la page", destructive: false) { NSWorkspace.shared.open(url); done() }
        } else if let mailto = leave.mailto {
            // L'expéditeur choisit ce texte, et il part à mon nom : il se lit avant.
            let mail = Mailbox.unsubscribing(mailto)
            ask("Se désabonner de \(name) ?", "Cet e-mail partira de ton adresse à \(mail?.to.first?.email ?? "l’expéditeur").\n\nObjet : \(mail?.subject ?? "")\nTexte : \((mail?.text ?? "").prefix(300))", "Envoyer la demande", destructive: false) { Task { if await box.unsubscribe(mailto: mailto) { done() } } }
        }
    }

    /* --- Fenêtres --- */

    func split(_ on: Bool) { box?.split(on) }
    func showMain() {
        uncover()
        openWindow?(id: "main")
        NSApp.activate()
    }
    func compose(to: [Address] = [], forward: Message? = nil, subject: String = "", text: String = "") {
        guard let box else { return }
        open(box.compose(to: to, forward: forward, subject: subject, text: text))
    }
    func resume(_ draft: DraftSummary) async {
        if let id = await box?.compose(draft: draft.id) { open(id) }
    }
    func open(_ composer: UUID) {
        openedComposers.insert(composer)
        openWindow?(id: "compose", value: composer)
    }
    func view(_ message: Message) { reading = message }
    /// Une règle à partir d'un e-mail reçu.
    func rule(for sender: Address) {
        guard let box else { return }
        ruling = RuleRequest(sender: sender, threads: (box.current.map(box.scope) ?? []).filter { $0.messages.contains { $0.from.email == sender.email } })
    }
    func settings(_ tab: SettingsTab, rule: RuleAsked? = nil) {
        (settingsTab, ruleAsked) = (tab, rule)
        openSettings?()
    }
    func closeAll() {
        openedComposers.forEach { dismissWindow?(id: "compose", value: $0) }
        openedComposers = []
        (question, side, filesTopic, trail) = (nil, nil, nil, Trail())
        uncover()
    }

    /// La discussion d'une notification, tout de suite ou dès que la boîte est ouverte.
    func reveal(_ key: String) {
        guard let box else { waitingKey = key; return }
        waitingKey = nil
        showMain()
        box.reveal(key)
        // Un rappel qu'on vient d'annoncer n'attend pas le prochain relevé.
        Task { await box.landReminders() }
    }
    func openWaitingKey() { if let waitingKey { reveal(waitingKey) } }

    /* --- Les tâches, recopiées dans Rappels --- */

    @ObservationIgnored private lazy var reminders = AppleReminders(session.preferences) { [weak self] in self?.box?.matchSoon() }
    /// La démo n'écrit pas ses tâches inventées dans les vrais Rappels.
    var canCopyTodos: Bool {
        #if DEBUG
        box != nil
        #else
        box?.me.demo == false
        #endif
    }
    private func mirror(for box: Mailbox) -> (any TodoMirror)? {
        guard box.me.demo else { return reminders }
        #if DEBUG
        DemoReminders.shared.onChange = { [weak self] in self?.box?.matchSoon() }
        return DemoReminders.shared
        #else
        return nil
        #endif
    }
    func resumeCopy(_ box: Mailbox) { if session.preferences.copiesTodos, let mirror = mirror(for: box) { box.mirror(in: mirror) } }
    /// Rend ce qui a empêché de commencer. Le Mac demande l'accès la première fois.
    func copyTodos(_ on: Bool) async -> MirrorTrouble? {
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
        // La boîte a pu se fermer pendant que le Mac posait sa question.
        guard self.box === box else { return nil }
        session.preferences.copiesTodos = true
        box.mirror(in: mirror, afresh: true)
        return nil
    }

    /* --- Adresses « mailto: » et « pli: » cliquées ailleurs --- */

    func open(_ urls: [URL]) {
        waitingMail += urls.filter { $0.scheme?.lowercased() == "mailto" }
        // N'importe quelle page peut appeler cette adresse : elle ne sait qu'ouvrir une tâche que j'ai déjà.
        if let id = urls.last(where: { $0.scheme?.lowercased() == "pli" }).flatMap({ TodoLink.find($0.absoluteString) }) { waitingTodo = id }
        openWaitingMail()
    }
    func openWaitingMail() {
        guard let box, openWindow != nil else { return }
        if let id = waitingTodo {
            waitingTodo = nil
            // Une adresse inventée ne doit rien fermer de ce qui est en cours.
            if let todo = box.todos.first(where: { $0.id == id }) {
                showMain()
                if box.sorting != nil { box.stopSorting() }
                box.open(todo)
            } else { box.say("Cette tâche n’est plus dans Pli.") }
        }
        for url in waitingMail {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { continue }
            func field(_ name: String) -> String { parts.queryItems?.first { $0.name.lowercased() == name }?.value ?? "" }
            compose(to: readTypedAddresses(parts.path).valid, subject: field("subject"), text: field("body"))
        }
        waitingMail = []
    }

    /* --- Connexion --- */

    private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor() }
        }
    }
    func connect() async { await session.connect(browse) }
    func allowPhotos() async { await session.allowPhotos(browse) }

    /// Ouvre une page de Google dans le navigateur et attend sa réponse.
    private func browse(_ page: URL, _ scheme: String) async throws -> URL {
        try await withCheckedThrowingContinuation { (done: CheckedContinuation<URL, any Error>) in
            // Le système répond depuis son propre fil : la réponse ne doit rien supposer du fil principal.
            let web = ASWebAuthenticationSession(url: page, callbackURLScheme: scheme) { @Sendable answer, error in
                if let answer { done.resume(returning: answer) }
                else if (error as? ASWebAuthenticationSessionError)?.code == .canceledLogin { done.resume(throwing: CancellationError()) }
                else { done.resume(throwing: error ?? CancellationError()) }
            }
            web.presentationContextProvider = anchor
            self.web = web
            web.start()
        }
    }

    /* --- Actions d'une discussion, identiques dans la liste, l'en-tête et la barre de menus --- */

    private func filing(_ first: Conversation, in box: Mailbox) -> [Entry] {
        let current = box.shelf(of: first)
        let destinations = box.preferences.inboxShelves.filter { $0 != current }
        var choices = destinations.map { side in
            Entry(side.title, side.symbol) { box.sort(first, side) }
        }
        if box.hasCustomShelf(first) { choices.append(Entry("Tri automatique", "arrow.counterclockwise") { box.sort(first, nil) }) }
        if choices.count == 1 { return [Entry("Ranger dans \(choices[0].title)", choices[0].symbol, choices[0].run)] }
        return [Entry(first.kind == .group ? "Ranger ce groupe" : "Ranger cet expéditeur", "tray", choices: choices)]
    }

    func entries(_ list: [Conversation]) -> [[Entry]] {
        guard let box, let first = list.first else { return [] }
        let threads = list.flatMap(box.scope)
        // Ouverte sans être dans la liste : il n'y a rien à ranger ici.
        let sorts = !threads.isEmpty
        if !sorts, box.isElsewhere { return [] }
        if box.isElsewhere {
            return [
                [box.view == "TRASH" ? Entry("Restaurer", "arrow.uturn.backward") { box.untrash(threads) } : Entry("Pas un spam", "checkmark.shield") { box.notSpam(threads) }],
                [Entry("Supprimer définitivement…", "trash", destructive: true) { [weak self] in self?.askDestroy(list) }],
            ]
        }
        let unread = threads.contains(where: \.isUnread)
        return [
            !sorts ? tasks(list) + reminders(list) : [
                threads.contains(where: \.inInbox) ? Entry("Archiver", "archivebox", shortcut: "E") { box.dismiss(list, .archive) } : Entry("Remettre dans Inbox", "tray.and.arrow.down") { box.unarchive(threads) },
            ] + (list.count == 1 && box.sorting == nil && box.isSortable(first) ? [Entry("Régler en 2 minutes", "timer", shortcut: "2") { [weak self] in self?.sprint(first) }] : []) + tasks(list) + reminders(list) + [
                unread ? Entry("Marquer comme lu", "envelope.open", shortcut: "M") { box.markRead(threads) } : Entry("Marquer comme non lu", "envelope.badge", shortcut: "M") { box.markUnread(list) },
                Entry("Libellés…", "tag", shortcut: "L") { [weak self] in self?.label(list) },
            ],
            list.count == 1 && box.preferences.splitsInbox && !first.people.isEmpty ? filing(first, in: box)
                + (first.kind == .group ? [] : first.people.prefix(1).map { sender in Entry("Créer une règle…", "wand.and.stars") { [weak self] in self?.ruling = RuleRequest(sender: sender, threads: threads) } }) : [],
            list.count == 1 && first.kind == .person && !box.isDirectory ? first.people.prefix(1).map { person in Entry("Voir tous nos échanges", "person.crop.circle") { box.meet(person) } } : [],
            list.count == 1 && !first.people.isEmpty ? [Entry("Nouveau message à \(first.kind == .group ? "ce groupe" : first.title)", "square.and.pencil") { [weak self] in self?.compose(to: first.people) }] : [],
            !sorts ? [] : [
                Entry("Signaler comme spam", "exclamationmark.shield", shortcut: "⇧⌘J") { box.dismiss(list, .spam) },
                Entry("Mettre à la corbeille", "trash", destructive: true, shortcut: "⌫") { box.dismiss(list, .trash) },
            ],
        ].filter { !$0.isEmpty }
    }
    private func tasks(_ list: [Conversation]) -> [Entry] {
        guard list.count == 1 else { return [] }
        return [Entry("À faire…", "checklist", shortcut: "T") { [weak self] in self?.plan(list[0]) }]
    }
    /// Fait une tâche de cette discussion, ou d'un de ses messages. Si elle existe déjà, c'est elle qu'on rouvre.
    func plan(_ conversation: Conversation, message: MessageMeta? = nil, only: [ThreadSummary]? = nil) {
        guard let box, !box.isElsewhere else { return }
        let draft = box.draftTodo(conversation, message: message, only: only)
        let known = box.todos(of: conversation).first { $0.message == draft.message.id }
        planning = TodoRequest(draft: draft, conversation: conversation, only: only, current: known)
    }
    func edit(_ todo: Todo) { planning = TodoRequest(draft: box?.savedTodo(todo), current: todo) }
    private func reminders(_ list: [Conversation]) -> [Entry] {
        guard let box, let first = list.first, list.contains(where: { !box.remindable($0).isEmpty }) else { return [] }
        let ask: @MainActor () -> Void = { [weak self] in self?.remind(list) }
        guard list.count == 1, let one = box.reminder(for: first) else { return [Entry("Me le rappeler…", "clock", shortcut: "B", ask)] }
        return [Entry(one.landed ? "Me le rappeler…" : "Modifier le rappel…", "clock", shortcut: "B", ask),
                Entry(one.landed ? "Terminer le rappel" : "Annuler le rappel", one.landed ? "checkmark.circle" : "xmark.circle") { box.finish(one) }]
    }
    /// `only` : les sujets visés, quand ce n'est pas la liste affichée qui les dit.
    func remind(_ list: [Conversation], only: [ThreadSummary]? = nil) {
        guard let box, !box.isElsewhere else { return }
        let rows = only == nil ? list.filter { !box.remindable($0).isEmpty } : list
        guard !rows.isEmpty else { return }
        reminding = ReminderRequest(list: rows, waits: rows.allSatisfy(box.isWaiting), current: rows.count == 1 ? box.reminder(for: rows[0]) : nil, only: only)
    }
    func label(_ list: [Conversation]) {
        let threads = list.flatMap { box?.scope($0) ?? [] }
        if !threads.isEmpty { labelling = LabelRequest(threads: threads) }
    }
    func askDestroy(_ list: [Conversation]) {
        guard let box, let first = list.first else { return }
        // Ce qu'on efface est fixé avant la question, pas après la réponse.
        let threads = list.flatMap(box.scope)
        guard !threads.isEmpty else { return }
        let what = list.count == 1 ? "Les messages de « \(first.title) »" : "Les messages de ces \(list.count) discussions"
        ask("Supprimer définitivement ?", "\(what) dans ce dossier seront effacés de Gmail. Impossible de revenir en arrière.", "Supprimer définitivement") { box.destroy(threads) }
    }
    func askEmpty() {
        guard let box else { return }
        let trash = box.view == "TRASH"
        ask(trash ? "Vider la corbeille ?" : "Supprimer tous les spams ?", "Tous les messages de ce dossier seront effacés de Gmail. Impossible de revenir en arrière.", trash ? "Vider la corbeille" : "Supprimer les spams") {
            Task { await box.emptyFolder() }
        }
    }
}
