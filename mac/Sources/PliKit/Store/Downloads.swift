import Foundation
import Network
import Observation

/// Jusqu'où remontent les messages gardés sur ce Mac sans qu'on ait à les ouvrir.
public enum Offline: String, CaseIterable, Identifiable, Sendable {
    case opened, month, quarter, year, all
    public var id: String { rawValue }
    public var title: String {
        switch self {
        case .opened: "Seulement ceux que j’ouvre"
        case .month: "1 mois"
        case .quarter: "3 mois"
        case .year: "1 an"
        case .all: "Tous les messages"
        }
    }
    /// Les messages plus récents que cette date sont gardés.
    func start(_ now: Date = Date()) -> Date {
        switch self {
        case .opened: .distantFuture
        case .month: now.addingTimeInterval(-31 * 86_400)
        case .quarter: now.addingTimeInterval(-92 * 86_400)
        case .year: now.addingTimeInterval(-366 * 86_400)
        case .all: Date(timeIntervalSince1970: 0)
        }
    }
}

/// Télécharge d'avance les messages récents, sans jamais passer devant ce que la personne demande.
///
/// À chaque lancement on compare la liste de Gmail à la copie locale : seul ce qui manque est lu,
/// du plus récent au plus ancien. Une interruption reprend donc là où elle s'était arrêtée.
@MainActor @Observable public final class Downloads {
    public enum State: Equatable, Sendable { case off, preparing, running, waiting, done }
    public private(set) var state = State.off
    /// Messages de la période déjà sur ce Mac, et leur nombre total.
    public private(set) var count = 0
    public private(set) var total = 0
    /// Place occupée par la copie locale, en octets.
    public private(set) var weight = 0

    @ObservationIgnored private let api: GmailAPI
    @ObservationIgnored private let library: Library
    @ObservationIgnored private let loader: Loader
    @ObservationIgnored private var period = Offline.opened
    @ObservationIgnored private var work: Task<Void, Never>?
    @ObservationIgnored private var arrivals: Task<Void, Never>?
    /// Arrivés pendant qu'on comparait : ils manquent à la liste de Gmail, pas à la boîte.
    @ObservationIgnored private var fresh: Set<String> = []
    @ObservationIgnored private let network = NWPathMonitor()

    init(_ loader: Loader) {
        (api, library, self.loader) = (loader.api, loader.library, loader)
        network.start(queue: .global(qos: .utility))
    }

    /// `first` : les fils déjà à l'écran, ceux qu'on a le plus de chances d'ouvrir.
    func start(_ period: Offline, first: [String] = []) {
        work?.cancel()
        self.period = period
        (count, total, fresh, state) = (0, 0, [], period == .opened ? .off : .preparing)
        work = Task(priority: .utility) { [weak self] in await self?.run(period, first) }
    }
    func stop() {
        work?.cancel()
        arrivals?.cancel()
        network.cancel()
    }

    private func run(_ period: Offline, _ first: [String]) async {
        let start = period.start()
        await library.trim(before: start)
        await library.fillIndex()
        weight = await library.weight()
        guard period != .opened else { return }
        for attempt in 0... {
            do {
                try await pass(since: start, first)
                state = .done
                weight = await library.weight()
                return
            } catch {
                // Hors ligne ou refus de Gmail : on reprendra, rien n'est perdu.
                guard !Task.isCancelled, !(error is CancellationError) else { return }
                state = .waiting
                try? await Task.sleep(for: .seconds(min(15 * pow(2, Double(attempt)), 600)))
                if Task.isCancelled { return }
            }
        }
    }

    private struct Step: Sendable {
        var thread: String
        var missing: [String]
        /// Messages du fil dans la période.
        var size: Int
        var trusted: Bool
    }

    private func pass(since start: Date, _ first: [String]) async throws {
        try await waitForNetwork()
        let began = Date()
        let after = Int(start.timeIntervalSince1970)
        let index = try await api.index((after > 0 ? "after:\(after) " : "") + "-in:draft -in:chats", priority: .download)
        let (have, trusted) = (await library.ids(of: .messages), await library.trusted())
        try Task.checkCancellation()
        var members: [String: [String]] = [:]
        for ref in index { members[ref.thread, default: []].append(ref.id) }
        let steps = (first + index.map(\.thread)).unique.compactMap { thread -> Step? in
            guard let ids = members[thread] else { return nil }
            let step = Step(thread: thread, missing: ids.filter { !have.contains($0) }, size: ids.count, trusted: trusted.contains(thread))
            return step.missing.isEmpty && step.trusted ? nil : step
        }
        total = index.count
        count = total - steps.reduce(0) { $0 + $1.missing.count }
        state = .running
        for from in stride(from: 0, to: steps.count, by: 6) {
            try await waitForNetwork()
            let batch = Array(steps[from..<min(from + 6, steps.count)])
            for read in try await pool(batch, 3, { [self] in try await fetch($0) }) { await keep(read, since: start) }
            try Task.checkCancellation()
            count += batch.reduce(0) { $0 + $1.missing.count }
            if from % 60 == 0 { weight = await library.weight() }
        }
        await library.sweep(keeping: Set(index.map(\.id)).union(fresh), since: start, readBefore: began)
    }

    private struct Read: Sendable { var messages: [Message] = []; var summary: ThreadSummary?; var isGuess = false }

    /// Le chemin le moins cher pour chaque fil : lire deux messages coûte autant que le fil entier.
    nonisolated private func fetch(_ step: Step) async throws -> Read {
        do {
            if step.missing.isEmpty { return Read(summary: try await api.summaries([step.thread], priority: .download).first) }
            // Le début d'un fil encore vivant peut dater d'avant la période : il vient avec.
            var missing = step.missing
            if step.trusted, let known = await library.take(ThreadSummary.self, from: .summaries, [step.thread])[step.thread] {
                let ids = known.messages.filter { isShown($0, in: "ALL") }.map(\.id)
                let have = await library.take(Message.self, from: .messages, ids)
                missing = (missing + ids.filter { have[$0] == nil }).unique
            }
            if missing.count == 1 {
                let messages = try await api.messages(missing, priority: .download)
                if step.trusted { return Read(messages: messages) }
                if step.size > 1 { return Read(messages: messages, summary: try await api.summaries([step.thread], priority: .download).first) }
                guard let only = messages.first else { return Read() }
                // Un premier message sans suite résume son fil à lui seul. Sans numéro de version, Gmail le confirmera à la première occasion.
                if only.inReplyTo.isEmpty { return Read(messages: messages, summary: ThreadSummary(id: step.thread, historyId: nil, messages: [only.meta]), isGuess: true) }
            }
            let whole = try await api.whole(step.thread, priority: .download)
            return Read(messages: whole.messages, summary: whole.summary)
        } catch let error as GmailError where error.status == 404 { return Read() } // Supprimé entre-temps.
    }
    private func keep(_ read: Read, since start: Date) async {
        // Ce qui date d'avant la période reste comme si on l'avait ouvert.
        let messages = read.messages.filter { !$0.has("DRAFT") }
        await library.keep(messages.filter { $0.date >= start }, ahead: true)
        await library.keep(messages.filter { $0.date < start })
        if let summary = read.summary, !summary.messages.isEmpty { await library.keep([summary], mine: loader.mine, ifMissing: read.isGuess) }
    }

    /// Un message vient d'arriver : il est déjà là quand on clique dessus.
    func arrived(_ threads: [ThreadSummary]) {
        guard period != .opened else { return }
        let (start, before) = (period.start(), arrivals)
        arrivals = Task(priority: .utility) { [weak self] in
            await before?.value
            for thread in threads {
                guard let self, !Task.isCancelled else { return }
                let ids = thread.messages.filter { $0.date >= start && isShown($0, in: "ALL") }.map(\.id)
                fresh.formUnion(ids)
                let have = await library.take(Message.self, from: .messages, ids)
                let missing = ids.filter { have[$0] == nil }
                guard !missing.isEmpty else { continue }
                let read = missing.count > 1 ? try? await api.whole(thread.id, priority: .background).messages : try? await api.messages(missing, priority: .background)
                await library.keep((read ?? []).filter { missing.contains($0.id) }, ahead: true)
            }
        }
    }

    /// Un partage de connexion se paie souvent au volume : on attend un vrai réseau.
    var isMetered: Bool { !api.transport.isDemo && (network.currentPath.isExpensive || network.currentPath.isConstrained) }
    private func waitForNetwork() async throws {
        while isMetered {
            state = .waiting
            try await Task.sleep(for: .seconds(20))
        }
        if state == .waiting { state = total > 0 ? .running : .preparing }
    }
}
