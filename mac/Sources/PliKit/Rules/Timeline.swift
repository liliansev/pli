import Foundation

public struct ReactionGroup: Hashable, Sendable {
    public var emoji: String
    public var names: [String]
    public var pending = false
}

/// Un message dans la discussion, avec tout ce qu'il faut pour le poser à sa place.
public struct TimelineItem: Identifiable, Hashable, Sendable {
    public var meta: MessageMeta
    public var message: Message?
    /// Changement de jour.
    public var day: String?
    /// Changement de sujet.
    public var topic: ThreadSummary?
    /// Première bulle d'une suite du même auteur.
    public var head: Bool
    /// Dernière bulle d'une suite : elle porte la pointe.
    public var tail: Bool
    public var quoted: MessageMeta?
    public var reactions: [ReactionGroup]
    public var id: String { meta.id }
}

public enum Timeline {
    /// Range tous les messages des sujets affichés dans un seul fil, du plus ancien au plus récent.
    public static func build(_ threads: [ThreadSummary], bodies: [String: Message], view: String, mine: Set<String>) -> [TimelineItem] {
        let metas = threads.flatMap { $0.messages.filter { isShown($0, in: view) } }.sorted { $0.date < $1.date }
        var byRfc: [String: MessageMeta] = [:]
        for meta in metas { if let id = bodies[meta.id]?.rfcId, !id.isEmpty { byRfc[id] = meta } }

        var reactions: [String: [ReactionGroup]] = [:]
        let visible = metas.filter { meta in
            guard let full = bodies[meta.id], let emoji = full.reaction, let target = byRfc[full.inReplyTo] else { return true }
            let name = mine.contains(meta.from.email) ? "Toi" : displayName(meta.from)
            var list = reactions[target.id] ?? []
            if let at = list.firstIndex(where: { $0.emoji == emoji }) { list[at].names.append(name) }
            else { list.append(ReactionGroup(emoji: emoji, names: [name])) }
            reactions[target.id] = list
            return false
        }

        let byThread = Dictionary(threads.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let days = visible.map { Dates.dayLabel($0.date) }
        var lastOf: [String: String] = [:]
        return visible.indices.map { i in
            let meta = visible[i]
            func joins(_ j: Int) -> Bool {
                guard visible.indices.contains(j) else { return false }
                let other = visible[j]
                return other.from.email == meta.from.email && other.threadId == meta.threadId
                    && abs(other.date.timeIntervalSince(meta.date)) < 600 && days[j] == days[i]
            }
            // On ne rappelle le message visé que si la réponse saute par-dessus d'autres.
            var quoted: MessageMeta?
            if let answer = bodies[meta.id]?.inReplyTo, !answer.isEmpty, let target = byRfc[answer],
                bodies[target.id]?.reaction == nil, lastOf[meta.threadId] != target.id { quoted = target }
            lastOf[meta.threadId] = meta.id
            return TimelineItem(
                meta: meta, message: bodies[meta.id],
                day: i == 0 || days[i - 1] != days[i] ? days[i] : nil,
                topic: i == 0 || visible[i - 1].threadId != meta.threadId ? byThread[meta.threadId] : nil,
                head: !joins(i - 1), tail: !joins(i + 1), quoted: quoted, reactions: reactions[meta.id] ?? [])
        }
    }

    /// Ma réaction s'affiche avant que Gmail l'ait enregistrée, sans doublon une fois qu'elle revient.
    public static func adding(_ emojis: [String], to reactions: [ReactionGroup]) -> [ReactionGroup] {
        var next = reactions
        for emoji in emojis {
            if let at = next.firstIndex(where: { $0.emoji == emoji }) {
                if !next[at].names.contains("Toi") { next[at].names.append("Toi") }
            } else { next.append(ReactionGroup(emoji: emoji, names: ["Toi"], pending: true)) }
        }
        return next
    }
}
