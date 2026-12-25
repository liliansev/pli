import SwiftUI

/// Les aperçus suivent la palette et la luminosité choisies.
struct LookSettings: View {
    @AppStorage("appearance") private var appearance = Appearance.system
    @Bindable private var look = Look.shared
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        SettingsPage {
            SettingsGroup(title: "Thème") {
                HStack(spacing: 12) {
                    ForEach(ThemeChoice.allCases) { theme in
                        Choice(title: theme.title, selected: look.theme == theme) { look.theme = theme } picture: {
                            ThemePicture(palette: theme.palette, isDark: scheme == .dark)
                        }
                    }
                }.padding(.vertical, 11)
                Divider()
                SettingsRow(title: "Luminosité") {
                    Picker("Luminosité", selection: $appearance) {
                        ForEach(Appearance.allCases) { Text($0.title).tag($0) }
                    }.pickerStyle(.segmented).frame(width: 288)
                }
                Divider()
                SettingsToggle(title: "Assombrir les e-mails en mode sombre", isOn: $look.darkensMail)
            }

            SettingsGroup(title: "Liste des discussions") {
                HStack(alignment: .top, spacing: 12) {
                    ForEach(Density.allCases) { density in
                        Choice(title: density.title, detail: density.text, selected: look.density == density) {
                            look.density = density
                        } picture: { DensityPicture(density: density) }
                    }
                }.padding(.vertical, 11)
                Divider()
                SettingsRow(title: "Taille du texte", detail: "Raccourcis ⌘ + et ⌘ −") {
                    Picker("Taille du texte", selection: $look.textSize) {
                        ForEach(Look.sizes, id: \.value) { Text($0.name).tag($0.value) }
                    }.pickerStyle(.segmented).frame(width: 315)
                }
            }
        }
    }
}

private struct Choice<Picture: View>: View {
    let title: String
    var detail: String?
    let selected: Bool
    let action: () -> Void
    @ViewBuilder var picture: Picture
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 5) {
                picture.frame(maxWidth: .infinity).frame(height: 74)
                    .clipShape(.rect(cornerRadius: 9))
                    .padding(3)
                    .overlay {
                        RoundedRectangle(cornerRadius: 12, style: .continuous)
                            .strokeBorder(selected ? Theme.primary : hovering ? Theme.muted : Theme.border, lineWidth: selected ? 2 : 1)
                    }
                VStack(spacing: 1) {
                    Text(title).font(.pli(13, selected ? 700 : 500)).foregroundStyle(selected ? Theme.primary : Theme.foreground)
                        .overlay(alignment: .leading) {
                            if selected {
                                Image(systemName: "checkmark").font(.system(size: 10, weight: .bold))
                                    .foregroundStyle(Theme.primary).offset(x: -16)
                            }
                        }
                    if let detail { Text(detail).font(.pli(11.5)).foregroundStyle(Theme.muted).multilineTextAlignment(.center) }
                }
            }.contentShape(.rect)
        }
        .buttonStyle(.plain).onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(detail.map { "\(title), \($0)" } ?? title)
        .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
    }
}

private struct ThemePicture: View {
    let palette: Palette
    let isDark: Bool

    var body: some View {
        let side = isDark ? palette.night : palette.day
        HStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Capsule().fill(palette.signal).frame(height: 8)
                ForEach([24, 18, 22, 15], id: \.self) { width in
                    Capsule().fill(side.text.opacity(width == 24 ? 0.9 : 0.45)).frame(width: CGFloat(width), height: 4)
                }
                Spacer(minLength: 0)
            }.padding(9).frame(width: 46).background(side.background)
            VStack(spacing: 6) {
                bubble(palette.bubble, 61, .leading)
                bubble(palette.mine, 48, .trailing)
                bubble(palette.bubble, 39, .leading)
            }.padding(.horizontal, 9).frame(maxWidth: .infinity, maxHeight: .infinity).background(palette.chat)
        }
    }

    private func bubble(_ color: Color, _ width: CGFloat, _ edge: Alignment) -> some View {
        RoundedRectangle(cornerRadius: 6).fill(color).frame(width: width, height: 14).frame(maxWidth: .infinity, alignment: edge)
    }
}

private struct DensityPicture: View {
    let density: Density
    private var comfort: Bool { density == .comfort }

    var body: some View {
        VStack(spacing: density == .compact ? 3 : 5) {
            ForEach(0..<(comfort ? 3 : density == .compact ? 5 : 7), id: \.self) { i in
                HStack(spacing: 6) {
                    if density == .zen {
                        Capsule().fill(Theme.foreground.opacity(0.75)).frame(width: 35, height: 3.5)
                        Capsule().fill(Theme.muted.opacity(0.4)).frame(height: 3.5)
                    } else {
                        Circle().fill(Theme.tint(Double(i * 95 % 360))).frame(width: comfort ? 17 : 10)
                        VStack(alignment: .leading, spacing: 3) {
                            Capsule().fill(Theme.foreground.opacity(0.75)).frame(width: CGFloat(38 + i * 17 % 22), height: comfort ? 4 : 3.5)
                            Capsule().fill(Theme.muted.opacity(0.4)).frame(height: 3)
                            if comfort { Capsule().fill(Theme.muted.opacity(0.4)).frame(width: 60, height: 3) }
                        }
                    }
                }.frame(height: comfort ? 17 : density == .compact ? 10 : 4)
            }
        }.padding(.horizontal, 10).frame(maxWidth: .infinity, maxHeight: .infinity).background(Theme.fill)
    }
}
