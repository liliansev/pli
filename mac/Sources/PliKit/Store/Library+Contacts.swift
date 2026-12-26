import Foundation
import SQLite3

/// Le carnet : qui apparaît dans quel échange. Il survit aux e-mails qui quittent ce Mac, et se vide avec lui.
extension Library {
    static func openContacts(_ db: OpaquePointer?) {
        // Une ligne sans adresse par échange : elle dit qu'on l'a déjà regardé.
        run(db, """
            CREATE TABLE IF NOT EXISTS faces (thread TEXT NOT NULL, email TEXT NOT NULL, name TEXT NOT NULL, date REAL NOT NULL, tie INTEGER NOT NULL,
            PRIMARY KEY (thread, email)) WITHOUT ROWID
            """)
        run(db, "CREATE INDEX IF NOT EXISTS met ON faces (email, date)")
    }

    /// `isGuess` : l'échange est peut-être incomplet, il ne remplace pas ce qu'on sait.
    func note(_ threads: [ThreadSummary], mine: Set<String>, isGuess: Bool = false) {
        guard !threads.isEmpty else { return }
        let how = isGuess ? "IGNORE" : "REPLACE"
        together { run in
            for thread in threads {
                let id = Value.text(thread.id)
                if !isGuess { run("DELETE FROM faces WHERE thread = ?", [id]) }
                run("INSERT OR \(how) INTO faces (thread, email, name, date, tie) VALUES (?, '', '', 0, 0)", [id])
                for face in Contacts.faces(of: thread, mine: mine) {
                    run("INSERT OR \(how) INTO faces (thread, email, name, date, tie) VALUES (?, ?, ?, ?, ?)",
                        [id, .text(face.person.email), .text(face.person.name), .real(face.date.timeIntervalSince1970), .whole(face.tie.rawValue)])
                }
            }
        }
    }

    /// Tous les expéditeurs et destinataires connus. À l'app d'écarter ceux qui ne sont pas des contacts.
    func contacts() -> [Contact] {
        rows("""
            SELECT email, MAX(date), COUNT(*), MAX(tie),
            (SELECT name FROM faces f WHERE f.email = faces.email AND name != '' ORDER BY tie = \(Contacts.Tie.author.rawValue) DESC, date DESC LIMIT 1)
            FROM faces WHERE email != '' GROUP BY email
            """) { row in
            guard let email = Self.name(row, 0) else { return nil }
            return Contact(address: Address(name: Self.name(row, 4) ?? "", email: email), last: Date(timeIntervalSince1970: sqlite3_column_double(row, 1)),
                           topics: Int(sqlite3_column_int64(row, 2)), isReal: Int(sqlite3_column_int64(row, 3)) > Contacts.Tie.automatic.rawValue)
        }
    }

    /// Les adresses de celles et ceux qui m'ont écrit eux-mêmes, ou à qui j'ai écrit.
    func acquaintances() -> Set<String> {
        Set(rows("SELECT DISTINCT email FROM faces WHERE tie > \(Contacts.Tie.automatic.rawValue)") { Self.name($0, 0) })
    }

    /// Tous nos échanges connus de ce Mac, même à plusieurs, du plus récent au plus ancien.
    func exchanges(with email: String, most: Int = 600) -> (threads: [ThreadSummary], doubtful: [String]) {
        let hits = search([.words(email, [.sender, .recipients, .copies], whole: true)], most: most) ?? []
        let ids = hits.map(\.thread).unique
        let found = take(ThreadSummary.self, from: .summaries, ids)
        // L'index cherche des mots : « lea@b.example » trouve aussi « marie.lea@b.example ».
        let threads = ids.compactMap { found[$0] }.filter { Conversations.involves($0, email) }
        let unsure = Set(hits.filter { !$0.isTrusted }.map(\.thread))
        return (threads, threads.map(\.id).filter(unsure.contains))
    }

    /// Regarde les échanges que ce Mac gardait déjà. Par petits lots : rien d'autre n'attend.
    nonisolated func fillContacts(mine: Set<String>) async {
        while !Task.isCancelled {
            let batch = await strangers()
            if batch.isEmpty { return }
            let threads = batch.compactMap { Self.unpack(ThreadSummary.self, $0.data) }
            await note(threads, mine: mine)
            // Un résumé illisible ne doit pas revenir sans fin.
            let read = Set(threads.map(\.id))
            await skip(batch.map(\.id).filter { !read.contains($0) })
        }
    }
    private func strangers() -> [(id: String, data: Data)] {
        rows("SELECT id, json FROM summaries WHERE id NOT IN (SELECT thread FROM faces) LIMIT 200") { row in
            guard let id = Self.name(row, 0), let data = Self.data(row, 1) else { return nil }
            return (id, data)
        }
    }
    private func skip(_ ids: [String]) { write("INSERT OR IGNORE INTO faces (thread, email, name, date, tie) VALUES (?, '', '', 0, 0)", ids.map { [.text($0)] }) }

    func forgetFaces(of threads: [String]) { write("DELETE FROM faces WHERE thread = ?", threads.map { [.text($0)] }) }
    /// Mes adresses ont changé : on ne sait plus qui est moi et qui ne l'est pas.
    func forgetFaces() {
        Self.run(db, "DELETE FROM faces")
        Self.run(db, "DELETE FROM state WHERE id = 'contacts'")
    }
}
