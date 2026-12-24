import Observation
import SwiftUI

/// Ce que chacun règle à son goût : le thème, la liste des discussions et la taille du texte.
/// Une vue qui lit une de ces valeurs, même à travers `Theme`, se redessine quand elle change.
@MainActor @Observable final class Look {
    static let shared = Look()

    var theme: ThemeChoice { didSet { save(theme.rawValue, "theme"); palette = theme.palette } }
    var density: Density { didSet { save(density.rawValue, "density") } }
    var textSize: Double { didSet { save(textSize, "textSize") } }
    /// En sombre, les e-mails mis en page prennent les couleurs de la discussion.
    var darkensMail: Bool { didSet { save(darkensMail, "darkensMail") } }
    private(set) var palette: Palette

    /// Les lignes de la liste suivent la taille du texte, sans jamais devenir énormes.
    var scale: Double { min(max(textSize / 14, 0.9), 1.16) }

    static let sizes: [(name: String, value: Double)] = [("Petite", 12.5), ("Normale", 14), ("Grande", 16), ("Très grande", 18.5)]
    /// La taille voisine, plus grande ou plus petite.
    func step(_ by: Int) {
        let now = Self.sizes.firstIndex { $0.value == textSize } ?? 1
        textSize = Self.sizes[min(max(now + by, 0), Self.sizes.count - 1)].value
    }

    @ObservationIgnored private let defaults = UserDefaults.standard
    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    private init() {
        let theme = ThemeChoice(rawValue: defaults.string(forKey: "theme") ?? "") ?? .postal
        let size = defaults.double(forKey: "textSize")
        (self.theme, palette) = (theme, theme.palette)
        darkensMail = defaults.object(forKey: "darkensMail") as? Bool ?? true
        density = Density(rawValue: defaults.string(forKey: "density") ?? "") ?? .comfort
        textSize = Self.sizes.map(\.value).min { abs($0 - size) < abs($1 - size) }.flatMap { size > 0 ? $0 : nil } ?? 14
    }
}

enum Density: String, CaseIterable, Identifiable {
    case comfort, compact, zen
    var id: String { rawValue }
    var title: String {
        switch self {
        case .comfort: "Confort"
        case .compact: "Compact"
        case .zen: "Zen"
        }
    }
    var text: String {
        switch self {
        case .comfort: "Grand et aéré"
        case .compact: "Plus de discussions à l'écran"
        case .zen: "Une ligne, sans avatar"
        }
    }
    var symbol: String {
        switch self {
        case .comfort: "rectangle.grid.1x2"
        case .compact: "list.bullet"
        case .zen: "line.3.horizontal"
        }
    }
    /// Hauteur d'une ligne de la liste, puis d'une ligne de la barre latérale.
    var row: Double { switch self { case .comfort: 78; case .compact: 50; case .zen: 32 } }
    var side: Double { switch self { case .comfort: 26; case .compact: 22; case .zen: 22 } }
    var avatar: Double { switch self { case .comfort: 48; case .compact: 32; case .zen: 0 } }
}

enum ThemeChoice: String, CaseIterable, Identifiable {
    case postal, sapin, figue
    var id: String { rawValue }
    var title: String {
        switch self {
        case .postal: "Postal"
        case .sapin: "Sapin"
        case .figue: "Figue"
        }
    }
    @MainActor var palette: Palette {
        switch self {
        case .postal: Self.all.postal
        case .sapin: Self.all.sapin
        case .figue: Self.all.figue
        }
    }
    @MainActor private static let all = (
        postal: Palette(hue: 264, ink: 0.12, side: 0.085, mine: (.init(0.91, 0.125, 95), .init(0.43, 0.08, 90)), signal: (.init(0.86, 0.17, 92), .init(0.86, 0.15, 92)), warm: 80),
        sapin: Palette(hue: 168, ink: 0.075, side: 0.05, mine: (.init(0.91, 0.105, 122), .init(0.42, 0.075, 128)), signal: (.init(0.87, 0.175, 122), .init(0.86, 0.16, 122)), warm: 128),
        figue: Palette(hue: 332, ink: 0.115, side: 0.075, mine: (.init(0.895, 0.075, 62), .init(0.43, 0.07, 52)), signal: (.init(0.83, 0.125, 62), .init(0.83, 0.12, 62)), warm: 50))
}

/// Toutes les couleurs d'un thème, en clair et en sombre, à partir d'une teinte de fond et de la couleur de mes messages.
struct Palette {
    let background, foreground, muted, fill, accent, selection, secondary, border, primary, onPrimary: Color
    let chat, lining, bubble, mine, onMine, mineMuted, signal, onSignal, shadow: Color
    let day, night: Theme.Side
    let mineInk, bubbleInk, mutedInk, linkInk: NSColor
    /// Encre foncée posée sur du blanc, même en sombre : le bas d'un e-mail, un message bref.
    let ink, deep: Color

    init(hue h: Double, ink c: Double, side s: Double, mine: (OKLCH, OKLCH), signal: (OKLCH, OKLCH), warm: Double) {
        func pair(_ light: OKLCH, _ dark: OKLCH) -> Color { Color(nsColor: .pair(light, dark)) }
        func fixed(_ l: Double, _ c: Double) -> Color { Color(nsColor: OKLCH(l, c, h).nsColor) }
        mineInk = .pair(.init(0.26, 0.05, warm - 5), .init(0.98, 0.02, warm + 15))
        bubbleInk = .pair(.init(0.24, 0.045, h), .init(0.95, 0.01, h))
        mutedInk = .pair(.init(0.49, 0.032, h), .init(0.73, 0.025, h))
        linkInk = .pair(.init(0.42, c + 0.02, h - 2), .init(0.83, 0.065, h - 2))
        (foreground, muted, onMine) = (Color(nsColor: bubbleInk), Color(nsColor: mutedInk), Color(nsColor: mineInk))

        background = pair(.init(0.995, 0.002, h), .init(0.21, 0.025, h))
        fill = pair(.init(0.96, 0.01, h), .init(0.27, 0.026, h))
        accent = pair(.init(0.948, 0.017, h), .init(0.31, 0.035, h))
        selection = pair(.init(0.915, 0.035, h), .init(0.33, 0.05, h))
        secondary = pair(.init(0.95, 0.014, h), .init(0.3, 0.03, h))
        border = pair(.init(0.905, 0.014, h), .init(0.33, 0.028, h))
        primary = pair(.init(0.36, c, h), .init(0.83, 0.065, h))
        onPrimary = pair(.init(0.99, 0.004, h), .init(0.22, 0.05, h))

        chat = pair(.init(0.935, 0.02, h - 4), .init(0.18, 0.026, h))
        lining = pair(.init(0.8, 0.055, h - 4, 0.42), .init(0.36, 0.045, h, 0.42))
        bubble = pair(.init(1, 0, 0), .init(0.29, 0.03, h))
        self.mine = pair(mine.0, mine.1)
        mineMuted = pair(.init(0.44, 0.06, warm), .init(0.87, 0.04, warm + 12))
        self.signal = pair(signal.0, signal.1)
        onSignal = pair(.init(0.27, 0.07, h), .init(0.25, 0.06, h))
        shadow = pair(.init(0.3, 0.06, h, 0.13), .init(0, 0, 0, 0.35))
        day = Theme.Side(background: fixed(0.29, s), text: fixed(0.9, 0.025), accent: fixed(0.4, s + 0.015), lining: fixed(0.36, s + 0.005))
        night = Theme.Side(background: fixed(0.17, 0.03), text: fixed(0.84, 0.02), accent: fixed(0.28, 0.045), lining: fixed(0.21, 0.032))
        (ink, deep) = (fixed(0.36, c), fixed(0.29, s))
    }
}
