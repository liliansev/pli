import SwiftUI

/// L'apparence se choisit à l'œil : chaque vignette est une petite discussion, dans ses vraies couleurs.
struct LookPage: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        @Bindable var look = Look.shared
        SettingsForm(title: "Apparence") {
            Section { row(Look.Appearance.allCases, \.title, look.appearance) { look.appearance = $0 } thumb: { MiniChat(theme: look.theme, scheme: $0.scheme) } } header: { Text("Mode") }
            Section { row(ThemeChoice.allCases, \.title, look.theme) { look.theme = $0 } thumb: { MiniChat(theme: $0, scheme: scheme) } } header: { Text("Couleurs") }
            Section { Toggle("Assombrir les e-mails en mode sombre", isOn: $look.darkensMail) }
        }
        .sensoryFeedback(.selection, trigger: look.appearance).sensoryFeedback(.selection, trigger: look.theme)
    }

    private func row<One: Identifiable & Equatable>(_ all: [One], _ title: KeyPath<One, String>, _ now: One, _ pick: @escaping (One) -> Void, @ViewBuilder thumb: @escaping (One) -> some View) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ForEach(all) { one in
                let isOn = one == now
                Button { pick(one) } label: {
                    VStack(spacing: 8) {
                        thumb(one).frame(height: 96).clipShape(.rect(cornerRadius: 14, style: .continuous))
                            .overlay { RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.foreground.opacity(0.1)) }
                            .padding(4).overlay { if isOn { RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Theme.primary, lineWidth: 2.5) } }
                        Text(one[keyPath: title]).font(.pli(13, isOn ? 700 : 500)).foregroundStyle(isOn ? Theme.primary : Theme.foreground).lineLimit(1).minimumScaleFactor(0.7)
                    }.frame(maxWidth: .infinity).contentShape(.rect)
                }.buttonStyle(.plain).accessibilityLabel(one[keyPath: title]).accessibilityAddTraits(isOn ? .isSelected : [])
            }
        }.padding(.vertical, 4).dynamicTypeSize(...DynamicTypeSize.accessibility1)
    }
}

/// Deux messages et un non-lu. Sans apparence imposée, moitié jour, moitié nuit.
private struct MiniChat: View {
    var theme: ThemeChoice
    var scheme: ColorScheme?

    var body: some View {
        if let scheme { page.environment(\.colorScheme, scheme) } else {
            page.environment(\.colorScheme, .light).overlay { page.environment(\.colorScheme, .dark).mask(alignment: .trailing) { GeometryReader { Color.black.frame(width: $0.size.width / 2).frame(maxWidth: .infinity, alignment: .trailing) } } }
        }
    }
    private var page: some View {
        let ink = theme.palette
        return VStack(spacing: 7) {
            bubble(ink.bubble, ink.muted, lines: [34, 22]).frame(maxWidth: .infinity, alignment: .leading)
            bubble(ink.mine, ink.mineMuted, lines: [28]).frame(maxWidth: .infinity, alignment: .trailing)
            Capsule().fill(ink.primary).frame(height: 14).overlay(alignment: .trailing) { Circle().fill(ink.signal).frame(width: 8, height: 8).padding(.trailing, 4) }
        }.padding(9).frame(maxWidth: .infinity, maxHeight: .infinity).background(ink.chat)
    }
    private func bubble(_ paper: Color, _ ink: Color, lines: [CGFloat]) -> some View {
        VStack(alignment: .leading, spacing: 4) { ForEach(lines, id: \.self) { Capsule().fill(ink.opacity(0.55)).frame(width: $0, height: 3.5) } }.padding(8).background(paper, in: .rect(cornerRadius: 9, style: .continuous))
    }
}
