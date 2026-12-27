import Foundation

/// La courbe de l'accueil. Gmail ne dit pas quand un mail a été traité, mais il sait lesquels attendent encore.
extension Mailbox {
    /// Ce que ce Mac savait déjà : la courbe s'affiche sans attendre.
    func recallFlow() async {
        if flow == Flow(), let known = await library.state(Flow.self, "flow"), flow == Flow() { flow = known }
    }
    /// Compte ce qui a pu changer depuis la dernière fois. Un mois terminé ne se recompte pas.
    public func countFlow() async {
        guard preferences.countsWeek, showsHome, isConfirmed, !isClosed, !isCounting, !hasSampleFlow else { return }
        isCounting = true
        defer { isCounting = false }
        await recallFlow()
        let now = clock(), late = Flow.Step.allCases.flatMap { Flow.spans($0, now) }.filter { flow.isStale($0, now) }
        guard !late.isEmpty else { return }
        do {
            _ = try await pool(late, 4) { span in try await self.count(span, now) }
            isFlowCut = false
        } catch { isFlowCut = !(error is CancellationError) }
        guard !isClosed else { return }
        flow.forget(before: now)
        // Même coupé en route, ce qui est compté reste compté.
        let done = flow
        save { await $0.setState(done, "flow") }
    }
    private func count(_ span: Flow.Span, _ now: Date) async throws {
        let dates = "after:\(Int(span.start.timeIntervalSince1970)) before:\(Int(span.end.timeIntervalSince1970))"
        // La corbeille compte : un mail effacé a été reçu, et traité.
        let received = flow.isFinal(span) ? nil : try await api.count("-in:sent -in:draft -in:chats -in:spam \(dates)", everywhere: true, priority: .background)
        let waiting = received == 0 ? 0 : try await api.count("in:inbox is:unread -in:sent \(dates)", priority: .background)
        if !isClosed { flow.learn(span, received: received, waiting: waiting, now) }
    }
}
