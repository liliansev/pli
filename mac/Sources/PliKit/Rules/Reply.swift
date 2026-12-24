import Foundation

public enum Replying {
    /// Destinataires d'une réponse, comme « Répondre à tous » (ou à l'expéditeur seul).
    public static func recipients(_ message: Message, mine: Set<String>, all: Bool = true) -> (to: [Address], cc: [Address]) {
        var seen = mine
        func unique(_ list: [Address]) -> [Address] { list.filter { seen.insert($0.email).inserted } }
        if mine.contains(message.from.email) {
            let to = unique(message.to)
            return (to.isEmpty && message.cc.isEmpty ? message.to : to, unique(message.cc))
        }
        let to = unique(message.replyTo.isEmpty ? [message.from] : message.replyTo)
        return (to.isEmpty ? [message.from] : to, all ? unique(message.to + message.cc) : [])
    }

    /// Google refuse les réactions sur les listes et au-delà de 20 destinataires.
    public static func canReact(_ message: Message) -> Bool {
        !message.bulk && message.reaction == nil && !message.rfcId.isEmpty && message.to.count + message.cc.count <= 20
    }
}
