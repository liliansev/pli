import SwiftUI

/// Les boutons de Pli : même hauteur, mêmes coins, trois voix. Un seul bouton principal par écran.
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
            // Éteint, un bouton principal redevient un bouton comme les autres.
            let filled = kind == .primary && enabled
            let ink = filled ? Theme.onPrimary : configuration.role == .destructive ? Theme.destructive : Theme.foreground
            configuration.label.font(.pli(13, 600)).lineLimit(1)
                .padding(.horizontal, isTight ? 9 : kind == .quiet ? 10 : 14).frame(minWidth: 32).frame(height: 32)
                .foregroundStyle(ink)
                .background(filled ? Theme.primary : kind == .quiet ? .clear : Theme.accent, in: shape)
                .overlay { shape.fill(ink.opacity(!enabled ? 0 : configuration.isPressed ? 0.14 : over ? 0.07 : 0)) }
                .opacity(enabled ? 1 : Theme.off).contentShape(shape).contentShape(.focusEffect, shape)
                .pointed { over = $0 }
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
                    Text(name).font(.pli(12.5, on ? 650 : 500)).foregroundStyle(on ? Theme.foreground : Theme.muted).lineLimit(1)
                        .frame(maxWidth: .infinity).frame(height: 26)
                        .background(on ? Theme.selection : .clear, in: .rect(cornerRadius: 8, style: .continuous)).contentShape(.rect)
                }.buttonStyle(.pliTouch(8))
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
