import Foundation

/// Un rangement fait sur ce Mac que Gmail n'a pas encore confirmé.
///
/// Il est écrit sur le disque avant de partir : une coupure, une fermeture ou un redémarrage ne le perdent pas.
/// Le rejouer deux fois ne change rien, on peut donc toujours recommencer.
struct Deed: Codable, Equatable, Sendable {
    /// L'ordre dans lequel les rangements ont été faits. C'est aussi celui dans lequel ils partent.
    var n = 0
    /// Exactement les messages que la personne avait sous les yeux.
    var messages: [String]
    /// Des fils entiers : moins cher, mais seulement sur le moment. Plus tard, ils auront peut-être reçu une réponse
    /// que personne n'a vue, et qu'il ne faut surtout pas archiver avec le reste.
    var threads: [String] = []
    var add: [String] = []
    var remove: [String] = []
    /// La corbeille a sa propre commande chez Gmail.
    var move: GmailAPI.Move?
    var at = Date()

    init(messages: [String], threads: [String] = [], add: [String] = [], remove: [String] = []) { (self.messages, self.threads, self.add, self.remove) = (messages, threads, add, remove) }
    init(messages: [String], threads: [String] = [], _ move: GmailAPI.Move) {
        self.init(messages: messages, threads: threads, add: move == .trash ? ["TRASH"] : [], remove: move == .trash ? ["INBOX"] : ["TRASH"])
        self.move = move
    }

    /// Au-delà, on ne sait plus ce que le fil contient chez Gmail.
    var isLate: Bool { at.timeIntervalSinceNow < -10 }
    func patch(_ labels: [String]) -> [String] { (labels + add).unique.filter { !remove.contains($0) } }
    func changes(_ labels: [String]) -> Bool { Set(patch(labels)) != Set(labels) }

    /// Une coupure ou une panne passagère : on réessaiera. Tout le reste est un refus.
    static func willPass(_ error: any Error) -> Bool {
        guard let error = error as? GmailError else { return error is SignInError || error is CancellationError }
        return [0, 401, 429].contains(error.status) || error.status >= 500
    }
}

/* --- Sur le disque --- */

extension Library {
    func deeds() -> [Deed] {
        if let waiting { return waiting }
        let found = rows("SELECT json FROM deeds ORDER BY n") { Self.unpack(Deed.self, Self.data($0)) }
        waiting = found
        return found
    }
    func save(_ deed: Deed) {
        guard let json = Self.pack(deed) else { return }
        waiting = deeds() + [deed]
        write("INSERT OR REPLACE INTO deeds (n, json) VALUES (?, ?)", [[.whole(deed.n), .blob(json)]])
        relabel(deed.messages, deed)
    }
    /// Gmail a répondu. `threads` : ces fils tels que Gmail les connaît maintenant.
    func finish(_ deed: Deed, _ threads: [ThreadSummary], mine: Set<String>) {
        waiting = deeds().filter { $0.n != deed.n }
        write("DELETE FROM deeds WHERE n = ?", [[.whole(deed.n)]])
        if !threads.isEmpty { keep(threads, mine: mine) }
    }
    /// L'index cherche dans ce que la personne voit, pas dans ce que Gmail sait déjà.
    private func relabel(_ ids: [String], _ deed: Deed) {
        let rows = ids.compactMap { id -> [Value]? in
            guard let known = self.rows("SELECT labels FROM entries WHERE id = ?", [.text(id)], { Self.name($0) }).first else { return nil }
            return [.text(" " + deed.patch(known.split(separator: " ").map(String.init)).joined(separator: " ") + " "), .text(id)]
        }
        write("UPDATE entries SET labels = ? WHERE id = ?", rows)
    }
    func overlaid(_ thread: ThreadSummary) -> ThreadSummary {
        let deeds = deeds()
        guard !deeds.isEmpty else { return thread }
        var next = thread
        for i in next.messages.indices {
            for deed in deeds where deed.messages.contains(next.messages[i].id) { next.messages[i].labelIds = deed.patch(next.messages[i].labelIds) }
        }
        return next
    }

    /* --- Les e-mails qui attendent le réseau --- */

    func outbox() -> [Pending] { rows("SELECT data FROM outbox ORDER BY at") { Self.data($0).flatMap { try? PropertyListDecoder().decode(Pending.self, from: $0) } } }
    func keep(_ pending: Pending) {
        let encoder = PropertyListEncoder()
        // Les pièces jointes voyagent telles quelles, sans grossir.
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(pending) else { return }
        write("INSERT OR REPLACE INTO outbox (id, data, at) VALUES (?, ?, ?)", [[.text(pending.id.uuidString), .blob(data), .real(pending.createdAt.timeIntervalSince1970)]])
    }
    func forget(_ pending: UUID) { write("DELETE FROM outbox WHERE id = ?", [[.text(pending.uuidString)]]) }
}

/* --- Dans la boîte --- */

extension Mailbox {
    /// Change l'écran tout de suite, note le rangement sur le disque, puis l'envoie à Gmail.
    func perform(_ deed: Deed) {
        var deed = deed
        let ids = Set(deed.messages)
        var threads: Set<String> = []
        var known: Set<String> = [], moved: Set<String> = []
        for (id, thread) in summaries where thread.messages.contains(where: { ids.contains($0.id) }) {
            var next = thread
            for i in next.messages.indices where ids.contains(next.messages[i].id) {
                let labels = next.messages[i].labelIds
                known.insert(next.messages[i].id)
                guard deed.changes(labels) else { continue }
                moved.insert(next.messages[i].id)
                if truth[next.messages[i].id] == nil { truth[next.messages[i].id] = labels }
                next.messages[i].labelIds = deed.patch(labels)
            }
            adjustCounts(from: thread, to: next)
            summaries[id] = next
            threads.insert(id)
        }
        // Ce qui est déjà comme il faut n'a pas à repartir. Un message que Pli n'a pas lu peut être dans n'importe quel état.
        deed.messages = deed.messages.unique.filter { !known.contains($0) || moved.contains($0) }
        guard !deed.messages.isEmpty else { return }
        lastDeed = max(lastDeed + 1, Int(Date().timeIntervalSince1970 * 1000))
        deed.n = lastDeed
        deeds.append(deed)
        epoch += 1
        for id in threads { touched[id] = epoch }
        rebuild()
        let (saved, labels) = (deed, labels)
        saving = Task { [library, saving] in
            await saving?.value
            await library.save(saved)
            await library.setState(labels, "labels")
        }
        push()
    }

    /// Envoie ce qui attend, sans jamais doubler un rangement plus ancien : annuler une action ne doit pas dépasser l'action elle-même.
    func push() {
        let previous = lastWrite
        lastWrite = Task {
            await previous?.value
            await sendDeeds()
        }
    }

    private func sendDeeds() async {
        // Avant d'avoir vérifié à qui est cette boîte, rien ne part.
        while isConfirmed, !isClosed, let deed = deeds.first {
            // Jamais avant d'être sur le disque : sinon il y arriverait après coup, et repartirait au prochain lancement.
            await saving?.value
            do { try await send(deed) } catch {
                if Deed.willPass(error) {
                    // Gmail répond, mais bute toujours sur la même action : elle ne doit pas retenir les suivantes pour toujours.
                    let isStuck = (error as? GmailError).map { $0.status >= 500 } ?? false
                    stumbles = isStuck ? stumbles + 1 : 0
                    if stumbles < 5 { _ = note(error); return }
                }
                await settle(deed, refused: error)
                continue
            }
            await settle(deed, refused: nil)
        }
    }
    private func send(_ deed: Deed) async throws {
        let whole = deed.isLate ? [] : deed.threads
        if let move = deed.move {
            if whole.isEmpty { try await api.move(move, deed.messages, messages: true, skipsMissing: deed.isLate) } else { try await api.move(move, whole) }
        } else if whole.isEmpty { try await api.modify(messages: deed.messages, add: deed.add, remove: deed.remove) }
        else { try await api.modify(threads: whole, add: deed.add, remove: deed.remove) }
    }

    /// Gmail a accepté le rangement, ou l'a refusé : dans ce cas les messages reviennent là où ils étaient, sans défaire ce qui a suivi.
    private func settle(_ deed: Deed, refused error: (any Error)?) async {
        stumbles = 0
        deeds.removeAll { $0.n == deed.n }
        let ids = Set(deed.messages), still = Set(deeds.flatMap(\.messages))
        epoch += 1
        var real: [ThreadSummary] = []
        for (id, thread) in summaries where thread.messages.contains(where: { ids.contains($0.id) }) {
            touched[id] = epoch
            var (next, known) = (thread, thread)
            for i in next.messages.indices {
                let message = next.messages[i].id
                guard var labels = truth[message] else { continue }
                if ids.contains(message) {
                    if error == nil { labels = deed.patch(labels) }
                    truth[message] = still.contains(message) ? labels : nil
                    next.messages[i].labelIds = overlaid(message, labels)
                }
                known.messages[i].labelIds = labels
            }
            if error != nil { adjustCounts(from: thread, to: next) }
            summaries[id] = next
            real.append(known)
        }
        if let error { rebuild(); showError(error) } else { countWaiting() }
        await library.finish(deed, real, mine: mine)
        scheduleLabels()
    }

    /// Les libellés d'un message une fois tout ce qui attend appliqué.
    private func overlaid(_ message: String, _ labels: [String]) -> [String] {
        deeds.reduce(labels) { $1.messages.contains(message) ? $1.patch($0) : $0 }
    }
    /// Un résumé venu de Gmail ou du disque ignore ce qui attend encore de partir : on le lui ajoute.
    func dressed(_ thread: ThreadSummary) -> ThreadSummary {
        guard !deeds.isEmpty else { return thread }
        let waiting = Set(deeds.flatMap(\.messages))
        var next = thread
        for i in next.messages.indices where waiting.contains(next.messages[i].id) {
            truth[next.messages[i].id] = next.messages[i].labelIds
            next.messages[i].labelIds = overlaid(next.messages[i].id, next.messages[i].labelIds)
        }
        return next
    }

    /// Compte les échanges rangés ici et pas encore chez Gmail. Une action annulée entre-temps ne compte plus.
    func countWaiting() {
        var topics = Dictionary(deeds.flatMap(\.messages).map { ($0, $0) }, uniquingKeysWith: { a, _ in a })
        if !topics.isEmpty {
            for thread in summaries.values {
                for message in thread.messages { if let known = truth[message.id] { topics[message.id] = Set(known) == Set(message.labelIds) ? "" : thread.id } }
            }
        }
        let count = Set(topics.values).subtracting([""]).count
        if waitingCount != count { waitingCount = count }
    }

    /// Reprend ce qui attendait au dernier passage.
    func recallWaiting() async {
        let saved = await library.deeds()
        deeds = saved + deeds.filter { new in !saved.contains { $0.n == new.n } }
        lastDeed = max(lastDeed, saved.last?.n ?? 0)
        outbox = await library.outbox() + outbox
    }

    /* --- Le réseau --- */

    /// Gmail répond de nouveau, ou ne répond plus.
    func linkChanged(_ online: Bool) {
        guard !isClosed, isOffline == online else { return }
        isOffline = !online
        rebuild()
        guard online else { return }
        for key in lists.keys { lists[key]?.moreFailed = false }
        rebuild()
        resume()
        reloadFailed()
    }
    /// Fait partir tout ce qui attendait le réseau.
    func resume() {
        guard isConfirmed, !isClosed else { return }
        if !deeds.isEmpty { push() }
        for pending in outbox where pending.status == .offline { sendNow(pending.id) }
    }
}

/// Dit si la dernière demande à Gmail est passée. Une seule annonce par changement.
final class Link: @unchecked Sendable {
    private let lock = NSLock()
    private var online = true
    private var changed: (@MainActor (Bool) -> Void)?

    func listen(_ changed: @escaping @MainActor (Bool) -> Void) { lock.withLock { self.changed = changed } }
    func report(_ now: Bool) {
        let tell = lock.withLock { () -> (@MainActor (Bool) -> Void)? in
            guard now != online else { return nil }
            online = now
            return changed
        }
        if let tell { Task { @MainActor in tell(now) } }
    }
}

struct WatchedTransport: GmailTransport {
    let inner: any GmailTransport
    let link: Link
    var isDemo: Bool { inner.isDemo }
    var fallbackName: String { inner.fallbackName }
    func send(_ request: GmailRequest) async throws -> Data {
        do {
            let data = try await inner.send(request)
            link.report(true)
            return data
        } catch let error as GmailError {
            // Un refus est encore une réponse.
            link.report(error.status != 0)
            throw error
        }
    }
}
