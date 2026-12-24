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

    /// À la déconnexion, rien de ce qu'on écrivait ni aucune adresse ne reste sur ce Mac.
    func forgetTexts() { (unsent, imageSenders, shelves) = ([:], [], [:]) }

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
        unsent = defaults.dictionary(forKey: "unsent") as? [String: String] ?? [:]
    }
}
