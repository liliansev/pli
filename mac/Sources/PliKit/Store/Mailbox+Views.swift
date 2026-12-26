import Foundation

/// Les vues : des filtres gardés sous un nom, propres à ce Mac et à ce compte.
extension Mailbox {
    /// Ce que donnerait un filtre, avant de le garder.
    public struct Found: Equatable, Sendable {
        public var count = 0
        public var more = false
        public var isReady = false
    }

    public internal(set) var views: [SavedView] {
        get { preferences.views[me.email] ?? [] }
        set { preferences.views[me.email] = newValue }
    }
    /// Une recherche explore toute la boîte. Elle ne modifie pas la vue qui se trouve dessous.
    var underlyingView: SavedView? { views.first { $0.id == view } }
    public var saved: SavedView? { isSearching ? nil : underlyingView }
    /// Le dossier où la liste cherche.
    public var folder: String { isSearching ? "ALL" : saved?.scope ?? view }
    /// Les filtres ne sont plus ceux que la vue a gardés.
    public var isChanged: Bool { saved.map { $0.criteria.tidy != criteria.tidy } ?? false }
    /// Les rappels, les brouillons, le carnet, la corbeille et les spams se parcourent, ils ne se filtrent pas.
    public var canFilter: Bool { isSearching || !(isElsewhere || view == Folder.draft.rawValue || view == Folder.reminders.rawValue || isTodoList || isDirectory) }
    public var canCreateViewFromList: Bool { canFilter && saved == nil && (isSearching || !criteria.isEmpty) }

    /// Le filtre affiché, prêt à devenir une vue.
    public var draftView: SavedView {
        var next = criteria.tidy
        if splits, next.kind == nil { next.kind = Criteria.Kind(shelf) }
        // Les favoris sont un critère, pas un dossier où chercher.
        if folder == Folder.starred.rawValue { next.starred = true }
        if isSearching { next.words = [search, next.words].filter { !$0.isEmpty }.joined(separator: " ") }
        return SavedView(scope: folder == Folder.starred.rawValue ? "ALL" : folder, criteria: next)
    }

    /// Crée la vue ou remplace celle qui porte le même identifiant, puis l'ouvre.
    public func save(_ view: SavedView) {
        var view = view
        (view.name, view.criteria) = (view.name.trimmed, view.criteria.tidy)
        guard !view.name.isEmpty, !view.criteria.isEmpty else { return }
        let before = views
        if let at = views.firstIndex(where: { $0.id == view.id }) { views[at] = view } else { views.append(view) }
        let isNew = before.count != views.count
        if self.view == view.id { filter(view.criteria) } else { setView(view.id) }
        viewsChanged()
        show(isNew ? "Vue « \(view.name) » créée" : "Vue « \(view.name) » enregistrée") { [weak self] in self?.bringBack(before) }
    }
    public func remove(_ view: SavedView) {
        let before = views
        let wasOpen = self.view == view.id
        if wasOpen { setView(Folder.inbox.rawValue) }
        views.removeAll { $0.id == view.id }
        viewsChanged()
        show("Vue « \(view.name) » supprimée") { [weak self] in
            self?.bringBack(before)
            if wasOpen { self?.setView(view.id) }
        }
    }
    public func moveViews(_ from: IndexSet, _ to: Int) {
        let moving = from.map { views[$0] }
        var rest = views.enumerated().filter { !from.contains($0.offset) }.map(\.element)
        rest.insert(contentsOf: moving, at: min(to - from.count { $0 < to }, rest.count))
        views = rest
    }
    private func bringBack(_ before: [SavedView]) {
        let open = saved
        views = before
        if let open {
            if let now = saved { if now.criteria != open.criteria { filter(now.criteria) } } else { setView(Folder.inbox.rawValue) }
        }
        viewsChanged()
    }
    private func viewsChanged() {
        rebuild()
        Task { await loadViewCounts() }
    }
}
