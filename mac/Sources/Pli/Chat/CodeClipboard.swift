import AppKit

/// La copie survit à la fermeture de la discussion. Seul le numéro de
/// changement du presse-papiers est conservé pendant les deux minutes.
@MainActor final class CodeClipboard {
    static var shared = CodeClipboard(board: .general)
    private let board: NSPasteboard
    private var change: Int?
    private var expiry: Task<Void, Never>?

    init(board: NSPasteboard) { self.board = board }

    func copy(_ code: String) -> Bool {
        let item = NSPasteboardItem()
        guard item.setString(code, forType: .string) else { return false }
        // Signaler aussi aux gestionnaires d'historique qu'il s'agit d'une copie sensible.
        item.setData(Data(), forType: .init("org.nspasteboard.ConcealedType"))
        item.setData(Data(), forType: .init("org.nspasteboard.TransientType"))
        board.prepareForNewContents(with: .currentHostOnly)
        guard board.writeObjects([item]) else { return false }
        let stamp = board.changeCount
        change = stamp
        expiry?.cancel()
        let deadline = ContinuousClock.now + .seconds(120)
        expiry = Task {
            do { try await Task.sleep(until: deadline, tolerance: .milliseconds(100)) } catch { return }
            if change == stamp { clearIfUnchanged() }
        }
        return true
    }

    func clearIfUnchanged() {
        guard let change else { return }
        self.change = nil
        if board.changeCount == change { board.clearContents() }
    }
}
