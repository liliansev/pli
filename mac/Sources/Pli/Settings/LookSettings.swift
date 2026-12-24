import SwiftUI

/// Apparence : tout se choisit sur une image de ce qu'on va obtenir, et s'applique tout de suite.
struct LookSettings: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    @Bindable private var look = Look.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Form {
            Section("Thème") {
                HStack(spacing: 12) {
                    ForEach(ThemeChoice.allCases) { theme in
                        Card(title: theme.title, isOn: look.theme == theme) { look.theme = theme } picture: { ThemePicture(palette: theme.palette, isDark: scheme == .dark) }
                    }
                }
                Picker("Luminosité", selection: $appearance) { ForEach(Appearance.allCases) { Text($0.title).tag($0) } }.pickerStyle(.segmented)
                Toggle(isOn: $look.darkensMail) { Text("Assombrir les e-mails en mode sombre"); Text("Leurs couleurs s'adaptent à la discussion.") }
            }
            Section("Liste des discussions") {
                HStack(spacing: 12) {
                    ForEach(Density.allCases) { density in
                        Card(title: density.title, text: density.text, isOn: look.density == density) { look.density = density } picture: { DensityPicture(density: density) }
                    }
                }
            }
            Section {
                Picker(selection: $look.textSize) { ForEach(Look.sizes, id: \.value) { Text($0.name).tag($0.value) } } label: { Text("Taille du texte"); Text("⌘ + et ⌘ − la changent aussi.") }
            }
        }.formStyle(.grouped)
    }
}

private struct Card<Picture: View>: View {
    var title: String
    var text: String?
    var isOn: Bool
    var action: () -> Void
    @ViewBuilder var picture: Picture

    var body: some View {
        Button(action: action) {
            VStack(spacing: 6) {
                picture.frame(height: 88).frame(maxWidth: .infinity).clipShape(.rect(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.border) }
                    .padding(3).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(isOn ? Theme.primary : .clear, lineWidth: 2.5) }
                VStack(spacing: 1) {
                    Text(title).fontWeight(isOn ? .semibold : .regular)
                    if let text { Text(text).font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center) }
                }
            }.contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityElement(children: .ignore)
        .accessibilityLabel(text.map { "\(title), \($0)" } ?? title).accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

/// Une petite fenêtre aux couleurs du thème.
private struct ThemePicture: View {
    var palette: Palette
    var isDark: Bool
    var body: some View {
        let side = isDark ? palette.night : palette.day
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(palette.signal).frame(height: 9)
                ForEach(0..<4, id: \.self) { i in Capsule().fill(side.text.opacity(i == 0 ? 0.9 : 0.45)).frame(width: [24, 18, 22, 15][i], height: 4) }
                Spacer(minLength: 0)
            }.padding(8).frame(width: 44).background(side.background)
            VStack(spacing: 6) {
                bubble(palette.bubble, 62, .leading)
                bubble(palette.mine, 50, .trailing)
                bubble(palette.bubble, 40, .leading)
            }.padding(8).frame(maxWidth: .infinity, maxHeight: .infinity).background(palette.chat)
        }
    }
    private func bubble(_ color: Color, _ width: CGFloat, _ edge: Alignment) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(color).frame(width: width, height: 18).frame(maxWidth: .infinity, alignment: edge)
    }
}

/// Quelques lignes de la liste, à l'échelle.
private struct DensityPicture: View {
    var density: Density
    var body: some View {
        VStack(spacing: density == .comfort ? 9 : density == .compact ? 7 : 8) {
            ForEach(0..<(density == .comfort ? 3 : density == .compact ? 5 : 7), id: \.self) { i in
                HStack(spacing: 6) {
                    if density != .zen { Circle().fill(Theme.tint(Double(i * 95 % 360))).frame(width: density == .comfort ? 24 : 13) }
                    if density == .zen {
                        Capsule().fill(Theme.foreground.opacity(0.75)).frame(width: 30, height: 3.5)
                        Capsule().fill(Theme.muted.opacity(0.4)).frame(height: 3.5)
                    } else {
                        VStack(alignment: .leading, spacing: density == .comfort ? 4 : 3) {
                            Capsule().fill(Theme.foreground.opacity(0.75)).frame(width: CGFloat(38 + i * 17 % 22), height: density == .comfort ? 5 : 3.5)
                            Capsule().fill(Theme.muted.opacity(0.4)).frame(height: density == .comfort ? 4 : 3)
                            if density == .comfort { Capsule().fill(Theme.muted.opacity(0.4)).frame(width: 60, height: 4) }
                        }
                    }
                }.frame(height: density == .comfort ? 24 : density == .compact ? 13 : 4)
            }
        }.padding(.horizontal, 10).padding(.top, 9).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top).background(Theme.background)
    }
}
