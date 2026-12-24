import AppKit
import SwiftUI

/// Une couleur du système de design, écrite comme dans DESIGN.md : clarté, intensité, teinte.
struct OKLCH {
    var l, c, h: Double
    var a = 1.0
    init(_ l: Double, _ c: Double, _ h: Double, _ a: Double = 1) { (self.l, self.c, self.h, self.a) = (l, c, h, a) }

    var nsColor: NSColor {
        let (x, y) = (c * cos(h * .pi / 180), c * sin(h * .pi / 180))
        let long = pow(l + 0.3963377774 * x + 0.2158037573 * y, 3)
        let medium = pow(l - 0.1055613458 * x - 0.0638541728 * y, 3)
        let short = pow(l - 0.0894841775 * x - 1.291485548 * y, 3)
        func encode(_ value: Double) -> Double {
            let v = min(max(value, 0), 1)
            return v <= 0.0031308 ? 12.92 * v : 1.055 * pow(v, 1 / 2.4) - 0.055
        }
        return NSColor(
            srgbRed: encode(4.0767416621 * long - 3.3077115913 * medium + 0.2309699292 * short),
            green: encode(-1.2684380046 * long + 2.6097574011 * medium - 0.3413193965 * short),
            blue: encode(-0.0041960863 * long - 0.7034186147 * medium + 1.707614701 * short), alpha: a)
    }
}

extension NSColor {
    static func pair(_ light: OKLCH, _ dark: OKLCH) -> NSColor {
        let (day, night) = (light.nsColor, dark.nsColor)
        return NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day }
    }
    convenience init?(hex: String) {
        guard let value = Int(hex.drop { $0 == "#" }, radix: 16) else { return nil }
        self.init(srgbRed: CGFloat(value >> 16 & 255) / 255, green: CGFloat(value >> 8 & 255) / 255, blue: CGFloat(value & 255) / 255, alpha: 1)
    }
}

/// Le jaune postal est réservé à mes messages, au non-lu et à l'envoi. Le bleu nuit porte le reste.
enum Theme {
    enum Ink {
        static let mine = NSColor.pair(.init(0.26, 0.05, 75), .init(0.98, 0.02, 95))
        static let bubble = NSColor.pair(.init(0.24, 0.045, 265), .init(0.95, 0.01, 260))
        static let muted = NSColor.pair(.init(0.49, 0.032, 262), .init(0.73, 0.025, 262))
        static let link = NSColor.pair(.init(0.42, 0.14, 262), .init(0.83, 0.065, 262))
    }
    static func color(_ light: OKLCH, _ dark: OKLCH) -> Color { Color(nsColor: .pair(light, dark)) }

    static let background = color(.init(0.995, 0.002, 255), .init(0.21, 0.025, 264))
    static let foreground = Color(nsColor: Ink.bubble)
    static let muted = Color(nsColor: Ink.muted)
    static let fill = color(.init(0.96, 0.01, 260), .init(0.27, 0.026, 264))
    static let accent = color(.init(0.948, 0.017, 262), .init(0.31, 0.035, 264))
    static let selection = color(.init(0.915, 0.035, 262), .init(0.33, 0.05, 264))
    static let secondary = color(.init(0.95, 0.014, 262), .init(0.3, 0.03, 264))
    static let border = color(.init(0.905, 0.014, 262), .init(0.33, 0.028, 264))
    static let primary = color(.init(0.36, 0.12, 264), .init(0.83, 0.065, 262))
    static let onPrimary = color(.init(0.99, 0.004, 255), .init(0.22, 0.05, 266))
    static let destructive = color(.init(0.53, 0.2, 25), .init(0.72, 0.17, 24))
    static let star = color(.init(0.55, 0.125, 65), .init(0.82, 0.15, 85))

    static let chat = color(.init(0.935, 0.02, 258), .init(0.18, 0.026, 264))
    static let lining = color(.init(0.8, 0.055, 260, 0.42), .init(0.36, 0.045, 264, 0.42))
    static let bubble = color(.init(1, 0, 0), .init(0.29, 0.03, 264))
    static let mine = color(.init(0.91, 0.125, 95), .init(0.43, 0.08, 90))
    static let onMine = Color(nsColor: Ink.mine)
    static let mineMuted = color(.init(0.44, 0.06, 80), .init(0.87, 0.04, 92))
    static let signal = color(.init(0.86, 0.17, 92), .init(0.86, 0.15, 92))
    static let onSignal = color(.init(0.27, 0.07, 266), .init(0.25, 0.06, 266))
    static let shadow = color(.init(0.3, 0.06, 264, 0.13), .init(0, 0, 0, 0.35))

    /// La barre latérale reste sombre dans les deux apparences, mais pas du même bleu : ses couleurs suivent celle de la fenêtre.
    struct Side {
        let background, text, accent, lining: Color
        static func of(_ scheme: ColorScheme) -> Side { scheme == .dark ? night : day }
        private static func fixed(_ l: Double, _ c: Double, _ h: Double) -> Color { Color(nsColor: OKLCH(l, c, h).nsColor) }
        private static let day = Side(background: fixed(0.29, 0.085, 266), text: fixed(0.9, 0.025, 262), accent: fixed(0.4, 0.1, 266), lining: fixed(0.36, 0.09, 266))
        private static let night = Side(background: fixed(0.17, 0.03, 264), text: fixed(0.84, 0.02, 262), accent: fixed(0.28, 0.045, 264), lining: fixed(0.21, 0.032, 264))
    }

    /// Chaque personne garde sa teinte : fond de pastille et nom dans les groupes.
    static func tint(_ hue: Double) -> Color { color(.init(0.87, 0.075, hue), .init(0.4, 0.075, hue)) }
    static func onTint(_ hue: Double) -> Color { color(.init(0.36, 0.1, hue), .init(0.92, 0.05, hue)) }
    static func name(_ hue: Double) -> Color { color(.init(0.46, 0.12, hue), .init(0.82, 0.09, hue)) }
}

/// Wix Madefor, livrée avec l'app sous licence libre OFL.
enum Typeface {
    static let bundle = Bundle.main.url(forResource: "Pli_Pli", withExtension: "bundle").flatMap(Bundle.init(url:)) ?? .module

    static func register() {
        let folder = bundle.url(forResource: "Fonts", withExtension: nil)!
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "ttf" { CTFontManagerRegisterFontsForURL(file as CFURL, .process, nil) }
    }

    private static let weightAxis = 0x7767_6874 // « wght »
    static func font(_ size: CGFloat, _ weight: CGFloat = 400, display: Bool = false, italic: Bool = false) -> NSFont {
        let name = display ? "WixMadeforDisplay-Regular" : italic ? "WixMadeforText-Italic" : "WixMadeforText-Regular"
        let descriptor = NSFontDescriptor(fontAttributes: [.name: name, .variation: [weightAxis: weight]])
        return NSFont(descriptor: descriptor, size: size) ?? .systemFont(ofSize: size)
    }
}

extension Font {
    static func pli(_ size: CGFloat, _ weight: CGFloat = 400) -> Font { Font(Typeface.font(size, weight)) }
    static func pliDisplay(_ size: CGFloat, _ weight: CGFloat = 800) -> Font { Font(Typeface.font(size, weight, display: true)) }
}

extension View {
    func bubbleShadow() -> some View { shadow(color: Theme.shadow, radius: 1.5, y: 1) }
    /// Une pastille d'information posée sur la discussion.
    func chip() -> some View {
        padding(.horizontal, 10).padding(.vertical, 4).background(Theme.bubble, in: .capsule).bubbleShadow()
    }
}
