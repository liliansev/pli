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
    let reach = Reach()
    var labelling: LabelRequest?
    var planning: TodoRequest?
    /// Une tâche déjà notée, dont on décide : un autre jour, faite, ou supprimée.
    var deciding: Todo?
    /// La carte de ménage ouverte.
    var cleaning: Cleaning?
    var ruling: RuleRequest?
    /// La vue en cours de réglage.
    var viewing: ViewRequest?
    var palette = false
    var paletteFile: URL?
    var simulatedLeaves = Set<String>()
    var showsFilters = false
    /// La fenêtre entière : le fond s'y étend d'un bord à l'autre, sous toutes les colonnes.
    var windowSize = CGSize.zero
    /// Où finissent la colonne de la barre latérale et celle de la liste.
    var sideEnd: CGFloat = 0
    var listEnd: CGFloat = 0
    /// Fenêtre étroite : la barre latérale n'a plus sa colonne, elle s'ouvre par-dessus.
    var isNarrow = false
    /// La barre latérale est à l'écran, dans sa colonne.
    var hasSidebar = true
    /// Une seule colonne : la discussion passe sous les boutons de la fenêtre.
    var isSingle = false
    var showsDrawer = false
    /// La hauteur de ce qui borde la discussion en bas : le message bref se pose au-dessus.
    var footing: CGFloat = 0
    var keepsFolders = false
    func toggleSidebar() {
        if isNarrow { showsFilters = false; return showsDrawer.toggle() }
        if box?.openKey != nil && UserDefaults.standard.bool(forKey: "focusReading") {
            keepsFolders = !hasSidebar
            if keepsFolders { UserDefaults.standard.set(true, forKey: "showsSidebar") }
        } else { UserDefaults.standard.set(!hasSidebar, forKey: "showsSidebar") }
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
    /// Ce que la souris éclaire : les touches s'y appliquent d'abord.
    let pointer = Pointer()
    /// Une carte est posée sur la fenêtre.
    var showsCard: Bool { palette || reading != nil || labelling != nil || planning != nil || deciding != nil || cleaning != nil || ruling != nil || viewing != nil || showsShortcuts }
    /// Une carte ou le tiroir : rien derrière ne doit réagir.
    var isCovered: Bool { showsCard || showsDrawer }
    func uncover() { palette = false; (reading, labelling, planning, deciding, cleaning, ruling, viewing) = (nil, nil, nil, nil, nil, nil, nil); (showsShortcuts, showsFilters, showsDrawer) = (false, false, false) }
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
    /// La discussion où l'on est en train d'écrire : le clavier est dans son champ, les lettres n'y sont plus des gestes.
    var writingIn: String?
    /// La discussion d'où un message vient de partir : le second clic d'un double clic ne doit rien ranger, ni ici ni dans la suivante.
    private(set) var justSent: String?
    /// La tâche dont l'échange se lit, avant d'être copié pour une IA.
    var briefing: UUID?
    func sent(from key: String) {
        justSent = key
        Task { try? await Task.sleep(for: .milliseconds(700)); if justSent == key { justSent = nil } }
    }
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
        } else if isSingle, let box, box.showsOne || !box.selection.isEmpty {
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
    /// Des fichiers lâchés sur l'icône du Dock, à joindre à un nouveau message.
    @ObservationIgnored private var waitingFiles: [URL] = []
    @ObservationIgnored private var waitingTodo: UUID?
    /// Une notification a ouvert Pli : sa discussion attend que la boîte soit là.
    @ObservationIgnored private var waitingKey: String?

    init(_ session: Session) {
        self.session = session
        // Inbox montre tout ; la barre latérale garde les catégories déjà choisies.
        session.preferences.gatherInbox(with: [])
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

    func restartDemo() {
        guard session.isPresentation, let box, box.me.demo, question == nil else { return }
        showMain()
        ask("Réinitialiser la démo ?", "Les messages, les brouillons et les tâches retrouveront leur état de départ. Tes essais seront effacés.", "Réinitialiser") {
            guard self.box === box else { return }
            self.keepsFolders = false
            UserDefaults.standard.set(true, forKey: "showsSidebar")
            Task { await self.session.restartPresentation() }
        }
    }

    /// Ouvre un lien d'e-mail. S'il affiche une adresse et en ouvre une autre, on le dit avant.
    func follow(_ url: URL, shown text: String) {
        if session.isPresentation { box?.say("Les liens externes sont désactivés dans la démo."); return }
        guard let safe = safeHref(url.absoluteString), let target = URL(string: safe) else { return }
        guard let lie = LinkCheck.lie(text, target) else { NSWorkspace.shared.open(target); return }
        ask("Ce lien mène ailleurs", "Il affiche « \(lie.shown) », mais il ouvre « \(lie.real) ». Si tu attends un mot de passe ou un paiement, passe plutôt par le site que tu connais.", "Ouvrir \(lie.real)", destructive: false) { NSWorkspace.shared.open(target) }
    }

    /// Inbox, une discussion à la fois.
    func sort() {
        guard let box else { return }
        uncover()
        closePanel(remember: false)
        box.startSorting()
        if box.sorting == nil { box.say(box.status == .loading ? "Inbox se charge encore. Réessaie dans un instant." : "Inbox est vide : il n’y a rien à trier.") }
    }

    /// Les envois automatiques d'Inbox, ou tout ce qui y dort depuis longtemps.
    func clean(_ what: Cleaning) {
        guard let box else { return }
        uncover()
        guard what == .fresh, box.freshRecord == nil else { cleaning = what; return }
        // Ce qu'on peut encore remettre se lit avant : arrivé après, il ferait grandir la carte.
        Task { await box.recallFresh(); if self.box === box, !isCovered { cleaning = what } }
    }
    /// Rien ne part et rien ne s'ouvre avant d'avoir dit à qui et où. `done` : la personne a accepté.
    func askLeave(_ leave: Unsubscribe, _ name: String, from: String? = nil, done: @escaping @MainActor () -> Void = {}) {
        guard let box else { return }
        if box.me.demo {
            guard let mailto = leave.mailto, let address = Mailbox.unsubscribing(mailto)?.to.first?.email, address.hasSuffix(".example") else {
                return box.say("Ce site de désabonnement est fictif.")
            }
            guard !simulatedLeaves.contains(address) else { return box.say("Demande déjà simulée.") }
            ask("Se désabonner de \(name) ?", "La démo simulera une demande à \(address).", "Simuler", destructive: false) {
                Task {
                    if await box.unsubscribe(mailto: mailto, from: from), self.box === box {
                        self.simulatedLeaves.insert(address)
                        done()
                    }
                }
            }
        } else if let url = leave.url.flatMap(URL.init(string:)) {
            ask("Se désabonner de \(name) ?", "La page de désabonnement de l’expéditeur va s’ouvrir dans ton navigateur (\(url.host() ?? "")).", "Ouvrir la page", destructive: false) { NSWorkspace.shared.open(url); done() }
        } else if let mailto = leave.mailto {
            // L'expéditeur choisit ce texte, et il part à mon nom : il se lit avant.
            guard let mail = Mailbox.unsubscribing(mailto) else { return box.say("L’adresse de désabonnement est invalide.") }
            ask("Se désabonner de \(name) ?", "Cet e-mail partira de \(from ?? "ton adresse") à \(mail.to.first?.email ?? "l’expéditeur").\n\nObjet : \(mail.subject)\nTexte : \(mail.text)", "Envoyer la demande", destructive: false) { Task { if await box.unsubscribe(mailto: mailto, from: from) { done() } } }
        }
    }

    /* --- Fenêtres --- */

    func split(_ on: Bool) { box?.split(on) }
    /// Tout ce que règlent Général et Apparence, comme au premier jour.
    func resetSettings() {
        if let box { box.resetSettings() } else { session.preferences.reset(nil) }
        Look.shared.reset()
        for key in ["appearance", "focusReading", Sounds.key] { UserDefaults.standard.removeObject(forKey: key) }
    }
    /// Une carte où l'on écrit : rien ne la ferme à la place de la personne.
    var holdsText: Bool { planning != nil || ruling != nil || viewing != nil }
    func showMain() {
        // Une notification ou un lien passe derrière elle, sans rien effacer.
        if !holdsText { uncover() }
        openWindow?(id: "main")
        NSApp.activate()
    }
    func compose(to: [Address] = [], cc: [Address] = [], bcc: [Address] = [], from: String? = nil, forward: Message? = nil, subject: String = "", text: String = "") {
        guard let box else { return }
        open(box.compose(to: to, cc: cc, bcc: bcc, from: from, forward: forward, subject: subject, text: text))
    }
    func resume(_ draft: DraftSummary) async {
        if let id = await box?.compose(draft: draft.id) { open(id) }
    }
    /// Une fenêtre d'écriture est devant.
    var isInComposer: Bool { NSApp.keyWindow?.identifier?.rawValue.hasPrefix("compose") == true }
    func open(_ composer: UUID) {
        openedComposers.insert(composer)
        openWindow?(id: "compose", value: composer)
    }
    /// Écrit à la même personne, sans répondre à ce qui est ouvert.
    func writeAnew(_ box: Mailbox) {
        guard let key = box.openKey else { return }
        var reply = box.reply(key)
        (reply.topic, reply.target) = (.new, nil)
        box.setReply(reply, key)
        focusReply += 1
    }
    func view(_ message: Message) { reading = message }
    /// L'e-mail que ⌘P imprime : celui qu'on lit en grand, sinon le dernier de la discussion ouverte.
    var printable: Message? {
        guard isFront, !showsFilters, question == nil else { return nil }
        if let reading { return reading }
        return isCovered || box?.openKey == nil ? nil : box?.timeline.last { $0.message != nil }?.message
    }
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
        paletteFile = nil
        simulatedLeaves.removeAll()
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

    /* --- Les tâches, partagées avec l'iPhone par Rappels --- */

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
    /// Ce que l'iPhone a noté ou coché entre-temps.
    func catchUpCopy() {
        guard let box, session.preferences.copiesTodos else { return }
        if !box.me.demo { reminders.refresh() }
        box.matchSoon()
    }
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
        waitingFiles += urls.filter(\.isFileURL)
        // N'importe quelle page peut appeler cette adresse : elle ne sait qu'ouvrir une tâche que j'ai déjà.
        if let id = urls.last(where: { $0.scheme?.lowercased() == "pli" }).flatMap({ TodoLink.find($0.absoluteString) }) { waitingTodo = id }
        openWaitingMail()
    }
    /// Une tâche qu'on vient d'annoncer, et qui n'a pas d'e-mail à ouvrir.
    func reveal(todo id: UUID) { waitingTodo = id; openWaitingMail() }
    func openWaitingMail() {
        guard let box, openWindow != nil else { return }
        if let id = waitingTodo {
            waitingTodo = nil
            // Une adresse inventée ne doit rien fermer de ce qui est en cours.
            if let todo = box.todos.first(where: { $0.id == id }) {
                showMain()
                if box.sorting != nil { box.stopSorting() }
                // Sans e-mail, c'est dans la liste qu'elle se montre.
                if todo.isFree { box.setView(Folder.todos.rawValue) }
                box.open(todo)
            } else { box.say("Cette tâche n’est plus dans Pli.") }
        }
        for url in waitingMail {
            guard let parts = URLComponents(url: url, resolvingAgainstBaseURL: false) else { continue }
            func field(_ name: String) -> String { parts.queryItems?.first { $0.name.lowercased() == name }?.value ?? "" }
            func people(_ name: String) -> [Address] { parts.queryItems?.filter { $0.name.lowercased() == name }.flatMap { readTypedAddresses($0.value ?? "").valid } ?? [] }
            compose(to: readTypedAddresses(parts.path).valid + people("to"), cc: people("cc"), bcc: people("bcc"), subject: field("subject"), text: field("body"))
        }
        waitingMail = []
        guard !waitingFiles.isEmpty else { return }
        write(with: waitingFiles, in: box)
        waitingFiles = []
    }
    /// Un seul message pour tout ce qui a été lâché ensemble.
    private func write(with files: [URL], in box: Mailbox) {
        let id = box.compose()
        open(id)
        Task {
            let read = await LocalFile.load(files, id.uuidString)
            guard let model = box.composers[id] else { return }
            if !read.files.isEmpty { model.add(read.files) }
            if let problem = read.problem { model.error = problem }
        }
    }

    /* --- Connexion --- */

    private final class Anchor: NSObject, ASWebAuthenticationPresentationContextProviding {
        func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
            MainActor.assumeIsolated { NSApp.keyWindow ?? NSApp.windows.first ?? ASPresentationAnchor() }
        }
    }
    func connect() async { await session.connect(browse) }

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

    /// La règle vise un expéditeur, indépendamment des catégories visibles dans Inbox.
    func ruleEntry(_ list: [Conversation]) -> Entry? {
        guard let box, !box.isElsewhere, list.count == 1, let conversation = list.first else { return nil }
        let people = conversation.people.filter { !$0.email.isEmpty && !box.mine.contains($0.email) }
        guard let first = people.first else { return nil }
        let threads = box.scope(conversation)
        func entry(_ sender: Address, title: String, icon: String) -> Entry {
            Entry(title, icon) { [weak self] in self?.ruling = RuleRequest(sender: sender, threads: threads) }
        }
        if people.count == 1 { return entry(first, title: "Créer une règle…", icon: "wand.and.stars") }
        let choices = people.map { person in
            let title = person.name.isEmpty ? person.email : "\(person.name) (\(person.email))"
            return entry(person, title: title, icon: "person")
        }
        return Entry("Créer une règle…", "wand.and.stars", choices: choices)
    }

    private func filing(_ first: Conversation, in box: Mailbox) -> [Entry] {
        filing(first.kind == .group ? "Ranger ce groupe" : "Ranger cet expéditeur", from: box.shelf(of: first), isCustom: box.hasCustomShelf(first), in: box) { box.sort(first, $0) }
    }
    private func filing(_ title: String, from current: Shelf, isCustom: Bool, in box: Mailbox, _ sort: @escaping @MainActor (Shelf?) -> Void) -> [Entry] {
        // Tout est déjà dans Inbox : y ranger quelqu'un, c'est seulement le sortir de sa catégorie.
        var choices = box.preferences.inboxShelves.filter { $0 != current }.map { side in Entry(side == .people ? "Inbox seulement" : side.title, side.symbol) { sort(side) } }
        if isCustom { choices.append(Entry("Tri automatique", "arrow.counterclockwise") { sort(nil) }) }
        if choices.count == 1, current != .people { return [Entry("Retirer de \(current.title)", choices[0].symbol, choices[0].run)] }
        if choices.count == 1 { return [Entry("Ranger dans \(choices[0].title)", choices[0].symbol, choices[0].run)] }
        return [Entry(title, "tray", choices: choices)]
    }

    /// Une personne du carnet. Ici, un geste porte sur tous nos échanges, même anciens ou à plusieurs : il le dit, et n'a pas de raccourci.
    func entries(_ contact: Contact) -> [[Entry]] {
        guard let box else { return [] }
        return [
            [Entry("Nouveau message à \(contact.name)", "square.and.pencil") { [weak self] in self?.compose(to: [contact.address]) }]
                + (box.current.map { $0.key == contact.id ? tasks([$0]) : [] } ?? []),
            [
                Entry("Archiver tous nos échanges", "archivebox") { Task { await box.archiveAll(contact) } },
                contact.unread > 0 ? Entry("Tout marquer comme lu", "envelope.open") { Task { await box.markAllRead(contact) } }
                    : Entry("Marquer comme non lu", "envelope.badge") { Task { await box.markUnread(contact) } },
                Entry("Libellés…", "tag") { [weak self] in self?.label(contact) },
            ],
            (box.preferences.splitsInbox ? filing("Ranger cet expéditeur", from: .people, isCustom: box.hasCustomShelf(contact), in: box) { box.sort(contact, $0) } : [])
                + [Entry("Créer une règle…", "wand.and.stars") { [weak self] in self?.ruling = RuleRequest(sender: contact.address, threads: []) }],
            [Entry("Copier l’adresse", "doc.on.doc") {
                NSPasteboard.copy(contact.address.email)
                box.say("Adresse copiée")
            }],
            [Entry("Tout mettre à la corbeille…", "trash", destructive: true) { [weak self] in self?.askTrash(contact) }],
        ]
    }
    func label(_ contact: Contact) {
        guard let box else { return }
        Task {
            guard let found = await box.exchanges(with: contact), self.box === box else { return }
            if found.threads.isEmpty { box.say("Aucun échange avec \(contact.name)" + found.limit) } else { labelling = LabelRequest(threads: found.threads) }
        }
    }
    /// Tout ce qui a été archivé sans être lu, chez Gmail compris.
    func askReadArchives() {
        guard let box else { return }
        Task {
            guard let ids = await box.unreadArchives(), self.box === box else { return }
            guard !ids.isEmpty else { return box.say("Tout ce qui est archivé est déjà lu") }
            ask(ids.count == 1 ? "Marquer comme lu ton e-mail archivé ?" : "Marquer comme lus tes \(ids.count.formatted(.number.locale(Locale(identifier: "fr_FR")))) e-mails archivés ?",
                "Dans toute ta boîte Gmail, avec ceux que tes règles rangent sans passer par Inbox. Aucun ne change de place.", "Marquer comme lu\(ids.count == 1 ? "" : "s")", destructive: false) { box.readArchives(ids) }
        }
    }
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
                "Reçus, envoyés et archivés.\(many)\(found.isWhole ? "" : " Gmail ne répond pas : seuls ceux que ce Mac connaît partiront.") Gmail les efface pour de bon au bout de 30 jours.",
                "Mettre à la corbeille") { box.trashAll(contact, found) }
        }
    }

    func entries(_ list: [Conversation]) -> [[Entry]] {
        guard let box, let first = list.first else { return [] }
        if box.isDirectory, let contact = box.directory.first(where: { $0.id == first.key }) { return entries(contact) }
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
        let unread = threads.contains(where: \.isUnread), ends = list.count == 1 && box.endsTodo(first)
        // Pendant le tri, une discussion déjà dans mes tâches se range en cochant.
        let shelving = sortingTodo(list) != nil ? [] : [
            threads.contains(where: \.inInbox) ? Entry(ends ? "Archiver et cocher la tâche" : "Archiver", "archivebox", shortcut: "E") { [weak self] in self?.dismiss(list, .archive) } : Entry("Remettre dans Inbox", "tray.and.arrow.down") { box.unarchive(threads) },
        ]
        var filingActions = list.count == 1 && box.preferences.splitsInbox && !first.people.isEmpty ? filing(first, in: box) : []
        if let rule = ruleEntry(list) { filingActions.append(rule) }
        return [
            !sorts ? tasks(list) : shelving + tasks(list) + [
                unread ? Entry("Marquer comme lu", "envelope.open", shortcut: "M") { box.markRead(threads) } : Entry("Marquer comme non lu", "envelope.badge", shortcut: "M") { box.markUnread(list) },
                Entry("Libellés…", "tag", shortcut: "L") { [weak self] in self?.label(list) },
            ],
            filingActions,
            list.count == 1 && first.kind == .person && !box.isDirectory ? first.people.prefix(1).map { person in Entry("Voir tous nos échanges", "person.crop.circle") { box.meet(person) } } : [],
            list.count == 1 && !first.people.isEmpty ? [Entry("Nouveau message à \(first.kind == .group ? "ce groupe" : first.title)", "square.and.pencil") { [weak self] in self?.compose(to: first.people) }] : [],
            !sorts ? [] : [
                Entry("Signaler comme spam", "exclamationmark.shield", shortcut: "⇧⌘J") { [weak self] in self?.dismiss(list, .spam) },
                Entry("Mettre à la corbeille", "trash", destructive: true, shortcut: "⌫") { [weak self] in self?.dismiss(list, .trash) },
            ],
        ].filter { !$0.isEmpty }
    }
    /// Beaucoup d'un coup, une touche ne suffit pas : on dit d'abord combien.
    func dismiss(_ list: [Conversation], _ how: Mailbox.Dismissal) {
        guard let box, !reach.isReading || list.count == 1 else { return }
        guard list.count >= 50, how != .archive || list.contains(where: { box.scope($0).contains(where: \.inInbox) }) else { return box.dismiss(list, how) }
        let run = { @MainActor in box.dismiss(list, how) }
        switch how {
        case .archive: ask("Archiver ces \(list.count) discussions ?", "Elles sortent d’Inbox et restent dans Gmail. ⌘Z les remet.", "Archiver", destructive: false, run)
        case .trash: ask("Mettre ces \(list.count) discussions à la corbeille ?", "Gmail les efface pour de bon au bout de 30 jours. ⌘Z les remet.", "Mettre à la corbeille", run)
        case .spam: ask("Signaler ces \(list.count) discussions comme spam ?", "Gmail bloquera d’autres messages comme ceux-là. ⌘Z les remet.", "Signaler comme spam", run)
        }
    }
    /// Quelqu'un de l'accueil : les gestes portent sur l'e-mail montré.
    func entries(_ item: Home.Item) -> [[Entry]] {
        guard let box else { return [] }
        return [
            [Entry("Ouvrir la discussion", "bubble.left.and.bubble.right") { box.open(item.conversation.key) }],
            (box.isInInbox(item) ? [Entry("Archiver", "archivebox", shortcut: "E") { box.dismiss(item, .archive) }] : [])
                + [Entry(item.todo == nil ? "À faire…" : "Autre jour…", item.todo == nil ? "checklist" : "clock", shortcut: "T") { [weak self] in self?.plan(item) }, Entry(item.done, "checkmark") { box.settle(item) }],
            box.mine.contains(item.message.from.email) ? [] : [Entry("Créer une règle…", "wand.and.stars") { [weak self] in
                self?.ruling = RuleRequest(sender: item.message.from, threads: item.threads)
            }],
            [Entry("Mettre à la corbeille", "trash", destructive: true, shortcut: "⌫") { box.dismiss(item, .trash) }],
        ]
    }
    func entries(_ drafts: [DraftSummary]) -> [[Entry]] {
        guard let first = drafts.first else { return [] }
        let isMany = drafts.count > 1
        return [
            isMany ? [] : [Entry("Ouvrir dans une fenêtre", "macwindow") { [weak self] in Task { await self?.resume(first) } }],
            [Entry(isMany ? "Supprimer…" : "Supprimer", "trash", destructive: true, shortcut: "⌫") { [weak self] in self?.askDiscard(drafts) }],
        ].filter { !$0.isEmpty }
    }
    /// Gmail n'a pas de corbeille pour les brouillons : on ne demande que s'il y en a plusieurs, un seul se récupère d'un clic.
    func askDiscard(_ drafts: [DraftSummary]) {
        guard let box, !drafts.isEmpty, !reach.isReading || drafts.count == 1 else { return }
        guard drafts.count > 1 else { return box.delete(drafts) }
        // Toute la liste est choisie : ceux qu'elle n'a pas encore montrés partent aussi.
        let all = reach.drafts(in: box)
        if all.count > drafts.count, Set(drafts.map(\.id)) == Set(box.pickedRows.map(\.id)) { return askDiscard(all.count) { box.deleteDrafts(all) } }
        askDiscard(drafts.count) { box.delete(drafts) }
    }
    private func askDiscard(_ count: Int, _ run: @escaping @MainActor () -> Void) {
        ask("Supprimer ces \(count) brouillons ?", "Gmail les efface pour de bon, sans passer par la corbeille. Tu auras 8 secondes pour annuler.", "Supprimer", run)
    }
    private func tasks(_ list: [Conversation]) -> [Entry] {
        let sorted = sortingTodo(list), todo = sorted ?? (list.count == 1 ? box?.todo(of: list[0]) : nil)
        guard let todo else { return [Entry("À faire…", "checklist", shortcut: "T") { [weak self] in self?.plan(list) }] }
        return [
            Entry("C’est fait", "checkmark.circle", shortcut: sorted == nil ? nil : "E") { [weak self] in self?.box?.finish(todo) },
            Entry("Replanifier la tâche…", "clock", shortcut: "T") { [weak self] in self?.deciding = todo },
            Entry("Modifier la tâche…", "pencil") { [weak self] in self?.edit(todo) },
            brief(todo),
        ]
    }
    func brief(_ todo: Todo) -> Entry { Entry(Self.briefs, "sparkles") { [weak self] in self?.copyBrief(todo) } }
    static let briefs = "Copier pour mon IA"
    /// Copie la tâche avec son échange. Rien ne part : c'est la personne qui colle, dans l'IA de son choix.
    func copyBrief(_ todo: Todo) {
        guard let box, briefing == nil else { return }
        briefing = todo.id
        Task {
            defer { briefing = nil }
            guard let brief = await box.brief(todo) else { return }
            NSPasteboard.copy(brief.text)
            box.say("Copié. Colle-le dans ton IA" + (brief.files.isEmpty ? " avec ⌘V." : brief.files.count == 1 ? ", et ajoutes-y le fichier joint." : ", et ajoutes-y les \(brief.files.count) fichiers joints."))
        }
    }
    /// La tâche de la discussion qu'on trie, si c'est d'elle qu'il s'agit.
    private func sortingTodo(_ list: [Conversation]) -> Todo? { list.count == 1 && list[0].key == box?.sorting?.at ? box?.sortingTodo : nil }
    /// Fait une tâche de cette discussion, ou d'un de ses messages. Plusieurs discussions : une tâche chacune. Déjà notée ou revenue, il n'y a plus à la noter : on en décide.
    /// `only` : les sujets visés, quand ce n'est pas la liste affichée qui les dit. `dated` : une date est déjà choisie, pour que l'e-mail revienne.
    func plan(_ list: [Conversation], message: MessageMeta? = nil, only: [ThreadSummary]? = nil, dated: Bool = false) {
        guard let box, !box.isElsewhere, let first = list.first else { return }
        guard list.count == 1 else { return planning = TodoRequest(drafts: list.map { box.draftTodo($0) }, isDated: dated) }
        let draft = box.draftTodo(first, message: message, only: only), open = box.todos(of: first)
        if let known = open.first(where: { $0.message == draft.message.id }) ?? (message == nil ? open.first { $0.reminder != nil } : nil) { return deciding = known }
        planning = TodoRequest(drafts: [draft], conversation: first, only: only, isDated: dated)
    }
    /// Une tâche à écrire, sans e-mail. Rien ne se ferme sous les doigts de quelqu'un qui écrit déjà.
    func newTodo() {
        guard box != nil, !showsCard, question == nil else { return }
        showsDrawer = false
        planning = TodoRequest()
    }
    /// Dans la liste « À faire », ce qu'on écrit est une tâche. Partout ailleurs, un message.
    var writesTodo: Bool { box.map { $0.isTodoList && $0.sorting == nil } == true }
    func write() { if writesTodo { newTodo() } else { compose() } }
    /// Ce qu'une tâche ouvre : son e-mail, ou elle-même quand je l'ai écrite.
    func show(_ todo: Todo) { if todo.isFree { if todo.done == nil { edit(todo) } } else { box?.open(todo) } }
    func edit(_ todo: Todo) { planning = TodoRequest(drafts: box?.savedTodo(todo).map { [$0] } ?? [], current: todo) }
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
