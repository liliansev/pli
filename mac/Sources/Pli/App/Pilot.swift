#if DEBUG
import AppKit
import PliKit

/// Conduit l'app pendant les essais, sans prendre la main sur le Mac. Absent des versions livrées.
@MainActor final class Pilot {
    static let shared = Pilot()
    func start(_ app: AppModel) {}
}
#endif
