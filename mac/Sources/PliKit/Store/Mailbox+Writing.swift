import Foundation
import Observation

/// Un message parti de l'écran mais pas encore chez Gmail : c'est là que vit l'annulation d'envoi.
public struct Pending: Codable, Identifiable, Sendable {
    public enum Status: Codable, Equatable, Sendable {
        case waiting, sending
        /// Jamais parti faute de réseau : il partira tout seul.
        case offline
        case failed(String)
    }
    public private(set) var id = UUID()
    /// La discussion où il s'affiche.
    public var key: String
    public var input: Outgoing
    public var files: [LocalFile]
    public var createdAt = Date()
    public var sendAt: Date
    public var status = Status.waiting
    /// Écrit dans sa propre fenêtre : c'est elle qui se rouvre si on l'arrête. Absent des envois gardés par une ancienne version.
    var window: Bool?
    /// La réponse visait un message précis, ou seulement son auteur : la reprendre ne doit pas l'adresser à tout le monde.
    var targetId: String?
    var toAll: Bool?
    /// Ce qu'il a rangé en partant : les messages sortis d'Inbox, ceux qui n'étaient pas lus, leurs discussions et les tâches cochées. Gardé avec lui, pour tout remettre s'il ne part pas.
    struct Tidied: Codable, Sendable { var messages: [String]; var unseen: [String]?; var threads: [String]; var todos: [UUID] }
    var tidied: Tidied?
    /// « Envoyer et suivre » : le moment où il revient si personne n'a répondu.
    public var follow: Date?

    /// Pourquoi il n'est pas parti, s'il a échoué.
    public var failure: String? { if case .failed(let why) = status { why } else { nil } }
    /// Coupé en route, ou pendant une panne de Gmail : il est peut-être parti. Dire le contraire ferait écrire deux fois.
    public var isDoubtful: Bool { failure == GmailError.cut.message || failure == GmailError.unsure.message }
}

/// Ce qu'on est en train d'écrire dans une discussion.
public struct Reply: Sendable {
    public enum Topic: Codable, Hashable, Sendable { case latest, thread(String), new }
    public var topic = Topic.latest
    public var subject = ""
    public var files: [LocalFile] = []
    /// Le message précis auquel on répond.
    public var target: Message?
    /// Faux : seulement à l'expéditeur.
    public var toAll = true
    /// Suivie : le moment où elle revient si personne n'a répondu.
    public var follow: Date?
    public init() {}
}

/// Les pièces jointes déjà téléchargées, le temps de la séance.
@MainActor final class FileCache {
    private let cache = NSCache<NSString, NSData>()
    init() { cache.totalCostLimit = 200 * 1024 * 1024 }
    subscript(_ file: Attachment) -> Data? {
        get { cache.object(forKey: file.stableKey as NSString) as Data? }
        set { if let newValue { cache.setObject(newValue as NSData, forKey: file.stableKey as NSString, cost: newValue.count) } }
    }
}

extension Array where Element == LocalFile {
    /// Ajoute des fichiers en respectant la limite de Gmail. Rend `nil` si elle est dépassée.
    public func adding(_ files: [LocalFile]) -> [LocalFile]? {
        let next = self + files
        return next.reduce(0) { $0 + $1.data.count } <= LocalFile.maxTotal ? next : nil
    }
    public static var tooBig: String { "Gmail limite un message à 25 Mo. Partage plutôt un lien vers le fichier." }
}

extension Mailbox {
    /* --- Envoyer --- */

    @discardableResult func enqueue(_ key: String, _ input: Outgoing, _ files: [LocalFile] = [], window: Bool = false, reply: Reply? = nil, follow: Date? = nil) -> UUID {
        // Une réaction part tout de suite : il n'y a rien à relire.
        let delay = input.reaction == nil ? Double(preferences.undoSeconds) : 0
        // Choisi puis laissé là, le jour a pu passer. Et de moi à moi, personne ne répondrait jamais.
        let wished = canFollow(input.to + input.cc + input.bcc) ? (follow ?? reply?.follow).map { $0 > clock() ? $0 : ReminderTime.usual(now: clock(), waits: true) ?? $0 } : nil
        let pending = Pending(key: key, input: input, files: files, sendAt: Date().addingTimeInterval(delay), window: window, targetId: reply?.target?.id, toAll: reply?.toAll, follow: wished)
        outbox.append(pending)
        rebuild()
        // Sur le disque dès maintenant : même si l'app s'arrête pendant le délai, il partira.
        if !isClosed { save { await $0.keep(pending, .offline) } }
        sendTasks[pending.id] = Task {
            if delay > 0 { try? await Task.sleep(for: .seconds(delay)) }
            if !Task.isCancelled, let before = leave(pending.id) { await deliver(before) }
        }
        return pending.id
    }

    /// Le dernier message de cette discussion qui n'est pas parti.
    public func unsent(_ key: String) -> Pending? { outbox.last { $0.key == key && $0.failure != nil && $0.input.reaction == nil } }

    /// Le sujet auquel répond ce message en route. `nil` : ce n'est pas une réponse, ou elle n'est pas partie.
    func answeredThread(_ pending: Pending) -> String? {
        if case .failed = pending.status { return nil }
        return pending.input.reaction == nil ? pending.input.replyToId.flatMap { bodies[$0]?.threadId } : nil
    }
    /// Le message quitte la file d'attente. Rend ce qu'il était, ou rien s'il est déjà en route : deux envois ne se croisent jamais.
    private func leave(_ id: UUID) -> Pending? {
        guard !isClosed, let at = outbox.firstIndex(where: { $0.id == id }), outbox[at].status != .sending else { return nil }
        let before = outbox[at]
        outbox[at].status = .sending
        return before
    }
    private func deliver(_ pending: Pending) async {
        let id = pending.id
        // Google n'a pas encore dit à qui est cette boîte : `resume` le fera partir.
        guard isConfirmed else { return await hold(id, .offline) }
        // Si l'app s'arrête au milieu, on ne saura pas s'il est parti : il ne doit pas repartir tout seul.
        await save { await $0.mark(id, .failed(GmailError.cut.message)) }.value
        do {
            let sent = try await api.send(pending.input, files: pending.files)
            // Avant toute attente : si l'app s'arrête ici, il est parti, et sa relance doit exister.
            follow(pending, sent.id, in: sent.threadId)
            await save { await $0.forget(id) }.value
            // Gmail supprime le brouillon en l'envoyant.
            if let draft = pending.input.draftId { drafts.removeAll { $0.id == draft }; preferences.followed[draft] = nil }
            if pending.input.replyToId != nil, pending.input.reaction == nil { noteReply() }
            // L'e-mail est parti : un raté d'affichage ne doit jamais proposer de le renvoyer.
            let started = epoch
            if let threads = try? await loader.summaries([sent.threadId], .action) {
                if let messages = try? await loader.messages([sent.id], .action) { for message in messages { bodies[message.id] = message } }
                if let date = threads.flatMap(\.messages).first(where: { $0.id == sent.id })?.date { stillOpen(sent.threadId, since: pending.createdAt, until: date) }
                steady(sent.id, threads.first { $0.id == sent.threadId })
                receive(threads, since: started)
                outbox.removeAll { $0.id == id }
                place(threads)
            } else {
                stillOpen(sent.threadId, since: pending.createdAt, until: clock())
                outbox.removeAll { $0.id == id }
                rebuild()
            }
            if pending.input.draftId != nil {
                if let at = labels.firstIndex(where: { $0.id == "DRAFT" }) { labels[at].total = max(0, labels[at].total - 1) }
                await loadDrafts()
                scheduleLabels()
            }
        } catch {
            guard let at = outbox.firstIndex(where: { $0.id == id }) else { return }
            let known = error as? GmailError
            // Sans réseau ou sans accès, rien n'est parti : il repartira tout seul.
            if error is SignInError || known == .offline || known == .unconfirmed || known?.status == 401 { await hold(id, .offline) }
            else if pending.input.reaction != nil {
                outbox.remove(at: at)
                save { await $0.forget(id) }
                showError(error)
                rebuild()
            } else { await hold(id, .failed(explain((known?.status ?? 0) >= 500 ? GmailError.unsure : error))) }
        }
        sendTasks[id] = nil
    }
    /// Quelqu'un d'autre que moi le reçoit : une réponse peut venir. Sans destinataire encore, on ne sait pas.
    func canFollow(_ people: [Address]) -> Bool { people.isEmpty || people.contains { !mine.contains($0.email) } }
    /// Il est chez Gmail : sa relance commence. Avant, annuler ou échouer ne devait rien laisser dans la liste.
    private func follow(_ pending: Pending, _ id: String, in thread: String) {
        let now = clock()
        // Resté longtemps sans réseau, il part après le jour prévu : on laisse quand même le temps de répondre.
        guard let wished = pending.follow, let due = wished > now ? wished : ReminderTime.usual(now: now, waits: true) else { return }
        let all = summaries[thread], input = pending.input, people = (input.to + input.cc).filter { !mine.contains($0.email) }
        let who = subject(of: [thread])?.title ?? (people.count > 1 ? people.map(firstName).joined(separator: ", ") : (people + input.bcc).first.map(displayName) ?? me.name)
        let about = !input.subject.isEmpty ? input.subject : all?.messages.last?.subject ?? input.replyToId.flatMap { bodies[$0]?.subject } ?? ""
        // Ce sujet est déjà suivi : on attend la réponse à ce dernier message, pas deux fois la même.
        let known = todos.first { $0.done == nil && $0.reminder.map { $0.unlessAnswered && !$0.landed && $0.threads.contains(thread) } == true }
        var todo = Todo(id: known?.id ?? UUID(), title: known?.title ?? TodoTitle.chase(who, subject: stripSubjectPrefix(about)), message: id, thread: thread, who: known?.who ?? who, made: known?.made ?? now)
        // Ce message lance l'attente : il ne veut pas dire que c'est fait.
        (todo.copy, todo.heard) = (known?.copy, now)
        todo.plan(due, all.map { [$0] } ?? [], unlessAnswered: true, now: now)
        todos = todos.filter { $0.id != todo.id } + [todo]
    }
    /// Le sujet, relu, dit ce qui était écrit avant ce message : seule la suite lui répond.
    private func steady(_ id: String, _ thread: ThreadSummary?) {
        guard let thread, let mail = thread.messages.first(where: { $0.id == id }), var todo = todos.first(where: { $0.message == id && $0.done == nil }), todo.reminder?.unlessAnswered == true else { return }
        todo.reminder?.known = Set(thread.messages.filter { $0.date <= mail.date }.map(\.id))
        todo.heard = max(todo.heard ?? mail.date, mail.date)
        todos = todos.map { $0.id == todo.id ? todo : $0 }
    }
    /// Ce que dit l'avis d'envoi quand le message est suivi.
    func followed(_ pending: UUID) -> String {
        guard let day = outbox.first(where: { $0.id == pending })?.follow.map({ Dates.dueDay($0, now: clock()) }) else { return "" }
        return ", relance \(day.first?.isNumber == true ? "le " : "")\(day) sauf réponse"
    }
    /// Quitter ou redémarrer ne perd pas ce qu'on a écrit.
    private func hold(_ id: UUID, _ status: Pending.Status) async {
        guard let at = outbox.firstIndex(where: { $0.id == id }) else { return }
        outbox[at].status = status
        let key = outbox[at].key, isHidden = key == "none", isDoubtful = outbox[at].isDoubtful
        // Il n'est pas parti : ce qu'il avait rangé revient dans Inbox, sinon rien n'y rappellerait qu'une réponse attend.
        let back = if case .failed = status { restore(id) } else { false }
        rebuild()
        // Destinataires cachés : aucune discussion ne montre où il en est.
        if isHidden {
            if case .failed(let text) = status { offerAgain(id, text) } else { show("Ton message partira au retour du réseau.") }
        } else if case .failed = status, openKey != key {
            // La discussion est déjà loin, parfois archivée : elle seule dit qu'il n'est pas parti.
            show("Un message n’est \(isDoubtful ? "peut-être " : "")pas parti." + (back ? " La discussion est revenue dans Inbox." : ""), isError: true, seconds: 30, action: "Voir", isUndo: false) { [weak self] in self?.open(key) }
        }
        // En entier, pas seulement son état : ce qui est déjà revenu dans Inbox ne doit pas y revenir au prochain lancement.
        guard let mail = outbox.first(where: { $0.id == id }) else { return }
        await save { await $0.keep(mail, status) }.value
    }
    /// Jamais par ⌘Z : renvoyer un message n'est pas revenir en arrière.
    private func offerAgain(_ id: UUID, _ text: String) {
        let isDoubtful = outbox.first { $0.id == id }?.isDoubtful == true
        show("Ton message n’est \(isDoubtful ? "peut-être " : "")pas parti. \(text)", isError: true, seconds: 30, action: "Réessayer", isUndo: false) { [weak self] in self?.sendNow(id) }
    }
    /// Au lancement : l'app s'est arrêtée pendant un envoi, et la liste des discussions ne le montre pas.
    public func tellDoubts() {
        let back = outbox.filter { if case .failed = $0.status { restore($0.id, noting: true) } else { false } }.map(\.id)
        let doubts = outbox.compactMap { pending in if case .failed(let text) = pending.status { (pending, text) } else { nil } }
        guard let (pending, text) = doubts.first(where: { $0.0.key == "none" }) ?? doubts.first else { return }
        guard pending.key != "none" else { return offerAgain(pending.id, text) }
        show("Un message n’est \(pending.isDoubtful ? "peut-être " : "")pas parti." + (back.contains(pending.id) ? " La discussion est revenue dans Inbox." : ""), isError: true, seconds: 30, action: "Voir", isUndo: false) { [weak self] in self?.open(pending.key) }
    }

    /// Reprend un message tant qu'il n'est pas parti, ou s'il a échoué.
    @discardableResult public func recall(_ id: UUID) -> Pending? {
        guard let at = outbox.firstIndex(where: { $0.id == id }), outbox[at].status != .sending else { return nil }
        sendTasks[id]?.cancel()
        sendTasks[id] = nil
        restore(id)
        let pending = outbox.remove(at: at)
        takenBack.insert(id)
        save { await $0.forget(id) }
        rebuild()
        return pending
    }
    /// Reprend un message là où il a été écrit. Vrai : c'est dans le champ de réponse. Ce qu'on y avait commencé depuis reste, à la suite.
    @discardableResult public func recallToReply(_ id: UUID) -> Bool {
        guard let pending = recall(id) else { return false }
        if pending.window == true { reopen(pending); return false }
        let begun = replyText(pending.key)
        var reply = Reply()
        reply.files = pending.files + (replies[pending.key]?.files ?? [])
        if let origin = pending.input.replyToId, let message = bodies[origin] { reply.topic = .thread(message.threadId) }
        else if pending.input.replyToId == nil { (reply.topic, reply.subject) = (.new, pending.input.subject) }
        reply.toAll = pending.toAll ?? true
        reply.target = pending.targetId.flatMap { bodies[$0] }
        reply.follow = pending.follow ?? replies[pending.key]?.follow
        replies[pending.key] = reply
        if let id = pending.targetId, reply.target == nil {
            Task { if let message = try? await loader.messages([id], .action).first { replies[pending.key]?.target = message } }
        }
        setReplyText([pending.input.text, begun].filter { !$0.trimmed.isEmpty }.joined(separator: "\n\n"), pending.key)
        return true
    }
    public func sendNow(_ id: UUID) {
        guard let before = leave(id) else { return }
        sendTasks[id]?.cancel()
        sendTasks[id] = Task { await deliver(before) }
    }
    /// Envoie sans attendre tout ce qui patiente : l'app va se fermer.
    public func flush() async {
        // Ce qui se prépare ou s'enregistre d'abord : couper au milieu ferait d'un envoi un brouillon, ou d'un brouillon deux.
        while !storing.isEmpty || composers.values.contains(where: \.isBusy) { try? await Task.sleep(for: .milliseconds(30)) }
        for pending in outbox where pending.status == .waiting { sendNow(pending.id) }
        for task in Array(sendTasks.values) { await task.value }
        for task in discarding.values { task.cancel() }
        let left = try? await pool(Array(discarding.keys), 8) { [api] id -> String? in
            do { try await api.deleteDraft(id); return nil } catch { return (error as? GmailError)?.status == 0 || error is SignInError ? id : nil }
        }
        discarding = [:]
        // Sans réseau, ils attendent son retour, ou le prochain lancement.
        eraseLater((left ?? []).compactMap(\.self))
        await settle()
        await saved()
    }
    /// Ce que Gmail n'a pas encore reçu, en toutes lettres.
    public var unsent: String? {
        let parts = [(outbox.count, "message"), (unsaved.count, "brouillon"), (waitingCount, "modification")].filter { $0.0 > 0 }.map { plural($0.0, $0.1) }
        return parts.isEmpty ? nil : parts.joined(separator: " et ")
    }
    /// Fermer maintenant perdrait ou ferait revenir quelque chose.
    public var hasUnsent: Bool { !outbox.isEmpty || !discarding.isEmpty || !deeds.isEmpty || !storing.isEmpty || savesLeft > 0 }

    /* --- Répondre dans une discussion --- */

    /// Une personne a la même clé dans Inbox et dans le carnet, qui montre aussi les échanges à plusieurs. Une réponse à un message absent d'ici
    /// ne compte pas : elle partirait à des gens qu'on ne voit pas.
    public func reply(_ key: String) -> Reply {
        var reply = replies[key] ?? Reply()
        if let target = reply.target, openKey == key, let threads = current?.threads, !threads.contains(where: { $0.id == target.threadId }) { (reply.target, reply.toAll) = (nil, true) }
        return reply
    }
    /// Dans le carnet : qui d'autre que son auteur lira la réponse à ce message.
    public func readers(of message: Message, all: Bool) -> [Address] {
        guard isDirectory else { return [] }
        let (to, cc) = Replying.recipients(message, mine: mine, all: all)
        return (to + cc).filter { $0.email != message.from.email }
    }
    /// « En privé » vaut pour le message visé : sans lui, la réponse va de nouveau à tout le monde.
    public func setReply(_ reply: Reply, _ key: String) {
        var reply = reply
        if reply.target == nil { reply.toAll = true }
        replies[key] = reply
    }
    /// À qui et dans quel sujet : gardé à part des fichiers, trop lourds pour être récrits à chaque lettre de l'objet.
    private struct Aim: Codable, Equatable {
        var topic: Reply.Topic, subject: String, target: Message?, toAll: Bool, follow: Date?
        init(_ reply: Reply) { (topic, subject, target, toAll, follow) = (reply.topic, reply.subject, reply.target, reply.toAll, reply.follow) }
        static func all(_ replies: [String: Reply]) -> [String: Aim] { let plain = Aim(Reply()); return replies.mapValues(Aim.init).filter { $0.value != plain } }
    }
    /// Le texte commencé survit à un arrêt de l'app. Sans le reste, une réponse à une seule personne partirait à tout le groupe, et sans ses fichiers.
    func keepReplies(from old: [String: Reply]) {
        guard !isClosed, !isRecallingReplies else { return }
        let aims = Aim.all(replies)
        if aims != Aim.all(old) { save { await $0.setState(aims, "replies") } }
        let files = replies.compactMapValues { $0.files.isEmpty ? nil : $0.files }
        if files.mapValues({ $0.map(\.id) }) != old.compactMapValues({ $0.files.isEmpty ? nil : $0.files.map(\.id) }) { save { await $0.setState(files, "replyFiles") } }
    }
    func recallReplies() async {
        let aims = await library.state([String: Aim].self, "replies") ?? [:], files = await library.state([String: [LocalFile]].self, "replyFiles") ?? [:]
        isRecallingReplies = true
        defer { isRecallingReplies = false }
        for key in Set(aims.keys).union(files.keys) where replies[key] == nil {
            var reply = Reply()
            if let aim = aims[key] { (reply.topic, reply.subject, reply.target, reply.toAll, reply.follow) = (aim.topic, aim.subject, aim.target, aim.toAll, aim.follow) }
            reply.files = files[key] ?? []
            replies[key] = reply
        }
    }
    public func replyText(_ key: String) -> String { preferences.unsent[key] ?? "" }
    /// Un texte est commencé, quel qu'il soit.
    public func hasReplyText(_ key: String) -> Bool { preferences.begun.contains(key) }
    public func setReplyText(_ text: String, _ key: String) { preferences.unsent[key] = text.isEmpty ? nil : text }

    /// Le sujet dans lequel la réponse partira ; `nil` pour un nouveau sujet.
    public func topic(_ key: String) -> ThreadSummary? {
        guard openKey == key, let threads = current?.threads else { return nil }
        // Dans le carnet, on écrit à la personne : un échange à plusieurs ne reçoit une réponse que si on le choisit.
        let last = isDirectory ? threads.last { Conversations.key(of: $0, mine: mine, grouping: .person) == key } : threads.last
        let reply = reply(key)
        if let target = reply.target { return threads.first { $0.id == target.threadId } ?? last }
        return switch reply.topic {
        case .new: nil
        case .latest: last
        case .thread(let id): threads.first { $0.id == id } ?? last
        }
    }

    /// Où partira la réponse, si ce n'est pas à l'adresse qu'on voit.
    public func detour(_ key: String) -> [Address] {
        guard let origin = reply(key).target ?? topic(key).flatMap({ $0.messages.last { !$0.has("DRAFT") } }).flatMap({ bodies[$0.id] }) else { return [] }
        return Replying.detour(origin, mine: mine)
    }

    /// Dans une discussion à plusieurs, la seule personne qui lira la réponse : le dernier message du sujet n'était qu'entre elle et moi.
    public func onlyReader(_ key: String) -> Address? {
        guard current?.kind == .group, reply(key).target == nil, let last = topic(key)?.messages.last(where: { !$0.has("DRAFT") }), let origin = bodies[last.id] else { return nil }
        let (to, cc) = Replying.recipients(origin, mine: mine)
        return to.count == 1 && cc.isEmpty ? to[0] : nil
    }

    public func canSend(_ key: String) -> Bool {
        guard !replyText(key).trimmed.isEmpty || !reply(key).files.isEmpty else { return false }
        return topic(key) != nil || !Conversations.fromKey(key).people.isEmpty || key == "self"
    }

    public func addFiles(_ files: [LocalFile], _ key: String) {
        guard let next = reply(key).files.adding(files) else { return show([LocalFile].tooBig, isError: true) }
        replies[key, default: Reply()].files = next
    }

    /// Envoyer peut aussi ranger la discussion ouverte : elle est dans Inbox, et on répond à ce qu'elle contient.
    public func canArchive(replying key: String) -> Bool {
        guard sorting == nil, openKey == key, !isElsewhere, topic(key) != nil else { return false }
        return isSettled(byReplyingTo: answered(key))
    }
    /// Ce que la vue montre de la discussion, et toujours le sujet auquel on répond : sous un libellé, il peut ne pas le porter.
    private func answered(_ key: String) -> [ThreadSummary] {
        guard let row = current, let topic = topic(key) else { return [] }
        let seen = scope(row)
        return seen.contains { $0.id == topic.id } ? seen : seen + [topic]
    }
    /// Il y a de quoi ranger, sans rien cocher en douce : répondre ne dit pas qu'une tâche revenue est faite. Une relance, elle, l'est dès qu'on écrit.
    func isSettled(byReplyingTo threads: [ThreadSummary]) -> Bool {
        let here = threads.filter(\.inInbox)
        return !here.isEmpty && ending(with: here).allSatisfy { $0.reminder?.unlessAnswered == true }
    }

    /// `archiving` : la discussion quitte Inbox avec la réponse, si elle y est. Pendant le tri, c'est toujours le cas.
    public func sendReply(_ key: String, archiving: Bool = false) async {
        // Ce qu'on avait sous les yeux en appuyant : lire le message d'origine peut prendre un instant.
        let ids = archiving && canArchive(replying: key) ? answered(key).map(\.id) : []
        guard canSend(key), let id = await launch(key, in: topic(key)) else { return }
        let threads = ids.compactMap { summaries[$0] }
        if sorting?.at == key { sortedReply(id, key) } else if isSettled(byReplyingTo: threads) { tidy(threads, after: id, key) }
    }
    /// La réponse est en route : la discussion quitte Inbox et la suivante arrive. « Annuler » rend les deux.
    func tidy(_ threads: [ThreadSummary], after pending: UUID, _ key: String, as move: Sorting.Move = .archive) {
        let ends = ending(with: threads.filter(\.inInbox)).count
        leave([key], as: move)
        let back = shelve(threads, with: pending), follow = followed(pending)
        show((isOffline ? "Ta réponse partira au retour du réseau" : follow.isEmpty ? "Réponse envoyée, discussion archivée" : "Envoyé et archivé") + checked(ends) + follow, seconds: max(6, Double(preferences.undoSeconds))) { [weak self] in
            guard let self else { return }
            if !recallToReply(pending) { tooLate(pending, back, "Ta réponse était déjà partie.", "La discussion est revenue dans Inbox.") }
            // Pendant le tri, c'est lui qui y ramène. Sauf si elle était déjà revenue, après un envoi raté.
            else if sorting == nil { open(key) } else { unsettle(key) }
        }
    }
    /// Le même geste, pour un message écrit dans sa fenêtre. S'il ne restait que cet e-mail à voir dans la discussion ouverte, on passe à la suivante.
    func tidy(_ thread: ThreadSummary, with pending: UUID) -> Pending.Tidied? {
        if let row = current, Set(scope(row).filter(\.inInbox).map(\.id)) == [thread.id] { leave([row.key]) }
        return shelve([thread], with: pending)
    }
    /// Range ce à quoi répond ce message, et le note avec lui : même si l'app s'arrête, un envoi raté remettra tout.
    func shelve(_ threads: [ThreadSummary], with pending: UUID) -> Pending.Tidied? {
        let here = threads.filter(\.inInbox), tidied = Pending.Tidied(messages: carrying(here, "INBOX"), unseen: unseen(archiving: here), threads: here.map(\.id), todos: ending(with: here).map(\.id))
        guard shelve(here) != nil else { return nil }
        if let at = outbox.firstIndex(where: { $0.id == pending }) {
            outbox[at].tidied = tidied
            if !isClosed { save { [mail = outbox[at]] in await $0.keep(mail, .offline) } }
        }
        return tidied
    }
    /// Remet ce que ce message avait rangé, une seule fois. Faux : il n'avait rien rangé, ou c'est déjà revenu.
    /// `noting` : il reste ici sans repartir, le disque doit donc l'apprendre aussi. En plein envoi, c'est `hold` qui l'écrit, s'il échoue.
    @discardableResult private func restore(_ id: UUID, noting: Bool = false) -> Bool {
        guard !isClosed, let at = outbox.firstIndex(where: { $0.id == id }), let tidied = outbox[at].tidied else { return false }
        outbox[at].tidied = nil
        untidied.insert(id)
        if noting { save { [mail = outbox[at]] in await $0.keep(mail, mail.status) } }
        putBack(tidied)
        return true
    }
    private func putBack(_ tidied: Pending.Tidied) {
        change(messages: tidied.messages, add: ["INBOX"])
        if let unseen = tidied.unseen, !unseen.isEmpty { change(messages: unseen, add: ["UNREAD"]) }
        // Inbox a pu se relire sans elles, ou l'app redémarrer : il faut aussi les y replacer.
        place(tidied.threads.compactMap { summaries[$0] })
        tidied.todos.forEach { edit($0) { $0.done = nil } }
    }
    /// « Annuler », trop tard pour le message : ce qu'il avait rangé revient quand même.
    func tooLate(_ id: UUID, _ tidied: Pending.Tidied?, _ gone: String, _ back: String) {
        // Repris entre-temps depuis sa bulle : tout est déjà revenu.
        guard !takenBack.contains(id) else { return show("Ton message est déjà revenu dans son champ.") }
        // Déjà revenu après un premier échec : depuis, la personne a pu le ranger elle-même.
        guard let tidied, !untidied.contains(id) else { return show(gone) }
        if !restore(id) { putBack(tidied) }
        show(gone + " " + back)
    }
    /// Ce qui est écrit pour cette discussion part dans ce sujet, ou dans un nouveau. Rend l'envoi, ou rien s'il n'a pas pu partir.
    func launch(_ key: String, in thread: ThreadSummary?) async -> UUID? {
        guard launching.insert(key).inserted else { return nil }
        defer { launching.remove(key) }
        var reply = reply(key)
        let text = replyText(key), before = replies[key] ?? Reply()
        var input = Outgoing()
        input.text = text.trimmed
        if let thread {
            let last = thread.messages.last { !$0.has("DRAFT") }
            var origin = reply.target ?? last.flatMap { bodies[$0.id] }
            if origin == nil, let last {
                do { origin = try await loader.messages([last.id], .action).first } catch { showError(error); return nil }
            }
            guard let origin else { show("Le message auquel tu réponds n’existe plus.", isError: true); return nil }
            bodies[origin.id] = origin
            (input.to, input.cc) = Replying.recipients(origin, mine: mine, all: reply.toAll)
            (input.replyToId, input.quote, input.signature) = (origin.id, true, preferences.signReplies)
            input.from = sender(of: origin.meta)
        } else {
            let people = identity?.people ?? Conversations.fromKey(key).people
            input.to = people.isEmpty ? [Address(name: me.name, email: me.email)] : people
            (input.subject, input.signature, input.from) = (reply.subject.trimmed, true, chosenSender)
        }
        // Le texte, ou à qui il va, a pu changer pendant la lecture du message d'origine.
        let now = replies[key] ?? Reply()
        guard replyText(key) == text, (now.topic, now.target?.id, now.toAll) == (before.topic, before.target?.id, before.toAll) else {
            show("Ta réponse a changé pendant l’envoi : elle n’est pas partie. Relis-la, puis envoie-la.", isError: true)
            return nil
        }
        // La cloche et les fichiers aussi.
        (reply.follow, reply.files) = (now.follow, now.files)
        replies[key] = nil
        setReplyText("", key)
        return enqueue(key, input, reply.files, reply: reply)
    }

    public func react(_ message: Message, _ emoji: String) {
        // Déjà la mienne, partie ou en route : la même ne part pas deux fois.
        guard let key = openKey, timeline.first(where: { $0.id == message.id })?.reactions.contains(where: { $0.emoji == emoji && $0.names.contains("Toi") }) != true else { return }
        var input = Outgoing()
        (input.to, input.cc) = Replying.recipients(message, mine: mine)
        (input.replyToId, input.reaction, input.from) = (message.id, emoji, sender(of: message.meta))
        enqueue(key, input)
    }

    /// Se désabonner par e-mail, quand la newsletter ne propose que ça.
    public nonisolated static func unsubscribing(_ mailto: String) -> Outgoing? {
        guard let parts = URLComponents(string: mailto) else { return nil }
        var input = Outgoing()
        input.to = [Address(email: parts.path.lowercased())]
        input.subject = String((parts.queryItems?.first { $0.name.lowercased() == "subject" }?.value ?? "unsubscribe").prefix(200))
        // Rien ne part qu'on n'ait pu lire en entier dans la question.
        input.text = String((parts.queryItems?.first { $0.name.lowercased() == "body" }?.value ?? "unsubscribe").prefix(300))
        return input
    }
    /// Une liste ne connaît que l'adresse qu'elle a inscrite : la demande part de celle-là.
    @discardableResult public func unsubscribe(mailto: String, from: String? = nil) async -> Bool {
        guard var input = Self.unsubscribing(mailto) else { return false }
        input.from = from
        do {
            _ = try await api.send(input, files: [])
            show("Demande de désabonnement envoyée")
            return true
        } catch { showError(error); return false }
    }

    /* --- Carnet d'adresses et fichiers --- */

    /// Les personnes déjà croisées dans la boîte, celles à qui j'écris d'abord.
    public var contacts: [Address] {
        var seen: [String: (address: Address, score: Int)] = [:]
        for message in summaries.values.lazy.flatMap(\.messages) {
            let written = mine.contains(message.from.email)
            for person in [message.from] + message.to + message.cc {
                if mine.contains(person.email) || (message.bulk && person.email == message.from.email) { continue }
                let known = seen[person.email] ?? (person, 0)
                seen[person.email] = (known.address.name.isEmpty ? person : known.address, known.score + (written ? 3 : 1))
            }
        }
        return seen.values.sorted { ($1.score, $0.address.email) < ($0.score, $1.address.email) }.map(\.address)
    }

    /// Un prénom ou un nom qui commence pareil passe avant une ressemblance au milieu de l'adresse.
    /// Ce que toutes les adresses partagent ne compte pas : « co » montrait tous les « .com », et « ma » tous les « gmail ».
    public static func suggest(_ contacts: [Address], _ typed: String, except: Set<String>) -> [Address] {
        let query = typed.trimmed.folded
        return contacts.enumerated().compactMap { at, person -> (Int, Int, Address)? in
            if except.contains(person.email) { return nil }
            let name = person.name.folded
            let starts = name.hasPrefix(query) || name.split(whereSeparator: { " -".contains($0) }).contains { $0.hasPrefix(query) }
            let parts = person.email.split(separator: "@", maxSplits: 1), house = parts.last ?? ""
            let words = ([house.startIndex] + house.indices.filter { ".-".contains(house[$0]) }.map(house.index(after:))).dropLast()
            let isInside = name.contains(query) || parts.first?.contains(query) == true || words.contains { house[$0...].hasPrefix(query) } || query.contains("@") && person.email.contains(query)
            let rank = query.isEmpty || starts ? 0 : person.email.hasPrefix(query) ? 1 : isInside ? 2 : 3
            return rank < 3 ? (rank, at, person) : nil
        }.sorted { ($0.0, $0.1) < ($1.0, $1.1) }.prefix(6).map(\.2)
    }

    /// `draft` : le brouillon qui porte ce fichier.
    public func content(_ file: Attachment, draft: String? = nil) async throws -> Data {
        if let known = files[file] { return known }
        var data: Data
        do { data = try await api.attachment(file) }
        catch let error as GmailError where error.status == 400 || error.status == 404 {
            // Gmail a changé l'identifiant de la pièce jointe : on relit le message pour la retrouver.
            var fresh = try await api.messages([file.messageId], priority: .action).first?.attachments.first { $0.stableKey == file.stableKey }
            // Récrit ailleurs, un brouillon change de message : ses fichiers y sont toujours.
            if fresh == nil, let draft { fresh = try await api.draft(draft).message.attachments.first { $0.name == file.name && $0.size == file.size } }
            guard let fresh else { throw error }
            data = try await api.attachment(fresh)
        }
        files[file] = data
        return data
    }

    /// Une image du texte d'un e-mail : ce Mac la garde, elle revient donc avec le message.
    public func picture(_ file: Attachment) async -> Data? {
        if let known = files[file] { return known }
        if let kept = await library.picture(file.stableKey) { files[file] = kept; return kept }
        guard let data = try? await content(file) else { return nil }
        if !isClosed { await library.keepPicture(data, file.stableKey) }
        return data
    }

    /* --- Fenêtres d'écriture --- */

    /// Prépare une fenêtre d'écriture et rend son identifiant. Sans `from`, il part de l'adresse par défaut.
    public func compose(to: [Address] = [], cc: [Address] = [], bcc: [Address] = [], from: String? = nil, forward: Message? = nil, subject: String = "", text: String = "") -> UUID {
        register(ComposeModel(self, to: to, cc: cc, bcc: bcc, from: from, subject: forward.map { "Tr: \(stripSubjectPrefix($0.subject))" } ?? subject, text: text, forward: forward))
    }
    public func compose(draft id: String) async -> UUID? {
        if let open = composer(of: id) { return claim(open) }
        if let item = kept(id) {
            while storing.contains(item.id) { try? await Task.sleep(for: .milliseconds(50)) }
            if let item = kept(id) { return leaveList(take(item), id) }
        }
        // Gmail vient de le recevoir : il s'y rouvre sous son nouveau nom.
        let id = storedAs[id] ?? id
        guard !id.hasPrefix(Unsaved.mark) else { await loadDrafts(); return nil }
        do {
            let draft = try await api.draft(id)
            // Ouvert ailleurs pendant la lecture : il n'y a qu'un texte.
            if let open = composer(of: id) { return claim(open) }
            let model = ComposeModel(self, draft: draft)
            composers[model.id] = model
            return leaveList(model, id)
        } catch {
            showError(error)
            await loadDrafts()
            return nil
        }
    }
    /// Il passe du volet à sa fenêtre, où qu'il en soit.
    private func claim(_ open: ComposeModel) -> UUID {
        open.stay()
        if openDraft?.model === open { return detachDraft() ?? open.id }
        open.isBesideList = false
        return open.id
    }
    /// Retrouve un brouillon : dans sa liste si elle est à l'écran, sinon dans une fenêtre.
    func find(draft row: String) {
        if isDraftList { return pickedDrafts = [storedAs[row] ?? row] }
        Task { if let window = await compose(draft: row) { onReopen?(window) } else { setView(Folder.draft.rawValue) } }
    }
    /// Choisi dans la liste mais ouvert dans sa fenêtre : le volet de droite le dit.
    private func leaveList(_ model: ComposeModel, _ id: String) -> UUID {
        if openDraft?.id == id { draftTask?.cancel(); openDraft?.state = .elsewhere(model) }
        return model.id
    }
    func register(_ model: ComposeModel) -> UUID {
        composers[model.id] = model
        return model.id
    }
    func plainSignature(from: String?) async -> String {
        if senders == nil { senders = try? await api.senders() }
        return Reader.plain(html: senders?.sending(from: from)?.signature ?? "")
    }
    /// D'où part une réponse à ce message : de mon adresse qui l'a reçu.
    public func sender(of message: MessageMeta) -> String? {
        Replying.sender(message, in: summaries[message.threadId]?.messages.filter { !$0.has("DRAFT") } ?? [], mine: mine)
    }
    /// D'où partira la réponse à ce sujet : c'est à son dernier message qu'elle répond.
    func sender(of thread: ThreadSummary?) -> String? { thread?.messages.last { !$0.has("DRAFT") }.flatMap(sender(of:)) }
    /// D'où partira ce qui s'écrit dans cette discussion : une réponse, ou un nouveau sujet.
    public func sender(_ key: String) -> String? { topic(key) == nil ? chosenSender : reply(key).target.map { sender(of: $0.meta) } ?? sender(of: topic(key)) }

    /// D'où partent les nouveaux messages. Sans choix, d'où Gmail écrit d'habitude.
    public var writesFrom: String {
        get { chosenSender ?? me.usual ?? me.email }
        set { preferences.senders[me.email] = newValue }
    }
    /// L'adresse choisie, tant qu'elle est encore à moi. `nil` : Gmail prend la sienne.
    var chosenSender: String? { preferences.senders[me.email].flatMap { mine.contains($0) ? $0 : nil } }
    /// Une adresse à annoncer : la principale va de soi. `nil` : Gmail prendra la sienne, qui peut être une autre.
    public func notable(_ sender: String?) -> String? {
        let from = sender ?? me.usual
        return from == me.email ? nil : from
    }
}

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
        for file in kept { out.append(LocalFile(name: file.name, mime: file.mime, data: try await box.content(file, draft: draftId))) }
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
            let pending = box.enqueue(onlyHidden ? "none" : key, input, all, window: true, follow: follow)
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
        Unsaved(id: id, input: input(), typed: [read(to, typedTo).rest, read(cc, typedCc).rest, read(bcc, typedBcc).rest], files: files, kept: kept, forward: forward, follow: follow)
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
            if isNew { box.show("Brouillon enregistré", action: "Supprimer") { [weak box] in box?.discardDraft(id) {} } } else { box.show("Brouillon enregistré") }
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
