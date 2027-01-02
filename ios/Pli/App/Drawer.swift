import SwiftUI
import UIKit

/// Le panneau glisse au-dessus de l'onglet, qui garde sa position et sa taille.
struct Drawer<Side: View, Page: View>: View {
    @Binding var isOpen: Bool
    /// Une discussion ouverte garde le bord gauche pour revenir à la liste.
    var canOpen: Bool
    @ViewBuilder var side: Side
    @ViewBuilder var page: Page
    @State private var wide: CGFloat = 330
    @State private var pull: CGFloat = 0
    private let slide = Animation.smooth(duration: 0.28)

    var body: some View {
        let shift = min(max((isOpen ? wide : 0) + pull, 0), wide)
        page
            .accessibilityHidden(isOpen)
            .overlay(alignment: .leading) {
                side.modifier(PanelLayer(shift: shift, wide: wide, isOpen: isOpen) { isOpen = false })
                    .motion(slide, value: isOpen)
            }
            .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { wide = min($0 * 0.82, 360) }
            .gesture(Pull(isOpen: isOpen, canOpen: canOpen) { pull = $0 } end: { moved, speed in
                // Le geste compte autant que la distance : un petit coup sec suffit.
                let lands = (isOpen ? wide : 0) + moved + speed * 0.18 > wide / 2
                withMotion(slide) { (isOpen, pull) = (lands, 0) }
            })
            .sensoryFeedback(.impact(weight: .light), trigger: isOpen)
            .onChange(of: isOpen) { _, now in Self.hush(now) }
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

/// Le voile et le panneau suivent le même déplacement, y compris si le geste est annulé.
/// Une fois le panneau sorti de l'écran, sa liste n'a plus à être rendue.
private struct PanelLayer: ViewModifier, Animatable {
    nonisolated var animatableData: CGFloat { get { shift } set { shift = newValue } }
    nonisolated(unsafe) var shift: CGFloat
    var wide: CGFloat
    var isOpen: Bool
    var close: () -> Void

    func body(content: Content) -> some View {
        if shift > 0 || isOpen {
            let part = shift / max(wide, 1)
            ZStack(alignment: .leading) {
                Color.black.opacity(0.32 * part).ignoresSafeArea()
                    .contentShape(.rect).onTapGesture(perform: close).accessibilityHidden(true)
                content.frame(width: wide).frame(maxHeight: .infinity)
                    .background { Theme.chat.ignoresSafeArea().shadow(color: .black.opacity(0.14 * part), radius: 10, x: 2) }
                    .contentShape(.rect).offset(x: shift - wide)
                    .allowsHitTesting(isOpen).accessibilityHidden(!isOpen)
                    .accessibilityElement(children: .contain).accessibilityAddTraits(.isModal).accessibilityAction(.escape, close)
            }
            .transition(.identity)
        }
    }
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
        /// Près du bord, la liste attend de savoir si le geste ouvre la barre.
        func gestureRecognizer(_ press: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
            other is UIPanGestureRecognizer && (isOpen || canOpen && press.location(in: press.view).x < Self.edge)
        }
    }
}
