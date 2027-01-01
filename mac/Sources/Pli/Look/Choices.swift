import SwiftUI

/// Le carré d'une case. `partly` : une partie seulement est cochée.
struct Tick: View {
    var on: Bool
    var partly = false
    var body: some View {
        Image(systemName: partly ? "minus.square.fill" : on ? "checkmark.square.fill" : "square").font(.system(size: 16))
            .foregroundStyle(on || partly ? Theme.primary : Theme.muted).frame(width: 20)
    }
}

/// Une case à cocher aux couleurs du thème, dont tout le texte se clique.
struct PliCheck: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration) }
    private struct Face: View {
        let configuration: Configuration
        var body: some View {
            Button { configuration.isOn.toggle() } label: {
                HStack(spacing: 7) {
                    Tick(on: configuration.isOn)
                    configuration.label
                }.frame(minHeight: 26).contentShape(.rect)
            }.buttonStyle(.pliTouch(7, spread: 4))
                .accessibilityRepresentation { Toggle(isOn: configuration.$isOn) { configuration.label } }
        }
    }
}
extension ToggleStyle where Self == PliCheck { static var pli: PliCheck { PliCheck() } }

/// Un choix dans une liste qui se déroule : la taille et la voix d'un bouton, deux petites flèches en plus.
struct PliMenu<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var choices: [(name: String, value: Value)]
    /// Occupe la largeur offerte au lieu de suivre son texte.
    var fills = false
    /// Sans cadre, au milieu d'un texte : seul le survol montre qu'il s'ouvre.
    var isQuiet = false
    init(_ title: String, selection: Binding<Value>, fills: Bool = false, isQuiet: Bool = false, _ choices: [(name: String, value: Value)]) {
        (self.title, _selection, self.fills, self.isQuiet, self.choices) = (title, selection, fills, isQuiet, choices)
    }
    private var now: String { choices.first { $0.value == selection }?.name ?? "" }

    var body: some View {
        Group { if isQuiet { menu.buttonStyle(.pliAction(7)) } else { menu.buttonStyle(.pli) } }
            .fixedSize(horizontal: !fills, vertical: true).accessibilityLabel(title).accessibilityValue(now)
    }
    private var menu: some View {
        Menu {
            Picker(title, selection: $selection) { ForEach(choices, id: \.value) { Text($0.name).tag($0.value) } }.pickerStyle(.inline).labelsHidden()
        } label: {
            HStack(spacing: 8) {
                Text(now).lineLimit(1).truncationMode(.middle)
                if fills { Spacer(minLength: 0) }
                Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)).foregroundStyle(Theme.muted)
            }.frame(minHeight: isQuiet ? 24 : nil).accessibilityElement(children: .combine)
        }.menuStyle(.button).menuIndicator(.hidden)
    }
}

/// Un seul choix parmi quelques phrases, l'une sous l'autre.
struct PliRadios<Value: Hashable>: View {
    var title: String
    @Binding var selection: Value
    var choices: [(name: String, value: Value)]
    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            ForEach(choices, id: \.value) { name, value in
                let on = value == selection
                Button { selection = value } label: {
                    HStack(spacing: 7) {
                        Image(systemName: on ? "largecircle.fill.circle" : "circle").font(.system(size: 15)).foregroundStyle(on ? Theme.primary : Theme.muted).frame(width: 20)
                        Text(name).font(.pli(13, on ? 600 : 500)).lineLimit(1).truncationMode(.middle)
                    }.frame(minHeight: 26).contentShape(.rect)
                }.buttonStyle(.pliTouch(7, spread: 4))
            }
        }
        .accessibilityRepresentation { Picker(title, selection: $selection) { ForEach(choices, id: \.value) { Text($0.name).tag($0.value) } }.pickerStyle(.radioGroup) }
    }
}

/// Un bouton sans fond : une icône, une ligne, une flèche. Un voile sous la souris dit qu'il se clique, un voile plus net que le clic est pris.
struct PliTouch: ButtonStyle {
    var radius: CGFloat = 7
    /// Le voile déborde du contenu, qui garde sa place.
    var spread: CGFloat = 0
    /// Plus léger sur une grande surface, où il pèserait.
    var veil = 0.11
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, style: self) }
    private struct Face: View {
        let configuration: Configuration
        let style: PliTouch
        @Environment(\.isEnabled) private var enabled
        @State private var over = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: style.radius, style: .continuous)
            configuration.label.opacity(enabled ? 1 : Theme.off).contentShape(.rect)
                // Par-dessus, pour se voir aussi quand le contenu a déjà un fond.
                .overlay { shape.fill(.primary).opacity(!enabled ? 0 : configuration.isPressed ? style.veil + 0.09 : over ? style.veil : 0).padding(.horizontal, -style.spread).allowsHitTesting(false) }
                .contentShape(.focusEffect, shape).pointed { over = $0 }
        }
    }
}
extension ButtonStyle where Self == PliTouch {
    static var pliTouch: PliTouch { PliTouch() }
    static func pliTouch(_ radius: CGFloat, spread: CGFloat = 0, veil: Double = 0.11) -> PliTouch { PliTouch(radius: radius, spread: spread, veil: veil) }
}

/// Dans une ligne de texte, les liens gardent leur couleur et les actions suivent les barres d'outils.
struct PliWord: ButtonStyle {
    var isAction = false
    func makeBody(configuration: Configuration) -> some View { Face(configuration: configuration, isAction: isAction) }
    private struct Face: View {
        let configuration: Configuration
        let isAction: Bool
        @Environment(\.isEnabled) private var enabled
        @State private var over = false
        var body: some View {
            let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
            let label = configuration.label.lineLimit(1).padding(.horizontal, 7).frame(minHeight: 26)
                .contentShape(shape).contentShape(.focusEffect, shape)
            Group {
                if isAction {
                    label.modifier(ActionInk(pressed: configuration.isPressed, ink: Theme.foreground.opacity(0.87)))
                } else {
                    label.underline(enabled && (over || configuration.isPressed))
                        .opacity(!enabled ? Theme.off : configuration.isPressed ? 0.64 : 1).pointed { over = $0 }
                }
            }
            // La cible déborde du texte sans déplacer les mots voisins.
            .padding(.horizontal, -7).padding(.vertical, -4)
        }
    }
}
extension ButtonStyle where Self == PliWord {
    static var pliWord: PliWord { PliWord() }
    static var pliInlineAction: PliWord { PliWord(isAction: true) }
}
