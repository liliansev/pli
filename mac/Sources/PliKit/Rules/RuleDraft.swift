import Foundation

/// Une règle en cours d'écriture : tout ce qu'un filtre Gmail sait faire, en champs simples à remplir.
public struct RuleDraft: Hashable, Sendable {
    public enum Importance: String, CaseIterable, Sendable {
        case auto, always, never
        public var title: String { switch self { case .auto: "Laisser Gmail décider"; case .always: "Toujours"; case .never: "Jamais" } }
    }
    public enum Unit: Int, CaseIterable, Sendable {
        case byte = 1, kilo = 1024, mega = 1_048_576
        public var title: String { switch self { case .byte: "octets"; case .kilo: "Ko"; case .mega: "Mo" } }
    }
    public static let categories = [("CATEGORY_PERSONAL", "Principale"), ("CATEGORY_SOCIAL", "Réseaux sociaux"), ("CATEGORY_UPDATES", "Notifications"), ("CATEGORY_FORUMS", "Forums"), ("CATEGORY_PROMOTIONS", "Promotions")]

    public var (from, to, subject, words, without) = ("", "", "", "", "")
    public var hasFile = false
    public var isSized = false
    public var isLarger = true
    public var size = 5
    public var unit = Unit.mega
    public var (archives, reads, stars, trashes, sparesSpam) = (false, false, false, false, false)
    public var importance = Importance.auto
    public var category = ""
    public var label = ""
    public var forward = ""
    /// Ce que Gmail connaît et que ces champs ne montrent pas. On le rend tel quel.
    private var excludesChats: Bool?
    private var (moreAdded, moreRemoved): ([String], [String]) = ([], [])

    public init(from: String = "") { self.from = from }
    public init(_ rule: FilterRule) {
        let (c, a) = (rule.criteria, rule.action)
        (from, to, subject, words, without) = (c.from ?? "", c.to ?? "", c.subject ?? "", c.query ?? "", c.negatedQuery ?? "")
        (hasFile, excludesChats, forward) = (c.hasAttachment ?? false, c.excludeChats, a.forward ?? "")
        if let bytes = c.size, bytes > 0, c.sizeComparison == "larger" || c.sizeComparison == "smaller" {
            unit = Unit.allCases.last { bytes % $0.rawValue == 0 } ?? .byte
            (isSized, isLarger, size) = (true, c.sizeComparison == "larger", bytes / unit.rawValue)
        }
        for id in a.addLabelIds ?? [] {
            switch id {
            case "STARRED": stars = true
            case "TRASH": trashes = true
            case "IMPORTANT": importance = .always
            case _ where category.isEmpty && Self.categories.contains { $0.0 == id }: category = id
            case _ where label.isEmpty && id.hasPrefix("Label_"): label = id
            default: moreAdded.append(id)
            }
        }
        for id in a.removeLabelIds ?? [] {
            switch id {
            case "INBOX": archives = true
            case "UNREAD": reads = true
            case "SPAM": sparesSpam = true
            case "IMPORTANT": importance = .never
            default: moreRemoved.append(id)
            }
        }
    }

    private func clean(_ text: String) -> String? { let text = text.trimmingCharacters(in: .whitespacesAndNewlines); return text.isEmpty ? nil : text }
    public var criteria: FilterCriteria {
        var c = FilterCriteria(from: clean(from), to: clean(to), subject: clean(subject), query: clean(words), hasAttachment: hasFile ? true : nil)
        (c.negatedQuery, c.excludeChats) = (clean(without), excludesChats)
        if isSized, size > 0 { (c.size, c.sizeComparison) = (size.multipliedReportingOverflow(by: unit.rawValue).overflow ? Int(Int32.max) : min(size * unit.rawValue, Int(Int32.max)), isLarger ? "larger" : "smaller") }
        return c
    }
    public var action: FilterAction {
        let add = [(stars, "STARRED"), (trashes, "TRASH"), (importance == .always, "IMPORTANT"), (!category.isEmpty, category), (!label.isEmpty, label)].filter(\.0).map(\.1) + moreAdded
        let remove = [(archives, "INBOX"), (reads, "UNREAD"), (sparesSpam, "SPAM"), (importance == .never, "IMPORTANT")].filter(\.0).map(\.1) + moreRemoved
        return FilterAction(addLabelIds: add.isEmpty ? nil : add, removeLabelIds: remove.isEmpty ? nil : remove, forward: clean(forward))
    }
    public var hasCriteria: Bool { criteria.search != nil }
    public var isReady: Bool { hasCriteria && action != FilterAction() }
}

extension FilterCriteria {
    /// La recherche Gmail qui retrouve les e-mails reçus répondant à ces critères. Rien si aucun critère n'est rempli.
    public var search: String? {
        func wrap(_ text: String) -> String { text.contains(where: \.isWhitespace) ? "(\(text))" : text }
        var parts: [String] = []
        if let from { parts.append("from:\(wrap(from))") }
        if let to { parts.append("to:\(wrap(to))") }
        if let subject { parts.append("subject:\"\(subject.replacingOccurrences(of: "\"", with: " "))\"") }
        if let query { parts.append(query.contains(" OR ") || query.contains("|") ? "(\(query))" : query) }
        if hasAttachment == true { parts.append("has:attachment") }
        if let size, let sizeComparison, size > 0 { parts.append("\(sizeComparison):\(size)") }
        // Un seul des mots exclus suffit à écarter l'e-mail : dans le doute, on en range moins.
        if let negatedQuery { parts.append("-{\(negatedQuery)}") }
        guard !parts.isEmpty else { return nil }
        // Une règle ne touche que ce qui arrive.
        return (parts + ["-in:sent", "-in:drafts", "-in:chats"]).joined(separator: " ")
    }
}

extension FilterRule {
    /// La règle en une phrase : quand elle s'applique, et ce qu'elle fait.
    public func words(_ labels: [MailLabel]) -> (when: String, then: String) {
        let (c, d) = (criteria, RuleDraft(self))
        let when = [
            c.from.map { "de \($0)" }, c.to.map { "à \($0)" }, c.subject.map { "objet « \($0) »" }, c.query.map { "contient « \($0) »" }, c.negatedQuery.map { "sans « \($0) »" },
            c.hasAttachment == true ? "avec pièce jointe" : nil, d.isSized ? "\(d.isLarger ? "plus" : "moins") de \(d.size) \(d.unit.title)" : nil,
        ].compactMap { $0 }
        let names = (action.addLabelIds ?? []).compactMap { id in labels.first { $0.id == id && $0.isUser }.map { "libellé « \($0.name) »" } }
        let then = [
            (d.archives, "archiver"), (d.reads, "marquer comme lu"), (d.stars, "ajouter aux favoris"), (d.trashes, "mettre à la corbeille"), (d.sparesSpam, "jamais en spam"),
            (d.importance == .always, "marquer comme important"), (d.importance == .never, "jamais important"),
            (!d.category.isEmpty, "catégorie \(RuleDraft.categories.first { $0.0 == d.category }?.1 ?? "")"), (!d.forward.isEmpty, "transférer à \(d.forward)"),
        ].filter(\.0).map(\.1) + names
        return (when.isEmpty ? "critère réglé dans Gmail" : when.joined(separator: ", "), then.isEmpty ? "action réglée dans Gmail" : then.joined(separator: ", "))
    }
    /// Vise-t-elle cet expéditeur, seul ou avec toute son entreprise ?
    public func aims(at email: String) -> Bool {
        guard let from = criteria.from?.lowercased(), let domain = email.split(separator: "@").last?.lowercased() else { return false }
        return from.split { " (){}|".contains($0) }.contains { [email.lowercased(), "@\(domain)", domain].contains(String($0)) }
    }
}
