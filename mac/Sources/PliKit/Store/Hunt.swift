import Foundation

/// Une liste demandée à Gmail.
struct Search: Hashable, Sendable { var label: String?; var q: String? }

/// Ce qu'il faut demander à Gmail pour un filtre.
///
/// Gmail cherche message par message : demander « non lu et pièce jointe » d'un coup raterait un fil où ce sont deux messages.
/// On demande donc une liste par critère, puis on garde les fils présents partout.
struct Plan: Equatable, Sendable {
    /// Une seule de ces listes suffit. La réponse est complète quand les `enough` premières sont lues jusqu'au bout.
    struct Group: Equatable, Sendable {
        var lists: [Search]
        var enough: Int
        /// Un fil déjà lu suffit pour vérifier ce critère sur place.
        var local: Bool
        init(_ lists: [Search], enough: Int? = nil, local: Bool = false) { (self.lists, self.enough, self.local) = (lists.unique, min(enough ?? lists.count, lists.unique.count), local) }
    }
    /// Un fil doit être dans chaque groupe.
    var groups: [Group] = []
    /// Et dans aucune de ces listes. Elles se lisent en entier : en rater un bout montrerait ce qu'on ne veut pas voir.
    var minus: [Search] = []
    /// À écarter si on le sait déjà, pour éviter des lectures inutiles.
    var skips: [Search] = []
    /// « En attente » part de ce que j'ai envoyé, puis cherche ces personnes dans le dossier.
    var sent: Search?
    var folder = Search()
}

/// Avance dans les listes d'un filtre, page après page, et rend les fils qui répondent à tout.
@MainActor final class Hunt {
    private struct Trail { var refs: [ThreadRef] = []; var next: String?; var started = false; var done: Bool { started && next == nil } }
    let plan: Plan
    private let api: GmailAPI
    private var trails: [Search: Trail] = [:]
    private var taken: Set<String> = []

    /// Pages lues d'affilée avant de rendre la main : la suite attend qu'on la demande.
    private static let patience = 4
    /// Une liste à soustraire se lit jusque-là, soit vingt mille fils.
    private static let most = 40

    init(_ plan: Plan, _ api: GmailAPI) { (self.plan, self.api) = (plan, api) }

    private func isDone(_ group: Plan.Group) -> Bool { group.lists.prefix(group.enough).allSatisfy { trails[$0]?.done == true } }
    /// Les groupes qui comptent encore. Quand l'un d'eux tient en quelques fils, ce que Pli sait vérifier seul ne vaut plus une longue lecture.
    private var useful: [Plan.Group] {
        let short = plan.groups.contains { isDone($0) && ids(of: $0).count <= 100 }
        return plan.groups.filter { !$0.local || isDone($0) || !short }
    }
    private func ids(of group: Plan.Group) -> Set<String> { Set(group.lists.flatMap { trails[$0]?.refs.map(\.id) ?? [] }) }

    /// Tout ce que Gmail pouvait donner a été lu.
    var isComplete: Bool { plan.sent.map { trails[$0]?.done == true } ?? useful.allSatisfy(isDone) }
    var isOver: Bool { isComplete && fresh.isEmpty }

    private var fresh: [ThreadRef] {
        if let sent = plan.sent { return (trails[sent]?.refs ?? []).filter { !taken.contains($0.id) } }
        guard let first = useful.min(by: { ids(of: $0).count < ids(of: $1).count }) else { return [] }
        let others = useful.filter { $0 != first }.map(ids)
        let away = Set((plan.minus + plan.skips).flatMap { trails[$0]?.refs.map(\.id) ?? [] }).union(taken)
        var seen = away
        return first.lists.flatMap { trails[$0]?.refs ?? [] }.filter { ref in others.allSatisfy { $0.contains(ref.id) } && seen.insert(ref.id).inserted }
    }

    private func turn(_ searches: [Search], _ priority: Pace.Priority) async throws {
        let wanted = searches.unique.filter { trails[$0]?.done != true }.map { ($0, trails[$0]?.next) }
        for (search, list) in try await pool(wanted, 6, { [api] in ($0.0, try await api.threads(label: $0.0.label, q: $0.0.q, page: $0.1, max: 500, priority: priority)) }) {
            var trail = trails[search] ?? Trail()
            (trail.refs, trail.next, trail.started) = (trail.refs + list.threads, list.next, true)
            trails[search] = trail
        }
    }
    private func finish(_ searches: [Search], _ priority: Pace.Priority) async throws {
        for _ in 0..<Self.most where searches.contains(where: { trails[$0]?.done != true }) { try await turn(searches, priority) }
    }

    /// Les prochains fils à lire. Peut n'en rendre aucun alors qu'il reste des pages : `isOver` le dit.
    func next(_ size: Int, _ priority: Pace.Priority) async throws -> [ThreadRef] {
        let open = plan.sent.map { [$0] } ?? useful.filter { !isDone($0) }.flatMap(\.lists)
        if trails.isEmpty {
            async let away: Void = finish(plan.minus, priority)
            async let start: Void = turn(open + plan.skips, priority)
            _ = try await (away, start)
        }
        for _ in 0..<Self.patience where fresh.count < size && !isComplete {
            try await turn(plan.sent.map { [$0] } ?? useful.filter { !isDone($0) }.flatMap(\.lists), priority)
        }
        let found = Array(fresh.prefix(size))
        taken.formUnion(found.map(\.id))
        return found
    }

    /// Leur lecture a échoué : « Réessayer » doit les retrouver.
    func giveBack(_ refs: [ThreadRef]) { taken.subtract(refs.map(\.id)) }

    /// Les fils de ces personnes, dans le dossier et avec tous les autres critères.
    func threads(with people: [Address], _ priority: Pace.Priority) async throws -> [ThreadRef] {
        let strict = plan.groups.filter { !$0.local }
        async let away: Void = finish(plan.minus, priority)
        async let lists: Void = finish(strict.flatMap { $0.lists.prefix($0.enough) }, priority)
        _ = try await (away, lists)
        var found: [ThreadRef] = []
        for start in stride(from: 0, to: people.count, by: Conversations.crowd) {
            let q = [plan.folder.q, Conversations.query(with: Array(people[start..<min(start + Conversations.crowd, people.count)]))].compactMap { $0 }.joined(separator: " ")
            found += try await api.threads(label: plan.folder.label, q: q, max: 500, priority: priority).threads
        }
        let away2 = Set(plan.minus.flatMap { trails[$0]?.refs.map(\.id) ?? [] }), sets = strict.map(ids)
        var seen = away2
        return found.filter { ref in sets.allSatisfy { $0.contains(ref.id) } && seen.insert(ref.id).inserted }
    }
}

extension Conversations {
    /// Autant de personnes par demande : au-delà, l'adresse de la requête devient trop longue.
    static let crowd = 20
    static func query(with people: [Address]) -> String { "{" + people.flatMap { ["from:\($0.email)", "to:\($0.email)", "cc:\($0.email)"] }.joined(separator: " ") + "}" }
}

extension Criteria {
    /// Un libellé supprimé ne doit rien trouver, plutôt que de laisser passer toute la boîte.
    private static let nothing = Search(q: "label:pli-libelle-supprime")

    private static let operators = Pattern(#"^(from|to|cc|bcc|de|à):"#, .caseInsensitive)
    private static func bare(_ text: String) -> String {
        String(text.map { "\"{}()".contains($0) ? " " : $0 }).trimmed
    }
    private static func quote(_ text: String) -> String? {
        var clean = bare(text)
        while clean.hasPrefix("-") { clean = String(clean.dropFirst()).trimmed }
        guard clean.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        return clean.contains(where: \.isWhitespace) ? "\"\(clean)\"" : clean
    }
    private static func list(_ text: String) -> [String] { text.split { ",;".contains($0) }.map(String.init) }

    /// « Léa, studio.fr » : chacun dans un sens ou dans l'autre.
    private var people: [String] { Self.list(who).compactMap { Self.quote(Self.operators.replace($0.trimmed)) } }
    /// Les mots tels quels, avec leur syntaxe Gmail, mais sans guillemet ni parenthèse laissés ouverts.
    private var text: String? {
        var clean = words.trimmed
        if clean.count(where: { $0 == "\"" }) % 2 == 1 { clean += "\"" }
        if clean.count(where: { $0 == "(" }) != clean.count(where: { $0 == ")" }) { clean = clean.filter { !"()".contains($0) } }
        if clean.count(where: { $0 == "{" }) != clean.count(where: { $0 == "}" }) { clean = clean.filter { !"{}".contains($0) } }
        return clean.contains { $0.isLetter || $0.isNumber } ? "(\(clean))" : nil
    }
    /// « facture, bon de commande » : deux choses à écarter. Une suite de mots sans virgule est une phrase.
    private var refused: [String] {
        Self.list(Pattern(" (OR|\\|) ").replace(without, ",")).flatMap { part in
            part.count(where: { $0 == "\"" }) > 1 ? Pattern(#""[^"]+"|[^\s"]+"#).matches(part).compactMap { Self.quote($0[0]) } : [Self.quote(part)].compactMap { $0 }
        }
    }

    /// Gmail écarte un message dès qu'il porte une invitation : celui qui apporte aussi un document se demande à part.
    static let documents = ["has:attachment -filename:ics", "has:attachment filename:ics {" + ["pdf", "doc", "docx", "xls", "xlsx", "ppt", "pptx", "csv", "txt", "zip", "pages", "numbers", "key"].map { "filename:\($0)" }.joined(separator: " ") + "}"]

    /// La même demande pour ce Mac. `nil` quand elle dépend de quelque chose que seul Gmail sait :
    /// qui a écrit en dernier demande d'avoir tout lu.
    func asks(in folder: String, search: String, mine: Set<String>, labels names: [MailLabel], skipsInvitations: Bool = false) -> (all: [Query], none: [Query])? {
        let c = tidy
        guard c.turn == nil, let place = Query(folder: folder) else { return nil }
        var all: [Query] = [], none: [Query] = []
        let who = c.people.isEmpty ? nil : "{" + c.people.flatMap { ["from:\($0)", "to:\($0)"] }.joined(separator: " ") + "}"
        for q in [search.isEmpty ? nil : search, who, c.text].compactMap({ $0 }) {
            guard let query = Query(q, mine: mine, labels: names), !query.isTooShort else { return nil }
            all.append(query)
        }
        if !c.refused.isEmpty {
            guard let query = Query("{" + c.refused.joined(separator: " ") + "}", mine: mine, labels: names) else { return nil }
            none.append(query)
        }
        if c.files { all.append(skipsInvitations ? .documents : .files) }
        if c.unread { all.append(.label("UNREAD")) }
        if c.starred { all.append(.label("STARRED")) }
        if !c.labels.isEmpty { all.append(.any(c.labels.sorted().map { .label($0) })) }
        if let period = c.period { if period.isOld { none.append(.since(period.cutoff)) } else { all.append(.since(period.cutoff)) } }
        if folder != "ALL" || all.isEmpty { all.append(place) }
        return (all, none)
    }

    func plan(in folder: String, _ names: [MailLabel], search: String = "", skipsInvitations: Bool = false) -> Plan {
        let c = tidy
        var plan = Plan()
        let base = Folder.query(folder)
        plan.folder = Search(label: base.label, q: base.q)
        let isLabel = Folder(rawValue: folder) == nil && folder != "ALL"
        let known = c.labels.sorted().filter { id in names.contains { $0.id == id } }
        if (isLabel && !names.isEmpty && !names.contains { $0.id == folder }) || (!c.labels.isEmpty && known.isEmpty) {
            plan.groups = [Plan.Group([Self.nothing])]
            return plan
        }
        let label = base.label
        let here = { (q: String) in Search(label: label, q: q) }
        let anywhere = { (q: String) in Search(q: q) }

        if !search.isEmpty { plan.groups.append(Plan.Group([anywhere(search)])) }
        // Dans la boîte, ses propres non-lus suffisent : un non-lu archivé dans un fil encore en boîte est rarissime.
        // Ailleurs, la réponse non lue n'a ni le libellé du fil, ni celui des envois.
        if c.unread { plan.groups.append(Plan.Group(folder == "INBOX" ? [here("is:unread"), anywhere("is:unread")] : [anywhere("is:unread")], enough: 1, local: true)) }
        if c.starred { plan.groups.append(Plan.Group([anywhere("is:starred")], local: true)) }
        if !known.isEmpty { plan.groups.append(Plan.Group(known.map { Search(label: $0) }, local: true)) }
        if c.files, skipsInvitations { plan.groups.append(Plan.Group(Self.documents.map(anywhere) + Self.documents.map(here), enough: 2)) }
        for q in [c.files && !skipsInvitations ? "has:attachment" : nil, c.people.isEmpty ? nil : "{" + c.people.flatMap { ["from:\($0)", "to:\($0)", "cc:\($0)"] }.joined(separator: " ") + "}", c.text] {
            if let q { plan.groups.append(Plan.Group([anywhere(q), here(q)], enough: 1)) }
        }
        if !c.refused.isEmpty { plan.minus = [anywhere("{" + c.refused.joined(separator: " ") + "}")] }

        if c.turn == .waiting {
            plan.sent = anywhere(["in:sent", c.period.flatMap { $0.isOld ? nil : $0.query }].compactMap { $0 }.joined(separator: " "))
            // Toute la boîte ou les envois, sans autre critère : ce que j'ai envoyé est déjà la réponse.
            if folder == "ALL" || folder == "SENT", plan.groups.isEmpty, plan.minus.isEmpty { return plan }
        } else if let period = c.period, period.isOld {
            // Si tout le fil est vieux, son message dans ce dossier l'est aussi.
            plan.groups.append(Plan.Group([here([base.q, period.query].compactMap { $0 }.joined(separator: " "))], local: true))
            plan.skips = [anywhere("newer_than:\(period.days)d")]
            return plan
        } else if let period = c.period {
            // Ma réponse récente à un vieux message n'a pas l'étiquette de la boîte de réception.
            let inbox = folder == "INBOX"
            if c.turn == .answer { plan.groups.append(Plan.Group([inbox ? here(period.query) : anywhere("-in:sent \(period.query)")], local: true)) }
            else { plan.groups.append(Plan.Group(inbox ? [here(period.query), Search(label: "SENT", q: period.query)] : [anywhere(period.query)], local: true)) }
        }
        if folder != "ALL" || (plan.groups.isEmpty && plan.sent == nil) { plan.groups.append(Plan.Group([plan.folder], local: true)) }
        return plan
    }
}
