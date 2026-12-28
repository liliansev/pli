import Foundation
import SQLite3

/// Le carnet : qui apparaît dans quel échange. Il survit aux e-mails qui quittent ce Mac, et se vide avec lui.
extension Library {
    static func openContacts(_ db: OpaquePointer?) {
        // Une ligne sans adresse par échange : elle dit qu'on l'a déjà regardé.
        run(db, """
            CREATE TABLE IF NOT EXISTS faces (thread TEXT NOT NULL, email TEXT NOT NULL, name TEXT NOT NULL, date REAL NOT NULL, tie INTEGER NOT NULL,
            mails INTEGER NOT NULL DEFAULT -1, PRIMARY KEY (thread, email)) WITHOUT ROWID
            """)
        // Un carnet d'avant ce compte : -1 vaut un e-mail, le temps de relire l'échange.
        if !run(db, "SELECT mails FROM faces LIMIT 0") { run(db, "ALTER TABLE faces ADD COLUMN mails INTEGER NOT NULL DEFAULT -1") }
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
                run("INSERT OR \(how) INTO faces (thread, email, name, date, tie, mails) VALUES (?, '', '', 0, 0, 0)", [id])
                for face in Contacts.faces(of: thread, mine: mine) {
                    run("INSERT OR \(how) INTO faces (thread, email, name, date, tie, mails) VALUES (?, ?, ?, ?, ?, ?)",
                        [id, .text(face.person.email), .text(face.person.name), .real(face.date.timeIntervalSince1970), .whole(face.tie.rawValue), .whole(face.mails)])
                }
            }
        }
    }

    struct Unread: Equatable, Sendable {
        var id: String
        var thread: String
        var sender: String
        var date: Date
    }
    /// Les e-mails reçus et pas encore lus, du plus récent au plus ancien. L'index suit chaque geste sans attendre Gmail.
    func unread() -> [Unread] {
        rows("SELECT e.id, e.thread, w.sender, e.date FROM entries e JOIN words w ON w.rowid = e.n WHERE instr(e.labels, ' UNREAD ') > 0 AND \(Self.shown) ORDER BY e.date DESC") { row in
            // « Léa Martin lea@studio.example » : l'adresse vient après la dernière espace.
            guard let id = Self.name(row, 0), let thread = Self.name(row, 1), let sender = Self.name(row, 2)?.split(separator: " ").last else { return nil }
            return Unread(id: id, thread: thread, sender: String(sender), date: Date(timeIntervalSince1970: sqlite3_column_double(row, 3)))
        }
    }

    /// Les sujets archivés dont un e-mail n'a jamais été lu.
    func unreadArchives() -> Set<String> {
        Set(rows("SELECT DISTINCT e.thread FROM entries e WHERE instr(e.labels, ' UNREAD ') > 0 AND instr(e.labels, ' INBOX ') = 0 AND \(Self.shown)") { Self.name($0) })
    }

    /// Tous les expéditeurs et destinataires connus. À l'app d'écarter ceux qui ne sont pas des contacts.
    func contacts() -> [Contact] {
        let unread = Dictionary(grouping: unread(), by: \.sender)
        var list = people()
        for i in list.indices {
            guard let mails = unread[list[i].address.email], let last = mails.first else { continue }
            list[i].unread = mails.count
            guard list[i].topics > Mailbox.pageOfThreads else { continue }
            let newer = rows("SELECT COUNT(*) FROM faces WHERE email = ? AND date > ?", [.text(last.sender), .real(last.date.timeIntervalSince1970)]) { Int(sqlite3_column_int64($0, 0)) }.first ?? 0
            if newer >= Mailbox.pageOfThreads { list[i].buried = last.id }
        }
        return list
    }
    private func people() -> [Contact] {
        rows("""
            SELECT email, MAX(date), COUNT(*), MAX(tie),
            (SELECT name FROM faces f WHERE f.email = faces.email AND name != '' ORDER BY tie = \(Contacts.Tie.author.rawValue) DESC, date DESC LIMIT 1),
            SUM(CASE WHEN tie > \(Contacts.Tie.automatic.rawValue) THEN ABS(mails) ELSE 0 END)
            FROM faces WHERE email != '' GROUP BY email
            """) { row in
            guard let email = Self.name(row, 0) else { return nil }
            return Contact(address: Address(name: Self.name(row, 4) ?? "", email: email), last: Date(timeIntervalSince1970: sqlite3_column_double(row, 1)),
                           topics: Int(sqlite3_column_int64(row, 2)), mails: Int(sqlite3_column_int64(row, 5)), isReal: Int(sqlite3_column_int64(row, 3)) > Contacts.Tie.automatic.rawValue)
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

    /// Regarde les échanges que ce Mac gardait déjà, et ceux dont on n'a pas compté les e-mails. Par petits lots : rien d'autre n'attend.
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
        rows("SELECT id, json FROM summaries WHERE NOT EXISTS (SELECT 1 FROM faces WHERE thread = summaries.id AND email = '' AND mails = 0) LIMIT 200") { row in
            guard let id = Self.name(row, 0), let data = Self.data(row, 1) else { return nil }
            return (id, data)
        }
    }
    private func skip(_ ids: [String]) { write("INSERT OR REPLACE INTO faces (thread, email, name, date, tie, mails) VALUES (?, '', '', 0, 0, 0)", ids.map { [.text($0)] }) }

    func forgetFaces(of threads: [String]) { write("DELETE FROM faces WHERE thread = ?", threads.map { [.text($0)] }) }
    /// Mes adresses ont changé : on ne sait plus qui est moi et qui ne l'est pas.
    func forgetFaces() {
        Self.run(db, "DELETE FROM faces")
        Self.run(db, "DELETE FROM state WHERE id = 'contacts'")
    }
}
