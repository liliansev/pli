import AppKit
import Sparkle

/// Les nouvelles versions : Sparkle les télécharge seul et les pose quand on quitte Pli. Sans adresse où les chercher (`SUFeedURL`), rien ne démarre.
@MainActor @Observable final class Updates: NSObject, SPUUpdaterDelegate {
    static let shared = Updates()
    /// Une version téléchargée attend que Pli se ferme.
    private(set) var isReady = false
    let isOn = Bundle.main.object(forInfoDictionaryKey: "SUFeedURL") != nil

    @ObservationIgnored private var controller: SPUStandardUpdaterController?
    @ObservationIgnored private var relaunch: (() -> Void)?

    func start() {
        guard isOn, controller == nil else { return }
        controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: self, userDriverDelegate: nil)
        askToMove()
    }
    /// Au même endroit : chercher, ou poser celle qui attend.
    func act() {
        if let relaunch { relaunch() } else { controller?.checkForUpdates(nil) }
    }

    func updater(_ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem, immediateInstallationBlock immediateInstallHandler: @escaping () -> Void) -> Bool {
        (relaunch, isReady) = (immediateInstallHandler, true)
        return true
    }

    /// Ouverte depuis l'image disque ou les téléchargements, macOS lance une copie en lecture seule : elle ne pourrait jamais se mettre à jour.
    private func askToMove() {
        let path = Bundle.main.bundlePath
        guard path.contains("/AppTranslocation/") || path.hasPrefix("/Volumes/") else { return }
        let alert = NSAlert()
        alert.messageText = "Range d’abord Pli dans Applications"
        alert.informativeText = "Quitte Pli, glisse son icône dans le dossier Applications, puis ouvre-la de là. Sinon, les nouvelles versions ne pourront pas s’installer."
        alert.addButton(withTitle: "Quitter")
        alert.addButton(withTitle: "Plus tard")
        if alert.runModal() == .alertFirstButtonReturn { NSApp.terminate(nil) }
    }
}
