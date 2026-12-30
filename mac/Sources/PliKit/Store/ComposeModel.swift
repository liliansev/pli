import Foundation
import Observation

/// Un message neuf, un transfert ou un brouillon, dans sa fenêtre.
@MainActor @Observable public final class ComposeModel: Identifiable {
    public let id: UUID
    public var to: [Address] { didSet { error = nil } }
    public var cc: [Address]
    public var bcc: [Address]
    /// Ce qui est tapé sans être validé.
    public var typedTo = "" { didSet { error = nil } }
    public var typedCc = ""
    public var typedBcc = ""
    public var subject: String
    public var text: String
    public var files: [LocalFile] = []
    /// Fichiers déjà dans le brouillon.
    public var kept: [Attachment] = []
    public let forward: Message?
    /// Suivi : le moment où il revient si personne n'a répondu.
    /// Gmail ne sait rien de ce choix : pour un brouillon, c'est cet appareil qui le garde.
    public var follow: Date? { didSet { if let draftId { box?.preferences.followed[draftId] = follow } } }
    /// Ce que l'e-mail portera sous le texte : le message transmis, ou celui auquel répond un brouillon.
    public struct Below {
        public var who: String
        public var text: String
        public var files = 0
        init(who: String, text: String) { (self.who, self.text) = (who, text) }
        init(_ message: Message) { (who, text, files) = (displayName(message.from), message.snippet.isEmpty ? message.subject : message.snippet, message.attachments.count { !$0.inline }) }
        init(_ html: String) {
            let quoted = Reader.quoted(html)
            (who, text) = (quoted?.who ?? "", String((quoted?.segments.map(\.text).joined() ?? "").split(whereSeparator: \.isWhitespace).joined(separator: " ").prefix(200)))
        }
    }
    public let below: Below?
    @ObservationIgnored private let carried: String?
    public private(set) var draftId: String?
    /// La version qu'on a réellement ouverte, même si la liste a déjà reçu la suivante.
    @ObservationIgnored private var draftVersion: String?
    public private(set) var signature = ""
    public var error: String?
    public private(set) var isBusy = false
    /// La fenêtre a fini son travail : elle peut se fermer sans rien enregistrer.
    public private(set) var isDone = false
    /// La fenêtre s'est fermée pendant que l'envoi se préparait : s'il échoue, le message devient un brouillon.
    @ObservationIgnored private var closesAfter = false

    @ObservationIgnored public private(set) weak var box: Mailbox?
    @ObservationIgnored private var initial: [String] = []
    @ObservationIgnored private let isDraft: Bool
    /// Le message transmis, même quand on n'a pas pu le relire.
    @ObservationIgnored private let forwardId: String?
    /// La signature se pose à l'envoi : elle n'est jamais dans le texte qu'on écrit.
    @ObservationIgnored private var signs: Bool
    /// Un brouillon sans signature parce que son adresse n'en a pas : une autre peut en avoir une. Se lit une fois, sur l'adresse d'origine.
    @ObservationIgnored private var isBare: Bool?
    /// Celle de mes adresses d'où il partira. Un brouillon garde la sienne. `nil` : Gmail choisit.
    public private(set) var from: String?
    /// La même, telle qu'elle s'affiche. En changer ne vaut que pour ce message.
    public var sender: String {
        get { from ?? box?.me.usual ?? box?.me.email ?? "" }
        set {
            guard newValue != sender else { return }
            from = newValue
            if isBare == true { signs = true }
            isBare = false
        }
    }
    /// Il s'écrit à droite de la liste des brouillons, pas dans sa fenêtre.
    public internal(set) var isBesideList = false
    /// Ce que ce Mac gardait, sa place, et ce qu'il contenait en s'ouvrant.
    @ObservationIgnored private var asKept: (item: Unsaved, at: Int, print: [String])?

    init(_ box: Mailbox, to: [Address], cc: [Address] = [], bcc: [Address] = [], from: String? = nil, subject: String, text: String, forward: Message?) {
        (id, self.box, self.to, self.cc, self.bcc, self.subject, self.text, self.forward, forwardId, isDraft, signs) = (UUID(), box, to, cc, bcc, subject, text, forward, forward?.id, false, true)
        self.from = from ?? box.chosenSender
        below = forward.map(Below.init)
        carried = nil
        initial = fingerprint
    }
    /// Un message que ce Mac gardait. Il n'a pas d'état d'origine : le refermer le garde toujours.
    init(_ box: Mailbox, _ item: Unsaved, at: Int) {
        let input = item.input
        (id, self.box, to, cc, bcc, subject, text) = (item.id, box, input.to, input.cc, input.bcc, input.subject, input.text)
        (forward, forwardId, isDraft, signs, carried) = (item.forward, input.forwardId, input.draftId != nil, input.signature, input.below)
        below = item.forward.map(Below.init) ?? input.below.map(Below.init) ?? input.forwardId.map { _ in Below(who: "", text: "") }
        from = input.from
        (typedTo, typedCc, typedBcc) = (item.typed[0], item.typed[1], item.typed[2])
        (files, kept, draftId, follow) = (item.files, item.kept, input.draftId, item.follow)
        draftVersion = item.draftVersion
        asKept = (item, at, fingerprint)
    }
    init(_ box: Mailbox, draft: Draft) {
        let message = draft.message
        (id, self.box, to, cc, bcc, subject, forward, forwardId, isDraft) = (UUID(), box, message.to, message.cc, message.bcc, message.subject, nil, nil, true)
        from = box.mine.contains(message.from.email) ? message.from.email : nil
        let found = Reader.unfinished(message)
        (text, signs, carried) = (found.typed, found.signed, found.below)
        below = found.below.map(Below.init)
        // Une image collée dans le texte y perd sa place : elle part en pièce jointe plutôt que de disparaître.
        kept = message.attachments.filter { !$0.isShown(in: found.below) }
        draftId = draft.id
        draftVersion = message.id
        follow = box.preferences.followed[draft.id]
        initial = fingerprint
    }

    public var title: String { forwardId != nil ? "Transférer" : isDraft ? "Brouillon" : subject.trimmed.isEmpty ? "Nouveau message" : subject }
    /// Ni destinataire, ni texte, ni fichier : il n'y a rien à envoyer.
    public var isBlank: Bool {
        to.isEmpty && cc.isEmpty && bcc.isEmpty && (typedTo + typedCc + typedBcc + text).trimmed.isEmpty && files.isEmpty && kept.isEmpty && below == nil
    }
    public var hasCopies: Bool { !cc.isEmpty || !bcc.isEmpty }
    private var fingerprint: [String] { [from ?? ""] + [to, cc, bcc].map { $0.map(\.email).joined(separator: ",") } + [typedTo, typedCc, typedBcc, subject, text] + files.map(\.name) + kept.map(\.name) }
    /// Un nouveau message où seule l'adresse d'envoi a changé ne contient toujours rien à garder.
    public var isUnchanged: Bool { fingerprint == initial || !isDraft && fingerprint.dropFirst() == initial.dropFirst() }
    /// Rien d'écrit depuis qu'il est ouvert, ici ou déjà gardé par ce Mac.
    public var isSaved: Bool { isUnchanged || isAsKept }
    /// Comme ce Mac l'a gardé, cloche comprise.
    private var isAsKept: Bool { asKept.map { $0.print == fingerprint && $0.item.follow == follow } == true }
    /// Suivre un message que je suis seul à recevoir n'aurait pas de fin.
    public var canFollow: Bool { box?.canFollow(to + cc + bcc) != false || !(typedTo + typedCc + typedBcc).trimmed.isEmpty }

    /// Chaque adresse a la sienne.
    public func loadSignature() async {
        guard let box, signs || carried == nil || box.preferences.signReplies else { return }
        let asked = from, text = await box.plainSignature(from: asked)
        // L'adresse a pu changer pendant la lecture.
        guard asked == from else { return }
        if signs { signature = text } else if isBare == nil, box.senders != nil { isBare = text.isEmpty }
    }

    public func add(_ added: [LocalFile]) {
        if let next = files.adding(added) { files = next } else { box?.show([LocalFile].tooBig, isError: true); error = [LocalFile].tooBig }
    }

    /// Ce qui est tapé sans être validé compte aussi comme destinataire.
    private func read(_ list: [Address], _ typed: String) -> (list: [Address], rest: String) {
        let (valid, rest) = readTypedAddresses(typed)
        return (list + valid.filter { new in !list.contains { $0.email == new.email } }, rest)
    }
    private func input() -> Outgoing {
        var out = Outgoing()
        (out.to, out.cc, out.bcc) = (read(to, typedTo).list, read(cc, typedCc).list, read(bcc, typedBcc).list)
        (out.subject, out.text, out.forwardId, out.signature, out.draftId) = (subject.trimmed, text, forwardId, signs, draftId)
        (out.below, out.from) = (carried, from)
        return out
    }
    /// Gmail remplace le brouillon entier à chaque enregistrement : ses fichiers sont relus d'abord.
    private func allFiles() async throws -> [LocalFile] {
        guard let box else { return files }
        var out: [LocalFile] = []
        // Un fichier de même nom et de même taille dans une autre version peut avoir changé.
        for file in kept { out.append(LocalFile(name: file.name, mime: file.mime, data: try await box.content(file))) }
        return out + files
    }

    /// L'e-mail auquel répond ce brouillon, ou celui qu'on transmet, s'il est encore dans Inbox : l'envoyer peut l'en sortir.
    public var answered: ThreadSummary? {
        guard let box, box.sorting == nil, let id = forward?.threadId ?? draftId.flatMap({ id in box.drafts.first { $0.id == id } })?.message.threadId, let thread = box.summaries[id] else { return nil }
        return box.isSettled(byReplyingTo: [thread]) ? thread : nil
    }
    /// Envoie. Faux : il manque quelque chose, la fenêtre reste ouverte avec l'explication.
    public func send(archiving: Bool = false) async -> Bool {
        let sent = await leave(archiving: archiving)
        guard !sent, closesAfter, !isDone else { return sent }
        // Refermée entre-temps, elle ne peut plus rien expliquer : on le dit à sa place, sinon on le croirait parti.
        closesAfter = false
        let why = error
        await close()
        if let why { box?.show("Ton message n’est pas parti. \(why)", isError: true, seconds: 30, action: "Rouvrir", isUndo: false) { [weak box, id = draftId ?? Unsaved.mark + id.uuidString] in box?.find(draft: id) } }
        return false
    }
    /// L'e-mail tel qu'il partirait maintenant. Rien : il manque quelque chose, et `error` dit quoi.
    private func ready() -> Outgoing? {
        if let wrong = [read(to, typedTo), read(cc, typedCc), read(bcc, typedBcc)].map(\.rest).first(where: { !$0.isEmpty }) {
            error = "« \(wrong) » n’est pas une adresse e-mail."
            return nil
        }
        let input = input()
        guard !(input.to + input.cc + input.bcc).isEmpty else { error = "Ajoute au moins un destinataire."; return nil }
        guard !text.trimmed.isEmpty || !files.isEmpty || !kept.isEmpty || below != nil else { error = "Écris un message avant de l’envoyer."; return nil }
        return input
    }
    private func leave(archiving: Bool) async -> Bool {
        guard let box, !isBusy, ready() != nil else { return false }
        isBusy = true
        defer { isBusy = false }
        do {
            var (all, before) = ([LocalFile](), kept)
            repeat { before = kept; all = try await allFiles() } while before != kept
            // Jeté, ou mis de côté parce que la boîte se ferme, pendant qu'on relisait ses fichiers : il ne part plus.
            guard !isDone, !box.isClosed else { return false }
            // Relu maintenant : on a pu continuer à écrire pendant « Envoi… ».
            guard let input = ready() else { return false }
            let people = (input.to + input.cc).filter { !box.mine.contains($0.email) }
            let onlyHidden = (input.to + input.cc).isEmpty
            let key = Conversations.key(for: people)
            let pending = box.enqueue(onlyHidden ? "none" : key, input, all, window: true, follow: follow, draftVersion: draftVersion)
            // Après l'attente des fichiers : l'e-mail a pu changer, ou être rangé, entre-temps.
            let thread = archiving ? answered : nil
            finish()
            let ends = thread.map { box.ending(with: [$0]).count } ?? 0, back = thread.flatMap { box.tidy($0, with: pending) }
            if onlyHidden || isBesideList || back != nil || box.sorting != nil {
                // Destinataires cachés : aucune discussion où montrer le message en partance. Pendant le tri, on n'en perd pas le fil. Depuis la liste des brouillons, on y reste. L'e-mail rangé, il n'y a plus rien à y voir.
                box.show((box.isOffline ? "Ton message partira au retour du réseau" : "Message envoyé" + (back == nil ? "" : ", e-mail archivé")) + box.checked(ends) + box.followed(pending), seconds: Double(max(box.preferences.undoSeconds, back == nil ? 3 : 6))) { [weak box] in
                    if box?.recall(pending) != nil { box?.reopen(self) } else { box?.tooLate(pending, back, "Le message est déjà parti.", "L’e-mail est revenu dans Inbox.") }
                }
            } else { box.reveal(key) }
            return true
        } catch {
            self.error = explain(error)
            return false
        }
    }

    /// Ce que la fenêtre contient, pour ce Mac.
    private func snapshot() -> Unsaved {
        Unsaved(id: id, input: input(), typed: [read(to, typedTo).rest, read(cc, typedCc).rest, read(bcc, typedBcc).rest], files: files, kept: kept, forward: forward, follow: follow, draftVersion: draftVersion)
    }
    /// Sa ligne dans la liste des brouillons.
    var row: DraftSummary { snapshot().summary(box.map { Address(name: $0.me.name, email: $0.me.email) } ?? Address(email: "")) }

    /// Fermer ne perd rien : ce qui est commencé devient un brouillon Gmail, ou reste sur ce Mac en attendant.
    public func close() async { if let item = setAside() { await store(item) } }

    /// Sur ce Mac tout de suite. Rend ce que Gmail doit encore recevoir.
    func setAside() -> Unsaved? {
        guard let box, !isDone else { return nil }
        // L'envoi se prépare encore : c'est lui qui dira s'il reste quelque chose à garder.
        if isBusy { closesAfter = true; box.shelve(snapshot()); return nil }
        // Seulement regardé, sans réseau : il reprend sa place, sans rien annoncer.
        let isIdle = box.isOffline && isAsKept
        let changed = !isUnchanged
        finish()
        if isIdle, let asKept { box.shelve(asKept.item, at: asKept.at); return nil }
        guard changed else { return nil }
        let item = snapshot()
        box.shelve(item)
        return item
    }
    /// On y revient pendant que son envoi se prépare : la copie mise de côté ne doit pas partir vers Gmail à sa place.
    func stay() {
        guard let box, closesAfter else { return }
        closesAfter = false
        box.hold(id)
    }
    /// Supprimé pendant que son envoi se préparait : il ne part plus.
    func halt() { if !isDone { finish() } }

    @ObservationIgnored private var backedUp: [String] = []
    /// Une panne n'emporte rien : ce qu'on tape est aussi sur le disque, quelques secondes plus tard.
    public func backUp() {
        guard let box, !isDone, !isBusy, !box.isClosed, !isSaved else { return }
        let print = fingerprint + [follow.map { "\($0)" } ?? ""]
        guard backedUp != print else { return }
        backedUp = print
        box.backUp(snapshot())
    }
    func store(_ item: Unsaved) async {
        guard let box else { return }
        let isNew = item.input.draftId == nil
        do {
            let id = try await box.store(item)
            draftId = id
            await box.loadLabels()
            await box.loadDrafts()
            if !isNew, id != item.input.draftId {
                box.show("Le brouillon a changé ailleurs. Ton texte a été enregistré à part.", seconds: 12)
            } else if isNew { box.show("Brouillon enregistré", action: "Supprimer") { [weak box] in box?.discardDraft(id) {} } } else { box.show("Brouillon enregistré") }
        } catch {
            let isCut = error is SignInError || (error as? GmailError).map { $0.status == 0 || $0.status == 401 } ?? true
            box.show("\(isCut ? "Gmail ne répond pas." : explain(error)) Ton message est gardé dans Brouillons.", seconds: 15, action: "Rouvrir") { [weak box] in box?.find(draft: item.row) }
        }
    }
    /// Garde le texte sans rien demander à Gmail : la boîte s'arrête maintenant.
    func park() {
        guard let box, !isDone else { return }
        let changed = !isUnchanged
        finish()
        if changed { box.shelve(snapshot()) }
    }

    public func discard() {
        guard let box, !isDone else { return }
        let changed = !isUnchanged
        finish()
        if let draftId { return box.discardDraft(draftId) { [weak box] in box?.reopen(self) } }
        if changed { box.show(isBesideList ? "Brouillon supprimé" : "Message abandonné", seconds: 8) { [weak box] in box?.reopen(self) } }
    }

    private func finish() {
        isDone = true
        box?.composers[id] = nil
        box?.unshelve(id)
        box?.finished(self)
    }
    /// Sa copie est partie du disque avec la fenêtre : il en faut une autre, même si on n'y touche plus.
    fileprivate func wakeUp() { (isDone, backedUp, asKept) = (false, [], nil) }
}

extension Mailbox {
    /// Rouvre un message refermé, à côté de sa liste ou dans sa fenêtre ; l'app est prévenue par `onReopen`.
    func reopen(_ model: ComposeModel) {
        // Seulement regardé avant d'être supprimé, et on est passé à autre chose : sa ligne suffit.
        if model.isBesideList, !isDraftList, model.isUnchanged { return }
        model.wakeUp()
        composers[model.id] = model
        hold(model.id)
        model.backUp()
        if model.isBesideList, isDraftList { return seatAgain(model) }
        model.isBesideList = false
        onReopen?(model.id)
    }
}
