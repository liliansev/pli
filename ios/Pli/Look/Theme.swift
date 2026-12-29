import SwiftUI
import UIKit

/// Une couleur du système de design, écrite comme dans DESIGN.md : clarté, intensité, teinte.
struct OKLCH: Sendable {
    var l, c, h: Double
    var a = 1.0
    init(_ l: Double, _ c: Double, _ h: Double, _ a: Double = 1) { (self.l, self.c, self.h, self.a) = (l, c, h, a) }

    var uiColor: UIColor {
        let (x, y) = (c * cos(h * .pi / 180), c * sin(h * .pi / 180))
        let long = pow(l + 0.3963377774 * x + 0.2158037573 * y, 3)
        let medium = pow(l - 0.1055613458 * x - 0.0638541728 * y, 3)
        let short = pow(l - 0.0894841775 * x - 1.291485548 * y, 3)
        func encode(_ value: Double) -> Double {
            let v = min(max(value, 0), 1)
            return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return UIColor(
            red: encode(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short),
            green: encode(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short),
            blue: encode(-0.0041960863 * long - 0.7034186147 * medium + 1.707614701 * short), alpha: a)
    }
}

extension UIColor {
    /// `strong` : les mêmes, quand « Augmenter le contraste » est réglé sur l'iPhone.
    static func pair(_ light: OKLCH, _ dark: OKLCH, strong: (OKLCH, OKLCH)? = nil) -> UIColor {
        let (day, night) = (light.uiColor, dark.uiColor), (sharpDay, sharpNight) = (strong?.0.uiColor ?? day, strong?.1.uiColor ?? night)
        return UIColor { @Sendable in
            let isSharp = $0.accessibilityContrast == .high
            return $0.userInterfaceStyle == .dark ? (isSharp ? sharpNight : night) : (isSharp ? sharpDay : day)
        }
    }
    convenience init?(hex: String) {
        guard let value = Int(hex.drop { $0 == "#" }, radix: 16) else { return nil }
        self.init(red: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

/// Les couleurs du thème choisi, les mêmes que sur le Mac. Celle de mes messages est réservée à mes messages, au non-lu et à l'envoi ; l'autre porte le reste.
@MainActor enum Theme {
    private static var now: Palette { Look.shared.palette }

    static var background: Color { now.background }
    static var foreground: Color { now.foreground }
    static var muted: Color { now.muted }
    static var fill: Color { now.fill }
    static var accent: Color { now.accent }
    static var selection: Color { now.selection }
    static var secondary: Color { now.secondary }
    static var border: Color { now.border }
    static var primary: Color { now.primary }
    static var onPrimary: Color { now.onPrimary }
    static var link: Color { now.link }
    /// La couleur du thème, assez vive pour un dessin.
    static var vivid: Color { now.vivid }
    /// Derrière une action qu'on découvre en glissant une ligne : son dessin y est toujours blanc.
    static var swipe: Color { now.swipe }
    static var swipeQuiet: Color { now.swipeQuiet }
    static let swipeDanger = color(.init(0.53, 0.2, 25), .init(0.5, 0.18, 25))

    static var chat: Color { now.chat }
    static var bubble: Color { now.bubble }
    static var mine: Color { now.mine }
    static var onMine: Color { now.onMine }
    static var mineMuted: Color { now.mineMuted }
    static var signal: Color { now.signal }
    static var onSignal: Color { now.onSignal }
    static var signalEdge: Color { now.signalEdge }
    static var shadow: Color { now.shadow }
    /// Le fond d'un avis bref : sombre dans les deux apparences.
    static var deep: Color { now.deep }

    /// Ce qu'on ne peut pas encore faire : la même pâleur partout.
    static let off = 0.45

    static func color(_ light: OKLCH, _ dark: OKLCH, strong: (OKLCH, OKLCH)? = nil) -> Color { Color(uiColor: .pair(light, dark, strong: strong)) }
    // Un danger ou une étoile se reconnaissent d'un thème à l'autre.
    static let destructive = color(.init(0.53, 0.2, 25), .init(0.735, 0.165, 24), strong: (.init(0.42, 0.17, 25), .init(0.82, 0.11, 24)))
    /// Ce qui arrive, dans un dessin. Il se distingue de `vivid` dans les trois thèmes, daltonisme compris.
    static let incoming = color(.init(0.65, 0.17, 47), .init(0.72, 0.17, 50))
    static let star = color(.init(0.55, 0.125, 65), .init(0.82, 0.15, 85))

    /// Chaque personne garde sa teinte : fond de pastille et nom dans les groupes.
    static func tint(_ hue: Double) -> Color { color(.init(0.87, 0.075, hue), .init(0.78, 0.085, hue)) }
    static func onTint(_ hue: Double) -> Color { color(.init(0.36, 0.1, hue), .init(0.27, 0.07, hue)) }
    /// Le titre d'un sujet : en sombre, une encre teintée plutôt qu'un aplat clair.
    static func band(_ hue: Double) -> Color { color(.init(0.87, 0.075, hue), .init(0.37, 0.055, hue)) }
    static func onBand(_ hue: Double) -> Color { color(.init(0.36, 0.1, hue), .init(0.88, 0.08, hue)) }
    static func name(_ hue: Double) -> Color { color(.init(0.46, 0.12, hue), .init(0.82, 0.09, hue), strong: (.init(0.36, 0.1, hue), .init(0.9, 0.06, hue))) }
}

/// Toutes les couleurs d'un thème, en clair et en sombre. Reprises telles quelles de l'app Mac.
struct Palette {
    let background, foreground, muted, fill, accent, selection, secondary, border, primary, onPrimary, link, vivid, swipe, swipeQuiet: Color
    let chat, bubble, mine, onMine, mineMuted, signal, signalEdge, onSignal, shadow, deep: Color

    /// De nuit, le fond est un anthracite presque sans teinte (`n`), et mes messages gardent un papier clair écrit à l'encre foncée.
    init(hue h: Double, ink c: Double, side s: Double, night n: Double, mine: (OKLCH, OKLCH), signal: (OKLCH, OKLCH), warm: Double) {
        func pair(_ light: OKLCH, _ dark: OKLCH, strong: (OKLCH, OKLCH)? = nil) -> Color { Color(uiColor: .pair(light, dark, strong: strong)) }
        foreground = pair(.init(0.24, 0.045, h), .init(0.95, n, h))
        muted = pair(.init(0.49, 0.032, h), .init(0.735, n, h), strong: (.init(0.37, 0.035, h), .init(0.87, n, h)))
        onMine = Color(uiColor: OKLCH(0.26, 0.05, warm - 5).uiColor)
        link = pair(.init(0.42, c + 0.02, h - 2), .init(0.8, 0.09, h - 2))
        vivid = pair(.init(0.55, 0.16, h), .init(0.73, 0.13, h), strong: (.init(0.44, 0.15, h), .init(0.83, 0.1, h)))
        swipe = pair(.init(0.36, c, h), .init(0.46, c, h))
        swipeQuiet = pair(.init(0.49, 0.032, h), .init(0.44, n, h))
        background = pair(.init(0.995, 0.002, h), .init(0.225, n, h))
        fill = pair(.init(0.96, 0.01, h), .init(0.275, n, h))
        accent = pair(.init(0.948, 0.017, h), .init(1, 0, 0, 0.1))
        selection = pair(.init(0.915, 0.035, h), .init(0.335, n, h))
        secondary = pair(.init(0.95, 0.014, h), .init(0.3, n, h))
        border = pair(.init(0.905, 0.014, h), .init(0.31, n, h), strong: (.init(0.62, 0.02, h), .init(0.6, n, h)))
        primary = pair(.init(0.36, c, h), .init(0.86, 0.035, h))
        onPrimary = pair(.init(0.99, 0.004, h), .init(0.22, 0.01, h))
        chat = pair(.init(0.935, 0.02, h - 4), .init(0.195, n, h))
        bubble = pair(.init(1, 0, 0), .init(0.3, n, h))
        self.mine = pair(mine.0, mine.1)
        mineMuted = pair(.init(0.44, 0.06, warm), .init(0.44, 0.06, warm), strong: (.init(0.32, 0.05, warm), .init(0.32, 0.05, warm)))
        self.signal = pair(signal.0, signal.1)
        signalEdge = pair(.init(0.55, 0.11, signal.0.h - 12), .init(0, 0, 0, 0))
        onSignal = pair(.init(0.27, 0.07, h), .init(0.24, 0.03, h))
        shadow = pair(.init(0.3, 0.06, h, 0.13), .init(0, 0, 0, 0.35))
        deep = pair(.init(0.29, s, h), .init(0.36, n, h))
    }
}

enum ThemeChoice: String, CaseIterable, Identifiable {
    case postal, sapin, figue
    var id: String { rawValue }
    var title: String { switch self { case .postal: "Postal"; case .sapin: "Sapin"; case .figue: "Figue" } }
    @MainActor var palette: Palette { switch self { case .postal: Self.all.postal; case .sapin: Self.all.sapin; case .figue: Self.all.figue } }
    @MainActor private static let all = (
        postal: Palette(hue: 264, ink: 0.12, side: 0.085, night: 0.002, mine: (.init(0.91, 0.125, 95), .init(0.875, 0.12, 92)), signal: (.init(0.86, 0.17, 92), .init(0.86, 0.15, 92)), warm: 80),
        sapin: Palette(hue: 168, ink: 0.075, side: 0.05, night: 0.006, mine: (.init(0.91, 0.105, 122), .init(0.86, 0.1, 124)), signal: (.init(0.87, 0.175, 122), .init(0.86, 0.16, 122)), warm: 128),
        figue: Palette(hue: 332, ink: 0.115, side: 0.075, night: 0.006, mine: (.init(0.895, 0.075, 62), .init(0.84, 0.085, 60)), signal: (.init(0.83, 0.125, 62), .init(0.83, 0.12, 62)), warm: 50))
}

/// Ce que chacun règle à son goût. Une vue qui lit une de ces valeurs, même à travers `Theme`, se redessine quand elle change.
@MainActor @Observable final class Look {
    static let shared = Look()
    enum Appearance: String, CaseIterable, Identifiable {
        case system, light, dark
        var id: String { rawValue }
        var title: String { switch self { case .system: "Automatique"; case .light: "Clair"; case .dark: "Sombre" } }
        var scheme: ColorScheme? { switch self { case .system: nil; case .light: .light; case .dark: .dark } }
    }
    var appearance: Appearance { didSet { defaults.set(appearance.rawValue, forKey: "appearance") } }
    var theme: ThemeChoice { didSet { defaults.set(theme.rawValue, forKey: "theme"); palette = theme.palette; dress() } }
    /// En sombre, les e-mails mis en page prennent les couleurs de la discussion.
    var darkensMail: Bool { didSet { defaults.set(darkensMail, forKey: "darkensMail") } }
    private(set) var palette: Palette
    @ObservationIgnored private let defaults = UserDefaults.standard

    private init() {
        let theme = ThemeChoice(rawValue: defaults.string(forKey: "theme") ?? "") ?? .postal
        (self.theme, palette) = (theme, theme.palette)
        appearance = Appearance(rawValue: defaults.string(forKey: "appearance") ?? "") ?? .system
        darkensMail = defaults.object(forKey: "darkensMail") as? Bool ?? true
        dress()
    }
    func reset() { (theme, appearance, darkensMail) = (.postal, .system, true) }
    /// Ce que le système dessine lui-même : les titres du haut, et le nombre de non lus sur l'onglet.
    private func dress() {
        let bar = UINavigationBar.appearance(), ink = UIColor(palette.foreground)
        if let large = UIFont.pliDisplay(32) { bar.largeTitleTextAttributes = [.font: large, .foregroundColor: ink] }
        if let small = UIFont.pliDisplay(17) { bar.titleTextAttributes = [.font: small, .foregroundColor: ink] }
        let tabs = UITabBarAppearance()
        for layout in [tabs.stackedLayoutAppearance, tabs.inlineLayoutAppearance, tabs.compactInlineLayoutAppearance] {
            for state in [layout.normal, layout.selected] {
                state.badgeBackgroundColor = UIColor(palette.signal)
                state.badgeTextAttributes = [.foregroundColor: UIColor(palette.onSignal)]
            }
        }
        UITabBar.appearance().standardAppearance = tabs
    }
}

extension UIFont {
    /// La police des titres, en gras, à la taille réglée sur l'iPhone.
    static func pliDisplay(_ size: CGFloat) -> UIFont? {
        let bold = UIFontDescriptor(fontAttributes: [.family: "Wix Madefor Display", .traits: [UIFontDescriptor.TraitKey.weight: UIFont.Weight.bold]])
        return UIFontMetrics(forTextStyle: size > 20 ? .largeTitle : .headline).scaledFont(for: UIFont(descriptor: bold, size: size), maximumPointSize: size > 20 ? 48 : 21)
    }
}

extension Glass {
    /// Le verre posé sur une discussion : une bulle passe dessous sans brouiller ce qu'il porte.
    @MainActor static var overChat: Glass { .regular.tint(Theme.bubble.opacity(0.8)) }
}

extension Font {
    /// Wix Madefor, livrée avec l'app sous licence libre OFL. Elle suit la taille de texte réglée sur l'iPhone.
    static func pli(_ size: CGFloat, _ weight: Int = 400) -> Font { .custom("WixMadeforText-Regular", size: size, relativeTo: style(size)).weight(value(weight)) }
    static func pliDisplay(_ size: CGFloat, _ weight: Int = 800) -> Font { .custom("WixMadeforDisplay-Regular", size: size, relativeTo: style(size)).weight(value(weight)) }

    private static func style(_ size: CGFloat) -> TextStyle {
        switch size { case 28...: .title; case 20..<28: .title3; case 17..<20: .body; case 15..<17: .subheadline; case 13..<15: .footnote; default: .caption }
    }
    private static func value(_ weight: Int) -> Weight {
        switch weight { case ..<450: .regular; case ..<550: .medium; case ..<650: .semibold; case ..<750: .bold; default: .heavy }
    }
}

extension View {
    func bubbleShadow() -> some View { shadow(color: Theme.shadow, radius: 1.5, y: 1) }
    /// Mes messages sont écrits sur un papier clair, même de nuit : ce qu'ils contiennent prend les couleurs du jour.
    func onPaper(_ mine: Bool = true) -> some View { transformEnvironment(\.colorScheme) { if mine { $0 = .light } } }
    /// Une pastille d'information posée sur la discussion.
    /// Le fond d'une pastille : ses bords sont ronds, et le restent quand son texte prend deux lignes.
    func pill(_ fill: Color) -> some View { background(fill, in: .rect(cornerRadius: 22, style: .continuous)) }
    func chip() -> some View { padding(.horizontal, 12).padding(.vertical, 5).background(Theme.bubble, in: .capsule).bubbleShadow() }
}
