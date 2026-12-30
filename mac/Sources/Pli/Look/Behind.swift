import AppKit
import SwiftUI

// macOS suit la souris zone par zone, sans regarder ce qui est posé par-dessus. Sous une carte, une ligne s'allumait
// donc encore, et sa bulle d'aide sortait. Ici, ce qui est recouvert le sait et se tait.

/// Ce qui est posé par-dessus un morceau d'écran : une carte, le tiroir, une question. Un objet et non une valeur :
/// le changer ne réveille que ce qui le lit, au lieu de redessiner toute la fenêtre.
@MainActor @Observable final class Cover {
    fileprivate var isOn = false
    @ObservationIgnored fileprivate var outer: Cover?
    var isBehind: Bool { isOn || outer?.isBehind == true }
}

extension EnvironmentValues {
    @Entry var cover: Cover?
}

extension View {
    /// Ce qui est recouvert ne réagit plus à la souris : ni survol, ni bulle d'aide, ni curseur, ni dépôt de fichiers.
    func behind(_ covered: Bool) -> some View { modifier(Behind(covered: covered)) }
    /// Une feuille hérite de la fenêtre qu'elle recouvre : elle, elle est devant.
    func inFront() -> some View { environment(\.cover, nil) }
    /// Tant que la souris est sur ce morceau, posé sur une partie seulement de l'écran, ce qu'il recouvre se tait.
    func covers(_ covered: Binding<Bool>) -> some View {
        onHover { covered.wrappedValue = $0 }.onDisappear { covered.wrappedValue = false }
    }
    /// À poser sur le contenu d'une fenêtre : une question ou un choix de fichiers ouvert dessus le recouvre.
    func mindsSheets() -> some View { modifier(MindsSheets()) }

    /// À poser sur les colonnes : sous une carte, leur séparation ne propose plus de les élargir.
    func holdsColumns(_ covered: Bool) -> some View { overlay { StillDividers(covered: covered).allowsHitTesting(false).accessibilityHidden(true) } }

    /// Le survol de Pli, à la place de `onHover`.
    func pointed(_ act: @escaping (Bool) -> Void) -> some View { modifier(Pointed(act: act)) }
    /// La bulle d'aide de Pli, à la place de `help`.
    func tip(_ text: String) -> some View { modifier(Tip(text: text)) }
}

private struct Behind: ViewModifier {
    let covered: Bool
    @Environment(\.cover) private var outer
    @State private var cover = Cover()
    func body(content: Content) -> some View {
        cover.outer = outer
        return content.environment(\.cover, cover).onChange(of: covered, initial: true) { cover.isOn = covered }
    }
}

private struct Pointed: ViewModifier {
    let act: (Bool) -> Void
    @Environment(\.cover) private var cover
    @State private var inside = false

    func body(content: Content) -> some View {
        content.onHover { inside = $0; if cover?.isBehind != true { act($0) } }
            // Recouvert sous la souris, il s'éteint. Découvert sous la souris, il se rallume.
            .onChange(of: cover?.isBehind == true) { _, behind in if inside { act(!behind) } }
    }
}

private struct Tip: ViewModifier {
    let text: String
    @Environment(\.cover) private var cover
    func body(content: Content) -> some View { content.help(cover?.isBehind == true ? "" : text) }
}

private struct MindsSheets: ViewModifier {
    @State private var covered = false
    func body(content: Content) -> some View { content.behind(covered).background { SheetWatch { covered = $0 } } }
}

/// Un texte qui se tait une fois recouvert : ni curseur de texte, ni main sur ses liens. macOS a deux chemins pour les poser,
/// les zones de curseur et le suivi de la souris : les deux se coupent ici.
class CoverableText: NSTextView {
    var isBehind = false { didSet { if isBehind != oldValue { window?.invalidateCursorRects(for: self) } } }
    override func resetCursorRects() { if !isBehind { super.resetCursorRects() } }
    override func mouseEntered(with event: NSEvent) { if !isBehind { super.mouseEntered(with: event) } }
    override func mouseMoved(with event: NSEvent) { if !isBehind { super.mouseMoved(with: event) } }
    // macOS demande à ce qu'il y a sous la souris de remettre le curseur, en sortant du champ d'une carte par exemple.
    override func cursorUpdate(with event: NSEvent) { if isBehind { NSCursor.arrow.set() } else { super.cursorUpdate(with: event) } }
}

/// Le curseur « élargir » vient de macOS, qui ne sait pas la séparation recouverte. Cette vue passe après elle, et l'efface.
private struct StillDividers: NSViewRepresentable {
    var covered: Bool
    final class Probe: NSView {
        /// Au tour suivant : les champs de texte apprennent d'abord qu'ils sont recouverts, et se taisent du même coup.
        var covered = false { didSet { if covered != oldValue { DispatchQueue.main.async { [weak self] in self?.renew() } } } }
        private func renew() {
            guard let window else { return }
            // La souris était peut-être sur un texte : la carte s'ouvre avec une flèche, puis choisit son curseur.
            if covered, window.isKeyWindow { NSCursor.arrow.set() }
            window.resetCursorRects()
        }
        override func resetCursorRects() {
            guard covered else { return }
            hush()
            // Le haut de la séparation est dans la barre de titre, que macOS prépare en dernier.
            DispatchQueue.main.async { [weak self] in if self?.covered == true { self?.hush() } }
        }
        private func hush() {
            guard let content = window?.contentView, let frame = content.superview else { return }
            func quiet(_ view: NSView, _ all: Bool) {
                if all || view is NSSplitView { view.discardCursorRects() }
                view.subviews.forEach { quiet($0, all) }
            }
            for part in frame.subviews { quiet(part, part !== content) }
        }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { Probe() }
    func updateNSView(_ probe: Probe, context: Context) { probe.covered = covered }
}

private struct SheetWatch: NSViewRepresentable {
    var tell: (Bool) -> Void
    final class Probe: NSView {
        var tell: (Bool) -> Void = { _ in }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            NotificationCenter.default.removeObserver(self)
            guard let window else { return }
            NotificationCenter.default.addObserver(self, selector: #selector(opens), name: NSWindow.willBeginSheetNotification, object: window)
            NotificationCenter.default.addObserver(self, selector: #selector(closes), name: NSWindow.didEndSheetNotification, object: window)
        }
        @objc private func opens() { tell(true) }
        // Une question peut en suivre une autre : la fenêtre reste alors recouverte.
        @objc private func closes() { tell(window?.attachedSheet != nil) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { let probe = Probe(); probe.tell = tell; return probe }
    func updateNSView(_ probe: Probe, context: Context) { probe.tell = tell }
}
