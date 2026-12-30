import Foundation

/// Le chemin parcouru, pour le bouton « retour » de la souris et son voisin « avancer ».
public struct Trail: Equatable, Sendable {
    /// Une liste, ou l'accueil, avec la discussion qui y est ouverte.
    public struct Place: Hashable, Sendable {
        public var view: String
        public var shelf = Shelf.people
        public var isHome = false
        public var key: String?
        func sharesList(with other: Place) -> Bool { (view, shelf, isHome) == (other.view, other.shelf, other.isHome) }
    }

    public private(set) var places: [Place] = []
    private var at = -1
    public var current: Place? { places.indices.contains(at) ? places[at] : nil }
    public init() {}

    /// `alone` : la discussion occupe toute la place, sans la liste à côté.
    public mutating func visit(_ place: Place, alone: Bool) {
        guard let now = current, now != place else { return current == nil ? push(place) : () }
        guard place.sharesList(with: now) else { return push(place) }
        if place.key == nil {
            // Refermer une discussion qui cachait sa liste, c'est déjà revenir.
            if alone, at > 0, places[at - 1] == place { at -= 1 } else { push(place) }
        } else if now.key == nil ? !alone : alone {
            // La liste seule n'est pas une étape quand on la voit toujours. Et là où elle est cachée, on revient à elle, pas à la voisine.
            replace(place)
        } else { push(place) }
    }

    /// Remonte, ou redescend, jusqu'au premier endroit qui s'ouvre encore. `go` y va, et dit où l'on est arrivé.
    @discardableResult public mutating func move(_ step: Int, _ go: (Place) -> Place?) -> Bool {
        var next = at + step
        while places.indices.contains(next) {
            if let reached = go(places[next]) {
                (at, places[next]) = (next, reached)
                return true
            }
            next += step
        }
        return false
    }

    private mutating func push(_ place: Place) {
        places = Array((places.prefix(at + 1) + [place]).suffix(100))
        at = places.count - 1
    }
    private mutating func replace(_ place: Place) {
        places = places.prefix(at) + [place]
    }
}

extension Mailbox {
    /// Là où l'on est. Rien pendant le tri ou une recherche : on n'y revient pas, on en sort.
    public var place: Trail.Place? {
        sorting != nil || isSearching ? nil : Trail.Place(view: view, shelf: shelf, isHome: isHome, key: isDraftList ? openDraft?.id ?? openKey : openKey)
    }

    /// Retourne à un endroit déjà vu, et dit où l'on arrive. Rien : il n'existe plus, et l'écran n'a pas bougé.
    public func revisit(_ place: Trail.Place) -> Trail.Place? {
        if place.isHome {
            goHome()
            if let key = place.key { open(key) }
            return self.place
        }
        guard Folder(rawValue: place.view) != nil || labels.contains(where: { $0.id == place.view }) || views.contains(where: { $0.id == place.view }) else { return nil }
        let isHere = self.place.map { ($0.view, $0.shelf, $0.isHome) == (place.view, place.shelf, false) } == true
        // Rangée depuis : revenir à une discussion partie de cette liste ne montrerait qu'une ligne absente.
        if isHere, let key = place.key, !holds(key) { return nil }
        setView(place.view, place.shelf)
        if let key = place.key { if holds(key) { if isDraft(key) { pickedDrafts = [key] } else { open(key) } } } else { close() }
        return self.place
    }
    private func isDraft(_ key: String) -> Bool { isDraftList && shownDrafts.contains { $0.id == key } }
    private func holds(_ key: String) -> Bool { isDraft(key) || isDirectory || isTodoList || status == .loading || shown.contains { $0.key == key } }
}
