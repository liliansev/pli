import Foundation

public enum Replying {
    /// Destinataires d'une réponse, comme « Répondre à tous » (ou à l'expéditeur seul).
    public static func recipients(_ message: Message, mine: Set<String>, all: Bool = true) -> (to: [Address], cc: [Address]) {
        var seen = mine
        func unique(_ list: [Address]) -> [Address] { list.filter { seen.insert($0.email).inserted } }
        if mine.wrote(message.meta) {
            let to = unique(message.to)
            return (to.isEmpty && message.cc.isEmpty ? message.to : to, unique(message.cc))
        }
        let to = unique(message.replyTo.isEmpty ? [message.from] : message.replyTo)
        return (to.isEmpty ? [message.from] : to, all ? unique(message.to + message.cc) : [])
    }

    /// Celle de mes adresses d'où part la réponse : celle à laquelle on m'a écrit, comme dans Gmail.
    public static func sender(_ message: MessageMeta, mine: Set<String>) -> String? {
        ([message.from] + message.to + message.cc).map(\.email).first(where: mine.contains)
    }

    /// Les adresses où partira la réponse, quand ce n'est pas celle qu'on voit : « Répondre à » peut en désigner une autre.
    public static func detour(_ message: Message, mine: Set<String>) -> [Address] {
        guard !mine.wrote(message.meta), !message.replyTo.isEmpty, !message.replyTo.contains(where: { $0.email == message.from.email }) else { return [] }
        return recipients(message, mine: mine, all: false).to.filter { $0.email != message.from.email }
    }

    /// Google refuse les réactions sur les listes et au-delà de 20 destinataires.
    public static func canReact(_ message: Message) -> Bool {
        !message.bulk && message.reaction == nil && !message.rfcId.isEmpty && message.to.count + message.cc.count <= 20
    }
}
