import Foundation
import Observation

/// Réglages propres à ce Mac.
@MainActor @Observable public final class Preferences {
    public var grouping: Grouping { didSet { defaults.set(grouping.rawValue, forKey: "grouping") } }
    /// Les personnes d'un côté, les notifications de l'autre. `Mailbox.split` la change et met l'écran à jour.
    public internal(set) var splitsInbox: Bool { didSet { defaults.set(splitsInbox, forKey: "splitsInbox") } }
    /// Expéditeurs rangés à la main d'un côté ou de l'autre.
    var shelves: [String: String] { didSet { defaults.set(shelves, forKey: "shelves") } }
    public var enterSends: Bool { didSet { defaults.set(enterSends, forKey: "enterSends") } }
    public var undoSeconds: Int { didSet { defaults.set(undoSeconds, forKey: "undoSeconds") } }
    public var blockImages: Bool { didSet { defaults.set(blockImages, forKey: "blockImages") } }
    /// Expéditeurs dont on montre toujours les images.
    public var imageSenders: Set<String> { didSet { defaults.set(imageSenders.sorted(), forKey: "imageSenders") } }
    public var signReplies: Bool { didSet { defaults.set(signReplies, forKey: "signReplies") } }
    public var notifications: Bool { didSet { defaults.set(notifications, forKey: "notifications") } }
    /// Textes commencés mais pas envoyés, par discussion.
    var unsent: [String: String] { didSet { defaults.set(unsent, forKey: "unsent") } }

    /// Les vues de chaque compte. `Mailbox.views` donne celles du compte ouvert.
    var views: [String: [SavedView]] { didSet { defaults.set(try? JSONEncoder().encode(views), forKey: "views") } }
    /// Les identifiants de libellés sont propres à chaque boîte.
    var foldedLabels: [String: [String]] { didSet { defaults.set(foldedLabels, forKey: "foldedLabels") } }

    /// À la déconnexion, rien de ce qu'on écrivait ni aucune adresse ne reste sur ce Mac.
    func forgetTexts(_ account: String?) {
        (unsent, imageSenders, shelves) = ([:], [], [:])
        // Quitter la démo ne touche pas aux vues de la vraie boîte.
        if let account {
            views[account] = nil
            foldedLabels[account] = nil
        }
    }

    @ObservationIgnored private let defaults: UserDefaults

    public init(_ defaults: UserDefaults = .standard) {
        self.defaults = defaults
        defaults.register(defaults: ["splitsInbox": true, "enterSends": true, "undoSeconds": 5])
        grouping = Grouping(rawValue: defaults.string(forKey: "grouping") ?? "") ?? .person
        splitsInbox = defaults.bool(forKey: "splitsInbox")
        shelves = defaults.dictionary(forKey: "shelves") as? [String: String] ?? [:]
        enterSends = defaults.bool(forKey: "enterSends")
        undoSeconds = defaults.integer(forKey: "undoSeconds")
        blockImages = defaults.bool(forKey: "blockImages")
        imageSenders = Set(defaults.stringArray(forKey: "imageSenders") ?? [])
        signReplies = defaults.bool(forKey: "signReplies")
        notifications = defaults.bool(forKey: "notifications")
        views = defaults.data(forKey: "views").flatMap { try? JSONDecoder().decode([String: [SavedView]].self, from: $0) } ?? [:]
        foldedLabels = defaults.dictionary(forKey: "foldedLabels") as? [String: [String]] ?? [:]
        unsent = defaults.dictionary(forKey: "unsent") as? [String: String] ?? [:]
    }
}
