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

    /// Celle de mes adresses d'où part la réponse : celle qui a reçu l'e-mail.
    /// Je relance, ou l'e-mail ne le dit pas (une liste, une copie cachée) : celle du dernier e-mail reçu dans ce sujet, sinon celle d'où j'y ai écrit.
    public static func sender(_ message: MessageMeta, in thread: [MessageMeta] = [], mine: Set<String>) -> String? {
        let all = [message] + thread.reversed()
        return all.lazy.filter { !mine.wrote($0) }.compactMap { ($0.to + $0.cc).map(\.email).first(where: mine.contains) }.first
            ?? all.first(where: mine.wrote)?.from.email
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
