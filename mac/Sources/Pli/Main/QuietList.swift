import AppKit
import SwiftUI

/// Un repère dans le contenu pour faire défiler la bonne zone depuis un bouton ou le clavier.
struct ScrollTarget: NSViewRepresentable {
    private final class Anchor { weak var view: NSView? }
    private let anchor = Anchor()
    func makeNSView(context: Context) -> NSView { NSView() }
    func updateNSView(_ view: NSView, context: Context) { anchor.view = view }
    var size: CGSize { anchor.view?.enclosingScrollView?.contentView.bounds.size ?? .zero }
    func move(x: CGFloat = 0, y: CGFloat = 0) {
        guard let scroll = anchor.view?.enclosingScrollView, let document = scroll.documentView else { return }
        let clip = scroll.contentView
        let bounds = clip.bounds
        let goal = NSPoint(x: max(0, min(document.frame.width - bounds.width, bounds.minX + x)),
                           y: max(0, min(document.frame.height - bounds.height, bounds.minY + y)))
        clip.scroll(to: goal)
        scroll.reflectScrolledClipView(clip)
    }
}

/// macOS peint sa propre sélection grise derrière la nôtre, et elle dépasse aux coins. Posé dans une ligne, ceci l'éteint pour toute la liste.
struct NoSystemSelection: NSViewRepresentable {
    final class Probe: NSView {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); quiet() }
        func quiet() {
            guard let table = enclosingScrollView?.documentView as? NSTableView, table.selectionHighlightStyle != .none else { return }
            table.selectionHighlightStyle = .none
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) { probe.quiet() }
}

/// Le clic droit dans une liste, sans le cadre carré que macOS dessine autour de la ligne.
///
/// Ce cadre vient de la liste elle-même quand elle reçoit le clic. On ouvre donc son menu à sa place, avec un voile arrondi sur la ligne visée.
@MainActor enum QuietMenus {
    private static var monitor: Any?

    static func install() {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.rightMouseDown, .leftMouseDown]) { event in
            guard event.type == .rightMouseDown || event.modifierFlags.contains(.control) else { return event }
            return MainActor.assumeIsolated { open(event) } ? nil : event
        }
    }

    /// Vrai si le clic visait une ligne : il ne reste alors rien à faire pour macOS.
    private static func open(_ event: NSEvent) -> Bool {
        guard let table = table(event), let row = row(event, table) else { return false }
        guard let menu = table.menu(for: event), !menu.items.isEmpty else { return true }
        let veil = veil(on: row)
        // La liste surveille son propre menu et dessine un cadre dès qu'il s'ouvre : on en montre donc une copie, au nom du voile.
        let own = NSMenu()
        own.autoenablesItems = menu.autoenablesItems
        for item in menu.items { menu.removeItem(item); own.addItem(item) }
        NSMenu.popUpContextMenu(own, with: event, for: veil)
        veil.removeFromSuperview()
        return true
    }
    static func table(_ event: NSEvent) -> NSTableView? {
        var place = event.window?.contentView?.superview?.hitTest(event.locationInWindow)
        while let here = place {
            if here is NSTextView || here is NSControl, !(here is NSTableView) { return nil }
            if let table = here as? NSTableView { return table }
            place = here.superview
        }
        return nil
    }
    static func row(_ event: NSEvent, _ table: NSTableView) -> NSTableRowView? {
        let index = table.row(at: table.convert(event.locationInWindow, from: nil))
        return index < 0 ? nil : table.rowView(atRow: index, makeIfNecessary: false)
    }
    static func veil(on row: NSTableRowView) -> NSView {
        let veil = NSView(frame: row.bounds.insetBy(dx: 6, dy: 0))
        veil.wantsLayer = true
        veil.layer?.cornerRadius = 12
        veil.layer?.cornerCurve = .continuous
        row.effectiveAppearance.performAsCurrentDrawingAppearance { veil.layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(0.07).cgColor }
        row.addSubview(veil)
        return veil
    }
}
