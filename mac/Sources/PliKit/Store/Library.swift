import Foundation
import SQLite3

private let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)

/// Copie locale des messages déjà lus, sur ce Mac et nulle part ailleurs.
///
/// Un message ne change jamais une fois reçu et un fil porte un numéro de version : on ne redemande
/// à Gmail que ce qui est inconnu ou modifié. Tout est effacé à la déconnexion.
public actor Library {
    enum Shelf: String, CaseIterable {
        case summaries, messages
        /// Au-delà, les plus anciennement lus s'en vont.
        var most: Int { self == .summaries ? 8000 : 3000 }
    }
    /// À augmenter quand la forme des données change : l'ancienne copie est jetée.
    private static let version = 1

    private let url: URL?
    private var db: OpaquePointer?

    /// Sans adresse, la copie ne vit qu'en mémoire : c'est le cas de la démo.
    public init(url: URL?) {
        self.url = url
        db = Self.open(url)
    }

    public static var standard: URL {
        URL.applicationSupportDirectory.appending(path: "Pli", directoryHint: .isDirectory).appending(path: "boite.sqlite")
    }

    private static func open(_ url: URL?) -> OpaquePointer? {
        if let url { try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true) }
        var db: OpaquePointer?
        guard sqlite3_open(url?.path(percentEncoded: false) ?? ":memory:", &db) == SQLITE_OK else {
            sqlite3_close(db)
            return nil
        }
        if number(db, "PRAGMA user_version") != version {
            for shelf in Shelf.allCases { run(db, "DROP TABLE IF EXISTS \(shelf.rawValue)") }
            run(db, "DROP TABLE IF EXISTS state")
            run(db, "PRAGMA user_version = \(version)")
        }
        run(db, "PRAGMA journal_mode = WAL")
        run(db, "PRAGMA secure_delete = ON")
        for shelf in Shelf.allCases {
            run(db, "CREATE TABLE IF NOT EXISTS \(shelf.rawValue) (id TEXT PRIMARY KEY, json BLOB NOT NULL, at REAL NOT NULL)")
            run(db, "DELETE FROM \(shelf.rawValue) WHERE id NOT IN (SELECT id FROM \(shelf.rawValue) ORDER BY at DESC LIMIT \(shelf.most))")
        }
        run(db, "CREATE TABLE IF NOT EXISTS state (id TEXT PRIMARY KEY, json BLOB NOT NULL)")
        return db
    }

    @discardableResult private static func run(_ db: OpaquePointer?, _ sql: String) -> Bool { sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK }
    private static func number(_ db: OpaquePointer?, _ sql: String) -> Int {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK, sqlite3_step(statement) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(statement, 0))
    }

    private func read(_ sql: String, _ id: String) -> Data? {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return nil }
        sqlite3_bind_text(statement, 1, id, -1, transient)
        guard sqlite3_step(statement) == SQLITE_ROW, let bytes = sqlite3_column_blob(statement, 0) else { return nil }
        return Data(bytes: bytes, count: Int(sqlite3_column_bytes(statement, 0)))
    }
    private func write(_ sql: String, _ rows: [(id: String, json: Data)]) {
        var statement: OpaquePointer?
        defer { sqlite3_finalize(statement) }
        guard !rows.isEmpty, sqlite3_prepare_v2(db, sql, -1, &statement, nil) == SQLITE_OK else { return }
        Self.run(db, "BEGIN")
        for row in rows {
            sqlite3_bind_text(statement, 1, row.id, -1, transient)
            _ = row.json.withUnsafeBytes { sqlite3_bind_blob(statement, 2, $0.baseAddress, Int32($0.count), transient) }
            sqlite3_step(statement)
            sqlite3_reset(statement)
        }
        Self.run(db, "COMMIT")
    }

    func take<T: Decodable>(_ type: T.Type, from shelf: Shelf, _ ids: [String]) -> [String: T] {
        var found: [String: T] = [:]
        for id in ids {
            if let data = read("SELECT json FROM \(shelf.rawValue) WHERE id = ?", id) { found[id] = try? JSONDecoder().decode(T.self, from: data) }
        }
        return found
    }
    func keep<T: Encodable & Identifiable>(_ items: [T], in shelf: Shelf) where T.ID == String {
        write("INSERT OR REPLACE INTO \(shelf.rawValue) (id, json, at) VALUES (?, ?, unixepoch('subsec'))",
              items.compactMap { item in (try? JSONEncoder().encode(item)).map { (item.id, $0) } })
    }

    /// Ce qui permet d'ouvrir l'app sans attendre : qui je suis, mes libellés, les listes affichées la dernière fois.
    func state<T: Decodable>(_ type: T.Type, _ name: String) -> T? {
        read("SELECT json FROM state WHERE id = ?", name).flatMap { try? JSONDecoder().decode(T.self, from: $0) }
    }
    func setState(_ value: some Encodable, _ name: String) {
        if let json = try? JSONEncoder().encode(value) { write("INSERT OR REPLACE INTO state (id, json) VALUES (?, ?)", [(name, json)]) }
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

    /// Résumés à jour, demandés à Gmail. Les fils supprimés manquent simplement à l'appel.
    func summaries(_ ids: [String], _ priority: Pace.Priority) async throws -> [ThreadSummary] {
        guard !ids.isEmpty else { return [] }
        let threads = try await api.summaries(ids, priority: priority)
        await library.keep(threads, in: .summaries)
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
        await library.keep(read, in: .messages)
        return Array(known.values) + read
    }

    /// Le contenu des messages d'un fil. Relire un fil entier coûte autant que deux messages seuls.
    func bodies(_ thread: ThreadSummary, _ priority: Pace.Priority) async throws -> [Message] {
        let ids = thread.messages.map(\.id)
        let known = await library.take(Message.self, from: .messages, ids)
        let missing = ids.filter { known[$0] == nil }
        if missing.isEmpty { return Array(known.values) }
        let read = missing.count > 2 ? try await api.thread(thread.id, priority: priority) : try await api.messages(missing, priority: priority)
        await library.keep(read, in: .messages)
        return Array(known.filter { missing.contains($0.key) == false }.values) + read.filter { missing.contains($0.id) }
    }
}
