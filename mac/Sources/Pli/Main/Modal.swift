import AppKit
import SwiftUI

/// Une carte posée sur la fenêtre. Un clic à côté ou Échap la referme.
struct Modal<Content: View>: View {
    var title: String
    /// Ouverte d'un coup d'Espace, elle se referme de même.
    var peeks = false
    /// On y remplit quelque chose : un clic à côté ne le jette pas.
    var holds = false
    var close: () -> Void
    @ViewBuilder var content: Content
    @State private var guardian = ModalGuard()

    var body: some View {
        ZStack {
            Color.black.opacity(0.45).ignoresSafeArea().contentShape(.rect).onTapGesture { if !holds { close() } }.accessibilityHidden(true)
            content
                .background(Theme.background).clipShape(.rect(cornerRadius: 16, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 16, style: .continuous).stroke(Theme.border, lineWidth: 1) }
                .background { ModalFrame(guardian: guardian) }
                .shadow(color: .black.opacity(0.3), radius: 30, y: 12).padding(24)
        }
        .transition(.opacity)
        .accessibilityElement(children: .contain).accessibilityLabel(title).accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
        .onAppear { guardian.start(peeks: peeks, holds: holds, close) }
        .goesBack { if !holds { close() } }
        .onDisappear { guardian.stop() }
    }
}

/// Garde la carte : Échap et les clics à côté la referment, où que soit le curseur, barre du haut comprise.
@MainActor final class ModalGuard {
    weak var card: NSView?
    private var monitor: Any?
    private weak var previous: NSResponder?
    private static weak var last: ModalGuard?
    /// La carte ouverte dans cette fenêtre.
    static func card(in window: NSWindow) -> NSView? { last?.card.flatMap { $0.window === window ? $0 : nil } }
    /// La barre du haut est dessinée au-dessus du voile : elle s'efface avec le reste.
    private weak var bar: NSView?
    private static var veils = 0

    func start(peeks: Bool = false, holds: Bool = false, _ close: @escaping () -> Void) {
        guard monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown]) { [weak self] event in
            guard MainActor.assumeIsolated({ self?.closes(event, peeks) == true }) else { return event }
            // Une touche restée enfoncée ne fait pas clignoter la carte.
            if event.type != .keyDown ? !holds : !event.isARepeat { close() }
            return nil
        }
    }
    func stop() {
        monitor.map(NSEvent.removeMonitor)
        monitor = nil
        if let bar { Self.veils -= 1; if Self.veils == 0 { bar.alphaValue = 1 } }
        bar = nil
        if Self.last === self { Self.last = nil }
        // « Répondre » a déjà donné le clavier au champ de réponse : le rendre à la liste ferait de chaque lettre un raccourci.
        if let view = previous as? NSView, let window = view.window, !(window.firstResponder is WritingField.Field) { window.makeFirstResponder(view) }
    }
    /// Le champ de réponse, derrière, ne doit plus recevoir ce qu'on tape. Il retrouve le curseur à la fermeture.
    func take(_ view: NSView) {
        guard card == nil, let window = view.window else { return }
        card = view
        if monitor != nil, let top = window.standardWindowButton(.closeButton)?.superview?.superview { (bar, top.alphaValue) = (top, 0.5); Self.veils += 1 }
        // Une carte en ouvre une autre : celle-ci rendra le clavier à la fermeture, pas celle qui s'efface.
        if let last = Self.last, last !== self { (previous, last.previous) = (last.previous, nil) } else { previous = window.firstResponder as? NSView }
        Self.last = self
        window.makeFirstResponder(nil)
    }
    private func closes(_ event: NSEvent, _ peeks: Bool) -> Bool {
        guard let card, let window = card.window, event.window === window else { return false }
        if event.type == .keyDown { return event.keyCode == 53 || (peeks && event.isBareSpace) }
        let holds = { (view: NSView) in view.bounds.contains(view.convert(event.locationInWindow, from: nil)) }
        // Les trois boutons de la fenêtre gardent leur rôle.
        let buttons = [NSWindow.ButtonType.closeButton, .miniaturizeButton, .zoomButton].compactMap(window.standardWindowButton)
        return !holds(card) && !buttons.contains(where: holds)
    }
}

extension NSEvent {
    /// Espace seul, sans aucune touche de commande.
    var isBareSpace: Bool { keyCode == 49 && modifierFlags.isDisjoint(with: [.command, .control, .option, .shift]) }
}

/// La place de la carte dans la fenêtre.
struct ModalFrame: NSViewRepresentable {
    var guardian: ModalGuard
    final class Probe: NSView {
        var guardian: ModalGuard?
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); guardian?.take(self) }
        override func hitTest(_ point: NSPoint) -> NSView? { nil }
    }
    func makeNSView(context: Context) -> Probe { let probe = Probe(); probe.guardian = guardian; return probe }
    func updateNSView(_ probe: Probe, context: Context) {}
}

/// La croix en haut à droite d'une carte.
struct CloseButton: View {
    var title = "Fermer"
    var keys = "Échap"
    var close: () -> Void
    @State private var over = false
    var body: some View {
        Button(action: close) { Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).foregroundStyle(over ? Theme.foreground : Theme.muted).frame(width: 28, height: 28).background(over ? Theme.selection : Theme.accent, in: .circle).contentShape(.circle) }
            .buttonStyle(.plain).onHover { over = $0 }.help("\(title) (\(keys))").accessibilityLabel(title)
    }
}
