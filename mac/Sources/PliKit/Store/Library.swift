import Foundation
import SQLite3

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Copie locale des messages, sur ce Mac et nulle part ailleurs.
///
/// Un message ne change jamais une fois reçu et un fil porte un numéro de version : on ne redemande
/// à Gmail que ce qui est inconnu ou modifié. Tout est effacé à la déconnexion.
public actor Library {
    enum Shelf: String, CaseIterable {
        case summaries, messages
        /// Hors de la période gardée, les plus anciennement lus s'en vont au-delà de ce nombre.
        var most: Int { self == .summaries ? 8000 : 3000 }
    }
    /// À augmenter quand la forme des données change : l'ancienne copie est jetée.
    private static let version = 2

    private let url: URL?
    private(set) var db: OpaquePointer?
    /// Les actions que Gmail n'a pas encore reçues, dans l'ordre. `nil` tant qu'on ne les a pas relues sur le disque.
    var waiting: [Deed]?
    var filling: Task<Void, Never>?

    /// Sans adresse, la copie ne vit qu'en mémoire : c'est le cas de la démo.
    public init(url: URL?) {
        self.url = url
        db = Self.open(url)
    }

    public static var standard: URL {
        URL.applicationSupportDirectory.appending(path: "Pli", directoryHint: .isDirectory).appending(path: "boite.sqlite")
    }

    private static func open(_ url: URL?) -> OpaquePointer? {
        if let url {
            var folder = url.deletingLastPathComponent()
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            // Gmail garde l'original : inutile d'en remplir les sauvegardes, ni d'y laisser des messages après la déconnexion.
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try? folder.setResourceValues(values)
        }
        var db: OpaquePointer?
        guard sqlite3_open(url?.path(percentEncoded: false) ?? ":memory:", &db) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        let found = number(db, "PRAGMA user_version")
        if found == 1 {
            // Ce qui a déjà été lu reste : il ne manque que de quoi le retrouver par personne et par date.
            run(db, "ALTER TABLE summaries ADD COLUMN who TEXT")
            for shelf in Shelf.allCases { run(db, "ALTER TABLE \(shelf.rawValue) ADD COLUMN date REAL") }
        } else if found != version {
            for shelf in Shelf.allCases { run(db, "DROP TABLE IF EXISTS \(shelf.rawValue)") }
            // Ce qui se relit chez Gmail s'en va. À qui est cette copie et les réponses commencées restent : sans propriétaire, tout ce qui attend serait effacé.
            run(db, "DELETE FROM state WHERE id IN ('labels', 'mine', 'history', 'contacts') OR id LIKE 'list:%'")
            run(db, "DROP TABLE IF EXISTS pictures")
            run(db, "DROP TABLE IF EXISTS entries")
            run(db, "DROP TABLE IF EXISTS words")
            run(db, "DROP TABLE IF EXISTS faces")
            run(db, "DROP TABLE IF EXISTS pieces")
        }
        run(db, "PRAGMA user_version = \(version)")
        run(db, "PRAGMA journal_mode = WAL")
        run(db, "PRAGMA secure_delete = ON")
        run(db, "CREATE TABLE IF NOT EXISTS summaries (id TEXT PRIMARY KEY, json BLOB NOT NULL, at REAL NOT NULL, who TEXT, date REAL)")
        run(db, "CREATE TABLE IF NOT EXISTS messages (id TEXT PRIMARY KEY, json BLOB NOT NULL, at REAL NOT NULL, date REAL)")
        run(db, "CREATE INDEX IF NOT EXISTS people ON summaries (who, date)")
        run(db, "CREATE INDEX IF NOT EXISTS days ON messages (date)")
        run(db, "CREATE TABLE IF NOT EXISTS state (id TEXT PRIMARY KEY, json BLOB NOT NULL)")
        run(db, "CREATE TABLE IF NOT EXISTS pictures (id TEXT PRIMARY KEY, data BLOB NOT NULL, at REAL NOT NULL)")
        // Ce qui n'existe nulle part ailleurs tant que Gmail ne l'a pas reçu : ces tables ne se jettent jamais avec la copie.
        run(db, "CREATE TABLE IF NOT EXISTS deeds (n INTEGER PRIMARY KEY, json BLOB NOT NULL)")
        run(db, "CREATE TABLE IF NOT EXISTS outbox (id TEXT PRIMARY KEY, data BLOB NOT NULL, status BLOB NOT NULL, at REAL NOT NULL)")
        run(db, "CREATE TABLE IF NOT EXISTS unsaved (id TEXT PRIMARY KEY, data BLOB NOT NULL, at REAL NOT NULL)")
        openIndex(db)
        openContacts(db)
        openPieces(db)
        return db
    }

    /* --- SQLite --- */

    enum Value { case text(String), real(Double), whole(Int), blob(Data), null }

    @discardableResult static func run(_ db: OpaquePointer?, _ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }
    static func number(_ db: OpaquePointer?, _ sql: String) -> Int {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }
    private static func bind(_ statement: OpaquePointer?, _ values: [Value]) {
        for (index, value) in values.enumerated() {
            let at = Int32(index + 1)
            switch value {
            case .text(let text): sqlite3_bind_text(statement, at, text, -1, transient)
            case .real(let number): sqlite3_bind_double(statement, at, number)
            case .whole(let number): sqlite3_bind_int64(statement, at, Int64(number))
            case .blob(let data): _ = data.withUnsafeBytes { sqlite3_bind_blob(statement, at, $0.baseAddress, Int32($0.count), transient) }
            case .null: sqlite3_bind_null(statement, at)
            }
        }
    }
    /// Une même écriture pour plusieurs lignes, d'un seul tenant.
    func write(_ sql: String, _ rows: [[Value]]) {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard !rows.isEmpty, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        Self.run(db, "BEGIN")
        for row in rows {
            Self.bind(statement, row)
            sqlite3_step(statement)
            sqlite3_reset(statement)
        }
        Self.run(db, "COMMIT")
    }
    /// Plusieurs écritures différentes, d'un seul tenant.
    func together(_ work: (Batch) -> Void) {
        let batch = Batch(db)
        Self.run(db, "BEGIN")
        work(batch)
        batch.close()
        Self.run(db, "COMMIT")
    }
    /// Garde chaque demande prête : la même sert pour des centaines de messages.
    final class Batch {
        private let db: OpaquePointer?
        private var ready: [String: OpaquePointer] = [:]
        fileprivate init(_ db: OpaquePointer?) { self.db = db }

        func callAsFunction(_ sql: String, _ values: [Value]) {
            var statement = ready[sql]
            if statement == nil {
                sqlite3_prepare_v2(db, sql, -1, &statement, nil)
                ready[sql] = statement
            }
            Library.bind(statement, values)
            sqlite3_step(statement)
            sqlite3_reset(statement)
        }
        fileprivate func close() { ready.values.forEach { sqlite3_finalize($0) } }
    }
    func rows<T>(_ sql: String, _ values: [Value] = [], _ read: (OpaquePointer?) -> T?) -> [T] { found(sql, values, read) ?? [] }
    /// Comme `rows`, mais `nil` si la demande n'a pas pu être faite.
    func found<T>(_ sql: String, _ values: [Value] = [], _ read: (OpaquePointer?) -> T?) -> [T]? {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        Self.bind(statement, values)
        var found: [T] = []
        while sqlite3_step(statement) == SQLITE_ROW { if let row = read(statement) { found.append(row) } }
        return found
    }
    static func data(_ statement: OpaquePointer?, _ column: Int32 = 0) -> Data? {
        sqlite3_column_blob(statement, column).map { Data(bytes: $0, count: Int(sqlite3_column_bytes(statement, column))) }
    }
    static func name(_ statement: OpaquePointer?, _ column: Int32 = 0) -> String? { sqlite3_column_text(statement, column).map { String(cString: $0) } }

    /* --- Ranger et retrouver --- */

    /// Un e-mail mis en page se compresse cinq fois environ.
    static func pack(_ item: some Encodable) -> Data? {
        guard let json = try? JSONEncoder().encode(item) else { return nil }
        return json.count < 1000 ? json : (try? (json as NSData).compressed(using: .lzfse) as Data) ?? json
    }
    static func unpack<T: Decodable>(_ type: T.Type, _ data: Data?) -> T? {
        guard let data else { return nil }
        // Un objet JSON commence par une accolade, jamais un bloc compressé.
        let json = data.first == UInt8(ascii: "{") ? data : (try? (data as NSData).decompressed(using: .lzfse) as Data) ?? data
        return try? JSONDecoder().decode(type, from: json)
    }

    func take<T: Decodable>(_ type: T.Type, from shelf: Shelf, _ ids: [String]) -> [String: T] {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard !ids.isEmpty, sqlite3_prepare_v2(db, "SELECT json FROM \(shelf.rawValue) WHERE id = ?", -1, &statement, nil) == SQLITE_OK else { return [:] }
        var found: [String: T] = [:]
        for id in ids {
            Self.bind(statement, [.text(id)])
            if sqlite3_step(statement) == SQLITE_ROW { found[id] = Self.unpack(type, Self.data(statement)) }
            sqlite3_reset(statement)
        }
        return found
    }

    /// `ahead` : téléchargé d'avance. Ces messages s'en vont dès qu'ils sortent de la période choisie.
    nonisolated func keep(_ messages: [Message], ahead: Bool = false) async {
        guard !messages.isEmpty else { return }
        // Un message qu'on ouvre est lu aussitôt après pour l'écran : autant garder cette lecture.
        await store(messages, messages.map { Reader.searchable($0, fresh: ahead) }, messages.map { ($0.id, Reader.pieces($0)) }, ahead)
    }
    private func store(_ messages: [Message], _ texts: [String], _ pieces: [(message: String, list: [Piece])], _ ahead: Bool) {
        let now = ahead ? 0 : Date().timeIntervalSince1970
        write("INSERT OR REPLACE INTO messages (id, json, at, date) VALUES (?, ?, ?, ?)", messages.compactMap { message in
            Self.pack(message).map { [.text(message.id), .blob($0), .real(now), .real(message.date.timeIntervalSince1970)] }
        })
        index(messages, texts)
        keep(pieces)
    }
    /// `mine` : mes adresses, pour savoir avec qui se passe chaque fil. `ifMissing` ne remplace jamais ce qu'on sait déjà.
    func keep(_ threads: [ThreadSummary], mine: Set<String>, ifMissing: Bool = false) {
        let now = Date().timeIntervalSince1970
        write("INSERT OR \(ifMissing ? "IGNORE" : "REPLACE") INTO summaries (id, json, at, who, date) VALUES (?, ?, ?, ?, ?)", threads.compactMap { thread in
            Self.pack(thread).map {
                [.text(thread.id), .blob($0), .real(now), .text(Conversations.key(of: thread, mine: mine, grouping: .person)),
                 thread.messages.last.map { .real($0.date.timeIntervalSince1970) } ?? .null]
            }
        })
        index(threads, isGuess: ifMissing)
        note(threads, mine: mine, isGuess: ifMissing)
    }

    /// Tout ce que ce Mac sait d'une discussion, en une seule lecture : ses sujets passés, puis les messages des plus récents.
    /// `key` est vide quand l'historique est déjà connu. `everything` : aussi les échanges à plusieurs où cette personne apparaît.
    func recall(_ key: String?, everything: Bool = false, with live: [ThreadSummary], depth: Int, except known: Set<String>) -> (past: [ThreadSummary], bodies: [Message], doubtful: [String]) {
        let all = everything ? key.map { exchanges(with: String($0.dropFirst(2))) } : nil
        let past = all?.threads ?? key.map { key in
            rows("SELECT json FROM summaries WHERE who = ? ORDER BY date DESC LIMIT 60", [.text(key)]) { Self.unpack(ThreadSummary.self, Self.data($0)) }
        } ?? []
        let recent = Dictionary((live + past).map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first }).values.sorted { ($0.messages.last?.date ?? .distantPast, $0.id) < ($1.messages.last?.date ?? .distantPast, $1.id) }.suffix(depth)
        let wanted = recent.flatMap(\.messages).map(\.id).filter { !known.contains($0) }
        return (past, Array(take(Message.self, from: .messages, wanted).values), all?.doubtful ?? [])
    }

    /// Les images glissées dans le texte d'un e-mail, une fois vues.
    func picture(_ key: String) -> Data? { rows("SELECT data FROM pictures WHERE id = ?", [.text(key)]) { Self.data($0) }.first }
    func keepPicture(_ data: Data, _ key: String) {
        guard data.count <= 2_000_000 else { return }
        write("INSERT OR REPLACE INTO pictures (id, data, at) VALUES (?, ?, ?)", [[.text(key), .blob(data), .real(Date().timeIntervalSince1970)]])
    }

    /* --- Garder une période --- */

    func ids(of shelf: Shelf) -> Set<String> { Set(rows("SELECT id FROM \(shelf.rawValue)") { Self.name($0) }) }
    /// Les fils dont le résumé est à jour : on peut les montrer sans demander à Gmail.
    func trusted() -> Set<String> { Set(rows("SELECT id FROM summaries WHERE who IS NOT NULL") { Self.name($0) }) }
    /// Ces fils ont changé pendant que Pli était fermé, ou tous si on ne sait plus lesquels.
    func mistrust(_ threads: [String]?, readBefore date: Date) {
        let before = Value.real(date.timeIntervalSince1970)
        if let threads { write("UPDATE summaries SET who = NULL WHERE id = ? AND at < ?", threads.map { [.text($0), before] }) }
        else { write("UPDATE summaries SET who = NULL WHERE at < ?", [[before]]) }
    }

    /// Ce qui n'existe plus dans Gmail ne reste pas sur ce Mac.
    func sweep(keeping ids: Set<String>, since start: Date, readBefore date: Date) {
        let known = rows("SELECT id FROM messages WHERE date >= ? AND at < ?", [.real(start.timeIntervalSince1970), .real(date.timeIntervalSince1970)]) { Self.name($0) }
        let gone = known.filter { !ids.contains($0) }
        write("DELETE FROM messages WHERE id = ?", gone.map { [.text($0)] })
        unindex(gone)
        dropFiles()
    }
    /// Les images et la liste des fichiers partent avec leur message.
    func dropFiles() {
        write("DELETE FROM pictures WHERE substr(id, 1, instr(id, '/') - 1) NOT IN (SELECT id FROM messages)", [[]])
        dropPieces()
    }

    /// Retire ce qui est sorti de la période, sauf les derniers messages ouverts à la main.
    func trim(before start: Date) {
        let limit = Value.real(start.timeIntervalSince1970)
        write("DELETE FROM messages WHERE at = 0 AND date < ?", [[limit]])
        for shelf in Shelf.allCases {
            write("DELETE FROM \(shelf.rawValue) WHERE (date IS NULL OR date < ?1) AND id NOT IN (SELECT id FROM \(shelf.rawValue) WHERE date IS NULL OR date < ?1 ORDER BY at DESC LIMIT \(shelf.most))", [[limit]])
        }
        trimIndex()
        dropFiles()
        write("DELETE FROM pictures WHERE id NOT IN (SELECT id FROM pictures ORDER BY at DESC LIMIT 400)", [[]])
        // La place libérée revient au Mac quand elle en vaut la peine.
        let free = Self.number(db, "PRAGMA freelist_count")
        if free > 2000, free * 4 > Self.number(db, "PRAGMA page_count") { Self.run(db, "VACUUM") }
    }

    /// Place occupée, en octets.
    func weight() -> Int { (Self.number(db, "PRAGMA page_count") - Self.number(db, "PRAGMA freelist_count")) * Self.number(db, "PRAGMA page_size") }

    /* --- État --- */

    /// Ce qui permet d'ouvrir l'app sans attendre : qui je suis, mes libellés, les listes affichées la dernière fois.
    func state<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        rows("SELECT json FROM state WHERE id = ?", [.text(name)]) { Self.data($0) }.first.flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    func setState(_ value: some Encodable, _ name: String) {
        if let json = try? JSONEncoder().encode(value) { write("INSERT OR REPLACE INTO state (id, json) VALUES (?, ?)", [[.text(name), .blob(json)]]) }
    }

    /// Une copie n'est jamais montrée à quelqu'un d'autre.
    /// Rend vrai si la boîte n'est pas celle d'avant.
    func claim(_ email: String) -> Bool {
        if state(String.self, "owner") == email { return false }
        erase()
        setState(email, "owner")
        return true
    }

    public func erase() {
        sqlite3_close(db)
        waiting = nil
        if let path = url?.path(percentEncoded: false) {
            for suffix in ["", "-wal", "-shm"] { try? FileManager.default.removeItem(atPath: path + suffix) }
        }
        db = Self.open(url)
    }
}

/// Lit dans la copie locale d'abord, chez Gmail ensuite.
struct Loader: Sendable {
    let api: GmailAPI
    let library: Library
    let mine: Set<String>

    /// Résumés à jour, demandés à Gmail. Les fils supprimés manquent simplement à l'appel.
    func summaries(_ ids: [String], _ priority: Pace.Priority) async throws -> [ThreadSummary] {
        guard !ids.isEmpty else { return [] }
        let threads = try await api.summaries(ids, priority: priority)
        await library.keep(threads, mine: mine)
        return threads
    }

    func page(label: String?, q: String?, page: String?, max: Int, _ priority: Pace.Priority) async throws -> (threads: [ThreadSummary], next: String?) {
        let list = try await api.threads(label: label, q: q, page: page, max: max, priority: priority)
        return (try await read(list.threads, priority), list.next)
    }
    /// Ne demande à Gmail que les fils inconnus ou modifiés.
    func read(_ refs: [ThreadRef], _ priority: Pace.Priority) async throws -> [ThreadSummary] {
        var known = await library.take(ThreadSummary.self, from: .summaries, refs.map(\.id))
        let outdated = refs.filter { $0.historyId == nil || known[$0.id]?.historyId != $0.historyId }.map(\.id)
        outdated.forEach { known[$0] = nil }
        for thread in try await summaries(outdated, priority) { known[thread.id] = thread }
        return refs.compactMap { known[$0.id] }
    }

    func messages(_ ids: [String], _ priority: Pace.Priority) async throws -> [Message] {
        let known = await library.take(Message.self, from: .messages, ids)
        let missing = ids.filter { known[$0] == nil }
        let read = missing.isEmpty ? [] : try await api.messages(missing, priority: priority)
        await library.keep(read)
        return Array(known.values) + read
    }

    /// La copie locale est déjà à l'écran. Au-delà de deux manquants, lire le fil entier coûte moins cher.
    func missingBodies(_ ids: [String], thread: String, _ priority: Pace.Priority = .action) async throws -> [Message] {
        let wanted = Set(ids)
        let read = ids.count > 2 ? try await api.thread(thread, priority: priority).filter { wanted.contains($0.id) }
            : try await api.messages(ids, priority: priority)
        try Task.checkCancellation()
        await library.keep(read)
        return read
    }
}
