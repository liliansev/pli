import SwiftUI
import UIKit

/// La barre latérale est sous la page : la page s'écarte sous le doigt, coins arrondis, et reste visible sur le côté pour y revenir.
struct Drawer<Side: View, Page: View>: View {
    @Environment(\.accessibilityReduceMotion) private var still
    @Binding var isOpen: Bool
    /// Une discussion ouverte garde le bord gauche pour revenir à la liste.
    var canOpen: Bool
    @ViewBuilder var side: Side
    @ViewBuilder var page: Page
    @State private var wide: CGFloat = 330
    /// Ce que le doigt ajoute à la place de la page.
    @State private var pull: CGFloat = 0
    /// Elle n'existe que le temps de servir, retour compris.
    @State private var isThere = false

    var body: some View {
        let shift = min(max((isOpen ? wide : 0) + pull, 0), wide)
        ZStack(alignment: .leading) {
            Theme.chat.ignoresSafeArea()
            if isThere || shift > 0 {
                side.frame(width: wide).allowsHitTesting(isOpen).modifier(Under(part: shift / wide))
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityAction(.escape) { isOpen = false }
            }
            page.modifier(Over(shift: shift, wide: wide) { isOpen = false })
        }
        .animation(still ? .easeOut(duration: 0.15) : .snappy(duration: 0.32), value: isOpen)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = min($0 * 0.82, 360) }
        .gesture(Pull(isOpen: isOpen, canOpen: canOpen) { pull = $0 } end: { moved, speed in
            // Le geste compte autant que la distance : un petit coup sec suffit.
            let lands = (isOpen ? wide : 0) + moved + speed * 0.18 > wide / 2
            withAnimation(still ? .easeOut(duration: 0.15) : .snappy(duration: 0.32)) { (isOpen, pull) = (lands, 0) }
        })
        .sensoryFeedback(.impact(weight: .light), trigger: isOpen)
        .onChange(of: isOpen) { _, now in
            Self.hush(now)
            guard !now else { return isThere = true }
            Task { try? await Task.sleep(for: .milliseconds(400)); if !isOpen { isThere = false } }
        }
    }
}

extension Drawer {
    /// Ouverte, elle est seule à se lire. `accessibilityHidden` s'arrête aux écrans du système : chacun de ceux de la page se tait lui-même.
    private static func hush(_ isOpen: Bool) {
        // Le clavier de la page couvrirait la barre.
        if isOpen { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil) }
        func tabs(_ screen: UIViewController?) -> UITabBarController? { screen as? UITabBarController ?? screen?.children.lazy.compactMap(tabs).first }
        func quiet(_ screen: UIViewController) { screen.viewIfLoaded?.accessibilityElementsHidden = isOpen; screen.children.forEach(quiet) }
        for scene in UIApplication.shared.connectedScenes { tabs((scene as? UIWindowScene)?.keyWindow?.rootViewController).map(quiet) }
        UIAccessibility.post(notification: .screenChanged, argument: nil)
    }
}

/// La page, son fond arrondi et son voile avancent d'un seul bloc : la même valeur pour tous, image par image. Animés chacun de leur côté, ils se décalaient.
private struct Over: ViewModifier, Animatable {
    nonisolated var animatableData: CGFloat { get { shift } set { shift = newValue } }
    nonisolated(unsafe) var shift: CGFloat
    var wide: CGFloat
    var close: () -> Void
    private static let corner: CGFloat = 46

    func body(content: Content) -> some View {
        let isMoved = shift > 0.5, part = shift / wide
        content
            .overlay { if isMoved { Theme.chat.opacity(0.5 * part).ignoresSafeArea().contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true) } }
            .mask { RoundedRectangle(cornerRadius: isMoved ? Self.corner : 0, style: .continuous).ignoresSafeArea() }
            .background { if isMoved { RoundedRectangle(cornerRadius: Self.corner, style: .continuous).fill(Theme.background).shadow(color: .black.opacity(0.16 * part), radius: 22, x: -4).ignoresSafeArea() } }
            .offset(x: shift)
    }
}
/// La barre latérale arrive un peu de la gauche, et s'éclaircit.
private struct Under: ViewModifier, Animatable {
    nonisolated var animatableData: CGFloat { get { part } set { part = newValue } }
    nonisolated(unsafe) var part: CGFloat
    func body(content: Content) -> some View { content.offset(x: (part - 1) * 40).opacity(0.2 + 0.8 * part) }
}

/// Le doigt parti du bord gauche ouvre ; vers la gauche, de n'importe où, il referme. Une ligne qui se balaye garde son geste partout ailleurs.
private struct Pull: UIGestureRecognizerRepresentable {
    var isOpen: Bool
    var canOpen: Bool
    var move: (CGFloat) -> Void
    var end: (_ moved: CGFloat, _ speed: CGFloat) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPanGestureRecognizer {
        let pan = UIPanGestureRecognizer()
        pan.maximumNumberOfTouches = 1
        pan.delegate = context.coordinator
        return pan
    }
    func updateUIGestureRecognizer(_ pan: UIPanGestureRecognizer, context: Context) { (context.coordinator.isOpen, context.coordinator.canOpen) = (isOpen, canOpen) }
    func makeCoordinator(converter: CoordinateSpaceConverter) -> Judge { Judge() }
    func handleUIGestureRecognizerAction(_ pan: UIPanGestureRecognizer, context: Context) {
        let moved = pan.translation(in: pan.view).x
        switch pan.state {
        case .began, .changed: move(moved)
        case .ended: end(moved, pan.velocity(in: pan.view).x)
        case .cancelled, .failed: end(0, 0)
        default: break
        }
    }

    final class Judge: NSObject, UIGestureRecognizerDelegate {
        var isOpen = false
        var canOpen = true
        private static let edge: CGFloat = 26

        func gestureRecognizerShouldBegin(_ press: UIGestureRecognizer) -> Bool {
            guard let pan = press as? UIPanGestureRecognizer else { return false }
            let speed = pan.velocity(in: pan.view)
            guard abs(speed.x) > abs(speed.y) else { return false }
            return isOpen ? speed.x < 0 : canOpen && speed.x > 0 && pan.location(in: pan.view).x - pan.translation(in: pan.view).x < Self.edge
        }
        /// Près du bord, la liste attend de savoir si c'est la page qu'on écarte.
        func gestureRecognizer(_ press: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && (isOpen || canOpen && press.location(in: press.view).x < Self.edge)
        }
    }
}
