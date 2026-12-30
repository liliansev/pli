import Foundation
import Observation

/// Réglages propres à ce Mac.
@MainActor @Observable public final class Preferences {
    public var grouping: Grouping { didSet { defaults.set(grouping.rawValue, forKey: scope + "grouping") } }
    /// Boîte unifiée ou séparée en catégories.
    public internal(set) var splitsInbox: Bool { didSet { defaults.set(splitsInbox, forKey: scope + "splitsInbox") } }
    public internal(set) var extraShelves: Set<Shelf> {
        didSet { defaults.set(extraShelves.map(\.rawValue).sorted(), forKey: scope + "extraShelves") }
    }
    /// Inbox montre tout, et ses catégories n'en sont que des filtres : un message mal classé s'y trouve quand même. Choisi par l'app, pas par la personne.
    public private(set) var gathersInbox = false
    /// Les catégories affichées tant que la personne n'a rien choisi.
    @ObservationIgnored private(set) var firstShelves: Set<Shelf> = []
    public func gatherInbox(with shelves: Set<Shelf>) {
        (gathersInbox, firstShelves) = (true, shelves.intersection(Shelf.optional))
        // Une seule fois : ensuite, ce que la personne règle l'emporte.
        guard !defaults.bool(forKey: "gathersInbox") else { return }
        defaults.set(true, forKey: "gathersInbox")
        (splitsInbox, extraShelves) = (true, extraShelves.union(firstShelves))
    }
    public var inboxShelves: [Shelf] { [.people, .news] + Shelf.optional.filter(extraShelves.contains) }
    /// Expéditeurs rangés à la main dans une catégorie.
    var shelves: [String: String] { didSet { defaults.set(shelves, forKey: scope + "shelves") } }
    /// L'ordre du carnet.
    var contactOrder: ContactOrder { didSet { defaults.set(contactOrder.rawValue, forKey: scope + "contactOrder") } }
    public var enterSends: Bool { didSet { defaults.set(enterSends, forKey: scope + "enterSends") } }
    public var undoSeconds: Int { didSet { defaults.set(undoSeconds, forKey: scope + "undoSeconds") } }
    /// Activé au départ. L'ancien nom, « blockImages », gardait un choix fait quand le départ était l'inverse : il ne compte plus.
    public var blockImages: Bool { didSet { defaults.set(blockImages, forKey: scope + "blocksImages") } }
    /// Expéditeurs dont on montre toujours les images.
    public var imageSenders: Set<String> { didSet { defaults.set(imageSenders.sorted(), forKey: scope + "imageSenders") } }
    public var showsLogos: Bool { didSet { defaults.set(showsLogos, forKey: scope + "showsLogos") } }
    /// Les images que la personne a reconnues elle-même : vrai, c'est une signature.
    var pieceMarks: [String: Bool] { didSet { defaults.set(pieceMarks, forKey: scope + "pieceMarks") } }
    /// Une invitation d'agenda n'est pas une pièce jointe. Se change par `Mailbox.ignoreInvitations`, qui refait les listes.
    public var ignoresInvitations: Bool { didSet { defaults.set(ignoresInvitations, forKey: scope + "ignoresInvitations") } }
    /// Les messages gardés sur ce Mac. Se change avec `Mailbox.keepOffline`.
    public internal(set) var offline: Offline { didSet { defaults.set(offline.rawValue, forKey: "offline") } }
    public var signReplies: Bool { didSet { defaults.set(signReplies, forKey: scope + "signReplies") } }
    /// Par compte, celle de mes adresses d'où partent les nouveaux messages. `Mailbox.writesFrom` donne celle du compte ouvert.
    var senders: [String: String] { didSet { defaults.set(senders, forKey: "senders") } }
    public var notifications: Bool { didSet { defaults.set(notifications, forKey: scope + "notifications") } }
    /// Textes commencés mais pas envoyés, par discussion.
    var unsent: [String: String] { didSet { defaults.set(unsent, forKey: scope + "unsent"); noteBegun() } }
    /// Les discussions où un texte est commencé. Une lettre de plus n'y change rien : ce qui ne regarde que cela ne se redessine pas à chaque frappe.
    private(set) var begun: Set<String> = []
    private func noteBegun() { let now = Set(unsent.keys); if now != begun { begun = now } }

    /// Suit le même stockage que les brouillons, notamment en mémoire pendant une présentation.
    func phrases(for key: String) -> [String] { QuickPhrases.read(from: defaults, key: key) }
    func savePhrases(_ phrases: [String], for key: String) { QuickPhrases.save(phrases, in: defaults, key: key) }

    /// Les vues de chaque compte. `Mailbox.views` donne celles du compte ouvert.
    var views: [String: [SavedView]] { didSet { defaults.set(try? JSONEncoder().encode(views), forKey: listPrefix + "views") } }
    /// Les identifiants de libellés sont propres à chaque boîte.
    var foldedLabels: [String: [String]] { didSet { defaults.set(foldedLabels, forKey: "foldedLabels") } }
    /// L'ordre choisi à la main, par compte. Gmail n'en a pas : il range les libellés par nom.
    var labelOrder: [String: [String]] { didSet { defaults.set(labelOrder, forKey: "labelOrder") } }
    /// Celui du reste de la barre latérale, par sorte de ligne. Vide : l'ordre de départ.
    var sideOrder: [String: [String]] { didSet { defaults.set(sideOrder, forKey: "sideOrder") } }
    /// Les groupes repliés de la barre latérale, les mêmes d'un compte à l'autre.
    var foldedGroups: Set<SideGroup> { didSet { defaults.set(foldedGroups.map(\.rawValue).sorted(), forKey: "foldedGroups") } }
    /// Les rappels d'une ancienne version, par compte. Chacun devient une tâche dès que son e-mail est connu.
    var reminders: [String: [Reminder]] { didSet { defaults.set(try? JSONEncoder().encode(reminders), forKey: "reminders") } }
    /// Tous comptes confondus : ce que le Mac peut encore annoncer quand aucune boîte n'est ouverte.
    public var reminderIDs: Set<String> { Set((reminders.values.joined().map(\.id) + todos.values.joined().filter { $0.done == nil && $0.reminder != nil }.map(\.id)).map(\.uuidString)) }
    /// Les choses à faire, par compte. `Mailbox.todos` donne celles du compte ouvert.
    var todos: [String: [Todo]] { didSet { defaults.set(try? JSONEncoder().encode(todos), forKey: "todos") } }
    /// Les tâches sont recopiées dans l'app Rappels, dans la liste de ce nom.
    public var copiesTodos: Bool { didSet { defaults.set(copiesTodos, forKey: "copiesTodos") } }
    public var todoList: String? { didSet { defaults.set(todoList, forKey: "todoList") } }
    /// Les copies de tâches retirées, à effacer là-bas.
    var tornCopies: [String] { didSet { if tornCopies != oldValue { defaults.set(tornCopies, forKey: "tornCopies") } } }
    /// Par compte, les discussions laissées exprès dans Inbox pendant un tri : leur dernier message, et quand.
    var kept: [String: [String: Date]] { didSet { defaults.set(kept, forKey: listPrefix + "kept") } }
    /// Les brouillons à suivre une fois envoyés, et jusqu'à quand attendre.
    var followed: [String: Date] { didSet { if followed != oldValue { defaults.set(followed, forKey: scope + "followed") } } }
    /// Les messages écartés de l'accueil, et quand : « C'est bon » vaut jusqu'au prochain message.
    var settled: [String: [String: Date]] { didSet { defaults.set(settled, forKey: listPrefix + "settled") } }

    /// Ce que j'ai réglé, par compte. `Mailbox.journal` donne celui du compte ouvert.
    var journals: [String: Journal] { didSet { defaults.set(try? JSONEncoder().encode(journals), forKey: "journals") } }
    /// Éteint, rien ne se note plus et rien ne se montre. Ce qui était noté attend.
    public var countsWeek: Bool { didSet { defaults.set(countsWeek, forKey: "keepsRecords") } }

    /// Une IA de ce Mac peut lire les e-mails et les tâches. Éteint au départ, et de nouveau dès que la boîte change : l'accord ne vaut que pour celle-ci.
    public var opensToAI: Bool { didSet { defaults.set(opensToAI, forKey: AIKeys.opens); if opensToAI, aiCode.isEmpty { aiCode = Self.newCode() } } }
    /// Elle peut aussi préparer des brouillons, noter des tâches et archiver. Jamais envoyer ni supprimer.
    public var letsAIPrepare: Bool { didSet { defaults.set(letsAIPrepare, forKey: AIKeys.prepares) } }
    /// Seule une IA configurée par la personne connaît ce code. En changer ferme la porte à toutes les autres.
    public private(set) var aiCode: String { didSet { defaults.set(aiCode, forKey: "aiCode") } }
    /// La dernière à être venue, et quand.
    public internal(set) var aiVisit: AIVisit? { didSet { defaults.set(try? JSONEncoder().encode(aiVisit), forKey: "aiVisit") } }
    private static func newCode() -> String { UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased() }
    /// Ferme la porte. Les IA déjà branchées devront l'être de nouveau.
    public func closeToAI() { (opensToAI, letsAIPrepare, aiCode, aiVisit) = (false, false, "", nil) }

    /// À la déconnexion, rien de ce qu'on écrivait ni aucune adresse ne reste sur ce Mac.
    func forgetTexts(_ account: String?) {
        (unsent, imageSenders, shelves, pieceMarks, followed) = ([:], [], [:], [:], [:])
        for key in Self.legacyKeys { defaults.removeObject(forKey: scope + "legacy." + key) }
        continuity = nil
        closeToAI()
        // Quitter la démo ne touche pas aux vues de la vraie boîte.
        if let account {
            views[account] = nil
            senders[account] = nil
            foldedLabels[account] = nil
            labelOrder[account] = nil
            reminders[account] = nil
            todos[account] = nil
            settled[account] = nil
            kept[account] = nil
            journals[account] = nil
        }
    }

    /// Ce que règle Général, et la barre latérale. Ni la signature et le compte, qui ont leur onglet, ni ce que la personne a écrit ou créé, ni ce que le Mac lui a permis : vues, tâches, notifications.
    public func reset(_ account: String?) {
        (grouping, splitsInbox, extraShelves) = (.person, true, firstShelves)
        (enterSends, undoSeconds, blockImages, ignoresInvitations, countsWeek) = (true, 5, true, true, true)
        (foldedGroups, sideOrder) = (Set(SideGroup.foldedAtFirst), [:])
        closeToAI()
        if let account { (senders[account], foldedLabels[account], labelOrder[account]) = (nil, nil, nil) }
    }

    @ObservationIgnored private let defaults: UserDefaults

    /// La démo ne doit jamais prendre les réponses, catégories ou suivis d’une autre boîte.
    @ObservationIgnored private var scope = "pli2.preview."
    // Ces trois cartes V1 sont déjà indexées par adresse. La démo a son propre domaine.
    @ObservationIgnored private var listPrefix = ""
    @ObservationIgnored var continuity: ContinuityHistory? {
        didSet { defaults.set(continuity.flatMap { try? JSONEncoder().encode($0) }, forKey: scope + "continuity") }
    }

    func bind(_ me: Me) {
        let next = Self.scope(me)
        guard next != scope else { return }
        let initial = scope == "pli2.preview." && defaults.string(forKey: Self.origin) == "none"
        scope = next
        let prefix = me.demo ? "pli2.demo." : ""
        if prefix != listPrefix {
            listPrefix = prefix
            views = defaults.data(forKey: prefix + "views").flatMap { try? JSONDecoder().decode([String: [SavedView]].self, from: $0) } ?? [:]
            kept = defaults.dictionary(forKey: prefix + "kept") as? [String: [String: Date]] ?? [:]
            settled = defaults.dictionary(forKey: prefix + "settled") as? [String: [String: Date]] ?? [:]
        }
        grouping = defaults.string(forKey: scope + "grouping").flatMap(Grouping.init(rawValue:)) ?? (initial ? grouping : .person)
        splitsInbox = defaults.object(forKey: scope + "splitsInbox") as? Bool ?? (initial ? splitsInbox : true)
        let extra = defaults.stringArray(forKey: scope + "extraShelves")
        extraShelves = extra.map { Set($0.compactMap(Shelf.init(rawValue:))).intersection(Shelf.optional) } ?? (initial ? extraShelves : firstShelves)
        contactOrder = defaults.string(forKey: scope + "contactOrder").flatMap(ContactOrder.init(rawValue:)) ?? (initial ? contactOrder : .recent)
        enterSends = defaults.object(forKey: scope + "enterSends") as? Bool ?? (initial ? enterSends : true)
        undoSeconds = defaults.object(forKey: scope + "undoSeconds") as? Int ?? (initial ? undoSeconds : 5)
        ignoresInvitations = defaults.object(forKey: scope + "ignoresInvitations") as? Bool ?? (initial ? ignoresInvitations : true)
        // Une exception d’images ou un accord de notifications dans la démo
        // ne donne jamais ce même accord pour une autre boîte.
        blockImages = defaults.object(forKey: scope + "blocksImages") as? Bool ?? (initial ? blockImages : true)
        showsLogos = defaults.object(forKey: scope + "showsLogos") as? Bool ?? (initial ? showsLogos : true)
        imageSenders = Set(defaults.stringArray(forKey: scope + "imageSenders") ?? [])
        pieceMarks = defaults.dictionary(forKey: scope + "pieceMarks") as? [String: Bool] ?? [:]
        notifications = defaults.object(forKey: scope + "notifications") as? Bool ?? (initial ? notifications : false)
        signReplies = defaults.object(forKey: scope + "signReplies") as? Bool ?? (initial ? signReplies : false)
        shelves = defaults.dictionary(forKey: scope + "shelves") as? [String: String] ?? [:]
        unsent = defaults.dictionary(forKey: scope + "unsent") as? [String: String] ?? [:]
        followed = defaults.dictionary(forKey: scope + "followed") as? [String: Date] ?? [:]
        continuity = defaults.data(forKey: scope + "continuity").flatMap { try? JSONDecoder().decode(ContinuityHistory.self, from: $0) }
    }
    func belongs(to me: Me) -> Bool { scope == Self.scope(me) }
    private static func scope(_ me: Me) -> String { "pli2.\(me.demo ? "demo" : "google").\(me.email)." }

    private static let origin = "pli2.v1.origin"
    private static let legacyKeys = ["unsent", "shelves", "followed", "pieceMarks", "imageSenders"]

    /// Avant claim(), même si Google ne répond pas ou si la reconnexion masque la copie.
    /// Un premier lancement sans preuve ne doit jamais accréditer la prochaine boîte.
    func migrateLegacy(_ cached: Me?, owner: String?, demo: Bool) {
        let mode = demo ? "demo" : "google"
        guard defaults.string(forKey: Self.origin) == mode else { return }
        guard let cached, cached.demo == demo, !cached.email.isEmpty, cached.email == owner else {
            defaults.set("unverified", forKey: Self.origin)
            return
        }
        let prefix = Self.scope(cached)
        for key in ["grouping", "splitsInbox", "extraShelves", "contactOrder", "enterSends", "undoSeconds",
                    "ignoresInvitations", "blocksImages", "showsLogos", "notifications", "signReplies"]
        where defaults.object(forKey: prefix + key) == nil {
            defaults.set(defaults.object(forKey: key), forKey: prefix + key)
        }
        // En cas d’interruption, les clés déjà récupérées ne sont jamais réécrites.
        // Si deux textes existent, le plus récent (V2) reste affiché, l’autre reste récupérable.
        func migrate<T: Equatable>(_ key: String, _: T.Type) {
            guard let old = defaults.dictionary(forKey: key) as? [String: T] else { return }
            let destination = prefix + key
            let local = defaults.dictionary(forKey: destination) as? [String: T] ?? [:]
            let conflicts = old.filter { key, value in local[key].map { $0 != value } ?? false }
            if !conflicts.isEmpty {
                defaults.set(conflicts, forKey: prefix + "legacy." + key)
                guard defaults.dictionary(forKey: prefix + "legacy." + key) as? [String: T] == conflicts else { return }
            }
            let merged = old.merging(local) { _, recent in recent }
            defaults.set(merged, forKey: destination)
            if defaults.dictionary(forKey: destination) as? [String: T] == merged { defaults.removeObject(forKey: key) }
        }
        migrate("unsent", String.self)
        migrate("shelves", String.self)
        migrate("followed", Date.self)
        migrate("pieceMarks", Bool.self)
        if let old = defaults.stringArray(forKey: "imageSenders") {
            let destination = prefix + "imageSenders"
            // Une autorisation retirée dans la V2 ne revient pas avec un ancien réglage.
            let key = defaults.object(forKey: destination) == nil ? destination : prefix + "legacy.imageSenders"
            defaults.set(old, forKey: key)
            if defaults.stringArray(forKey: key) == old { defaults.removeObject(forKey: "imageSenders") }
        }
        defaults.set("done", forKey: Self.origin)
    }

    func hasText(for owner: String) -> Bool {
        defaults.dictionary(forKey: "pli2.google." + owner + ".unsent")?.isEmpty == false
    }

    public init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Session.connect et startDemo changent « account ». Ne jamais déduire le
        // propriétaire V1 du compte choisi après la mise à jour ou après expiration.
        if defaults.string(forKey: Self.origin) == nil {
            defaults.set(defaults.string(forKey: "account") ?? "none", forKey: Self.origin)
        }
        defaults.register(defaults: ["splitsInbox": true, "enterSends": true, "undoSeconds": 5, "blocksImages": true, "keepsRecords": true, "showsLogos": true, "ignoresInvitations": true, "foldedGroups": SideGroup.foldedAtFirst.map(\.rawValue)])
        func initial(_ key: String) -> String {
            let preview = "pli2.preview." + key
            return defaults.object(forKey: preview) == nil ? key : preview
        }
        grouping = Grouping(rawValue: defaults.string(forKey: initial("grouping")) ?? "") ?? .person
        splitsInbox = defaults.bool(forKey: initial("splitsInbox"))
        extraShelves = Set((defaults.stringArray(forKey: initial("extraShelves")) ?? []).compactMap(Shelf.init(rawValue:))).intersection(Shelf.optional)
        shelves = defaults.dictionary(forKey: "pli2.preview.shelves") as? [String: String] ?? [:]
        contactOrder = ContactOrder(rawValue: defaults.string(forKey: initial("contactOrder")) ?? "") ?? .recent
        enterSends = defaults.bool(forKey: initial("enterSends"))
        undoSeconds = defaults.integer(forKey: initial("undoSeconds"))
        blockImages = defaults.bool(forKey: initial("blocksImages"))
        showsLogos = defaults.bool(forKey: initial("showsLogos"))
        imageSenders = Set(defaults.stringArray(forKey: "pli2.preview.imageSenders") ?? [])
        pieceMarks = defaults.dictionary(forKey: "pli2.preview.pieceMarks") as? [String: Bool] ?? [:]
        ignoresInvitations = defaults.bool(forKey: initial("ignoresInvitations"))
        offline = Offline(rawValue: defaults.string(forKey: "offline") ?? "") ?? .quarter
        signReplies = defaults.bool(forKey: initial("signReplies"))
        senders = defaults.dictionary(forKey: "senders") as? [String: String] ?? [:]
        notifications = defaults.bool(forKey: initial("notifications"))
        views = defaults.data(forKey: "views").flatMap { try? JSONDecoder().decode([String: [SavedView]].self, from: $0) } ?? [:]
        reminders = defaults.data(forKey: "reminders").flatMap { try? JSONDecoder().decode([String: [Reminder]].self, from: $0) } ?? [:]
        todos = defaults.data(forKey: "todos").flatMap { try? JSONDecoder().decode([String: [Todo]].self, from: $0) } ?? [:]
        journals = defaults.data(forKey: "journals").flatMap { try? JSONDecoder().decode([String: Journal].self, from: $0) } ?? [:]
        countsWeek = defaults.bool(forKey: "keepsRecords")
        opensToAI = defaults.bool(forKey: AIKeys.opens)
        letsAIPrepare = defaults.bool(forKey: AIKeys.prepares)
        aiCode = defaults.string(forKey: "aiCode") ?? ""
        aiVisit = defaults.data(forKey: "aiVisit").flatMap { try? JSONDecoder().decode(AIVisit.self, from: $0) }
        copiesTodos = defaults.bool(forKey: "copiesTodos")
        todoList = defaults.string(forKey: "todoList")
        tornCopies = defaults.stringArray(forKey: "tornCopies") ?? []
        kept = defaults.dictionary(forKey: "kept") as? [String: [String: Date]] ?? [:]
        followed = defaults.dictionary(forKey: "pli2.preview.followed") as? [String: Date] ?? [:]
        settled = defaults.dictionary(forKey: "settled") as? [String: [String: Date]] ?? [:]
        foldedLabels = defaults.dictionary(forKey: "foldedLabels") as? [String: [String]] ?? [:]
        labelOrder = defaults.dictionary(forKey: "labelOrder") as? [String: [String]] ?? [:]
        sideOrder = defaults.dictionary(forKey: "sideOrder") as? [String: [String]] ?? [:]
        foldedGroups = Set((defaults.stringArray(forKey: "foldedGroups") ?? []).compactMap(SideGroup.init(rawValue:)))
        unsent = defaults.dictionary(forKey: "pli2.preview.unsent") as? [String: String] ?? [:]
        begun = Set(unsent.keys)
    }
}
