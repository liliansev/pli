import PliKit
import SwiftUI

/// La durée habituelle à droite, le détail au survol ou avec VoiceOver.
struct SortCall: View {
    @Environment(AppModel.self) private var app
    var box: Mailbox
    /// Hors de la barre latérale, la ligne peut indiquer aussi le nombre de discussions.
    var isRow = true
    private static let symbol = NSImage(systemSymbolName: "envelope.stack", accessibilityDescription: nil) == nil ? "envelope" : "envelope.stack"

    var body: some View {
        let pile = box.toSort
        if pile.count == 0 && pile.isReady && !pile.more {
            SideCommand(title: "Tout est trié", symbol: "checkmark")
                .accessibilityElement(children: .combine)
        } else {
            let time = box.sortingTime
            let count = pile.count == 0 ? "" : "\(pile.count)\(pile.more ? "+" : "")"
            let detail = isRow ? time ?? count : time.map { "\(count) en \($0)" } ?? count
            let quantity = pile.count > 0 ? (pile.more ? "Au moins " : "") + plural(pile.count, "discussion") : ""
            let hint = quantity + (time.map { " · environ \($0)" } ?? "")
            Button { app.sort() } label: {
                SideCommand(title: "Faire le tri", symbol: Self.symbol, detail: detail)
            }
            .buttonStyle(.pliAction(6, ink: .primary))
            .tip((hint.isEmpty ? "Traiter Inbox une discussion à la fois" : hint) + " (⇧⌘T)")
            .accessibilityLabel("Faire le tri").accessibilityValue(hint)
        }
    }
}
