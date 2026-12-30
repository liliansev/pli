import CryptoKit
import Foundation

/// Repères privés au compte. Aucun deuxième exemplaire des textes, même supprimés.
/// Un export inchangé garde la date du geste, un aller-retour ne le rend pas plus récent.
struct ContinuityHistory: Codable, Equatable {
    struct Stamp: Codable, Equatable {
        var date: Date
        var digest: String
        /// Dernier texte effectivement repris de l’autre appareil. Proposer le sien via
        /// Handoff n’est pas un accusé de réception.
        var base: String?
    }
    var options: Stamp?
    var views: [String: Stamp] = [:]
    var shelves: [String: Stamp] = [:]
    var settled: [String: Stamp] = [:]
    var kept: [String: Stamp] = [:]
    var replies: [String: Stamp] = [:]
    var sorting: SortingBookmark?
    var sortDate: Date?
    var resume = false
    /// La base de démonstration est en mémoire. Au redémarrage, ne pas transformer
    /// une réponse privée ou accompagnée d’un fichier en réponse simple transférable.
    struct Context: Codable, Equatable {
        var topics: [String: String] = [:]
        var localOnly: Set<String> = []
    }
    var context: Context?

    var latest: Date {
        let changes = [views, shelves, settled, kept, replies].compactMap { $0.values.map(\.date).max() }
        return (changes + [options?.date, sortDate].compactMap { $0 }).max() ?? Date(timeIntervalSince1970: 0)
    }

    static func stamp<T: Encodable>(_ value: T, at date: Date) throws -> Stamp {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return Stamp(date: date, digest: Data(SHA256.hash(data: try encoder.encode(value))).base64url)
    }
}

/// Une position, jamais des gestes à rejouer. Un nouveau message change le repère de sa discussion.
struct SortingBookmark: Codable, Equatable {
    var grouping: Grouping
    var queue: [String]
    var passed: [String]
    var at: String

    static func token(_ row: Conversation, account: String = "") -> String {
        Data(SHA256.hash(data: Data("\(account)\(row.key)\n\(row.last.id)".utf8))).base64url
    }
}

/// Forme du fichier .pli2. Une valeur absente mais datée dit qu’on l’a retirée.
/// Pas d’adresse du compte, d’autorisation, de tâche, d’action en attente ou d’objet Gmail.
struct ContinuityFile: Codable {
    static let limit = 2 * 1024 * 1024
    static let format = "app.pli.v2.demo"
    static let handoff = "app.pli.v2.handoff"
    // Marge pour le dictionnaire userInfo de NSUserActivity.
    static let handoffLimit = 60 * 1024
    static let demoEmail = Seed.load().me.email
    var kind = format
    var version = 1
    var account: String
    var date: Date
    struct Change<Value: Codable>: Codable {
        var date: Date
        var value: Value?
        var base: String?
    }
    struct Answer: Codable, Equatable {
        var text: String
        /// Le sujet explicitement choisi, par exemple depuis « Aujourd’hui ».
        var thread: String?
    }
    struct Options: Codable {
        var grouping: Grouping
        var split: Bool
        var extra: [String]
        var order: String
        var ignoresInvitations: Bool
        var undoSeconds: Int

        @MainActor init(_ p: Preferences) {
            (grouping, split, extra) = (p.grouping, p.splitsInbox, p.extraShelves.map(\.rawValue).sorted())
            (order, ignoresInvitations, undoSeconds) = (p.contactOrder.rawValue, p.ignoresInvitations, p.undoSeconds)
        }
    }
    var options: Change<Options>
    var views: [String: Change<SavedView>]
    var order: [String]
    var shelves: [String: Change<String>]
    var settled: [String: Change<Date>]
    var kept: [String: Change<Date>]
    var replies: [String: Change<Answer>]
    var omitted: Int
    var sorting: Change<SortingBookmark>?

    enum Problem: LocalizedError {
        case demo, wrongAccount, invalid, size, busy, pending, reading, tooLarge
        var errorDescription: String? {
            switch self {
            case .demo: "Ouvre la démo de Pli 2 et attends que la boîte soit prête."
            case .wrongAccount: "Cette reprise vient d’une autre boîte."
            case .pending: "Attends que Pli ait confirmé le compte ouvert."
            case .reading: "Reviens à l’accueil avant de reprendre le tri d’un autre appareil."
            case .tooLarge: "La reprise dépasse la taille permise par Pli pour Handoff."
            case .invalid: "Ce fichier de continuité est incomplet ou incompatible avec Pli 2."
            case .size: "Ce fichier de continuité dépasse 2 Mo."
            case .busy: "Quitte le tri en cours avant de reprendre celui d’un autre appareil."
            }
        }
    }

    /// Contrôler tout le fichier avant de modifier le premier réglage.
    func check(for owner: String, now: Date, live: Bool = false) throws {
        guard kind == (live ? Self.handoff : Self.format), version == 1 else { throw Problem.invalid }
        guard account == owner else { throw Problem.wrongAccount }
        func valid(_ d: Date) -> Bool { d >= Date(timeIntervalSince1970: 0) && d <= date }
        func label(_ id: String) -> Bool { id.hasPrefix("Label_") && id.utf8.count < 128 }
        func identifier(_ id: String) -> Bool { !id.isEmpty && id.utf8.count <= 256 && !id.contains("\0") }
        guard date <= now.addingTimeInterval(300), valid(options.date), let settings = options.value,
              [0, 5, 10, 20, 30].contains(settings.undoSeconds), ContactOrder(rawValue: settings.order) != nil,
              Set(settings.extra).isSubset(of: Shelf.optional.map(\.rawValue)), settings.extra.count <= Shelf.optional.count,
              views.count <= 500, order.count == Set(order).count, Set(order) == Set(views.compactMapValues(\.value).keys),
              shelves.count <= 2_000, kept.count <= 5_000, settled.count <= 5_000, replies.count <= 500, (0...500).contains(omitted)
        else { throw Problem.invalid }
        if live {
            guard omitted == 0, replies.isEmpty, views.count <= 16,
                  [shelves.count, settled.count, kept.count].allSatisfy({ $0 <= 64 }),
                  (sorting?.value?.queue.count ?? 0) <= 64 else { throw Problem.invalid }
        }
        for (id, change) in views {
            guard valid(change.date), id.hasPrefix("vue-"), identifier(id) else { throw Problem.invalid }
            if live, UUID(uuidString: String(id.dropFirst(4))) == nil { throw Problem.invalid }
            guard let view = change.value else { continue }
            if live, !Self.portable(view) { throw Problem.invalid }
            let c = view.criteria
            guard id == view.id, !view.name.trimmed.isEmpty, view.name.utf8.count <= 512,
                  SavedView.scopes.contains(view.scope) || label(view.scope), !c.isEmpty,
                  c.labels.count <= 100, c.labels.allSatisfy(label),
                  [c.words, c.who, c.without].allSatisfy({ $0.utf8.count <= 8192 }) else { throw Problem.invalid }
        }
        for (key, change) in shelves {
            guard valid(change.date), live ? Self.token(key) : Self.example(key),
                  change.value.map({ Shelf(rawValue: $0) != nil }) != false else { throw Problem.invalid }
        }
        for entries in [settled, kept] {
            for (id, change) in entries {
                guard valid(change.date), live ? Self.token(id) : identifier(id), change.value.map(valid) != false else { throw Problem.invalid }
            }
        }
        for (token, change) in replies {
            guard token.utf8.count == 43, valid(change.date), change.base.map({ $0.utf8.count == 43 }) != false,
                  change.value?.thread.map(identifier) != false,
                  (change.value?.text.utf8.count ?? 0) <= 256 * 1024 else { throw Problem.invalid }
        }
        if let sorting {
            guard valid(sorting.date) else { throw Problem.invalid }
            if let mark = sorting.value {
                let queue = Set(mark.queue)
                guard queue.count <= 2000, queue.count == mark.queue.count, queue.contains(mark.at),
                      queue.allSatisfy(Self.token), mark.passed.count == Set(mark.passed).count, mark.passed.count <= queue.count,
                      Set(mark.passed).isSubset(of: queue), !mark.passed.contains(mark.at) else { throw Problem.invalid }
            }
        }
    }

    static func token(_ value: String) -> Bool {
        value.utf8.count == 43 && value.utf8.allSatisfy { byte in
            (65...90).contains(byte) || (97...122).contains(byte) || (48...57).contains(byte) || byte == 45 || byte == 95
        }
    }

    /// Conserver le filtre entier ou le laisser sur place. Retirer un critère privé élargirait la vue.
    static func portable(_ view: SavedView) -> Bool {
        let c = view.criteria
        return view.id.hasPrefix("vue-") && UUID(uuidString: String(view.id.dropFirst(4))) != nil &&
            SavedView.scopes.contains(view.scope) && !c.isEmpty && c.labels.isEmpty &&
            c.who.isEmpty && c.words.isEmpty && c.without.isEmpty && !view.name.trimmed.isEmpty &&
            view.name.utf8.count <= 96 && !view.name.contains("@") && view.name.rangeOfCharacter(from: .controlCharacters) == nil
    }

    static func example(_ key: String) -> Bool {
        guard key.utf8.count <= 2048 else { return false }
        let group = Conversations.fromKey(key).people
        if key.hasPrefix("g:"), Conversations.key(for: group) != key { return false }
        let people = key.hasPrefix("g:") ? group.map(\.email) : [key]
        return !people.isEmpty && people.allSatisfy { $0.split(separator: "@").count == 2 && $0.hasSuffix(".example") }
    }
}

/// Seuls les choix de l’autre appareil plus récents s’appliquent. Un ajout local absent du
/// fichier reste ici. Une suppression datée évite qu’un ancien fichier le fasse réapparaître.
extension ContinuityFile {
    typealias Stamp = ContinuityHistory.Stamp

    static func changes<T: Codable>(_ values: [String: T], since stamps: inout [String: Stamp], at now: Date, only keys: Set<String>? = nil) throws -> [String: Change<T>] {
        var changes: [String: Change<T>] = [:]
        for key in keys ?? Set(values.keys).union(stamps.keys) {
            let value = values[key], stamp = try ContinuityHistory.stamp(value, at: now)
            if stamps[key]?.digest != stamp.digest {
                stamps[key] = Stamp(date: now, digest: stamp.digest, base: stamps[key]?.base)
            }
            changes[key] = Change(date: stamps[key]?.date ?? now, value: value, base: stamps[key]?.base)
        }
        return changes
    }

    static func merge<T: Codable>(_ changes: [String: Change<T>], into local: inout [String: T], since stamps: inout [String: Stamp], protect: Bool = false) throws {
        for (key, change) in changes {
            let current = try ContinuityHistory.stamp(local[key], at: change.date)
            var incoming = try ContinuityHistory.stamp(change.value, at: change.date)
            if let prior = stamps[key] {
                guard change.date > prior.date, current.digest == prior.digest else { continue }
                if protect, current.digest != incoming.digest, prior.base != current.digest, change.base != current.digest { continue }
            } else if local[key] != nil && (change.value == nil || (protect && current.digest != incoming.digest)) { continue }
            local[key] = change.value
            if protect { incoming.base = incoming.digest }
            stamps[key] = incoming
        }
    }
}
