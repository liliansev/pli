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
            }.buttonStyle(.pliAction(7))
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
                }.buttonStyle(.pliAction(7))
            }
        }
        .accessibilityRepresentation { Picker(title, selection: $selection) { ForEach(choices, id: \.value) { Text($0.name).tag($0.value) } }.pickerStyle(.radioGroup) }
    }
}

/// Une action dans une phrase. La cible déborde du texte sans déplacer les mots voisins.
struct PliWord: ButtonStyle {
    var ink: Color = Theme.foreground
    var preserve = false
    func makeBody(configuration: Configuration) -> some View {
        let shape = RoundedRectangle(cornerRadius: 7, style: .continuous)
        configuration.label.lineLimit(1).padding(.horizontal, 7).frame(minHeight: 26)
            .contentShape(shape).contentShape(.focusEffect, shape)
            .modifier(ActionInk(pressed: configuration.isPressed, ink: ink, destructive: configuration.role == .destructive, preserve: preserve))
            .padding(.horizontal, -7).padding(.vertical, -4)
    }
}
extension ButtonStyle where Self == PliWord {
    static var pliWord: PliWord { PliWord() }
    static func pliWord(_ ink: Color, preserve: Bool = false) -> PliWord { PliWord(ink: ink, preserve: preserve) }
    static var pliInlineAction: PliWord { PliWord(ink: Theme.foreground.opacity(0.87)) }
}
