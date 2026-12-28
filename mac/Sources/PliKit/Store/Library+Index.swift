import Foundation
import SQLite3

/// L'index de recherche : de quoi répondre sans Gmail, sur tout ce que ce Mac a déjà reçu.
///
/// `entries` dit de quel message il s'agit, `words` contient ses mots, sans accents ni majuscules.
/// Un message dont on n'a que le résumé se trouve par son expéditeur, son objet et ses premiers mots.
extension Library {
    /// Ce qu'on sait d'un message : rien encore, son résumé, ou tout son texte.
    private enum Known: Int { case nothing, summary, everything }

    static func openIndex(_ db: OpaquePointer?) {
        run(db, """
            CREATE TABLE IF NOT EXISTS entries (n INTEGER PRIMARY KEY, id TEXT NOT NULL UNIQUE, thread TEXT NOT NULL, date REAL NOT NULL,
            labels TEXT NOT NULL, known INTEGER NOT NULL DEFAULT 0, files INTEGER, size INTEGER)
            """)
        run(db, "CREATE INDEX IF NOT EXISTS topics ON entries (thread)")
        run(db, "CREATE INDEX IF NOT EXISTS recent ON entries (date)")
        // Peu de messages sont non lus, et le carnet les compte souvent.
        run(db, "CREATE INDEX IF NOT EXISTS unread ON entries (date) WHERE instr(labels, ' UNREAD ') > 0")
        run(db, "CREATE VIRTUAL TABLE IF NOT EXISTS words USING fts5(sender, recipients, copies, subject, body, files, tokenize = 'unicode61 remove_diacritics 2', prefix = '2 3')")
    }

    /* --- Remplir --- */

    private static func people(_ list: [Address]) -> Value { .text(list.map { "\($0.name) \($0.email)" }.joined(separator: "\n")) }
    /// Des espaces autour de chaque libellé : « Label_1 » ne doit pas trouver « Label_12 ».
    private static func labels(_ ids: [String]) -> Value { .text(" " + ids.joined(separator: " ") + " ") }

    /// Les résumés disent qui, quand, et avec quels libellés. `isGuess` : il en manque peut-être un bout.
    func index(_ threads: [ThreadSummary], isGuess: Bool = false) {
        let threads = threads.map(overlaid)
        // Une devinette ne remplace jamais ce qu'on sait.
        let known = isGuess ? "NOTHING" : "UPDATE SET labels = excluded.labels"
        together { run in
            for thread in threads {
                for message in thread.messages where !message.has("DRAFT") {
                    let id = Value.text(message.id)
                    run("INSERT INTO entries (id, thread, date, labels) VALUES (?, ?, ?, ?) ON CONFLICT (id) DO \(known)",
                        [id, .text(thread.id), .real(message.date.timeIntervalSince1970), Self.labels(message.labelIds)])
                    run("INSERT INTO words (rowid, sender, recipients, copies, subject, body, files) SELECT n, ?2, ?3, ?4, ?5, ?6, '' FROM entries WHERE id = ?1 AND known = 0",
                        [id, Self.people([message.from]), Self.people(message.to), Self.people(message.cc), .text(message.subject), .text(message.snippet)])
                    run("UPDATE entries SET known = 1 WHERE id = ? AND known = 0", [id])
                }
            }
        }
        guard !isGuess else { return }
        // Un message effacé dans Gmail ne se retrouve plus.
        for thread in threads {
            let live = Set(thread.messages.map(\.id))
            unindex(rows("SELECT id FROM entries WHERE thread = ?", [.text(thread.id)]) { Self.name($0) }.filter { !live.contains($0) })
        }
    }

    /// Le texte entier d'un message remplace son résumé. Un message reçu ne change plus : une seule fois suffit.
    func index(_ messages: [Message], _ texts: [String]) {
        together { run in
            for (message, text) in zip(messages, texts) where !message.has("DRAFT") {
                let id = Value.text(message.id)
                let files = message.attachments.filter { !$0.inline }
                // Gmail compte la taille de l'e-mail tel qu'il voyage : un fichier y pèse un tiers de plus.
                let size = message.text.utf8.count + message.html.utf8.count + message.attachments.reduce(0) { $0 + $1.size } * 4 / 3
                run("INSERT INTO entries (id, thread, date, labels) VALUES (?, ?, ?, ?) ON CONFLICT (id) DO NOTHING",
                    [id, .text(message.threadId), .real(message.date.timeIntervalSince1970), Self.labels(message.labelIds)])
                run("DELETE FROM words WHERE rowid = (SELECT n FROM entries WHERE id = ? AND known = 1)", [id])
                run("INSERT INTO words (rowid, sender, recipients, copies, subject, body, files) SELECT n, ?2, ?3, ?4, ?5, ?6, ?7 FROM entries WHERE id = ?1 AND known < 2",
                    [id, Self.people([message.from]), Self.people(message.to), Self.people(message.cc + message.bcc), .text(message.subject), .text(text), .text(files.map(\.name).joined(separator: "\n"))])
                run("UPDATE entries SET known = 2, files = ?2, size = ?3 WHERE id = ?1 AND known < 2", [id, .whole(files.count), .whole(size)])
            }
        }
    }

    func unindex(_ ids: [String]) {
        guard !ids.isEmpty else { return }
        together { run in
            for id in ids {
                run("DELETE FROM words WHERE rowid = (SELECT n FROM entries WHERE id = ?)", [.text(id)])
                run("DELETE FROM entries WHERE id = ?", [.text(id)])
            }
        }
    }

    /// Ce qui a quitté ce Mac quitte aussi l'index. Le résumé, s'il reste, y revient avec `fillIndex`.
    func trimIndex() {
        let gone = rows("""
            SELECT id FROM entries WHERE thread IN (SELECT thread FROM entries WHERE known = 2 AND id NOT IN (SELECT id FROM messages))
            OR (known < 2 AND thread NOT IN (SELECT id FROM summaries))
            """) { Self.name($0) }
        unindex(gone)
        // Les mots effacés restent dans l'index jusqu'à ce qu'on le resserre.
        if !gone.isEmpty { Self.run(db, "INSERT INTO words (words) VALUES ('optimize')") }
    }

    /// Indexe ce que ce Mac gardait déjà avant de savoir chercher. Par petits lots : rien d'autre n'attend.
    func fillIndex() async {
        let before = filling
        let task = Task(priority: .utility) { await before?.value; await fill() }
        filling = task
        await task.value
    }
    nonisolated private func fill() async {
        var at = 0
        while !Task.isCancelled {
            let batch = await missingSummaries(after: at)
            guard let last = batch.last else { break }
            at = last.row
            await index(batch.compactMap { Self.unpack(ThreadSummary.self, $0.data) }, isGuess: true)
        }
        var before = Int.max
        while !Task.isCancelled {
            let batch = await missingMessages(before: before)
            guard let last = batch.last else { break }
            before = last.row
            let messages = batch.compactMap { Self.unpack(Message.self, $0.data) }
            await index(messages, messages.map { Reader.searchable($0, fresh: true) })
        }
    }
    private func missingSummaries(after row: Int) -> [(row: Int, data: Data)] {
        rows("SELECT rowid, json FROM summaries WHERE rowid > ? AND id NOT IN (SELECT thread FROM entries) ORDER BY rowid LIMIT 100", [.whole(row)]) { found in
            Self.data(found, 1).map { (Int(sqlite3_column_int64(found, 0)), $0) }
        }
    }
    private func missingMessages(before row: Int) -> [(row: Int, data: Data)] {
        rows("SELECT rowid, json FROM messages WHERE rowid < ? AND id NOT IN (SELECT id FROM entries WHERE known = 2) ORDER BY rowid DESC LIMIT 40", [.whole(row)]) { found in
            Self.data(found, 1).map { (Int(sqlite3_column_int64(found, 0)), $0) }
        }
    }

    /* --- Chercher --- */

    struct Hit: Equatable, Sendable {
        var id: String
        var thread: String
        var date: Date
        /// Faux : le fil a changé pendant que Pli était fermé, il n'existe peut-être plus.
        var isTrusted: Bool
    }

    /// Les messages les plus récents d'abord. Le premier critère désigne les messages, les suivants tout leur fil : un non lu et une pièce jointe
    /// peuvent être deux messages du même échange. `nil` si ce Mac ne sait pas chercher.
    func search(_ all: [Query], none: [Query] = [], older date: Date? = nil, most: Int) -> [Hit]? {
        guard let first = all.first else { return nil }
        var values: [Value] = []
        var parts = [Self.clause(first, &values)]
        for query in all.dropFirst() { parts.append("e.thread IN (SELECT e.thread FROM entries e WHERE \(Self.clause(query, &values)) AND \(Self.shown))") }
        for query in none { parts.append("e.thread NOT IN (SELECT e.thread FROM entries e WHERE \(Self.clause(query, &values)) AND \(Self.shown))") }
        parts.append(all.contains(where: \.looksElsewhere) ? "instr(e.labels, ' DRAFT ') = 0" : Self.shown)
        if let date, date != .distantFuture { parts.append("e.date < ?"); values.append(.real(date.timeIntervalSince1970)) }
        values.append(.whole(most))
        return found("SELECT e.id, e.thread, e.date, (SELECT who IS NOT NULL FROM summaries WHERE id = e.thread) FROM entries e WHERE \(parts.joined(separator: " AND ")) ORDER BY e.date DESC LIMIT ?", values) { row in
            guard let id = Self.name(row, 0), let thread = Self.name(row, 1) else { return nil }
            return Hit(id: id, thread: thread, date: Date(timeIntervalSince1970: sqlite3_column_double(row, 2)), isTrusted: sqlite3_column_int(row, 3) == 1)
        }
    }

    static let shown = "instr(e.labels, ' TRASH ') = 0 AND instr(e.labels, ' SPAM ') = 0 AND instr(e.labels, ' DRAFT ') = 0"

    private static func clause(_ query: Query, _ values: inout [Value]) -> String {
        func inWords(_ match: String) -> String {
            values.append(.text(match))
            return "e.n IN (SELECT rowid FROM words WHERE words MATCH ?)"
        }
        if let match = query.match { return inWords(match) }
        switch query {
        case .words: return "0"
        case .all(let list):
            // Tous les mots d'un coup : l'index les croise bien plus vite que nous.
            let texts = list.compactMap(\.match)
            var parts = texts.isEmpty ? [] : [inWords(texts.joined(separator: " AND "))]
            for query in list where query.match == nil { parts.append(clause(query, &values)) }
            return parts.isEmpty ? "1" : "(" + parts.joined(separator: " AND ") + ")"
        case .any(let list):
            return list.isEmpty ? "0" : "(" + list.map { clause($0, &values) }.joined(separator: " OR ") + ")"
        case .not(let query): return "NOT \(clause(query, &values))"
        case .label(let id): values.append(.text(" \(id) ")); return "(instr(e.labels, ?) > 0)"
        case .files: return "(e.files > 0)"
        // L'index garde un nom par ligne : on compare le nombre de fichiers à celui des noms en « .ics ».
        case .documents: return "(e.files > 0 AND e.files > (SELECT (length(files) + 1 - length(replace(lower(files) || char(10), '.ics' || char(10), ''))) / 5 FROM words WHERE rowid = e.n))"
        case .since(let date): values.append(.real(date.timeIntervalSince1970)); return "(e.date >= ?)"
        case .before(let date): values.append(.real(date.timeIntervalSince1970)); return "(e.date < ?)"
        case .over(let size): values.append(.whole(size)); return "(e.size > ?)"
        case .under(let size): values.append(.whole(size)); return "(e.size < ?)"
        case .anywhere: return "1"
        }
    }

    /// Parmi ces messages, ceux dont ce Mac a lu tout le texte.
    func readInFull(_ ids: [String]) -> Set<String> {
        Set(ids.filter { !rows("SELECT id FROM entries WHERE id = ? AND known = 2", [.text($0)]) { Self.name($0) }.isEmpty })
    }

    /* --- Oublier --- */

    /// Gmail n'a plus ces fils.
    func remove(threads: [String]) {
        for thread in threads {
            let ids = rows("SELECT id FROM entries WHERE thread = ?", [.text(thread)]) { Self.name($0) }
            write("DELETE FROM messages WHERE id = ?", ids.map { [.text($0)] })
            unindex(ids)
        }
        dropFiles()
        write("DELETE FROM summaries WHERE id = ?", threads.map { [.text($0)] })
        forgetFaces(of: threads)
    }
    /// Gmail n'a plus ces messages. Le reste de leur fil demeure.
    func remove(messages: Set<String>, mine: Set<String>) {
        let threads = messages.flatMap { rows("SELECT thread FROM entries WHERE id = ?", [.text($0)]) { Self.name($0) } }.unique
        write("DELETE FROM messages WHERE id = ?", messages.map { [.text($0)] })
        dropFiles()
        var rest: [ThreadSummary] = []
        for var thread in take(ThreadSummary.self, from: .summaries, threads).values {
            thread.messages.removeAll { messages.contains($0.id) }
            rest.append(thread)
        }
        unindex(Array(messages))
        remove(threads: rest.filter(\.messages.isEmpty).map(\.id))
        keep(rest.filter { !$0.messages.isEmpty }, mine: mine)
    }
}
