import Foundation

/// Le trombone d'une ligne. Le résumé d'un message ne dit pas s'il porte un fichier : Gmail le sait, et le dit pour toute Inbox en une demande.
extension Mailbox {
    /// À redemander quand la liste change. Deux demandes ne se suivent pas de trop près.
    public func lookFiles() async {
        guard isConfirmed, !isClosed, !isOffline, clock().timeIntervalSince(enclosedAt) > 15 else { return }
        enclosedAt = clock()
        do {
            var found: Set<String> = []
            for query in preferences.ignoresInvitations ? Criteria.documents : ["has:attachment"] {
                found.formUnion(try await api.index("in:inbox \(query)", priority: .background).map(\.thread))
            }
            if !isClosed, found != enclosed { enclosed = found }
        } catch { enclosedAt = .distantPast }
    }
    public func hasFiles(_ row: Conversation) -> Bool { row.threads.contains { enclosed.contains($0.id) } }
}
