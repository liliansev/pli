import AppKit
import WebKit

/// La touche Tab, quand « Navigation au clavier » est activée sur le Mac : elle reste dans la carte ouverte, et le bouton atteint se montre.
///
/// Le système, lui, passe aussi par les boutons cachés derrière la carte, et par ceux hors de l'écran sans y défiler.
@MainActor enum TabKey {
    static func install(_ app: AppModel) {
        NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in MainActor.assumeIsolated { steps(event, app) } ? nil : event }
    }

    private static func steps(_ event: NSEvent, _ app: AppModel) -> Bool {
        guard event.keyCode == 48, event.modifierFlags.isDisjoint(with: [.command, .option]), let window = event.window else { return false }
        // Maj-Tab émet parfois un caractère différent de Tab. La touche physique reste la même.
        if event.modifierFlags.contains(.control) {
            guard window === NSApp.keyWindow else { return false }
            return app.cycle(event.modifierFlags.contains(.shift) ? -1 : 1)
        }
        // Une carte vient de s'ouvrir, rien n'a le clavier : SwiftUI n'annonce ses boutons qu'à partir de sa propre vue.
        if ModalGuard.card(in: window) != nil, window.firstResponder === window { window.makeFirstResponder(window.contentView) }
        let isInMail = window.firstResponder is WKWebView, back = event.modifierFlags.contains(.shift)
        // Le système choisit d'abord : un champ peut garder Tab pour lui, une suggestion ou une liste à décaler.
        window.sendEvent(event)
        arrive(window, back)
        // Un e-mail mis en page passe d'abord ses liens, et ne rend Tab qu'un instant plus tard.
        if isInMail { Task { try? await Task.sleep(for: .milliseconds(50)); arrive(window, back) } }
        return true
    }
    private static func arrive(_ window: NSWindow, _ back: Bool) {
        if let card = ModalGuard.card(in: window) { hold(window, in: card, back: back) }
        if let view = view(in: window) { reveal(view) }
    }

    /// Ce qui a le clavier. Un champ de texte le prête à l'éditeur de la fenêtre.
    private static func view(in window: NSWindow) -> NSView? {
        if let editor = window.firstResponder as? NSText, editor.isFieldEditor { return editor.delegate as? NSView }
        return window.firstResponder as? NSView
    }

    /// Sorti de la carte, on continue dans le même sens jusqu'à y revenir.
    private static func hold(_ window: NSWindow, in card: NSView, back: Bool) {
        guard let start = view(in: window), !belongs(start, to: card) else { return }
        var next = start
        for _ in 0..<500 {
            guard let view = back ? next.previousValidKeyView : next.nextValidKeyView, view !== start else { break }
            if belongs(view, to: card) { window.makeFirstResponder(view); return }
            next = view
        }
        // Rien à atteindre dans cette carte : ce qu'on tape ne doit pas partir derrière.
        window.makeFirstResponder(nil)
    }

    /// SwiftUI pose tous ses boutons à plat dans la fenêtre : seule leur place dit s'ils sont dans la carte.
    private static func belongs(_ view: NSView, to card: NSView) -> Bool {
        guard let content = card.window?.contentView, view.isDescendant(of: content) else { return false }
        // Ce qui défile derrière peut passer sous la carte : c'est alors tout son cadre qui dépasse.
        var outer = view
        while let scroller = outer.enclosingScrollView { outer = scroller }
        guard card.convert(card.bounds, to: nil).insetBy(dx: -1, dy: -1).contains(outer.convert(outer.bounds, to: nil)) else { return false }
        // La liste et la discussion sont dans les colonnes de la fenêtre, jamais une carte.
        var above = view.superview
        while let parent = above { if parent is NSSplitView { return false }; above = parent.superview }
        return true
    }

    private static func reveal(_ view: NSView) {
        guard !(view is NSText), let scroller = view.enclosingScrollView, let document = scroller.documentView, view !== document else { return }
        // SwiftUI pose ses boutons à côté du contenu qui défile, pas dedans.
        let clip = scroller.contentView, frame = view.convert(view.bounds, to: clip), seen = clip.bounds
        // De la place autour : un titre reste collé en haut de la discussion. D'un e-mail plus haut que l'écran, on montre le début.
        let room = min(64, max(0, (seen.height - frame.height) / 2)), isTall = frame.height > seen.height - 80
        guard isTall ? !seen.intersects(frame) : !seen.insetBy(dx: 0, dy: 40).contains(frame) else { return }
        let goal = isTall ? CGRect(x: frame.minX, y: frame.minY - 64, width: frame.width, height: seen.height) : frame.insetBy(dx: 0, dy: -room)
        document.scrollToVisible(document.convert(goal, from: clip))
        // Comme un défilement à la main : la discussion ne se recale plus sur son dernier message.
        NotificationCenter.default.post(name: NSScrollView.didLiveScrollNotification, object: scroller)
    }
}
