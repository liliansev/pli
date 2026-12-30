import SwiftUI

/// Le verre de macOS 26, pour ce qui flotte : la barre latérale, la zone d'écriture, le nom et les boutons du haut. Les fenêtres et les cartes restent pleines.
/// Avant macOS 26, ou quand le Mac demande plus de contraste ou moins de transparence, chaque surface garde son fond.
@MainActor enum Sheer {
    static var isOn: Bool {
        guard #available(macOS 26, *) else { return false }
        return !Look.shared.isFirm && !Look.shared.isOpaque
    }
}

extension View {
    /// Teinté aux couleurs du thème : le texte se lit même quand une photo claire passe dessous, en sombre.
    /// Posé derrière : ce qui est écrit dessus garde ses couleurs, et le champ garde le clavier si le réglage change.
    func sheer(_ shape: some Shape, plain: Color = .clear, tint: Color? = nil) -> some View {
        background {
            if #available(macOS 26, *), Sheer.isOn { Color.clear.glassEffect(.regular.tint(tint ?? Theme.fill.opacity(0.6)), in: shape) } else { shape.fill(plain) }
        }
    }
    /// Un clic entre deux boutons s'arrête là : il n'ouvre pas ce qui passe dessous.
    func stopsClicks() -> some View { background { Color.clear.contentShape(.rect).onTapGesture {} } }
    /// Les boutons du haut, ensemble dans une même capsule. Seul, un bouton est rond. `isBare` : posés sur une carte, dont ils toucheraient le coin, ils s'en passent.
    func toolCapsule(isAlone: Bool = false, isBare: Bool = false) -> some View {
        buttonStyle(ToolButton()).padding(.horizontal, Sheer.isOn ? isAlone ? 1 : 3 : 0).frame(height: 36).background { if !isBare { Color.clear.sheer(.capsule) } }
    }
}

/// Un bouton de la barre du haut : l'icône seule, un rond sous la souris.
struct ToolButton: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    private struct Face: View {
        let configuration: Configuration
        @Environment(\.isEnabled) private var enabled
        @State private var over = false
        var body: some View {
            configuration.label.labelStyle(.iconOnly).font(.system(size: 15)).foregroundStyle(Theme.foreground).opacity(enabled ? 1 : Theme.off).frame(width: 34, height: 30)
                .background { Capsule().fill(.primary).opacity(!enabled ? 0 : configuration.isPressed ? 0.2 : over ? 0.11 : 0) }
                .contentShape(.capsule).contentShape(.focusEffect, .capsule).pointed { over = $0 }
        }
    }
}
