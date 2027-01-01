import SwiftUI

extension EnvironmentValues {
    /// Les pictogrammes qui ont leur propre couleur au repos rejoignent le texte sous la souris.
    @Entry var actionTint: Color?
}

/// Les listes et les boutons partagent le rendu, même quand le clavier pilote la ligne visée.
private struct HoverInk: ViewModifier {
    let lit: Bool
    let ink: Color
    let preserve: Bool
    @Environment(\.accessibilityDifferentiateWithoutColor) private var distinguish
    @Environment(\.accessibilityReduceMotion) private var still
    func body(content: Content) -> some View {
        let strong = Look.shared.isFirm
        let tint = lit && !strong && !preserve ? Theme.vividText : nil
        let color = tint ?? ink
        content.foregroundStyle(color)
            .environment(\.actionTint, tint)
            // Garder le rouge des suppressions et le contraste des choix à fond plein.
            .overlay(alignment: .bottom) {
                if lit && (distinguish || strong || preserve) {
                    color.frame(height: 1.5).padding(.horizontal, 3).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .animation(still ? nil : .easeOut(duration: 0.12), value: lit)
    }
}
extension View {
    func hoverInk(_ lit: Bool, ink: Color = Theme.foreground, preserve: Bool = false) -> some View {
        modifier(HoverInk(lit: lit, ink: ink, preserve: preserve))
    }
}

struct ActionInk: ViewModifier {
    let pressed: Bool
    var ink: Color = Theme.foreground
    var destructive = false
    var preserve = false
    @Environment(\.isEnabled) private var enabled
    @State private var over = false

    func body(content: Content) -> some View {
        content.hoverInk(enabled && (over || pressed), ink: destructive ? Theme.destructive : ink, preserve: destructive || preserve)
            .opacity(!enabled ? Theme.off : pressed ? 0.64 : 1)
            .pointed { over = $0 }
    }
}

/// Pour les outils qui définissent déjà les dimensions de leur libellé.
struct PliAction: ButtonStyle {
    var radius: CGFloat
    var ink: Color = Theme.foreground
    var preserve = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.contentShape(.rect).contentShape(.focusEffect, .rect(cornerRadius: radius))
            .modifier(ActionInk(pressed: configuration.isPressed, ink: ink, destructive: configuration.role == .destructive, preserve: preserve))
    }
}
extension ButtonStyle where Self == PliAction {
    static func pliAction(_ radius: CGFloat, ink: Color = Theme.foreground, preserve: Bool = false) -> PliAction {
        PliAction(radius: radius, ink: ink, preserve: preserve)
    }
}

/// Les boutons de Pli. Un seul bouton principal par écran.
struct PliButton: ButtonStyle {
    enum Kind { case primary, secondary, quiet }
    var kind = Kind.secondary
    /// Fenêtre étroite : moins d'air autour du texte.
    var isTight = false

    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, kind: kind, isTight: isTight) }

    private struct Face: View {
        let configuration: Configuration
        let kind: Kind
        let isTight: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var over = false

        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
            let label = configuration.label.font(.pli(13, kind == .quiet ? 550 : 600)).lineLimit(1)
                .padding(.horizontal, isTight ? 9 : kind == .quiet ? 10 : 14).frame(minWidth: 32).frame(height: 32)
                .contentShape(shape).contentShape(.focusEffect, shape)
            if kind == .primary {
                // Éteint, un bouton principal redevient un bouton comme les autres.
                let ink = enabled ? Theme.onPrimary : Theme.foreground
                label.foregroundStyle(ink).background(enabled ? Theme.primary : Theme.accent, in: shape)
                    .overlay { shape.fill(ink.opacity(!enabled ? 0 : configuration.isPressed ? 0.14 : over ? 0.07 : 0)) }
                    .opacity(enabled ? 1 : Theme.off).pointed { over = $0 }
            } else {
                label.background(kind == .quiet ? .clear : Theme.accent, in: shape)
                    .modifier(ActionInk(pressed: configuration.isPressed, destructive: configuration.role == .destructive))
            }
        }
    }
}
extension ButtonStyle where Self == PliButton {
    static var pli: PliButton { PliButton() }
    static var pliPrimary: PliButton { PliButton(kind: .primary) }
    static var pliQuiet: PliButton { PliButton(kind: .quiet) }
}

/// Quelques choix qui s'excluent, tous visibles.
struct Segments<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var choices: [(name: String, value: Value)]
    init(_ title: String, selection: Binding<Value>, _ choices: [(name: String, value: Value)]) {
        (self.title, _selection, self.choices) = (title, selection, choices)
    }

    var body: some View {
        HStack(spacing: 2) {
            ForEach(choices, id: \.value) { name, value in
                let on = value == selection
                Button { selection = value } label: {
                    Text(name).font(.pli(12.5, on ? 650 : 500)).lineLimit(1)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background(on ? Theme.selection : .clear, in: .rect(cornerRadius: 8, style: .continuous)).contentShape(.rect)
                }.buttonStyle(.pliAction(8, ink: on ? Theme.foreground : Theme.muted))
            }
        }
        .padding(3).background(Theme.background, in: .rect(cornerRadius: 11, style: .continuous))
        .accessibilityRepresentation { Picker(title, selection: $selection) { ForEach(choices, id: \.value) { Text($0.name).tag($0.value) } } }
    }
}

/// Fait lire ce texte à VoiceOver, avant ce que l'écran annoncerait de lui-même.
@MainActor func announce(_ text: String) {
    var spoken = AttributedString(text)
    spoken.accessibilitySpeechAnnouncementPriority = .high
    AccessibilityNotification.Announcement(spoken).post()
}

extension View {
    /// Reçoit les touches sans dessiner de cadre. Posé derrière : les boutons de l'écran gardent le leur quand on y passe au clavier.
    func holdsKeys(_ focus: FocusState<Bool>.Binding) -> some View {
        background { Color.clear.focusable().focusEffectDisabled().focused(focus).accessibilityHidden(true) }
    }
    /// VoiceOver lit ce message dès qu'il apparaît, même si le curseur est ailleurs.
    func announces(_ text: String?) -> some View {
        onChange(of: text) {
            if let text { announce(text) }
        }
    }
    /// Le texte d'exemple d'un champ vide, assez foncé pour se lire.
    func prompt(_ text: String, when empty: Bool) -> some View {
        overlay(alignment: .leading) {
            if empty { Text(text).foregroundStyle(Theme.muted).lineLimit(1).allowsHitTesting(false).accessibilityHidden(true) }
        }
    }
    /// Le cadre d'un champ : visible au repos, plus net quand on y écrit.
    func fieldFrame(focused: Bool) -> some View {
        padding(.horizontal, 11).frame(height: 32)
            .background(Theme.fill, in: .rect(cornerRadius: 10, style: .continuous))
            .overlay { RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(focused ? Theme.primary.opacity(0.6) : Theme.border) }
    }
}

/// Ce que devient un fichier qu'on lâche ici.
struct DropVeil: View {
    var body: some View {
        RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Theme.background.opacity(0.94)).strokeBorder(Theme.primary, style: StrokeStyle(lineWidth: 2, dash: [7, 5]))
            .overlay { Label("Dépose tes fichiers pour les joindre", systemImage: "paperclip").font(.pli(16, 700)) }.padding(10).allowsHitTesting(false)
    }
}

/// Une ligne de texte à remplir.
struct PliField: View {
    var title: String
    var hint: String
    @Binding var text: String
    @FocusState private var focused: Bool
    var body: some View {
        TextField(title, text: $text, prompt: Text("")).textFieldStyle(.plain).labelsHidden().autocorrectionDisabled()
            .focused($focused).prompt(hint, when: text.isEmpty).fieldFrame(focused: focused).accessibilityLabel(title)
    }
}
