import Foundation

/// Les champs modifiables d'une réponse. Les adresses incomplètes restent telles
/// qu'on les a saisies jusqu'à la reprise du brouillon, même après un redémarrage.
public struct ReplyHeaders: Codable, Equatable, Sendable {
    public var to: String
    public var cc: String
    public var bcc = ""
    public var from: String?
    public var subject: String
    let origin: String?
    let thread: String?
    private let originalSubject: String

    init(to: [Address], cc: [Address], from: String?, subject: String, origin: Message?) {
        self.to = to.map(\.email).joined(separator: ", ")
        self.cc = cc.map(\.email).joined(separator: ", ")
        self.from = from
        self.subject = subject
        originalSubject = subject
        self.origin = origin?.id
        thread = origin?.threadId
    }

    /// Gmail regroupe les réponses de même objet. Un objet différent ouvre un sujet.
    public var changesSubject: Bool { origin != nil && subject.trimmed != originalSubject }

    public var error: String? {
        let fields = [to, cc, bcc].map(readTypedAddresses)
        if let wrong = fields.first(where: { !$0.rest.isEmpty }) { return "« \(wrong.rest) » n’est pas une adresse e-mail." }
        let addresses = fields.flatMap(\.valid).map(\.email)
        if addresses.isEmpty { return "Ajoute au moins un destinataire." }
        var seen = Set<String>()
        if let twice = addresses.first(where: { !seen.insert($0).inserted }) { return "« \(twice) » figure déjà parmi les destinataires." }
        return nil
    }

    func apply(to input: inout Outgoing) {
        func read(_ text: String, keeping known: [Address]) -> [Address] {
            readTypedAddresses(text).valid.map { person in
                known.first { $0.email == person.email } ?? person
            }
        }
        let prior = input.to + input.cc
        input.to = read(to, keeping: prior)
        input.cc = read(cc, keeping: prior)
        input.bcc = read(bcc, keeping: prior)
        input.from = from
        input.subject = subject.trimmed
        // Ne pas transmettre l'historique à une personne ajoutée en cours de rédaction.
        let readers = Set(prior.map(\.email))
        if !(input.to + input.cc + input.bcc).allSatisfy({ readers.contains($0.email) }) { input.quote = false }
    }
}

extension Mailbox {
    /// Tant qu'aucun champ n'a été changé, suivre exactement les choix de la réponse rapide.
    public func replyHeaders(_ key: String) -> ReplyHeaders? {
        let reply = reply(key)
        if let edited = reply.headers { return edited }
        guard openKey == key, !isLoadingConversation else { return nil }
        if let thread = topic(key) {
            guard let origin = reply.target ?? thread.messages.last(where: { !$0.has("DRAFT") }).flatMap({ bodies[$0.id] }) else { return nil }
            let (to, cc) = Replying.recipients(origin, mine: mine, all: reply.toAll)
            let subject = stripSubjectPrefix(origin.subject)
            return ReplyHeaders(to: to, cc: cc, from: sender(of: origin.meta), subject: subject.isEmpty ? "" : "Re: \(subject)", origin: origin)
        }
        return ReplyHeaders(to: newReaders(key), cc: [], from: chosenSender, subject: reply.subject, origin: nil)
    }

    func newReaders(_ key: String) -> [Address] {
        let people = identity?.people ?? Conversations.fromKey(key).people
        return people.isEmpty ? [Address(name: me.name, email: me.email)] : people
    }
}
