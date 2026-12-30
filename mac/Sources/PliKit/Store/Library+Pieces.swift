import Foundation
import SQLite3

/// Les fichiers de chaque message, déjà triés : la liste d'une discussion s'affiche sans relire ses e-mails. Une ligne par message lu, même sans fichier.
extension Library {
    static func openPieces(_ db: OpaquePointer?) {
        run(db, "CREATE TABLE IF NOT EXISTS pieces (message TEXT PRIMARY KEY, rules INTEGER NOT NULL, json BLOB NOT NULL) WITHOUT ROWID")
    }

    private struct Kept: Codable { var list: [Piece] }

    func keep(_ pieces: [(message: String, list: [Piece])]) {
        write("INSERT OR REPLACE INTO pieces (message, rules, json) VALUES (?, ?, ?)", pieces.compactMap { message, list in
            Self.pack(Kept(list: list)).map { [.text(message), .whole(Reader.pieceRules), .blob($0)] }
        })
    }

    /// Les fichiers de ces messages. Un message que ce Mac n'a pas lu manque à la réponse.
    nonisolated func pieces(_ messages: [String]) async -> [String: [Piece]] {
        var found = await sorted(messages)
        // Reçus avant que Pli sache trier : on les relit une fois, par petits lots pour ne rien bloquer.
        let rest = messages.filter { found[$0] == nil }
        for from in stride(from: 0, to: rest.count, by: 40) {
            if Task.isCancelled { break }
            let read = await take(Message.self, from: .messages, Array(rest[from..<min(from + 40, rest.count)]))
            let fresh = read.values.map { (message: $0.id, list: Reader.pieces($0)) }
            await keep(fresh)
            for (message, list) in fresh { found[message] = list }
        }
        return found
    }
    private func sorted(_ messages: [String]) -> [String: [Piece]] {
        var found: [String: [Piece]] = [:]
        // SQLite limite le nombre de valeurs d'une demande.
        for from in stride(from: 0, to: messages.count, by: 500) {
            let batch = messages[from..<min(from + 500, messages.count)]
            let marks = Array(repeating: "?", count: batch.count).joined(separator: ",")
            for (message, list) in rows("SELECT message, json FROM pieces WHERE rules = \(Reader.pieceRules) AND message IN (\(marks))", batch.map { .text($0) }, { row -> (String, [Piece])? in
                guard let message = Self.name(row, 0), let kept = Self.unpack(Kept.self, Self.data(row, 1)) else { return nil }
                return (message, kept.list)
            }) { found[message] = list }
        }
        return found
    }

    /// Les fichiers partent avec leur message.
    func dropPieces() { write("DELETE FROM pieces WHERE message NOT IN (SELECT id FROM messages)", [[]]) }
}
