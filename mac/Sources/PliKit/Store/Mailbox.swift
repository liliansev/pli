import Foundation
import Observation

/// Ce qu'on dit à la personne quand Gmail refuse.
public func explain(_ error: any Error) -> String {
    // L'endroit seulement, jamais ce qui s'y trouve : de quoi réparer depuis une capture.
    if let error = error as? DecodingError { return "Gmail a répondu, mais Pli n’a pas su lire sa réponse (\(error.place))." }
    guard let error = error as? GmailError else { return (error as? LocalizedError)?.errorDescription ?? "Quelque chose n’a pas marché. Réessaie, ou rouvre Pli si ça continue." }
    if error.status == 0 || error == .signedOut { return error.message }
    return switch error.status {
    case 400 where error.message.localizedCaseInsensitiveContains("already exists"): "Cette règle existe déjà dans Gmail."
    case 400: error.message.contains("destinataire") ? error.message : "Gmail a refusé cette demande. Vérifie ce que tu as écrit, puis réessaie."
    case 401: GmailError.signedOut.message
    case 403: "Gmail ne laisse pas Pli faire ça. Déconnecte-toi puis reconnecte-toi dans Réglages > Compte."
    case 404: "Cet élément n’existe plus dans Gmail. Actualise pour voir où tu en es."
    case 409: "Un libellé porte déjà ce nom. Choisis-en un autre."
    case 413: "Le message dépasse 25 Mo, la limite de Gmail. Retire un fichier, ou envoie un lien."
    case 429: "Trop de demandes à Gmail. Réessaie dans une minute."
    default: "Gmail ne répond pas. Réessaie dans un instant."
    }
}

extension DecodingError {
    var place: String {
        let (path, missing): ([any CodingKey], (any CodingKey)?) = switch self {
        case .keyNotFound(let key, let context): (context.codingPath, key)
        case .typeMismatch(_, let context), .valueNotFound(_, let context), .dataCorrupted(let context): (context.codingPath, nil)
        @unknown default: ([], nil)
        }
        let steps = (path + (missing.map { [$0] } ?? [])).map { $0.intValue.map(String.init) ?? $0.stringValue }
        return steps.isEmpty ? "réponse entière" : steps.joined(separator: " > ")
    }
}

public enum LoadStatus: Equatable, Sendable { case loading, ready, failed(String) }

/// Une liste de fils : un dossier, une recherche ou l'historique d'une discussion.
struct Listing {
    var ids: [String] = []
    var next: String?
    var status = LoadStatus.loading
    var loadingMore = false
    var pages = 0
    /// Lectures terminées, avec ou sans résultat.
    var steps = 0
    /// Une liste filtrée avance dans plusieurs listes à la fois.
    var hunt: Hunt?
    var moreFailed = false
    /// Ce que ce Mac a trouvé tout seul, avant Gmail ou à sa place.
    var here: [String] = []
    /// Les suivants sur ce Mac sont plus anciens que cette date. `nil` : il n'y a plus rien à y chercher.
    var hereNext: Date?
    var askedHere = false
    var isHereOver = false
    /// On a fait défiler la suite trouvée ici : elle reste, même une fois que Gmail a répondu.
    var wentOnHere = false
    /// Trouvés ici, mais modifiés pendant que Pli était fermé.
    var doubtful: Set<String> = []
    @MainActor var isOpen: Bool { hereNext != nil || (hunt.map { !$0.isOver } ?? (next != nil)) }
    var readAt = Date.distantPast
    var request = 0
}

/// Message bref en bas de la fenêtre, avec de quoi revenir en arrière.
public struct Notice: Identifiable, Sendable {
    public let id = UUID()
    public var text: String
    public var isError = false
    public var action: String?
}

@MainActor final class UndoStep {
    let title: String
    let notice: UUID
    /// Faux : le bouton d'un message bref, que ⌘Z ne doit pas déclencher.
    let isUndo: Bool
    private var work: (() -> Void)?
    init(_ title: String, _ notice: UUID, _ isUndo: Bool, _ work: @escaping () -> Void) { (self.title, self.notice, self.isUndo, self.work) = (title, notice, isUndo, work) }
    var isOpen: Bool { work != nil }
    func run() { let next = work; work = nil; next?() }
}

/// La boîte ouverte : tout ce que l'écran affiche, et tout ce qu'on peut y faire.
@MainActor @Observable public final class Mailbox {
    public internal(set) var me: Me
    /// Toutes mes adresses, alias compris.
    public let mine: Set<String>
    public let preferences: Preferences
    @ObservationIgnored let api: GmailAPI
    @ObservationIgnored let library: Library
    @ObservationIgnored let loader: Loader
    /// Les messages gardés d'avance sur ce Mac.
    public let downloads: Downloads

    /* --- Ce que l'écran lit --- */

    public private(set) var view = Folder.inbox.rawValue
    /// L'accueil est l'écran affiché. Une discussion ouverte de là s'y referme. Dessous, la liste reste celle d'Inbox : y passer est immédiat.
    public private(set) var isHome = false
    /// La catégorie affichée, quand la boîte est séparée.
    public private(set) var shelf = Shelf.people
    @ObservationIgnored private var inbox = InboxIndex()
    @ObservationIgnored private var extraUnread: [String] = []
    /// Discussions non lues par catégorie.
    public private(set) var waiting: [Shelf: Int] = [:]
    /// Et toutes ensemble : quelqu'un qui écrit dans deux catégories ne compte qu'une fois.
    private var waitingInAll = 0
    /// Il reste dans Gmail des non lus qu'on n'a pas encore vus : le compte des notifications est un minimum.
    public private(set) var waitsForMore = false
    /// Change à chaque lecture terminée, même quand elle n'a rien donné à montrer.
    public private(set) var loaded = 0
    public internal(set) var labels: [MailLabel] = []
    /// Les règles du compte, telles que Gmail les a renvoyées la dernière fois.
    public internal(set) var rules: [FilterRule] = []
    public private(set) var conversations: [Conversation] = []
    /// Les discussions après filtre, dans l'ordre affiché.
    public private(set) var shown: [Conversation] = []
    public private(set) var status = LoadStatus.loading
    public private(set) var hasMore = false
    /// La suite n'est pas arrivée : on propose de réessayer au lieu de tourner sans fin.
    public private(set) var moreFailed = false
    public private(set) var current: Conversation?
    public private(set) var timeline: [TimelineItem] = []
    public private(set) var isLoadingConversation = false
    public private(set) var conversationError: String?
    public private(set) var hasOlder = false
    public private(set) var loadingOlder = false
    /// Le premier message non lu au moment où on a ouvert la discussion.
    public private(set) var firstUnread: String?
    /// La ligne ouverte montrait autre chose que la fin de la discussion : on se cale sur ce message, pas sur le dernier.
    public private(set) var aim: String?
    /// La recherche en cours, une fois la frappe posée.
    public var search: String { searchRequest.text }
    private var searchRequest = NaturalSearch("")
    public internal(set) var drafts: [DraftSummary] = []
    public internal(set) var draftsStatus = LoadStatus.loading
    public internal(set) var draftsNext: String?
    /// Les brouillons choisis dans leur liste. Un seul : il s'ouvre à droite.
    public var pickedDrafts: Set<String> = [] { didSet { if pickedDrafts != oldValue { draftsPicked() } } }
    public internal(set) var openDraft: OpenDraft?
    public internal(set) var outbox: [Pending] = []
    /// Messages refermés que Gmail n'a pas encore : ils sont sur ce Mac.
    public internal(set) var unsaved: [Unsaved] = []
    public internal(set) var notice: Notice?
    /// Gmail demande une pause : mieux vaut le dire que laisser croire à un blocage.
    public internal(set) var isSlowed = false
    /// Gmail ne répond plus : on continue avec ce que ce Mac connaît.
    public internal(set) var isOffline = false
    /// Échanges rangés ici, que Gmail ne connaît pas encore sous leur nouvel état.
    public internal(set) var waitingCount = 0
    /// La recherche en cours utilise un mot que seul Gmail comprend.
    public private(set) var needsGmail = false
    /// Une recherche sans aucun mot, faite de filtres seulement.
    private var roams = false
    public internal(set) var undoTitle: String?
    public var composers: [UUID: ComposeModel] = [:]
    /// Le carnet : les personnes avec qui j'échange, puis celles qui répondent à ce qu'on tape, dans l'ordre choisi.
    public internal(set) var directory: [Contact] = []
    public internal(set) var listedContacts: [Contact] = []
    public internal(set) var directoryStatus = LoadStatus.loading
    /// Combien de contacts la liste montre : une page, puis une de plus à chaque demande.
    var contactLimit = Mailbox.pageOfContacts
    public internal(set) var scan = ContactScan()
    /// Le carnet ne montre que les personnes dont un e-mail attend d'être lu.
    public internal(set) var asksUnread = false
    /// Des e-mails ont été archivés avant d'être lus : sur le site de Gmail, par une règle, ou avant que Pli les marque comme lus.
    public internal(set) var hasUnreadArchives = false
    public internal(set) var unreadScan = UnreadScan()
    public var contactText = "" { didSet { if contactText != oldValue { contactTextChanged() } } }
    /// La couleur de chaque sujet de la discussion ouverte.
    public private(set) var hues: [String: Double] = [:]
    var replies: [String: Reply] = [:] { didSet { keepReplies(from: oldValue) } }
    /// La tâche choisie dans la liste « À faire ».
    public internal(set) var pickedTodo: UUID?
    /// Les tâches dont le sujet a reçu une réponse de moi depuis.
    var answeredTodos: Set<UUID> = []
    /// Le tri en cours.
    public internal(set) var sorting: Sorting? { didSet { sortingChanged(from: oldValue) } }
    /// Ce que le tri trouverait dans Inbox : le bouton de la barre latérale le dit partout.
    public private(set) var toSort = Found(count: 0, more: false)
    /// Les envois automatiques d'Inbox, par expéditeur.
    public private(set) var clutter = Clutter()
    /// Ce que « Repartir à neuf » a archivé et qu'on peut encore remettre.
    public internal(set) var freshRecord: FreshRecord?
    /// Le message que la discussion doit montrer en s'ouvrant.
    @ObservationIgnored var wished: String?
    /// La tâche la plus pressée de chaque sujet.
    public private(set) var planned: [String: Todo] = [:]
    /// Ce qui m'attend, sur l'accueil.
    public internal(set) var home = Home()
    /// Les mails reçus et traités, pour la courbe de l'accueil.
    public internal(set) var flow = Flow()
    /// Gmail n'a pas répondu avant la fin du compte.
    public internal(set) var isFlowCut = false
    @ObservationIgnored var isCounting = false
    /// Les sujets d'Inbox qui portent une pièce jointe. `lookFiles` les demande à Gmail.
    public internal(set) var enclosed: Set<String> = []
    @ObservationIgnored var enclosedAt = Date.distantPast
    /// La boîte de démonstration est trop petite pour avoir une année derrière elle.
    @ObservationIgnored var hasSampleFlow = false
    /// Les réponses annulées depuis l'accueil, revenues dans leur champ. La dernière est à la fin.
    public internal(set) var givenBack: [String] = []

    /// Le filtre en cours. Dans une vue, il part de celui qu'elle a gardé.
    public private(set) var criteria = Criteria()
    private var found: [ListKey: Found] = [:]
    /// Non lus de chaque vue. `more` : Gmail en a d'autres qu'on n'a pas lus.
    public private(set) var viewCounts: [String: Found] = [:]
    public var selection: Set<String> = [] { didSet { if selection != oldValue { selectionChanged(from: oldValue) } } }
    public var openKey: String? { selection.count == 1 ? selection.first : nil }
    public var searchText = "" { didSet { if searchText != oldValue { searchChanged() } } }
    /// La fenêtre est devant : ce qu'on voit est lu.
    public var isActive = true { didSet { if isActive, !oldValue { readOpen(); seeReminder(); Task { await sync() } } } }

    /// On regarde sans toucher : ouvrir une discussion ne la marque pas comme lue.
    @ObservationIgnored var readsOnly = false
    /// Un message vient d'arriver : l'app prévient si la personne est ailleurs.
    @ObservationIgnored public var onIncoming: ((MessageMeta, String) -> Void)?
    @ObservationIgnored public var onSignedOut: (() -> Void)?
    /// La discussion déjà ouverte doit montrer ce sujet, à ce message.
    @ObservationIgnored public var onGo: ((_ thread: String, _ message: String) -> Void)?
    /// Une fenêtre d'écriture doit réapparaître.
    @ObservationIgnored public var onReopen: ((UUID) -> Void)?

    /* --- Coulisses --- */

    struct ListKey: Hashable { var view: String; var search = ""; var criteria = Criteria() }
    var lists: [ListKey: Listing] = [:]
    private var histories: [String: Listing] = [:]
    @ObservationIgnored var summaries: [String: ThreadSummary] = [:]
    public internal(set) var bodies: [String: Message] = [:]
    /// Les pièces jointes de la discussion ouverte.
    public internal(set) var pieces = PieceList()
    /// Ce que toute la discussion a fait changer d'avis sur une image : vrai, elle se montre.
    var verdicts: [String: Bool] = [:]
    /// Les fichiers de chaque message lu de la discussion ouverte.
    @ObservationIgnored var book: [String: [Piece]] = [:]
    @ObservationIgnored var bookKey: String?
    @ObservationIgnored var askedPieces: Set<String> = []
    @ObservationIgnored var pieceReadings: [String: PieceReading] = [:]
    private var hits: Set<String> = []
    /// Trouvés par Gmail dans des messages que ce Mac connaît sans y voir ces mots : souvent une réponse qui recopie le bon message.
    private var echoes: Set<String> = []
    /// Les sujets que montrait chaque ligne choisie, au moment où on l'a choisie. Une action ne touche qu'eux,
    /// et la ligne reste sous les yeux même si on la lit ou si on y répond.
    private var frozen: [String: [String]] = [:]
    private var failedThreads: Set<String> = []
    /// Personnes dont ce Mac a déjà relu tous les échanges, même à plusieurs.
    @ObservationIgnored private var recalledWhole: Set<String> = []
    @ObservationIgnored var directoryTask: Task<Void, Never>?
    /// Change quand le carnet repart de zéro : une lecture commencée avant n'a plus rien à dire.
    @ObservationIgnored var scanRound = 0
    @ObservationIgnored var directoryIsStale = false
    /// Celles et ceux que je connais, pour distinguer une personne d'un service.
    @ObservationIgnored var acquaintances: Set<String> = []
    @ObservationIgnored var isFillingContacts = false
    @ObservationIgnored var contactTask: Task<Void, Never>?
    @ObservationIgnored var unreadTask: Task<Void, Never>?
    /// Un geste sur tous les échanges d'une personne est en cours : un seul à la fois.
    @ObservationIgnored var isGathering = false
    private var depth = Mailbox.pageOfThreads
    /// Ceux qu'on est en train d'enregistrer, et ceux dont la fenêtre s'est rouverte.
    @ObservationIgnored var storing: Set<UUID> = []
    @ObservationIgnored var reopened: Set<UUID> = []
    @ObservationIgnored private var knowsFirstUnread = false
    /// On est entré dans la discussion par un sujet ancien, et on n'en a pas encore vu la fin.
    @ObservationIgnored private var endsLater = false
    @ObservationIgnored private var reading: Set<String> = []
    @ObservationIgnored private var bodyTasks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var lastSeen: [String: Int] = [:]
    @ObservationIgnored private var visit = 0
    @ObservationIgnored private var preparing: (id: String, task: Task<Message?, Never>)?
    @ObservationIgnored private var prepared: Message?
    @ObservationIgnored private var historyTask: Task<Void, Never>?
    @ObservationIgnored private var recallTask: Task<Void, Never>?
    /// La discussion ouverte se relit sur le Mac : rien ne se demande à Gmail avant de savoir ce qui manque.
    @ObservationIgnored private var recalling = false
    @ObservationIgnored private var searchTask: Task<Void, Never>?
    /// Ce que cherche `searchTask`.
    @ObservationIgnored private var sought = ""
    @ObservationIgnored private var labelsTask: Task<Void, Never>?
    /// Les libellés déplacés partent l'un après l'autre.
    @ObservationIgnored var labelWork: (turn: UUID, task: Task<Void, Never>)?
    /// Pendant ce temps, ce que Gmail a vraiment : les noms, et l'ordre qui allait avec.
    @ObservationIgnored var labelBase: (run: UUID, names: [(id: String, name: String)], order: [String]?)?
    @ObservationIgnored private var historyId: String
    /// La relève en cours : qui en veut une attend celle-ci.
    @ObservationIgnored private var pulling: Task<Bool, Never>?
    @ObservationIgnored private var pulledAt = Date.distantPast
    /// La copie locale sait tout ce qui a changé pendant que Pli était fermé.
    @ObservationIgnored private var caughtUp = false
    @ObservationIgnored private var announced: Set<String> = []
    @ObservationIgnored private let startedAt = Date()
    /// Depuis quand la synchro a tout vu passer.
    @ObservationIgnored var syncedSince = Date()
    /// Les discussions dont tout est lu depuis cette date.
    @ObservationIgnored var completeSince: [String: Date] = [:]
    /// Les messages qui ressemblaient à une réaction, une fois ouverts.
    @ObservationIgnored var reactions: [String: Bool] = [:]

    /// Les sujets mis de côté, absents d'Inbox, puis ceux qui en sont revenus.
    @ObservationIgnored private(set) var asleep: Set<String> = []
    @ObservationIgnored private(set) var raised: Set<String> = []
    @ObservationIgnored var isLanding = false
    /// Les sujets des rappels ont été relus chez Gmail depuis l'ouverture.
    @ObservationIgnored var areRemindersRead = false
    /// Revenus sans avoir pu demander à Gmail, tels qu'ils étaient avant.
    @ObservationIgnored var blind: [UUID: Reminder] = [:]
    /// L'heure qu'il est pour les rappels et l'accueil. Les essais la font avancer.
    @ObservationIgnored public var clock: () -> Date = { Date() }
    /// Le jour qu'il est. À minuit, ce qui s'affiche à la date d'aujourd'hui se redessine.
    private var day = Calendar.current.startOfDay(for: Date())
    /// La même heure, pour ce qui s'affiche.
    public var now: Date { _ = day; return clock() }
    func turnDay() { let today = Calendar.current.startOfDay(for: clock()); if today != day { day = today } }
    @ObservationIgnored var showsHome = false
    @ObservationIgnored var homeScreens = 0
    /// Combien d'écrans les montrent : l'écran de fin du tri reste sous la carte.
    @ObservationIgnored var showsClutter = 0
    @ObservationIgnored var isLoadingHome = false
    /// La dernière lecture de l'accueil à laquelle Gmail n'a pas répondu.
    @ObservationIgnored var homeFailedAt: Date?
    /// Ce que demande chaque message, une fois lu. Vide : rien.
    @ObservationIgnored var asks: [String: String] = [:]
    /// Ceux qu'on n'a pu juger que sur leur extrait : à relire.
    @ObservationIgnored var guessed: Set<String> = []
    /// Ceux qui se règlent en deux minutes.
    @ObservationIgnored var brisk: Set<String> = []
    @ObservationIgnored var sprintTask: Task<Void, Never>?
    @ObservationIgnored var seekTask: Task<Void, Never>?
    /// Le tri qu'on vient de quitter, et celui dont on a effacé les chiffres.
    @ObservationIgnored var lastSorting: Sorting?
    /// Le dernier message de chaque ligne à son entrée dans le tri, avant un éventuel archivage.
    @ObservationIgnored var sortingTokens: [String: String] = [:]
    @ObservationIgnored var forgottenSorting: UUID?
    @ObservationIgnored var homeTask: Task<Void, Never>?
    @ObservationIgnored var askTask: Task<Void, Never>?
    @ObservationIgnored var todoTask: Task<Void, Never>?
    /// L'app où mes tâches sont recopiées, si on l'a demandé.
    @ObservationIgnored var mirror: (any TodoMirror)?
    @ObservationIgnored var mirrorTask: Task<Void, Never>?
    /// On vient de redemander la copie : ce qui manque là-bas est à refaire, pas effacé.
    @ObservationIgnored var mirrorsAfresh = false
    /// Les sujets de tâches venues d'un autre appareil, déjà demandés à Gmail.
    @ObservationIgnored var askedThreads: Set<String> = []
    public internal(set) var mirrorTrouble: MirrorTrouble?

    /// Compte les écritures : une lecture commencée avant l'une d'elles ne doit pas défaire ce qu'on vient de faire.
    @ObservationIgnored var epoch = 0
    @ObservationIgnored var touched: [String: Int] = [:]
    /// Les rangements que Gmail n'a pas confirmés, dans l'ordre.
    @ObservationIgnored var deeds: [Deed] = []
    /// Les libellés que Gmail connaît, pour les seuls messages que ces rangements touchent.
    @ObservationIgnored var truth: [String: [String]] = [:]
    @ObservationIgnored var lastDeed = 0
    @ObservationIgnored var stuck = Stuck()
    /// Ce qu'on a rangé depuis qu'on vide la corbeille.
    @ObservationIgnored var rescued: Set<String>?
    /// Une discussion rangée laisse sa place à la suivante. Sur un téléphone, on revient à la liste : ouvrir la suivante la marquerait lue sans qu'on l'ait vue.
    @ObservationIgnored public var opensNext = true
    /// Google a confirmé à qui est cette boîte. Avant, on ne fait que regarder.
    @ObservationIgnored public private(set) var isConfirmed = false { didSet { link.allowsWriting = isConfirmed } }
    @ObservationIgnored private let link = Link()
    @ObservationIgnored var lastWrite: Task<Void, Never>?
    /// La dernière écriture sur le disque, et combien il en reste.
    @ObservationIgnored var saving: Task<Void, Never>?
    @ObservationIgnored var savesLeft = 0
    @ObservationIgnored var isRecallingReplies = false
    /// Les discussions dont la réponse se prépare : deux Entrée n'envoient pas deux fois.
    @ObservationIgnored var launching: Set<String> = []
    @ObservationIgnored var undoSteps: [UndoStep] = []
    @ObservationIgnored var noticeTask: Task<Void, Never>?
    @ObservationIgnored var sendTasks: [UUID: Task<Void, Never>] = [:]
    /// Les messages repris avant de partir : « Annuler » n'a plus rien à y défaire.
    @ObservationIgnored var takenBack: Set<UUID> = []
    /// Les messages dont le rangement a déjà été défait.
    @ObservationIgnored var untidied: Set<UUID> = []
    /// Brouillons abandonnés, encore récupérables. Leurs numéros sont sur le disque : fermer Pli sans réseau ne les fait pas revenir.
    var discarding: [String: Task<Void, Never>] = [:] {
        didSet {
            guard !isClosed, Set(discarding.keys) != Set(oldValue.keys) else { return }
            save { [ids = discarding.keys.sorted()] in await $0.setState(ids, "discarded") }
        }
    }
    /// Avant de proposer de nouveau à Gmail un brouillon qu'il a refusé : une minute, puis deux, jusqu'à une heure.
    @ObservationIgnored var storePause = (until: Date.distantPast, wait: 60.0)
    @ObservationIgnored var draftTask: Task<Void, Never>?
    /// Avance à chaque relecture de la liste des brouillons, et à chaque enregistrement : une réponse partie avant ne dit plus vrai.
    @ObservationIgnored var draftsTurn = 0
    /// Les brouillons déjà lus, par version, et les lectures en route.
    @ObservationIgnored var readDrafts: [String: Draft] = [:]
    @ObservationIgnored var draftReads: [String: Task<Draft, any Error>] = [:]
    /// Le nom Gmail de ce que ce Mac gardait.
    @ObservationIgnored var storedAs: [String: String] = [:]
    /// Le temps de changer d'avis. Les essais le raccourcissent.
    @ObservationIgnored var discardDelay = Duration.seconds(8)
    @ObservationIgnored let files = FileCache()
    @ObservationIgnored let opened: OpenedFiles
    /// On a quitté cette boîte : ce qui arrive encore ne doit plus rien écrire.
    @ObservationIgnored private(set) var isClosed = false
    /// Mes adresses d'envoi et leur signature, relues après chaque modification.
    @ObservationIgnored var senders: [SendAs]?

    nonisolated static let pageOfThreads = 6

    init(me: Me, api: GmailAPI, library: Library, preferences: Preferences, opened: OpenedFiles = .standard) {
        preferences.bind(me)
        self.opened = opened
        let api = api.watched(link)
        (self.me, self.api, self.library, self.preferences) = (me, api, library, preferences)
        mine = Set(me.aliases)
        loader = Loader(api: api, library: library, mine: mine)
        downloads = Downloads(loader)
        historyId = me.historyId
        link.listen { [weak self] online in self?.linkChanged(online) }
    }

    /* --- Démarrer --- */

    /// Affiche tout de suite ce que ce Mac connaît déjà, sans rien demander à Gmail.
    func restore() async {
        labels = LabelColors.spread(await library.state([MailLabel].self, "labels") ?? [])
        await recallWaiting()
        await recallReplies()
        await recallAcquaintances()
        await recallTodos()
        await recallFlow()
        fillContacts()
        Task(priority: .utility) { [library] in await library.fillIndex() }
        guard let saved = await library.state(SavedList.self, "list:\(view)"), !saved.ids.isEmpty else { return }
        let known = await library.take(ThreadSummary.self, from: .summaries, saved.ids)
        meet(known.values)
        lists[ListKey(view: view)] = Listing(ids: saved.ids.filter { known[$0] != nil }, next: nil, status: .ready, readAt: .distantPast)
        rebuild()
    }
    private struct SavedList: Codable { var ids: [String] }
    /// Le carnet se fait avec ce que ce Mac gardait déjà.
    func fillContacts() {
        isFillingContacts = true
        Task(priority: .utility) {
            await library.fillContacts(mine: mine)
            isFillingContacts = false
            // Lu d'avance : le carnet s'ouvre sans attendre.
            refreshDirectory()
        }
    }

    /// Relit la boîte. `me` est relu d'abord : rien ne peut arriver entre le repère de synchro et les listes.
    func start(_ fresh: Me? = nil) async {
        if let fresh { (me, historyId, syncedSince, completeSince) = (fresh, fresh.historyId, Date(), [:]) }
        (isConfirmed, areRemindersRead) = (true, false)
        resume()
        async let list: Void = load(listKey, replace: true)
        async let names: Void = loadLabels()
        async let past: Void = catchUpIndex()
        _ = await (list, names, past)
        guard !isClosed else { return }
        tellDoubts()
        if isDirectory { openDirectory() }
        downloads.start(preferences.offline, first: ahead)
        if draftCount > 0 { await loadDrafts() }
        await landReminders()
        if showsHome { homeTask = Task { await loadHome() }; Task { await countFlow() } }
        await loadUnread()
        await loadViewCounts()
        Task { await resumeContacts() }
    }

    /// Les fils à l'écran, les premiers à garder d'avance.
    private var ahead: [String] { shown.prefix(40).flatMap { $0.threads.map(\.id) } }

    /// Choisit jusqu'où remontent les messages gardés sur ce Mac.
    public func keepOffline(_ period: Offline) {
        guard period != preferences.offline, !isClosed else { return }
        preferences.offline = period
        downloads.start(period, first: ahead)
    }

    /// Ce que d'autres appareils ont changé depuis la dernière fois : ces résumés ne sont plus dignes de confiance.
    private func catchUpIndex() async {
        let (began, marker) = (Date(), historyId)
        do {
            // Mes adresses décident avec qui se passe chaque fil.
            let same = await library.state(Set<String>.self, "mine") == mine
            if same, let saved = await library.state(String.self, "history") {
                let result = try await api.sync(since: saved, most: 5000)
                await library.mistrust(result.reset ? nil : result.changed, readBefore: began)
            } else { await library.mistrust(nil, readBefore: began) }
            if !same { await restartContacts() }
            guard !isClosed else { return }
            await library.setState(mine, "mine")
            await library.setState(marker, "history")
            caughtUp = true
        } catch { _ = note(error) }
    }

    /* --- Naviguer --- */

    public var title: String { isHome ? "Aujourd’hui" : isSearching ? "Recherche" : saved?.name ?? (splits ? shelf.title : Folder.title(of: view, labels: labels)) }
    /// La liste affichée est une catégorie de la boîte.
    public var splits: Bool { preferences.splitsInbox && view == Folder.inbox.rawValue && !isSearching && !(preferences.gathersInbox && shelf == .people) }
    /// Inbox ne contient que les personnes : le reste a sa propre liste.
    private var keepsPeopleApart: Bool { preferences.splitsInbox && !preferences.gathersInbox }
    public var isElsewhere: Bool { !isSearching && Folder.isElsewhere(view) }
    public var isSearching: Bool { !search.isEmpty || roams }

    /// Cherche partout avec des filtres seuls : « Pièce jointe », « Avec Léa ». Un mot tapé ensuite s'y ajoute.
    public func roam(_ next: Criteria) {
        guard !isClosed, !next.isEmpty else { return }
        searchText = ""
        searchTask?.cancel()
        pickedDrafts = []
        (sorting, isHome, roams, selection) = (nil, false, true, [])
        criteria = next
        rebuild()
        refreshIfOld()
    }

    public func setView(_ next: String, _ requested: Shelf = .people) {
        let side = preferences.splitsInbox && next == "INBOX" ? requested.displayed(in: preferences.extraShelves) : .people
        guard next != view || side != shelf || isHome || isSearching || !searchText.isEmpty else { return }
        (sorting, isHome) = (nil, false)
        searchTask?.cancel()
        pickedDrafts = []
        shelf = side
        (view, searchText, searchRequest, roams, selection, contactText, pickedTodo) = (next, "", NaturalSearch(""), false, [], "", nil)
        contactLimit = Self.pageOfContacts
        if asksUnread { asksUnread = false; arrangeContacts() }
        criteria = saved?.criteria ?? Criteria()
        rebuild()
        refreshIfOld()
    }

    /* --- Catégories de la boîte --- */

    private func category(_ thread: ThreadSummary) -> Shelf {
        if raised.contains(thread.id) { return .people }
        if let known = inbox.categories[thread.id] { return known }
        let messages = thread.messages.filter { isShown($0, in: "ALL") }
        return Shelf.of(messages, who: Conversations.identify(messages, mine: mine), mine: mine, choices: preferences.shelves)
    }

    func shelf(of thread: ThreadSummary) -> Shelf { category(thread) }
    func regrouped(_ threads: [ThreadSummary]) -> Conversation? {
        Conversations.group(threads, mine: mine, grouping: preferences.grouping, view: Folder.inbox.rawValue, knows: knows).first
    }

    private func matches(_ thread: ThreadSummary, _ target: Shelf) -> Bool {
        let detected = category(thread)
        // Une vue « Newsletters » fonctionne même quand sa catégorie est masquée.
        return target == .news ? detected.displayed(in: preferences.extraShelves) == .news : detected == target
    }
    /// Le filtre « Sites et applis » conserve aussi les catégories qui ont leur propre raccourci.
    private func matchesKind(_ thread: ThreadSummary, _ kind: Criteria.Kind?) -> Bool {
        if kind == .automatic { return category(thread) != .people }
        return kind?.shelf.map { matches(thread, $0) } ?? true
    }
    /// Se montre dans Inbox plutôt que dans Notifications.
    func isAmongPeople(_ thread: ThreadSummary) -> Bool { !keepsPeopleApart || matches(thread, .people) }

    /// Si le même expéditeur est présent dans deux catégories, chaque ligne ne donne
    /// accès qu'aux sujets de sa catégorie, y compris pour un archivage groupé.
    private func inCurrentShelf(_ row: Conversation) -> Conversation? {
        guard splits else { return row }
        let threads = row.threads.filter { matches($0, shelf) }
        if threads.isEmpty { return nil }
        if threads.count == row.threads.count { return row }
        return Conversations.group(threads, mine: mine, grouping: preferences.grouping, view: "INBOX", knows: knows).first
    }

    /// L'accueil, sans rien d'ouvert. Ce qu'on cherchait ou filtrait s'efface.
    public func goHome() {
        if !isHome {
            setView(Folder.inbox.rawValue)
            filter(Criteria())
            isHome = true
        }
        close()
    }

    /// La liste affichée ne laisse pas voir ce sujet : on passe là où il a sa place.
    func turn(to thread: String) {
        guard let thread = summaries[thread] else { return }
        // L'accueil ouvre de tout, sans changer d'écran.
        if isHome { if splits, !matches(thread, shelf) { shelf = category(thread); rebuild() }; return }
        if splits, !matches(thread, shelf) { setView(Folder.inbox.rawValue, category(thread)) }
        else if !matchesKind(thread, criteria.kind) { filter(Criteria()) }
    }
    public func shelf(of conversation: Conversation) -> Shelf {
        let last = conversation.threads.first { $0.id == conversation.last.threadId }
        return last.map { category($0).displayed(in: preferences.extraShelves) } ?? .people
    }
    public func shelf(of key: String) -> Shelf {
        inbox.category(for: key)?.displayed(in: preferences.extraShelves) ?? (key.hasPrefix("c:") ? .news : .people)
    }

    public func shouldNotify(_ message: MessageMeta) -> Bool {
        !preferences.splitsInbox || inbox.categories[message.threadId] == .people
    }

    public func separate(_ side: Shelf, _ on: Bool) {
        guard Shelf.optional.contains(side), preferences.extraShelves.contains(side) != on else { return }
        // Une sélection déjà faite ne doit jamais s'élargir à ce qui change de catégorie.
        if (splits && (shelf == .news || shelf == side)) || criteria.kind == .channel { selection = [] }
        if on { preferences.extraShelves.insert(side) } else { preferences.extraShelves.remove(side) }
        if shelf == side, !on { shelf = .news }
        rebuild()
    }

    /// Les invitations d'agenda comptent, ou non, parmi les pièces jointes.
    public func ignoreInvitations(_ on: Bool) {
        guard on != preferences.ignoresInvitations else { return }
        preferences.ignoresInvitations = on
        enclosedAt = .distantPast
        // Un filtre « Pièce jointe » ne demande plus la même chose : sa liste repart de zéro, et une lecture en cours ne compte plus.
        for (key, old) in lists where key.criteria.files {
            var fresh = Listing()
            fresh.request = old.request + 1
            lists[key] = fresh
        }
        rebuild()
        sortPieces()
        if criteria.files { refreshIfOld() }
    }

    /// Ouvre une discussion de la boîte, du bon côté.
    public func reveal(_ key: String) {
        setView(Folder.inbox.rawValue, keepsPeopleApart ? shelf(of: key) : .people)
        open(key)
    }
    public func split(_ on: Bool) {
        guard on != preferences.splitsInbox else { return }
        (preferences.splitsInbox, shelf, selection) = (on, .people, [])
        if saved == nil { criteria = Criteria() }
        rebuild()
        if on { Task { await loadUnread() } }
    }
    /// Général et la barre latérale, comme au départ. Ce qui change les listes passe par les mêmes gestes que dans les réglages.
    public func resetSettings() {
        regroup(.person)
        split(true)
        for shelf in Shelf.optional { separate(shelf, preferences.firstShelves.contains(shelf)) }
        ignoreInvitations(true)
        preferences.reset(me.email)
    }
    /// Non lus d'une vue de la barre latérale.
    public func unread(_ view: String, _ side: Shelf = .people) -> Int {
        if let count = viewCounts[view] { return count.count }
        if view == Folder.inbox.rawValue, preferences.splitsInbox { return preferences.gathersInbox && side == .people ? waitingInAll : waiting[side] ?? 0 }
        // Gmail compte encore ce que Pli a mis de côté.
        let away = view == Folder.inbox.rawValue ? asleep.count { summaries[$0].map { $0.inInbox && $0.isUnread } ?? false } : 0
        return max(0, (labels.first { $0.id == view }?.unread ?? 0) - away)
    }
    /// Un sujet déjà connu, qu'il soit ou non dans la liste ouverte.
    public func held(topic id: String) -> ThreadSummary? { summaries[id] }
    /// Ce qui mérite la pastille du Dock : les personnes d'abord, quand la boîte est séparée.
    public var alerting: Int { (preferences.splitsInbox ? waiting[.people] ?? 0 : unread(Folder.inbox.rawValue)) + returned }
    /// Les rappels revenus qu'on n'a pas rouverts. Un message non lu compte déjà.
    private var returned: Int { reminders.count { one in one.isNew && !one.threads.contains { summaries[$0]?.isUnread == true } } }
    public func hasCustomShelf(_ conversation: Conversation) -> Bool { preferences.shelves[Shelf.name(conversation)] != nil }
    public func hasCustomShelf(_ contact: Contact) -> Bool { preferences.shelves[contact.address.email] != nil }
    /// Range les messages passés et à venir de cet expéditeur. Sans choix, Pli reprend le tri automatique.
    public func sort(_ conversation: Conversation, _ side: Shelf?) { sort(conversation.key, Shelf.name(conversation), conversation.title, side) }
    /// Rangée ailleurs que dans Inbox, cette personne quitte aussi le carnet.
    public func sort(_ contact: Contact, _ side: Shelf?) { sort(contact.id, contact.address.email, contact.name, side) }
    private func sort(_ key: String, _ name: String, _ title: String, _ side: Shelf?) {
        let before = preferences.shelves
        preferences.shelves[name] = side?.rawValue
        if splits { selection.remove(key) }
        rebuild()
        show(side.map { "\(title) ira dans \($0.title)" } ?? "Tri automatique rétabli") { [weak self] in
            self?.preferences.shelves[name] = before[name]
            self?.rebuild()
        }
    }

    /// Les non lus plus anciens que la première page : sans eux, le compte de chaque côté serait faux.
    private func loadUnread() async {
        guard preferences.splitsInbox, let total = labels.first(where: { $0.id == "INBOX" })?.unread else { return }
        let known = summaries.values.count { thread in belongs(thread, to: "INBOX") && thread.messages.contains { $0.has("INBOX") && $0.has("UNREAD") } }
        guard total > known else { return waitsForMore = false }
        let started = epoch
        guard let page = try? await loader.page(label: "INBOX", q: "is:unread", page: nil, max: 100, .background) else { return }
        receive(page.threads, since: started)
        extraUnread = page.threads.map(\.id)
        waitsForMore = page.next != nil
        rebuild()
    }

    /* --- Filtrer --- */

    /// La liste à laquelle appartient une saisie en attente dans le panneau des filtres.
    public struct FilterContext: Equatable {
        fileprivate let view: String
        fileprivate let shelf: Shelf
        fileprivate let search: String
        fileprivate let criteria: Criteria
        fileprivate let selection: Set<String>
    }

    public var filterContext: FilterContext {
        FilterContext(view: view, shelf: shelf, search: search, criteria: criteria, selection: selection)
    }

    /// Change le filtre de la liste, sans toucher à la vue ouverte.
    public func filter(_ next: Criteria, from context: FilterContext? = nil) {
        guard next != criteria, !isClosed else { return }
        // Ni un changement de dossier, ni une pastille, ni un clic sur une discussion
        // ne doivent être annulés par la fermeture du panneau ou la fin du délai de frappe.
        if let context, context != filterContext { return }
        // La liste change : ce qui était choisi dans l'ancienne ne l'est plus dans la nouvelle.
        (selection, isHome) = ([], false)
        criteria = next
        // Plus aucun filtre ni aucun mot : il n'y a plus rien à chercher partout, on revient d'où l'on venait.
        if roams, next.isEmpty { (roams, criteria) = (false, underlyingView?.criteria ?? next) }
        prune()
        rebuild()
        refreshIfOld()
    }
    /// Retrouve les filtres gardés par la vue.
    public func restoreView() { if let saved { filter(saved.criteria) } }

    /// Compte ce que donnerait une vue. La liste lue sert ensuite à l'ouvrir sans attendre.
    public func look(_ view: SavedView) async {
        let key = ListKey(view: view.scope, criteria: view.criteria.tidy)
        found = [key: found[key] ?? Found()]
        rebuild()
        if (lists[key]?.readAt ?? .distantPast).timeIntervalSinceNow < -60 { await load(key) }
        // Encore rien : on va un peu plus loin avant de le dire.
        for _ in 0..<3 where found[key]?.count == 0 && lists[key]?.isOpen == true && !Task.isCancelled { await load(key, more: true, .background) }
    }
    public func found(_ view: SavedView) -> Found? { found[ListKey(view: view.scope, criteria: view.criteria.tidy)] }
    public func stopLooking() { found = [:]; prune() }

    func unreadKey(_ view: SavedView) -> ListKey { ListKey(view: view.scope, criteria: view.criteria.tidy.with { $0.unread = true }) }

    /// Les non lus de chaque vue, relus sans se presser.
    func loadViewCounts() async {
        for view in views {
            let key = unreadKey(view)
            if (lists[key]?.readAt ?? .distantPast).timeIntervalSinceNow < -300, lists[key]?.status != .loading { await load(key, .background) }
        }
    }

    /// Chaque mot tapé dans un filtre fait une liste : on ne garde que celles qui servent encore.
    private func prune() {
        let used = Set(views.flatMap { [ListKey(view: $0.scope, criteria: $0.criteria.tidy), unreadKey($0)] } + [listKey] + found.keys + [Self.answerKey])
        lists = lists.filter { $0.key.criteria.isEmpty || used.contains($0.key) }
    }

    /// Gmail a montré cette liste jusqu'au bout depuis l'ouverture. Ce que ce Mac avait gardé ne suffit pas à le dire.
    var isReadThrough: Bool { !hasMore && (lists[listKey]?.pages ?? 0) > 0 }

    private var listKey: ListKey { ListKey(view: folder, search: searchRequest.query, criteria: criteria.tidy) }

    private func refreshIfOld() {
        if isDraftList { return arriveInDrafts() }
        if isDirectory { return openDirectory() }
        let key = listKey
        guard (lists[key]?.readAt ?? .distantPast).timeIntervalSinceNow < -60 else { return }
        Task { await load(key) }
    }

    /// Relit le dossier affiché.
    public func refresh() async {
        if isDraftList { return await loadDrafts(afresh: true) }
        if isDirectory {
            refreshDirectory()
            if let key = openKey { histories[key]?.readAt = .distantPast; await loadHistory(key) }
            return await readContacts()
        }
        await load(listKey, replace: true)
        await loadLabels()
    }

    private func searchChanged() {
        let text = searchText.trimmed
        // Une espace de plus ne relance rien, et surtout n'arrête pas la recherche en cours.
        guard text != sought else { return }
        sought = text
        searchTask?.cancel()
        if text.isEmpty {
            guard isSearching else { return }
            lists = lists.filter { $0.key.search.isEmpty }
            (searchRequest, roams, hits, echoes, selection, criteria, needsGmail) = (NaturalSearch(""), false, [], [], [], underlyingView?.criteria ?? Criteria(), false)
            rebuild()
            return refreshIfOld()
        }
        isHome = false
        searchTask = Task {
            var isStale: Bool { Task.isCancelled || isClosed || sought != text }
            // Ce Mac répond pendant la frappe, Gmail quand elle se pose.
            try? await Task.sleep(for: .milliseconds(30))
            guard !isStale else { return }
            // La recherche fouille toute la boîte : elle ne garde pas le filtre du dossier d'où elle part.
            let kept = isSearching ? criteria : Criteria()
            let request = NaturalSearch(text, contacts: directory, now: now)
            let near = await near(ListKey(view: "ALL", search: request.query, criteria: kept.tidy))
            guard !isStale else { return }
            if let near { begin(request, kept, near) }
            try? await Task.sleep(for: .milliseconds(320))
            guard !isStale else { return }
            if near == nil { begin(request, kept, nil) }
            await askGmail(text)
        }
    }

    /// Remplace la recherche précédente d'un coup : les lignes ne disparaissent pas entre deux lettres.
    private func begin(_ request: NaturalSearch, _ kept: Criteria, _ near: Near?) {
        lists = lists.filter { $0.key.search.isEmpty }
        pickedDrafts = []
        (searchRequest, roams, criteria, hits, echoes, selection, needsGmail) = (request, false, kept, Set(near?.hits ?? []), [], [], near == nil)
        lists[listKey] = Listing(ids: near?.threads ?? [], here: near?.threads ?? [], hereNext: near?.next, askedHere: true, isHereOver: near?.next == nil, doubtful: near?.doubtful ?? [])
        rebuild()
    }

    private func askGmail(_ text: String) async {
        let key = listKey
        async let list: Void = load(key)
        async let found = try? api.matches(key.search)
        let ids = await found ?? []
        let read = await library.readInFull(ids)
        await list
        guard search == text else { return }
        echoes = Set(ids).intersection(read)
        hits.formUnion(Set(ids).subtracting(read))
        rebuild()
    }

    /* --- Ce que ce Mac sait répondre --- */

    struct Near: Sendable {
        var threads: [String] = []
        var hits: [String] = []
        var next: Date?
        var doubtful: Set<String> = []
    }
    /// Une page de résultats sur ce Mac : assez pour remplir l'écran et faire défiler.
    private static let hereAtOnce = 120

    /// `nil` quand la liste demande quelque chose que seul Gmail sait.
    private func near(_ key: ListKey, older: Date? = nil) async -> Near? {
        guard let asked = key.criteria.asks(in: key.view, search: key.search, mine: mine, labels: labels, skipsInvitations: preferences.ignoresInvitations) else { return nil }
        let most = key.search.isEmpty && key.criteria.isEmpty ? 40 : Self.hereAtOnce
        guard let found = await library.search(asked.all, none: asked.none, older: older, most: most) else { return nil }
        let threads = found.map(\.thread).unique
        meet(await library.take(ThreadSummary.self, from: .summaries, threads.filter { summaries[$0] == nil }).values)
        return Near(threads: threads.filter { summaries[$0] != nil }, hits: key.search.isEmpty ? [] : found.map(\.id),
                    next: found.count == most ? found.last?.date : nil,
                    // Tant qu'on n'a pas demandé ce qui a changé ailleurs, rien n'est sûr.
                    doubtful: Set(found.filter { !$0.isTrusted || !caughtUp }.map(\.thread)))
    }

    /// Une liste encore vide montre d'abord ce que ce Mac connaît.
    func prefill(_ key: ListKey) async {
        guard lists[key]?.askedHere != true, lists[key]?.ids.isEmpty != false else { return }
        lists[key, default: Listing()].askedHere = true
        let near = await near(key)
        guard !isClosed, var listing = lists[key], listing.ids.isEmpty else { return }
        (listing.ids, listing.here, listing.hereNext, listing.isHereOver) = (near?.threads ?? [], near?.threads ?? [], near?.next, near?.next == nil)
        listing.doubtful = near?.doubtful ?? []
        lists[key] = listing
        if !listing.ids.isEmpty { rebuild() }
    }
    /// La suite de la liste, prise sur ce Mac.
    private func loadHere(_ key: ListKey, older: Date) async {
        lists[key]?.loadingMore = true
        let near = await near(key, older: older)
        guard var now = lists[key] else { return }
        let threads = near?.threads ?? []
        (now.ids, now.here, now.hereNext, now.isHereOver, now.loadingMore) = ((now.ids + threads).unique, (now.here + threads).unique, near?.next, near?.next == nil, false)
        now.wentOnHere = true
        now.doubtful.formUnion(near?.doubtful ?? [])
        now.steps += 1
        lists[key] = now
        if key == listKey { hits.formUnion(near?.hits ?? []) }
        rebuild()
    }
    /// Ces fils ont changé pendant que Pli était fermé, et Gmail ne les a pas cités : existent-ils encore ?
    /// Faux : Gmail n'a pas répondu jusqu'au bout.
    @discardableResult func verify(_ ids: [String]) async -> Bool {
        for start in stride(from: 0, to: ids.count, by: 20) {
            let (batch, started) = (Array(ids[start..<min(start + 20, ids.count)]), epoch)
            guard !isClosed, let read = try? await loader.summaries(batch, .background) else { return false }
            receive(read, since: started)
            let gone = batch.filter { id in !read.contains { $0.id == id } }
            if !gone.isEmpty { forget(gone); await library.remove(threads: gone) }
            rebuild()
        }
        return true
    }

    /// Le réseau est revenu : les listes que Gmail n'a pas pu lire se relisent.
    func reloadFailed() {
        if !search.isEmpty { let text = search; searchTask = Task { await askGmail(text) } } else if isDraftList { Task { await loadDrafts() } } else { refreshIfOld() }
        if conversationError != nil || hasFailedBodies { retryConversation() }
        homeFailedAt = nil
        retryHome()
    }

    private func selectionChanged(from old: Set<String>) {
        // Une discussion et un brouillon n'occupent pas la même place en même temps.
        if !selection.isEmpty, !pickedDrafts.isEmpty { pickedDrafts = [] }
        // Ouvrir autre chose, c'est quitter le tri.
        if let sorting, openKey != sorting.at || selection.count > 1 { self.sorting = nil }
        // Une ligne maintenue à l'écran par la sélection peut sortir du filtre quand on la quitte.
        // Sinon les listes, les vues et leurs compteurs sont déjà à jour.
        let releasesRows = !old.isSubset(of: selection) && (!criteria.isEmpty ||
            frozen.values.joined().contains { lists[listKey]?.ids.contains($0) != true })
        freeze(shown)
        let before = old.count == 1 ? old.first : nil
        if openKey == nil {
            pickedTodo = nil
            // L'accueil avait ouvert une newsletter : dessous, la liste redevient Inbox.
            if isHome, shelf != .people { shelf = .people; rebuild() }
        }
        guard openKey != before else {
            if releasesRows { rebuild() }
            return
        }
        (depth, firstUnread, knowsFirstUnread, conversationError, reading) = (Self.pageOfThreads, nil, false, nil, [])
        let row = openKey.flatMap { key in shown.first { $0.key == key } }
        endsLater = row.map(isFollowed) ?? false
        let wish = wished
        wished = nil
        // Parmi les non lus du carnet, un e-mail ancien se cacherait sous des mois d'échanges déjà lus.
        let buried = isDirectory && asksUnread ? directory.first { $0.id == openKey }?.buried : nil
        aim = wish ?? buried ?? row?.hit?.id ?? (endsLater ? row.flatMap { row in row.threads.flatMap(\.messages).filter { $0.has("UNREAD") && !mine.wrote($0) }.min { $0.date < $1.date } ?? row.last }?.id : nil)
        historyTask?.cancel()
        // Un aller-retour partage la lecture en cours. Seul le sujet le plus récent de la
        // discussion précédente peut finir en arrière-plan, même si on parcourt toute la liste.
        let previous = openKey == nil ? nil : current?.last.threadId
        let returning = Set((row?.threads.map(\.id) ?? []) + (openKey.flatMap { histories[$0]?.ids } ?? []))
        for (id, task) in bodyTasks where id != previous && !returning.contains(id) {
            task.cancel()
            bodyTasks[id] = nil
        }
        visit += 1
        // Lue, la personne ouverte restait sous les yeux : elle sort du filtre quand on la quitte.
        if isDirectory, asksUnread { arrangeContacts() }
        if let id = row?.last.id { usePrepared([id]) }
        recallTask?.cancel()
        recalling = false
        if let key = openKey { recall(key, row) }
        if releasesRows { rebuild() } else { rebuildConversation(conversations) }
        if let key = openKey { historyTask = Task { await loadHistory(key) } }
    }

    /// Archives, libellé, recherche : la ligne ne montre que certains sujets. La discussion en a-t-elle de plus récents ?
    private func isFollowed(_ row: Conversation) -> Bool {
        guard !isElsewhere, !row.key.hasPrefix("t:"), row.hit != nil || view != Folder.inbox.rawValue || !criteria.isEmpty else { return false }
        let own = Set(row.threads.map(\.id)), date = (row.hit ?? row.last).date
        return summaries.values.contains { thread in
            guard !own.contains(thread.id), let last = thread.messages.last, last.date > date else { return false }
            return Conversations.key(of: thread, mine: mine, grouping: .person) == row.key && belongs(thread, to: "ALL")
        }
    }
    /// On est allé jusqu'au bout de la discussion : tout est lu.
    public func reachEnd() {
        guard endsLater else { return }
        endsLater = false
        readOpen()
    }

    /// Tout ce que ce Mac sait de la discussion arrive d'un coup : ses sujets passés et leurs messages.
    private func recall(_ key: String, _ row: Conversation?) {
        guard !isElsewhere, !isClosed else { return }
        let known = histories[key]?.ids.compactMap { summaries[$0] }
        let live = ((row?.threads ?? []) + (known ?? [])).unique
        let isWhole = person(key) != nil
        // Un sujet qu'on y a joint d'avance ne fait pas tout l'historique.
        let asksPast = isWhole ? !recalledWhole.contains(key) : (known == nil || histories[key]?.readAt == .distantPast && histories[key]?.askedHere == false) && !key.hasPrefix("t:")
        let have = Set(live.flatMap { $0.messages.map(\.id) }.filter { bodies[$0] != nil })
        guard asksPast || live.contains(where: { $0.messages.contains { !have.contains($0.id) && isShown($0, in: "ALL") } }) else { return }
        recalling = true
        recallTask = Task {
            let found = await library.recall(asksPast ? key : nil, everything: isWhole, with: live, depth: Self.pageOfThreads, except: have)
            guard !Task.isCancelled, !isClosed, openKey == key else { return }
            // Avec les messages, ce qu'on sait déjà de leurs fichiers : aucun logo ne se montre le temps d'un éclair.
            let sorted = await library.pieces(found.bodies.map(\.id))
            guard !Task.isCancelled, !isClosed, openKey == key else { return }
            if bookKey == key { book.merge(sorted) { old, _ in old } }
            if isWhole { recalledWhole.insert(key) }
            histories[key]?.askedHere = true
            meet(found.past)
            if !found.past.isEmpty { histories[key, default: Listing()].ids = ((histories[key]?.ids ?? []) + found.past.map(\.id)).unique }
            remember(found.bodies)
            recalling = false
            rebuildConversation(conversations)
            // Modifiés pendant que Pli était fermé : la page que Gmail va rendre ne les cite pas forcément.
            if !found.doubtful.isEmpty { await verify(Array(found.doubtful.prefix(60))) }
        }
    }

    /// Retient ce que montrent les lignes choisies. Une ligne déjà retenue ne change plus tant qu'on ne la quitte pas.
    private func freeze(_ rows: [Conversation]) {
        var next = frozen.filter { selection.contains($0.key) }
        for row in rows where selection.contains(row.key) && next[row.key] == nil { next[row.key] = row.threads.map(\.id) }
        if next != frozen { frozen = next }
    }

    /// Les sujets qu'une action peut toucher : ceux que la liste montrait quand on a choisi la ligne, jamais plus.
    /// Vide si la discussion n'est pas dans la liste, et alors il n'y a rien à ranger.
    public func scope(_ conversation: Conversation) -> [ThreadSummary] {
        let given = Set(conversation.threads.map(\.id))
        let ids = frozen[conversation.key] ?? shown.first { $0.key == conversation.key }?.threads.map(\.id) ?? []
        return ids.filter(given.contains).compactMap { summaries[$0] }
    }

    /// Ouvre une discussion, même si elle n'est pas dans la liste.
    public func open(_ key: String) { selection = [key] }
    public func close() { (selection, pickedDrafts) = ([], []) }

    /// Passe à la discussion voisine dans la liste.
    public func step(_ offset: Int, extending: Bool = false) {
        if sorting != nil { return offset > 0 ? passSorting() : backSorting() }
        if isTodoList { return stepTodo(offset) }
        if isDraftList { return stepDraft(offset, extending: extending) }
        let rows = isHome ? home.keys : isDirectory ? listedContacts.map(\.id) : shown.map(\.key)
        let at = selection.isEmpty ? nil : offset < 0
            ? rows.firstIndex(where: selection.contains)
            : rows.lastIndex(where: selection.contains)
        let next = at.map { $0 + offset } ?? 0
        guard rows.indices.contains(next) else { return }
        if isDirectory, next == contactLimit { showMoreContacts() }
        // Le carnet et l'accueil s'ouvrent sur une personne à la fois.
        if extending, at != nil, !isDirectory, !isHome { selection.insert(rows[next]); return }
        selection = [rows[next]]
    }

    /// De qui il s'agit, même avant d'avoir lu le moindre message.
    public var identity: (kind: ConversationKind, title: String, people: [Address], isService: Bool)? {
        guard let key = openKey else { return nil }
        if let current { return (current.kind, current.title, current.people, current.isService) }
        let (kind, people) = Conversations.fromKey(key)
        let known = people.map { person in directory.first { $0.address.email == person.email }?.address ?? contacts.first { $0.email == person.email } ?? person }
        return (kind, key.hasPrefix("t:") ? "Discussion" : Conversations.title(kind, known), known, kind == .channel && !people.contains { knows($0.email) })
    }

    /* --- Lire les listes --- */

    func note(_ error: any Error) -> String? {
        if error is CancellationError { return nil }
        if (error as? GmailError)?.status == 401 { onSignedOut?() }
        return explain(error)
    }

    private func load(_ key: ListKey, more: Bool = false, replace: Bool = false, _ priority: Pace.Priority = .reading, round: Int = 0) async {
        guard key.view != Folder.contacts.rawValue else { return }
        if key.view == Folder.todos.rawValue { return await loadTodos(key) }
        if more, let older = lists[key]?.hereNext { return lists[key]?.loadingMore == true ? () : await loadHere(key, older: older) }
        if !more { await prefill(key) }
        if !key.criteria.isEmpty { return await hunt(key, more: more, priority) }
        var listing = lists[key] ?? Listing()
        if more, listing.next == nil || listing.loadingMore { return }
        listing.request += 1
        (listing.loadingMore, listing.moreFailed) = (more, false)
        if listing.ids.isEmpty, !more { listing.status = .loading }
        lists[key] = listing
        rebuild()
        let request = listing.request
        var query = Folder.query(key.view)
        if !key.search.isEmpty { query.q = [key.search, query.q].compactMap { $0 }.joined(separator: " ") }
        let started = epoch
        // « Annuler » n'est peut-être pas encore arrivé chez Gmail : sa page ne le saura pas non plus.
        let returning = more ? [] : Set(deeds.filter { $0.add.contains(key.view) || $0.move == .untrash }.flatMap(\.messages))
        do {
            let page = try await api.threads(label: query.label, q: query.q, page: more ? listing.next : nil, max: 25, priority: priority)
            // Dans une recherche, ce que ce Mac a déjà trouvé et tient à jour n'est pas relu.
            let isSearch = !key.search.isEmpty
            let sure = isSearch ? Set(listing.here).subtracting(listing.doubtful) : []
            let read = try await loader.read(page.threads.filter { !sure.contains($0.id) }, priority)
            guard var now = lists[key], now.request == request else { return }
            receive(read, since: started)
            let found = Set(read.map(\.id)).union(sure)
            let ids = page.threads.map(\.id).filter(found.contains)
            let isBarren = more && Set(ids).isSubset(of: now.ids)
            // Relire la première page ne referme pas les suivantes : la synchro les a gardées à jour.
            let keepsRest = !more && !replace && now.pages > 1
            now.next = keepsRest ? now.next : page.next
            now.pages = more ? now.pages + 1 : max(1, keepsRest ? now.pages : 1)
            // Dans un dossier, Gmail a le dernier mot : ce Mac n'a servi qu'à patienter, sauf si on a déjà fait défiler ce qu'il connaît.
            if !isSearch, !now.wentOnHere { now.here = [] }
            let here = isSearch ? now.here : now.here.filter { !now.doubtful.contains($0) }
            // Remis dans cette liste pendant la lecture : la page, plus ancienne que le geste, ne le sait pas.
            let late = more || isSearch ? [] : touched.keys.filter { id in
                guard let thread = summaries[id], belongs(thread, to: key.view) else { return false }
                return touched[id, default: 0] > started || !returning.isEmpty && thread.messages.contains { returning.contains($0.id) }
            }
            now.ids = more ? (now.ids + ids).unique : keepsRest ? (ids + now.ids).unique : (ids + here + late).unique
            if !isSearch { (now.hereNext, now.isHereOver) = (nil, false) }
            let doubts = more ? [] : now.doubtful.subtracting(ids).sorted()
            if !more { now.doubtful = [] }
            (now.status, now.loadingMore, now.readAt) = (.ready, false, Date())
            now.steps += 1
            lists[key] = now
            if !isSearch, !more { await library.setState(SavedList(ids: ids), "list:\(key.view)") }
            if isSearch, !doubts.isEmpty { Task { await verify(doubts) } }
            // Cette page n'a rien appris à une liste déjà lue ici : on va directement à la suivante.
            if isBarren, now.next != nil, round < 4 { return await load(key, more: true, priority, round: round + 1) }
        } catch { failed(key, request, more, error) }
        rebuild()
    }
    func failed(_ key: ListKey, _ request: Int, _ more: Bool, _ error: any Error) {
        guard var now = lists[key], now.request == request else { return }
        now.loadingMore = false
        if let text = note(error) {
            // Gmail ne répond pas : ce Mac prend la suite.
            if now.hereNext == nil, !now.isHereOver { now.hereNext = .distantFuture }
            if now.hereNext != nil { now.steps += 1 }
            // La suite ne se redemande pas en boucle : c'est à la personne de réessayer.
            if more { now.moreFailed = now.hereNext == nil } else { now.status = now.ids.isEmpty && now.hereNext == nil ? .failed(text) : .ready }
        }
        lists[key] = now
    }

    /// Oublie la lecture en cours de cette liste : sa réponse arrivera trop tard.
    func drop(reading key: ListKey) {
        lists[key]?.request += 1
        lists[key]?.loadingMore = false
    }
    func reload(_ key: ListKey) async { await load(key, replace: true, .background) }
    func deepen(_ key: ListKey) async -> Bool {
        await load(key, more: lists[key]?.ids.isEmpty == false, .background)
        return lists[key]?.isOpen == true && lists[key]?.moreFailed != true
    }
    /// La suite de la liste. `asked` : la personne l'a demandée, sinon le défilement suffit à attendre un peu.
    public func loadMore(asked: Bool = false) async { await load(listKey, more: true, asked ? .reading : .background) }

    /// Lit la liste jusqu'au bout, pour choisir aussi ce qu'on n'a pas fait défiler. `each` reçoit à chaque page toutes les lignes, et les clés de celles qui viennent d'arriver ; faux, il arrête tout.
    /// Un sujet tombé pendant ce temps-là n'y est pas : personne ne l'a choisi. Rend faux si la suite n'est pas venue, ou si la liste a changé.
    public func readThrough(_ each: (_ rows: [Conversation], _ fresh: Set<String>) -> Bool) async -> Bool {
        guard !isHome, !isDirectory, !isDraftList else { return false }
        let (key, side, began) = (listKey, shelf, Date())
        var (threads, known) = (Set(shown.flatMap { $0.threads.map(\.id) }), Set(shown.map(\.key)))
        var (step, stalls) = (-1, 0)
        func hand() -> Bool {
            threads.formUnion(shown.flatMap(\.threads).filter { ($0.messages.map(\.date).max() ?? .distantPast) <= began }.map(\.id))
            let rows = shown.compactMap { row in
                var row = row
                row.threads.removeAll { !threads.contains($0.id) }
                return row.threads.isEmpty ? nil : row
            }
            let keys = Set(rows.map(\.key))
            guard each(rows, keys.subtracting(known)) else { return false }
            known.formUnion(keys)
            return true
        }
        while !isClosed, !Task.isCancelled, listKey == key, shelf == side, let listing = lists[key], stalls < 3 {
            // Sans réseau depuis l'ouverture, la liste s'arrête à ce que cet appareil connaît : on ne dit pas que c'est tout.
            // La dernière page a pu arriver d'elle-même, déjà en route : elle passe aussi.
            guard listing.isOpen else { return listing.pages > 0 && hand() }
            if listing.status == .loading || listing.loadingMore { try? await Task.sleep(for: .milliseconds(40)); continue }
            // Arrêté au milieu d'une page, on la finit : elle est déjà payée, et la liste reprend sa lecture normale derrière elle.
            await Task { await load(key, more: true) }.value
            guard !isClosed, !Task.isCancelled, listKey == key, shelf == side, let now = lists[key], !now.moreFailed else { return false }
            stalls = now.steps == step ? stalls + 1 : 0
            step = now.steps
            guard hand() else { return false }
        }
        return false
    }
    /// Toutes les lignes affichées sont choisies : les suivantes aussi, jusqu'au bout. Une ligne qu'on décoche entre-temps le reste.
    public func selectThrough() async -> Bool {
        let start = selection
        return await readThrough { rows, fresh in
            // Une seule ligne : on vient d'en ouvrir une, ou de tout fermer.
            guard !selection.isEmpty, selection.count > 1 || selection == start else { return false }
            // Une personne déjà choisie peut avoir un sujet plus ancien, qui vient seulement d'être lu.
            for row in rows where selection.contains(row.key) || fresh.contains(row.key) { frozen[row.key] = ((frozen[row.key] ?? []) + row.threads.map(\.id)).unique }
            selection.formUnion(fresh)
            return true
        }
    }

    private func loadHistory(_ key: String, more: Bool = false) async {
        guard !isClosed, !Task.isCancelled, !isElsewhere, openKey == key else { return }
        var listing = histories[key] ?? Listing()
        if more { guard listing.next != nil, !listing.loadingMore else { return } }
        else if listing.readAt.timeIntervalSinceNow > -60 { return }
        listing.loadingMore = more
        listing.request += 1
        histories[key] = listing
        if more { loadingOlder = true }
        defer {
            // Une lecture des anciens messages interrompue doit pouvoir reprendre au retour.
            if more, histories[key]?.request == listing.request, histories[key]?.loadingMore == true {
                histories[key]?.loadingMore = false
                if openKey == key { loadingOlder = false }
            }
        }
        let started = epoch
        var fetched: [ThreadSummary] = []
        do {
            if key.hasPrefix("t:") {
                let id = String(key.dropFirst(2))
                if summaries[id] == nil { fetched = try await loader.summaries([id], .action) }
                listing.ids = [id]
            } else {
                // En passant vite d'une discussion à l'autre, on ne va pas chercher l'historique de chacune.
                if !more, current != nil || isDirectory { try await Task.sleep(for: .milliseconds(250)) }
                let who = current.map { ($0.kind, $0.people) } ?? Conversations.fromKey(key)
                let page = try await loader.page(label: nil, q: Conversations.historyQuery(who.0, who.1), page: more ? listing.next : nil, max: isDirectory ? 20 : 10, current == nil ? .action : .background)
                fetched = page.threads
                listing.ids = ((histories[key]?.ids ?? []) + page.threads.map(\.id)).unique
                listing.next = page.next
            }
            (listing.status, listing.loadingMore, listing.readAt) = (.ready, false, Date())
        } catch {
            guard histories[key]?.request == listing.request, !Task.isCancelled, !isClosed else { return }
            listing = histories[key] ?? listing
            listing.loadingMore = false
            if let text = note(error) {
                listing.status = .failed(text)
                if openKey == key { conversationError = text }
            }
        }
        guard !isClosed, !Task.isCancelled, histories[key]?.request == listing.request else { return }
        let changed = fetched.contains { summaries[$0.id] != $0 }
        if changed { receive(fetched, since: started) }
        histories[key] = listing
        if changed { rebuild() }
        else if openKey == key { rebuildConversation(conversations) }
    }

    public func retryConversation() {
        conversationError = nil
        failedThreads = []
        guard let key = openKey else { return }
        rebuild()
        historyTask = Task { await loadHistory(key) }
    }

    /// Montre la discussion jusqu'à ce sujet, même s'il est plus ancien que ce qu'on voit. Rend son premier message.
    public func reach(_ thread: String) -> String? {
        guard let threads = current?.threads, let at = threads.firstIndex(where: { $0.id == thread }) else { return nil }
        depth = max(depth, threads.count - at)
        rebuildConversation(conversations)
        return timeline.first { $0.meta.threadId == thread }?.id
    }

    /// Montre les sujets plus anciens : ceux qu'on a déjà d'abord, puis la page suivante chez Gmail.
    public func showOlder() async {
        guard let key = openKey else { return }
        let known = current?.threads.count ?? 0
        let wasShort = known <= depth
        depth += Self.pageOfThreads
        rebuildConversation(conversations)
        if wasShort || known < depth { await loadHistory(key, more: true) }
        // La discussion déjà à l'écran le reste : l'échec se dit à part.
        if openKey == key, let error = conversationError, !timeline.isEmpty { show(error, isError: true) }
    }

    func loadLabels() async {
        do {
            let fresh = try await api.labels()
            // Un renommage en route relira la liste lui-même.
            guard deeds.isEmpty, labelWork == nil else { return }
            labels = LabelColors.spread(fresh)
            await library.setState(fresh, "labels")
            // Un libellé supprimé ailleurs ramène aux discussions.
            if underlyingView == nil, Folder(rawValue: view) == nil, !fresh.contains(where: { $0.id == view }) { setView(Folder.inbox.rawValue) }
            Task { await loadViewCounts() }
        } catch { if labels.isEmpty { _ = note(error) } }
    }
    /// Les compteurs sont déjà ajustés à l'écran ; Gmail confirme un peu plus tard, une seule fois par rafale.
    func scheduleLabels() {
        labelsTask?.cancel()
        labelsTask = Task {
            try? await Task.sleep(for: .seconds(1.5))
            if !Task.isCancelled { await loadLabels() }
        }
    }

    /* --- Tenir l'état à jour --- */

    /// Pose des résumés frais, sans défaire une action en cours.
    func receive(_ threads: [ThreadSummary], since started: Int) {
        for var thread in threads {
            if let local = summaries[thread.id], (touched[thread.id] ?? 0) > started {
                let mineNow = Dictionary(local.messages.map { ($0.id, $0.labelIds) }, uniquingKeysWith: { a, _ in a })
                for i in thread.messages.indices { if let known = mineNow[thread.messages[i].id] { thread.messages[i].labelIds = known } }
                summaries[thread.id] = thread
            } else { summaries[thread.id] = dressed(thread) }
            Contacts.meet(thread, mine: mine, known: &acquaintances)
        }
    }
    /// Des résumés relus sur ce Mac. Ce qui est déjà en mémoire est au moins aussi frais.
    func meet(_ threads: some Sequence<ThreadSummary>) {
        for thread in threads where summaries[thread.id] == nil {
            summaries[thread.id] = dressed(thread)
            Contacts.meet(thread, mine: mine, known: &acquaintances)
        }
    }

    /// Une liste relue a pu les perdre de vue : ils y reprennent leur place.
    func enlist(_ threads: [ThreadSummary]) {
        for (key, listing) in lists where key.search.isEmpty && listing.status == .ready && !key.criteria.needsGmail {
            let known = Set(listing.ids), missing = threads.map(\.id).filter { id in !known.contains(id) }
            guard !missing.isEmpty else { continue }
            let lost = Set(threads.filter { belongs(summaries[$0.id] ?? $0, to: key.view) }.map(\.id)).intersection(missing)
            if !lost.isEmpty { lists[key]?.ids = missing.filter(lost.contains) + listing.ids }
        }
    }
    /// Range des fils nouveaux ou modifiés dans toutes les listes où ils ont leur place.
    func place(_ threads: [ThreadSummary]) {
        let ids = threads.map(\.id)
        // Un filtre sur le contenu : seul Gmail sait si ce qui vient de changer en fait partie.
        for (key, listing) in lists where key.search.isEmpty && listing.status == .ready && key.criteria.needsGmail { lists[key]?.readAt = .distantPast }
        enlist(threads)
        for thread in threads {
            let key = Conversations.key(of: thread, mine: mine, grouping: preferences.grouping)
            if histories[key] != nil || key == openKey { histories[key, default: Listing()].ids = ((histories[key]?.ids ?? []) + [thread.id]).unique }
            // Un échange à plusieurs se range aussi chez chacun.
            for one in Set(thread.messages.flatMap { [$0.from] + $0.to + $0.cc }.map { "p:\($0.email)" }) where one != key {
                guard let known = histories[one]?.ids, !known.contains(thread.id) else { continue }
                histories[one]?.ids = known + [thread.id]
            }
        }
        failedThreads.subtract(ids)
        rebuild()
        recheck(threads)
        if criteria.needsGmail, !isSearching { refreshIfOld() }
    }

    /// Des messages n'existent plus. Un fil qui en garde d'autres reste.
    func drop(_ messages: Set<String>) {
        var gone: [String] = []
        for (id, thread) in summaries where thread.messages.contains(where: { messages.contains($0.id) }) {
            var next = thread
            next.messages.removeAll { messages.contains($0.id) }
            if next.messages.isEmpty { gone.append(id) } else { summaries[id] = next }
        }
        forget(gone)
    }

    func forget(_ ids: [String]) {
        let gone = Set(ids)
        ids.forEach { summaries[$0] = nil }
        for key in lists.keys { lists[key]?.ids.removeAll(where: gone.contains) }
        for key in histories.keys { histories[key]?.ids.removeAll(where: gone.contains) }
        rebuild()
    }

    /// Le regroupement a changé : une clé de discussion n'a plus le même sens.
    public func regroup(_ grouping: Grouping) {
        guard grouping != preferences.grouping else { return }
        selection = []
        (histories, recalledWhole) = ([:], [])
        preferences.grouping = grouping
        rebuild()
    }

    /// Chaque sujet doit répondre au filtre : la ligne ne montre, et on ne range, que ceux-là.
    private func fits(_ thread: ThreadSummary, _ c: Criteria) -> Bool {
        let messages = thread.messages.filter { isShown($0, in: "ALL") }
        if c.unread, !messages.contains(where: { $0.has("UNREAD") }) { return false }
        if c.starred, !messages.contains(where: { $0.has("STARRED") }) { return false }
        if !c.labels.isEmpty, !messages.contains(where: { !c.labels.isDisjoint(with: $0.labelIds) }) { return false }
        // « En attente » juge toute la discussion : ma réponse récente peut suivre une question ancienne.
        if c.turn != .waiting, let period = c.period, !period.isOld, let last = messages.last, !period.holds(last.date) { return false }
        return true
    }

    /// Recalcule ce que l'écran montre. Tout passe par ici, après chaque changement.
    func rebuild() {
        let key = listKey
        let listing = lists[key] ?? Listing()
        tidyReminders()
        let (nap, back) = sleepers()
        (asleep, raised) = (nap, Set(back.keys))
        let byThread = Dictionary(openTodos.flatMap { one in (one.origin + (one.reminder?.threads ?? [])).map { ($0, one) } }, uniquingKeysWith: { a, _ in a })
        if byThread != planned { planned = byThread }
        let answered = Set(todos.filter(hasReply).map(\.id))
        if answered != answeredTodos { answeredTodos = answered }
        inbox = InboxIndex(summaries.values, mine: mine, grouping: preferences.grouping,
                           choices: preferences.shelves, extras: preferences.extraShelves, asleep: nap, raised: raised)
        lazy var known = wholes()
        /// `trusts` : ce que ce Mac croit savoir suffit, faute de pouvoir demander à Gmail.
        func fits(_ conversation: Conversation, _ c: Criteria, held: Bool = false, trusts: Bool = false) -> Bool {
            if c.kind == .group, conversation.kind != .group { return false }
            if held { return true }
            guard c.judgesAll else { return true }
            let whole = known[conversation.key] ?? conversation
            return judge(whole, c, isNews: c.turn != nil && shelf(of: conversation) != .people) && (trusts || isSure(whole, c))
        }
        func arrange(_ key: ListKey, keeping held: Set<String> = []) -> [Conversation] {
            var ids = ((lists[key]?.ids ?? []) + held).unique
            // Afficher aussi les sujets de la relève des non lus, même au-delà de la
            // première page, sans ajouter ceux d'un historique ou d'une autre recherche.
            if splits, key == ListKey(view: "INBOX"), !extraUnread.isEmpty { ids = (ids + extraUnread).unique }
            // Le temps que Gmail réponde, le dossier déjà lu donne une première réponse.
            if lists[key]?.status != .ready, !key.criteria.isEmpty, !key.criteria.needsGmail, key.search.isEmpty {
                ids = (ids + (lists[ListKey(view: key.view)]?.ids ?? (key.view == "ALL" ? lists[ListKey(view: "INBOX")]?.ids ?? [] : []))).unique
            }
            // Un rappel revenu se voit toujours dans Inbox, même trop ancien pour les pages déjà lues.
            if key.view == Folder.inbox.rawValue, key.search.isEmpty, !key.criteria.needsGmail, !back.isEmpty { ids = (back.keys.sorted() + ids).unique }
            let isTodos = key.view == Folder.todos.rawValue
            if isTodos { ids = todos.flatMap(\.origin).unique }
            // Mis de côté : plus dans Inbox, ni dans une vue qui demande qui doit répondre. Partout ailleurs, la discussion se retrouve.
            let hides = !nap.isEmpty && key.search.isEmpty && (key.view == Folder.inbox.rawValue || key.criteria.turn != nil)
            let rows = Conversations.group(
                ids.compactMap { summaries[$0] }.filter { thread in
                    guard belongs(thread, to: isTodos ? "ALL" : key.view, searching: !key.search.isEmpty) else { return false }
                    if hides, nap.contains(thread.id), !held.contains(thread.id) { return false }
                    if !matchesKind(thread, key.criteria.kind) { return false }
                    return held.contains(thread.id) || self.fits(thread, key.criteria)
                },
                mine: mine, grouping: preferences.grouping, view: key.view, knows: knows)
            // Un rappel revient à sa place : celle d'un message arrivé à l'heure dite.
            guard !back.isEmpty, key.view == Folder.inbox.rawValue, key.search.isEmpty else { return rows }
            func place(_ row: Conversation) -> Date { row.threads.compactMap { back[$0.id] }.reduce(row.last.date, max) }
            return rows.sorted { place($0) > place($1) }
        }
        var groups = arrange(key, keeping: Set(frozen.values.joined()))
        if !hits.isEmpty || !echoes.isEmpty {
            for i in groups.indices {
                let messages = groups[i].threads.flatMap(\.messages)
                func latest(_ ids: Set<String>) -> MessageMeta? { messages.filter { ids.contains($0.id) }.max { $0.date < $1.date } }
                groups[i].hit = latest(hits) ?? latest(echoes)
            }
            if searchRequest.latest {
                groups.sort { ($0.hit?.date ?? .distantPast) > ($1.hit?.date ?? .distantPast) }
            }
        }
        let visible = groups.compactMap { inCurrentShelf($0) }.filter { fits($0, key.criteria, held: frozen[$0.key] != nil) }
        freeze(visible)
        for (asked, _) in found {
            let count = arrange(asked).count { fits($0, asked.criteria) }
            let now = Found(count: count, more: lists[asked]?.isOpen ?? false, isReady: lists[asked].map { $0.status != .loading } ?? false)
            if found[asked] != now { found[asked] = now }
        }
        var counts: [String: Found] = [:]
        for view in views {
            let asked = unreadKey(view)
            counts[view.id] = Found(count: arrange(asked).count { $0.unread > 0 && fits($0, asked.criteria) }, more: lists[asked]?.isOpen ?? false)
        }
        if counts != viewCounts { viewCounts = counts }
        let pile = lists[ListKey(view: Folder.inbox.rawValue)]
        let held = keptToday.isEmpty && !todos.contains(where: { $0.done == nil && !$0.isFree }) ? 0 : spared(in: arrange(ListKey(view: Folder.inbox.rawValue))).count
        let left = Found(count: max(0, (keepsPeopleApart ? inbox.people : inbox.all) - held), more: pile?.isOpen ?? false, isReady: pile.map { $0.status != .loading } ?? false)
        if left != toSort { toSort = left }
        if showsHome {
            func rows(_ key: ListKey) -> [Conversation] { arrange(key).filter { fits($0, key.criteria, trusts: isOffline) } }
            arrangeHome(rows(Self.answerKey), known)
        }
        if showsClutter > 0 {
            let inbox = ListKey(view: Folder.inbox.rawValue)
            let mess = sweep(arrange(inbox), more: lists[inbox]?.isOpen ?? false)
            if mess != clutter { clutter = mess }
        }
        if loaded != listing.steps { loaded = listing.steps }
        if inbox.counts != waiting { waiting = inbox.counts }
        if inbox.unread != waitingInAll { waitingInAll = inbox.unread }
        if groups != conversations { conversations = groups }
        if visible != shown { shown = visible }
        if status != listing.status { status = listing.status }
        if hasMore != listing.isOpen { hasMore = listing.isOpen }
        if moreFailed != listing.moreFailed { moreFailed = listing.moreFailed }
        countWaiting()
        rebuildConversation(groups)
        if isDirectory { refreshDirectory() }
        // Gmail vient peut-être de confirmer qu'il n'y a rien de plus ancien. Le geste en cours finit d'abord : il n'a pas encore tout rangé.
        if sorting != nil, sorting?.at == nil {
            noteSitting()
            if sorting?.end == .looking { Task { settleSorting() } }
        }
    }

    /// L'adresse de la personne ouverte dans le carnet. On y voit tous nos échanges, même à plusieurs.
    private func person(_ key: String) -> String? { isDirectory && key.hasPrefix("p:") ? String(key.dropFirst(2)) : nil }

    private func grouping(_ key: String) -> Grouping { key.hasPrefix("t:") ? .subject : .person }
    /// Ce sujet se montre-t-il dans cette discussion ?
    func isPart(_ thread: ThreadSummary, of key: String) -> Bool {
        guard person(key).map({ Conversations.involves(thread, $0) }) ?? (Conversations.key(of: thread, mine: mine, grouping: grouping(key)) == key) else { return false }
        return splits ? matches(thread, shelf) : matchesKind(thread, criteria.kind)
    }
    /// Un sujet trouvé plus loin rejoint la discussion.
    func foresee(_ thread: String, in key: String) { histories[key, default: Listing()].ids = ((histories[key]?.ids ?? []) + [thread]).unique }
    func join(_ thread: String, to key: String) {
        histories[key, default: Listing()].ids = ((histories[key]?.ids ?? []) + [thread]).unique
        rebuildConversation(conversations)
    }

    private func rebuildConversation(_ groups: [Conversation]) {
        guard let key = openKey else {
            (current, timeline, isLoadingConversation, hasOlder, loadingOlder) = (nil, [], false, false, false)
            return refreshPieces()
        }
        let live = shown.first { $0.key == key } ?? groups.first { $0.key == key }.flatMap { inCurrentShelf($0) }
        let scope = isElsewhere ? view : "ALL"
        let history = isElsewhere ? nil : histories[key]
        let grouping = grouping(key)
        var all: [String: ThreadSummary] = [:]
        let person = person(key)
        for thread in (history?.ids ?? []).compactMap({ summaries[$0] }) where isPart(thread, of: key) { all[thread.id] = thread }
        for thread in live?.threads ?? [] { all[thread.id] = thread }
        // Gmail compte aussi les brouillons adressés à cette personne : seuls, ils n'ont rien à montrer, et rien à quoi répondre.
        let ordered = all.values.filter { $0.messages.contains { isShown($0, in: scope) } }.sorted { ($0.messages.last?.date ?? .distantPast, $0.id) < ($1.messages.last?.date ?? .distantPast, $1.id) }
        let whole = person.map { email in
            let name = directory.first { $0.address.email == email }?.address ?? ordered.reversed().lazy.flatMap(\.messages).map(\.from).first { $0.email == email && !$0.name.isEmpty }
            return Conversations.Identity(key: key, kind: .person, people: [name ?? Address(email: email)])
        }
        var found = Conversations.group(ordered, mine: mine, grouping: grouping, view: scope, whole: whole, knows: knows).first { $0.key == key }
        found?.threads = ordered
        // Le même avatar que sur la ligne ouverte, même si l'historique en dit plus.
        if let live { found?.isService = live.isService }
        if found != current { current = found }

        // Dans la corbeille ou les spams, une discussion restaurée n'a plus rien à montrer.
        if found == nil, isElsewhere, lists[listKey]?.status == .ready { return selection = [] }

        let aimed = aim.flatMap { id in ordered.firstIndex { $0.messages.contains { $0.id == id } } }
        let threads = Array(ordered.suffix(max(depth, aimed.map { ordered.count - $0 } ?? 0)))
        // Lu au survol, arrivé pendant que ce Mac relisait sa copie de la discussion : inutile de le redemander.
        if !recalling { usePrepared(threads.flatMap(\.messages).map(\.id)) }
        var items = Timeline.build(threads, bodies: bodies, view: scope, mine: mine)
        for pending in outbox where pending.key == key {
            guard let emoji = pending.input.reaction, let at = items.firstIndex(where: { $0.id == pending.input.replyToId }) else { continue }
            items[at].reactions = Timeline.adding([emoji], to: items[at].reactions)
        }
        if !knowsFirstUnread, !items.isEmpty {
            firstUnread = items.first { $0.meta.has("UNREAD") && !mine.wrote($0.meta) }?.id
            knowsFirstUnread = true
        }
        // Les sujets plus anciens, pas encore affichés, ont déjà leur couleur dans le volet. À leur vraie place : remonter la discussion ne repeint rien.
        let painted = Topics.paint(ordered.dropLast(threads.count).map(\.id) + items.map(\.meta.threadId), hues)
        if painted != hues { hues = painted }
        if items != timeline { timeline = items }
        let waits = !isElsewhere && found == nil && history?.status != .ready && conversationError == nil
        if isLoadingConversation != waits { isLoadingConversation = waits }
        let older = ordered.count > threads.count || history?.next != nil
        if hasOlder != older { hasOlder = older }
        if loadingOlder != (history?.loadingMore ?? false) { loadingOlder = history?.loadingMore ?? false }
        refreshPieces()
        loadBodies(threads)
        readOpen()
        seeReminder()
    }

    /// La souris s'est posée sur une ligne. Un seul message est gardé à l'avance, en mémoire
    /// uniquement. Il ne rejoint la copie locale que si on ouvre effectivement la discussion.
    public func prepare(_ row: Conversation) async {
        let id = row.last.id
        guard !Task.isCancelled, !isClosed, isActive, !isSlowed, !isSearching, !isElsewhere,
              selection.count < 2, openKey != row.key, bodies[id] == nil, preparing == nil, prepared?.id != id,
              bodyTasks[row.last.threadId] == nil, shown.contains(where: { $0.key == row.key && $0.last.id == id }) else { return }
        let single = row.threads.first { $0.id == row.last.threadId }?.messages.count == 1
        let task = Task(priority: .utility) { [library, api] () -> Message? in
            if let local = await library.take(Message.self, from: .messages, [id])[id] { return local }
            // Un sujet de plusieurs messages se lit à meilleur coût en entier au clic.
            guard single, !Task.isCancelled else { return nil }
            return await api.preview(id)
        }
        preparing = (id, task)
        let message = await task.value
        preparing = nil
        guard !isClosed, let message, message.id == id, bodies[id] == nil, bodyTasks[row.last.threadId] == nil else { return }
        prepared = message
    }

    /// Réutiliser la lecture déjà lancée par le tri. Aucun nouvel accès réseau,
    /// ni ouverture de discussion, ni chargement de pièce jointe pour cet aperçu.
    public func nextSortingMail() async -> Message? {
        guard let at = sorting?.at, let id = nextToSort?.last.id, !isClosed, isActive, !isSlowed else { return nil }
        var candidate = bodies[id] ?? prepared
        if candidate?.id != id, let preparing, preparing.id == id { candidate = await preparing.task.value }
        guard !Task.isCancelled, let message = candidate, message.id == id,
              message.html.utf8.count <= 1_500_000, message.embedded.isEmpty,
              me.demo || !loadsImages(of: message) else { return nil }
        let rich = await Task.detached(priority: .utility) {
            guard Reader.body(message) == .rich else { return false }
            _ = Reader.page(message, images: false, own: true)
            return true
        }.value
        guard rich, !Task.isCancelled, !isClosed, isActive, !isSlowed,
              sorting?.at == at, nextToSort?.last.id == id else { return nil }
        return message
    }

    /// Le message lu au survol sert à l'ouverture, et ne rejoint la copie de ce Mac qu'à ce moment-là.
    private func usePrepared(_ wanted: [String]) {
        guard let message = prepared, wanted.contains(message.id) else { return }
        prepared = nil
        remember([message])
        Task { if !isClosed { await library.keep([message]) } }
    }

    /// La mémoire est réservée en priorité aux dernières discussions parcourues. Garder aussi
    /// les réactions du fil ouvert, même si elles n'ont pas de bulle à elles dans la chronologie.
    private func remember(_ messages: [Message]) {
        guard !messages.isEmpty else { return }
        // Une seule annonce pour tout le lot : l'écran ne se recalcule qu'une fois.
        bodies.merge(messages.map { ($0.id, $0) }) { _, new in new }
        for message in messages { lastSeen[message.id] = visit }
        guard bodies.count > 600 else { return }
        let visible = Set(current?.threads.flatMap { $0.messages.map(\.id) } ?? [])
        let oldest = bodies.keys.filter { !visible.contains($0) }.sorted { lastSeen[$0, default: 0] < lastSeen[$1, default: 0] }
        for id in oldest.prefix(bodies.count - 500) {
            bodies[id] = nil
            lastSeen[id] = nil
        }
    }

    private func loadBodies(_ threads: [ThreadSummary]) {
        guard !isClosed, !recalling else { return }
        let scope = isElsewhere ? view : "ALL"
        for thread in threads.reversed() {
            let ids = thread.messages.filter { isShown($0, in: scope) }.map(\.id)
            let wanted = ids.filter { bodies[$0] == nil }
            for id in ids where bodies[id] != nil { lastSeen[id] = visit }
            guard !wanted.isEmpty, bodyTasks[thread.id] == nil, !failedThreads.contains(thread.id) else { continue }
            let preview = preparing.flatMap { wanted.contains($0.id) ? $0.task : nil }
            bodyTasks[thread.id] = Task {
                // Une réponse récente peut manquer sur le Mac. Les messages déjà là s'affichent
                // avant le départ de la requête, même si Gmail est hors ligne.
                let local = await library.take(Message.self, from: .messages, wanted)
                if !local.isEmpty { await Reader.prepare(Array(local.values)) }
                guard !Task.isCancelled, !isClosed else { return }
                remember(Array(local.values))
                if let preview, let message = await preview.value, wanted.contains(message.id), local[message.id] == nil {
                    guard !Task.isCancelled, !isClosed else { return }
                    remember([message])
                    await library.keep([message])
                }
                guard !Task.isCancelled, !isClosed else { return }
                let missing = wanted.filter { bodies[$0] == nil }
                if !missing.isEmpty {
                    if !local.isEmpty, displays(thread.id) { rebuildConversation(conversations) }
                    do {
                        let read = try await loader.missingBodies(missing, thread: thread.id)
                        await Reader.prepare(read)
                        guard !Task.isCancelled, !isClosed else { return }
                        remember(read)
                        // Un message que Gmail ne rend plus ne doit pas être redemandé sans fin.
                        if displays(thread.id), missing.contains(where: { bodies[$0] == nil }) { failedThreads.insert(thread.id) }
                    } catch {
                        guard !Task.isCancelled, !isClosed else { return }
                        if displays(thread.id) { failedThreads.insert(thread.id); _ = note(error) }
                    }
                }
                bodyTasks[thread.id] = nil
                if displays(thread.id) { rebuildConversation(conversations) }
            }
        }
    }

    private func displays(_ thread: String) -> Bool { current?.threads.contains { $0.id == thread } == true }

    /// Certains messages de la discussion ne se chargent pas.
    public var hasFailedBodies: Bool { !failedThreads.isEmpty && current?.threads.contains { failedThreads.contains($0.id) } == true }

    /// La chronologie garde les repères de tous les messages. Ne pas dessiner une petite
    /// bulle d'extrait qui devra grandir ensuite, sauf si l'extrait est tout ce qu'on a.
    public var displayTimeline: [TimelineItem] {
        let ready = timeline.filter { $0.message != nil || failedThreads.contains($0.meta.threadId) }
        return ready.count == timeline.count ? ready : Timeline.chapters(ready)
    }

    /// Réservé au petit jeu de messages de départ de l’app de présentation.
    func preparePresentation(_ server: DemoServer) async {
        let examples = await server.examples()
        await Reader.prepare(examples.messages)
        guard !isClosed, !Task.isCancelled else { return }
        remember(examples.messages)
        // Le même correspondant peut avoir un sujet dans Inbox et un autre déjà archivé.
        // Les présenter ensemble dès le clic évite de décaler la page après son premier dessin.
        let threads = Dictionary(grouping: examples.messages, by: \.threadId).map { id, messages in
            ThreadSummary(id: id, historyId: nil, messages: messages.map(\.meta).sorted { $0.date < $1.date })
        }.filter { belongs($0, to: "ALL") }
        meet(threads)
        for thread in threads {
            foresee(thread.id, in: Conversations.key(of: thread, mine: mine, grouping: .person))
        }
        for message in examples.messages {
            for file in message.attachments {
                if let data = examples.files[file.id] { files.keepExample(file, data: data) }
            }
        }
    }

    /// La démo tient en mémoire. La palette peut trouver un fichier même avant la première lecture.
    public func prepareDemoFiles() async {
        guard me.demo, api.transport.isDemo, !isClosed, !isOffline,
              let matches = try? await api.index("has:attachment", priority: .background) else { return }
        let missing = matches.map(\.id).filter { bodies[$0] == nil }
        guard !missing.isEmpty, !isClosed, !Task.isCancelled,
              let loaded = try? await loader.messages(missing, .background),
              !isClosed, !Task.isCancelled else { return }
        remember(loaded.filter { bodies[$0.id] == nil })
    }

    /// Le contenu d'un message trouvé, pour montrer le passage quand l'aperçu ne suffit pas.
    public func loadFound(_ id: String) async {
        guard bodies[id] == nil, let message = try? await loader.messages([id], .background).first else { return }
        guard !isClosed, !Task.isCancelled else { return }
        remember([message])
    }

    /// Marque la discussion ouverte comme lue, une seule fois par message pour ne pas insister si Gmail refuse.
    private func readOpen() {
        guard isActive, !readsOnly, !isElsewhere, let current, current.unread > 0 else { return }
        // Dans le carnet, seulement ce qui est à l'écran : une personne peut avoir des années de non lus.
        let seen = isDirectory ? Set(timeline.flatMap { [$0.id] + $0.answers }) : nil
        // Ouverte sur un sujet plus ancien, la suite attend qu'on y descende.
        let ids = (endsLater ? scope(current) : current.threads).flatMap(\.messages).filter { $0.has("UNREAD") && !reading.contains($0.id) && seen?.contains($0.id) != false }.map(\.id)
        guard !ids.isEmpty else { return }
        reading.formUnion(ids)
        Task { change(messages: ids, remove: ["UNREAD"]) }
    }

    /* --- Relever le courrier --- */

    /// Demande à Gmail ce qui a changé. À appeler régulièrement tant que l'app est ouverte.
    public func sync() async {
        let isFresh = await pull()
        await landReminders()
        if isFresh { retryHome(); Task { await countFlow() } }
    }
    /// Ce Mac sait tout ce qui a changé chez Gmail, à l'instant.
    var isUpToDate: Bool { pulledAt.timeIntervalSinceNow > -10 }
    func pull() async -> Bool {
        if let pulling { return await pulling.value }
        guard isConfirmed, !isClosed else { return false }
        let task = Task { await readChanges() }
        pulling = task
        let isRead = await task.value
        pulling = nil
        if isRead { pulledAt = Date() }
        return isRead
    }
    /// Faux : Gmail n'a pas répondu.
    private func readChanges() async -> Bool {
        if !deeds.isEmpty {
            // Ce qui attend part d'abord. Si Gmail ne répond toujours pas, inutile de lui demander autre chose.
            push()
            await settle()
            if isOffline { return false }
        }
        let started = epoch
        do {
            let result = try await api.sync(since: historyId)
            retry()
            if result.reset {
                areRemindersRead = false
                (historyId, syncedSince, completeSince) = (result.historyId, Date(), [:])
                await catchUpIndex()
                extraUnread = []
                (histories, recalledWhole) = ([:], [])
                for key in lists.keys { lists[key]?.readAt = .distantPast }
                await refresh()
                // Lus ailleurs pendant l'absence : ceux que la première page ne montre pas compteraient toujours comme non lus.
                await verify(summaries.values.filter { $0.isUnread && $0.inInbox }.sorted { ($0.messages.last?.date ?? .distantPast) > ($1.messages.last?.date ?? .distantPast) }.prefix(200).map(\.id))
                await loadUnread()
                if let key = openKey { await loadHistory(key) }
                return true
            }
            let threads = try await loader.summaries(result.changed, .reading)
            // Le repère n'avance qu'une fois les changements lus : un raté se rattrape au passage suivant.
            historyId = result.historyId
            if !caughtUp { await catchUpIndex() } else if !result.changed.isEmpty { await library.setState(historyId, "history") }
            guard !result.changed.isEmpty else { return true }
            let before = summaries
            receive(threads, since: started)
            let removed = Set(result.changed).subtracting(threads.map(\.id))
            if !removed.isEmpty { forget(Array(removed)); await library.remove(threads: Array(removed)) }
            place(threads)
            // Mes propres actions reviennent par ici : inutile de recompter si rien n'a bougé pour moi.
            if !removed.isEmpty || threads.contains(where: { before[$0.id]?.messages != summaries[$0.id]?.messages }) { scheduleLabels() }
            if !removed.isEmpty || threads.contains(where: { $0.messages.contains { $0.has("DRAFT") } }) { await loadDrafts() }
            announce(threads)
            downloads.arrived(threads.filter { !displays($0.id) })
            return true
        } catch {
            _ = note(error)
            return false
        }
    }

    private func announce(_ threads: [ThreadSummary]) {
        for thread in threads {
            for message in thread.messages where message.has("INBOX") && message.has("UNREAD") && message.date >= startedAt {
                // Un message n'est annoncé qu'une fois, même s'il change encore.
                if announced.insert(message.id).inserted {
                    onIncoming?(message, Conversations.key(of: thread, mine: mine, grouping: preferences.grouping))
                }
            }
        }
    }

    /* --- Dire --- */

    /// Un « Annuler » reste plus longtemps pour qui écoute l'écran au lieu de le regarder.
    @ObservationIgnored public var noticePace = 1.0
    func show(_ text: String, isError: Bool = false, seconds: Double = 6, action: String? = nil, isUndo: Bool = true, undo: (() -> Void)? = nil) {
        let next = Notice(text: text, isError: isError, action: undo == nil ? nil : action ?? "Annuler")
        notice = next
        if let undo {
            undoSteps = undoSteps.filter(\.isOpen).suffix(19) + [UndoStep(text, next.id, isUndo, undo)]
            if isUndo { undoTitle = text }
        }
        noticeTask?.cancel()
        noticeTask = Task {
            try? await Task.sleep(for: .seconds(undo == nil ? seconds : seconds * noticePace))
            if !Task.isCancelled, notice?.id == next.id { notice = nil }
        }
    }
    func showError(_ error: any Error) { if let text = note(error) { show(text, isError: true) } }
    public func say(_ text: String) { show(text) }

    /// De quoi revenir en arrière par ⌘Z, sans message : l'écran montre déjà ce qui vient de se passer.
    func remember(_ title: String, undo: @escaping () -> Void) {
        undoSteps = undoSteps.filter(\.isOpen).suffix(19) + [UndoStep(title, UUID(), true, undo)]
        undoTitle = title
    }

    /// Le message bref est lu, et écarté du doigt. ⌘Z et l'annulation suivante restent possibles.
    public func hideNotice() { notice = nil }
    /// Le bouton du message bref.
    public func runNoticeAction() {
        let step = undoSteps.last { $0.notice == notice?.id }
        notice = nil
        if step?.isUndo == true { undoing { step?.run() } } else { step?.run() }
        refreshUndo()
    }
    /// ⌘Z : revient sur la dernière action, même si son message a disparu.
    public func undoLast() {
        guard let step = undoSteps.last(where: { $0.isOpen && $0.isUndo }) else { return }
        if notice?.id == step.notice { notice = nil }
        undoing { step.run() }
        refreshUndo()
    }
    func refreshUndo() {
        undoSteps.removeAll { !$0.isOpen }
        undoTitle = undoSteps.last(where: \.isUndo)?.title
    }
    func dropUndo(_ notice: UUID?) {
        undoSteps.removeAll { $0.notice == notice }
        refreshUndo()
    }

    /// Attend la fin des écritures en cours.
    public func settle() async { while let task = lastWrite { await task.value; if lastWrite == task { break } } }

    func stop() {
        isClosed = true
        link.allowsWriting = false
        downloads.stop()
        preparing?.task.cancel()
        prepared = nil
        [todoTask, draftTask, mirrorTask, historyTask, recallTask, searchTask, labelsTask, noticeTask, directoryTask, contactTask, unreadTask, homeTask, askTask, sprintTask, seekTask].forEach { $0?.cancel() }
        pulling?.cancel()
        bodyTasks.values.forEach { $0.cancel() }
    }
}
