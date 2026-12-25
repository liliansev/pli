import Foundation

/// Ce qu'on peut demander à une discussion. Tout est facultatif, et tout se cumule.
/// Même forme que la version web : `lib/validations/views.ts`.
public struct Criteria: Hashable, Sendable {
    public enum Kind: String, Codable, CaseIterable, Sendable {
        case people, group, channel
        public var title: String { switch self { case .people: "Personnes"; case .group: "Groupes"; case .channel: "Notifications" } }
    }
    /// Qui a écrit en dernier.
    public enum Turn: String, Codable, CaseIterable, Sendable {
        case answer, waiting
        public var title: String { self == .answer ? "À répondre" : "En attente de réponse" }
    }
    public enum Period: String, Codable, CaseIterable, Sendable {
        case day = "1d", week = "7d", month = "30d", quarter = "3m", overMonth = "old1m", overYear = "old1y"
        public var title: String {
            switch self {
            case .day: "24 heures"
            case .week: "7 jours"
            case .month: "30 jours"
            case .quarter: "3 mois"
            case .overMonth: "Plus d'un mois"
            case .overYear: "Plus d'un an"
            }
        }
        var days: Int { switch self { case .day: 1; case .week: 7; case .month, .overMonth: 30; case .quarter: 90; case .overYear: 365 } }
        var isOld: Bool { self == .overMonth || self == .overYear }
        var query: String { "\(isOld ? "older" : "newer")_than:\(days)d" }
        /// Un vieil échange est un échange sans rien de récent : c'est le dernier message qui compte.
        func holds(_ last: Date, now: Date = Date()) -> Bool { (last < now.addingTimeInterval(-Double(days) * 86_400)) == isOld }
    }

    public var kind: Kind?
    public var turn: Turn?
    public var (unread, starred, files) = (false, false, false)
    /// Au moins un de ces libellés.
    public var labels: Set<String> = []
    public var period: Period?
    /// Noms, adresses ou domaines, séparés par des virgules.
    public var who = ""
    public var words = ""
    public var without = ""

    public init() {}
    public init(_ change: (inout Criteria) -> Void) { change(&self) }

    /// Des espaces ne font pas un critère : deux filtres égaux s'écrivent toujours pareil.
    public var tidy: Criteria { with { ($0.who, $0.words, $0.without) = (who.trimmed, words.trimmed, without.trimmed) } }
    public var isEmpty: Bool { tidy == Criteria() }
    public func with(_ change: (inout Criteria) -> Void) -> Criteria { var copy = self; change(&copy); return copy }

    /// Seul Gmail peut répondre à ces critères : ils portent sur le contenu des messages.
    var needsGmail: Bool { files || !who.isEmpty || !words.isEmpty || !without.isEmpty }
}

extension Criteria: Codable {
    private enum Key: String, CodingKey { case kind, turn, unread, starred, files, labels, period, who, words, without }
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: Key.self)
        // Un critère inconnu, écrit par une version plus récente, ne fait pas perdre la vue.
        kind = try? c.decodeIfPresent(Kind.self, forKey: .kind)
        turn = try? c.decodeIfPresent(Turn.self, forKey: .turn)
        period = try? c.decodeIfPresent(Period.self, forKey: .period)
        unread = try c.decodeIfPresent(Bool.self, forKey: .unread) ?? false
        starred = try c.decodeIfPresent(Bool.self, forKey: .starred) ?? false
        files = try c.decodeIfPresent(Bool.self, forKey: .files) ?? false
        labels = try c.decodeIfPresent(Set<String>.self, forKey: .labels) ?? []
        who = try c.decodeIfPresent(String.self, forKey: .who) ?? ""
        words = try c.decodeIfPresent(String.self, forKey: .words) ?? ""
        without = try c.decodeIfPresent(String.self, forKey: .without) ?? ""
    }
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: Key.self)
        try c.encodeIfPresent(kind, forKey: .kind)
        try c.encodeIfPresent(turn, forKey: .turn)
        try c.encodeIfPresent(period, forKey: .period)
        for (on, key) in [(unread, Key.unread), (starred, .starred), (files, .files)] where on { try c.encode(true, forKey: key) }
        if !labels.isEmpty { try c.encode(labels.sorted(), forKey: .labels) }
        for (text, key) in [(who, Key.who), (words, .words), (without, .without)] where !text.isEmpty { try c.encode(text, forKey: key) }
    }
}

/* --- Lire un filtre --- */

extension Criteria {
    public struct Part: Identifiable, Sendable {
        public var id: String
        public var text: String
        /// Le filtre qui reste quand on retire ce critère.
        public var without: Criteria
    }
    /// Chaque critère en clair.
    public func parts(_ names: [MailLabel]) -> [Part] {
        var all: [Part] = []
        func add(_ id: String, _ text: String?, _ change: (inout Criteria) -> Void) { if let text { all.append(Part(id: id, text: text, without: with(change))) } }
        func typed(_ text: String, _ show: (String) -> String) -> String? { text.trimmed.isEmpty ? nil : show(text.trimmed) }
        add("unread", unread ? "Non lus" : nil) { $0.unread = false }
        add("turn", turn?.title) { $0.turn = nil }
        add("starred", starred ? "Favoris" : nil) { $0.starred = false }
        add("files", files ? "Pièce jointe" : nil) { $0.files = false }
        add("kind", kind?.title) { $0.kind = nil }
        add("who", typed(who) { "Avec \($0)" }) { $0.who = "" }
        for id in labels.sorted() { add("label-\(id)", names.first { $0.id == id }?.name ?? "Libellé supprimé") { $0.labels.remove(id) } }
        add("period", period?.title) { $0.period = nil }
        add("words", typed(words) { "« \($0) »" }) { $0.words = "" }
        add("without", typed(without) { "Sans « \($0) »" }) { $0.without = "" }
        return all
    }
}

/* --- Demander à Gmail --- */

extension Criteria {
    /// Un libellé supprimé ne doit rien trouver, plutôt que de laisser passer toute la boîte.
    private static let nothing = "label:pli-libelle-supprime"

    private static func quote(_ text: String) -> String {
        let clean = String(text.map { "\"{}()".contains($0) ? " " : $0 }).trimmed
        return clean.contains(where: \.isWhitespace) ? "\"\(clean)\"" : clean
    }
    /// Dans une recherche, Gmail écrit les libellés en minuscules et avec des tirets.
    static func term(label name: String) -> String { "label:" + String(name.lowercased().map { $0.isWhitespace || "/&|(){}\"".contains($0) ? "-" : $0 }) }

    /// Ce qu'il faut demander à Gmail pour ne rien manquer. `Mailbox` vérifie ensuite chaque discussion.
    ///
    /// L'API cherche message par message, pas dans tout l'échange. Un favori et un non-lu peuvent être deux messages du même fil,
    /// et mes réponses ne sont ni dans la boîte de réception ni sous le libellé du fil. On ne demande donc ensemble que
    /// ce qui peut être vrai d'un seul message : l'état le plus rare guide la recherche, le reste se lit sur place.
    func request(in folder: String, _ names: [MailLabel]) -> (label: String?, q: String?) {
        let c = tidy
        let base = Folder.query(folder)
        let isLabel = Folder(rawValue: folder) == nil && folder != "ALL"
        let known = c.labels.sorted().compactMap { id in names.first { $0.id == id } }
        if isLabel, !names.isEmpty, !names.contains(where: { $0.id == folder }) { return (nil, Self.nothing) }
        if !c.labels.isEmpty, known.isEmpty { return (nil, Self.nothing) }

        var terms: [String] = []
        let byLabel = isLabel || !known.isEmpty
        let byStar = !byLabel && c.starred
        let byUnread = !byLabel && !byStar && c.unread
        let byMe = !byLabel && !byStar && !byUnread && c.turn == .waiting && !c.files && c.words.isEmpty && folder != "ARCHIVE"
        if byStar { terms.append("is:starred") }
        if byUnread { terms.append("is:unread") }
        if byMe { terms.append("from:me") }
        if c.files { terms.append("has:attachment") }
        let people = c.who.split { ",;".contains($0) }.map { Self.quote(String($0)) }.filter { !$0.isEmpty }
        if !people.isEmpty { terms.append("{" + people.flatMap { ["from:\($0)", "to:\($0)"] }.joined(separator: " ") + "}") }
        // Une réponse récente dans un fil rangé ne porte pas toujours son libellé : la date se lit alors sur place.
        if let period = c.period, !byLabel, !byStar { terms.append(period.query) }
        if !c.words.isEmpty { terms.append(c.words.contains(" OR ") || c.words.contains("|") ? "(\(c.words))" : c.words) }
        terms += Pattern(#""[^"]+"|\S+"#).matches(c.without).map { "-" + $0[0].drop { $0 == "-" } }.filter { $0.count > 1 }

        var label = base.label
        if !isLabel, byLabel {
            if known.count > 1 { terms.append("{" + known.map { Self.term(label: $0.name) }.joined(separator: " ") + "}") }
            label = known.count == 1 ? known[0].id : nil
        } else if byStar || c.turn == .waiting { label = nil } else if let q = base.q { terms.insert(q, at: 0) }
        return (label, terms.isEmpty ? nil : terms.joined(separator: " "))
    }
}

/// Un filtre gardé sous un nom. Il ne change rien dans Gmail : les discussions y entrent et en sortent toutes seules.
public struct SavedView: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    public var name: String
    /// Où chercher : « ALL » pour toute la boîte, sinon un dossier ou un libellé.
    public var scope: String
    public var criteria: Criteria
    public init(id: String = "vue-\(UUID().uuidString.lowercased())", name: String = "", scope: String = "INBOX", criteria: Criteria = Criteria()) {
        (self.id, self.name, self.scope, self.criteria) = (id, name, scope, criteria)
    }

    public static let scopes = ["INBOX", "ALL", "ARCHIVE", "SENT"]
    /// Des vues utiles à presque tout le monde, à ajouter d'un geste.
    public static var examples: [SavedView] {
        [
            SavedView(name: "À répondre", criteria: Criteria { ($0.kind, $0.turn, $0.period) = (.people, .answer, .month) }),
            SavedView(name: "En attente de réponse", scope: "ALL", criteria: Criteria { ($0.kind, $0.turn, $0.period) = (.people, .waiting, .month) }),
            SavedView(name: "Avec pièce jointe", scope: "ALL", criteria: Criteria { ($0.files, $0.period) = (true, .quarter) }),
        ]
    }
    public static func title(of scope: String, _ labels: [MailLabel]) -> String {
        scope == "ALL" ? "Toute la boîte" : Folder(rawValue: scope)?.title ?? labels.first { $0.id == scope }?.name ?? "Libellé supprimé"
    }
}
