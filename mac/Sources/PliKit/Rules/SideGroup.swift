import Foundation

/// Ce qui se replie dans la barre latérale. Les libellés ont en plus leur propre arbre.
public enum SideGroup: String, CaseIterable, Sendable {
    /// Notifications, et les autres catégories dessous.
    case news
    case folders, views, labels

    /// Ce qu'on ouvre une fois de temps en temps n'occupe pas la barre d'office.
    static let foldedAtFirst: [SideGroup] = [.news, .folders]
}

extension Folder {
    /// Le courrier rangé, par opposition à ce qui attend quelque chose de toi.
    public static let tidy: [Folder] = [.starred, .sent, .draft, .archive, .spam, .trash]
}

extension Mailbox {
    /// Notifications et les catégories choisies dans les réglages.
    public var sideShelves: [Shelf] { preferences.splitsInbox ? preferences.inboxShelves.filter { $0 != .people } : [] }

    public func isFolded(_ group: SideGroup) -> Bool { preferences.foldedGroups.contains(group) }
    public func toggle(_ group: SideGroup) {
        if preferences.foldedGroups.remove(group) == nil { preferences.foldedGroups.insert(group) }
    }

    /// Un groupe replié garde à l'écran la ligne choisie : on sait toujours où l'on est.
    public func shown<Row>(_ rows: [Row], in group: SideGroup, isChosen: (Row) -> Bool) -> [Row] {
        isFolded(group) ? rows.filter(isChosen) : rows
    }
    /// Replier ne changerait rien si la seule ligne du groupe est celle qu'on regarde, ou s'il n'y en a aucune : pas de flèche pour rien.
    public func folds<Row>(_ rows: [Row], isChosen: (Row) -> Bool) -> Bool { !rows.allSatisfy(isChosen) }
    /// Repliées, les catégories ne perdent aucun non lu : leur ligne les compte toutes.
    public var foldedNews: Int { (isFolded(.news) ? sideShelves : [.news]).reduce(0) { $0 + unread(Folder.inbox.rawValue, $1) } }
}
