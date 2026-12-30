import SwiftUI

/// Un mouvement, sauf pour qui les a réduits dans les réglages de l'iPhone.
private struct Motion<Value: Equatable>: ViewModifier {
    @Environment(\.accessibilityReduceMotion) private var still
    var animation: Animation?
    var value: Value
    func body(content: Content) -> some View { content.animation(still ? nil : animation, value: value) }
}

extension View {
    func motion<Value: Equatable>(_ animation: Animation?, value: Value) -> some View { modifier(Motion(animation: animation, value: value)) }
}

/// Le même réglage, pour ce qu'un geste déclenche.
@MainActor func withMotion(_ animation: Animation = .snappy(duration: 0.2), _ run: () -> Void) {
    withAnimation(UIAccessibility.isReduceMotionEnabled ? nil : animation, run)
}
