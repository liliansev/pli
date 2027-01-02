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
    /// L'échange d'où vient ce message.
    public var thread: ThreadSummary
    /// Il réunit d'autres personnes que mon correspondant et moi.
    public var isShared: Bool
    /// Premier message d'un sujet, ou retour à ce sujet après un autre.
    public var opens = false
    /// Ce sujet était déjà passé plus haut.
    public var resumes = false
    /// Le message suivant parle d'autre chose.
    public var closes = false
    /// Changement de sujet.
    public var topic: ThreadSummary? { opens ? thread : nil }
    /// Première bulle d'une suite du même auteur.
    public var head: Bool
    /// Dernière bulle d'une suite : elle porte la pointe.
    public var tail: Bool
    public var quoted: MessageMeta?
    public var reactions: [ReactionGroup]
    /// Les messages qui portent ces réactions : ils ne se montrent pas autrement.
    var answers: [String] = []
    public var id: String { meta.id }
}

public enum Timeline {
    /// Si le premier non-lu dépasse tout juste l’écran, une ligne qui change
    /// de hauteur ne doit pas faire apparaître d’un coup tout le contexte.
    public static func openingOffset(first: CGFloat, bottom: CGFloat, context: CGFloat) -> CGFloat {
        let overflow = max(0, bottom - first)
        return min(bottom, max(0, first - min(context, overflow)))
    }

    /// Range tous les messages des sujets affichés dans un seul fil, du plus ancien au plus récent.
    public static func build(_ threads: [ThreadSummary], bodies: [String: Message], view: String, mine: Set<String>) -> [TimelineItem] {
        let metas = threads.flatMap { $0.messages.filter { isShown($0, in: view) } }.sorted { $0.date < $1.date }
        var byRfc: [String: MessageMeta] = [:]
        for meta in metas { if let id = bodies[meta.id]?.rfcId, !id.isEmpty { byRfc[id] = meta } }

        var reactions: [String: [ReactionGroup]] = [:]
        var answers: [String: [String]] = [:]
        let visible = metas.filter { meta in
            guard let full = bodies[meta.id], let emoji = full.reaction, let target = byRfc[full.inReplyTo] else { return true }
            let name = mine.wrote(meta) ? "Toi" : displayName(meta.from)
            var list = reactions[target.id] ?? []
            if let at = list.firstIndex(where: { $0.emoji == emoji }) { list[at].names.append(name) }
            else { list.append(ReactionGroup(emoji: emoji, names: [name])) }
            reactions[target.id] = list
            answers[target.id, default: []].append(meta.id)
            return false
        }

        let byThread = Dictionary(threads.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let days = visible.map { Dates.dayLabel($0.date) }
        var lastOf: [String: String] = [:]
        let shared = byThread.mapValues { Conversations.identify($0.messages, mine: mine).kind == .group }
        return chapters(visible.indices.map { i in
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
                thread: byThread[meta.threadId]!, isShared: shared[meta.threadId] ?? false,
                head: !joins(i - 1), tail: !joins(i + 1), quoted: quoted, reactions: reactions[meta.id] ?? [], answers: answers[meta.id] ?? [])
        })
    }

    /// Coupe la discussion en chapitres : un sujet, puis un autre. À refaire quand certains messages ne se montrent pas encore.
    static func chapters(_ items: [TimelineItem]) -> [TimelineItem] {
        var items = items
        var seen: Set<String> = []
        for i in items.indices {
            let thread = items[i].meta.threadId
            items[i].opens = i == 0 || items[i - 1].meta.threadId != thread
            items[i].closes = i == items.count - 1 || items[i + 1].meta.threadId != thread
            items[i].resumes = items[i].opens && !seen.insert(thread).inserted
        }
        return items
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
