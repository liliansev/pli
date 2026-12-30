import AppKit
import SwiftUI

/// Replie la colonne du milieu : l'accueil n'a pas de liste à côté de lui. SwiftUI ne sait replier que les colonnes du bord,
/// et changer le nombre de colonnes referait toute la barre latérale. Si macOS change un jour ce qu'il y a dessous, la colonne reste, vide.
struct ListFold: NSViewRepresentable {
    var isFolded: Bool

    final class Mark: NSView {
        var isFolded = false { didSet { fold() } }
        private weak var columns: NSSplitViewController?
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); fold() }
        func fold() {
            if columns == nil {
                var view = superview
                while let now = view, !(now is NSSplitView) { view = now.superview }
                columns = (view as? NSSplitView)?.delegate as? NSSplitViewController
            }
            guard let items = columns?.splitViewItems, items.count == 3, items[1].isCollapsed != isFolded else { return }
            items[1].canCollapse = true
            items[1].isCollapsed = isFolded
        }
    }
    func makeNSView(context: Context) -> Mark { Mark() }
    func updateNSView(_ mark: Mark, context: Context) { mark.isFolded = isFolded }
}
