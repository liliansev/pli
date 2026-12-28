import AppKit
import os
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

/// Les couleurs du thème choisi. Celle de mes messages est réservée à mes messages, au non-lu et à l'envoi ; l'autre porte le reste.
@MainActor enum Theme {
    private static var now: Palette { Look.shared.palette }

    enum Ink {
        @MainActor static var mine: NSColor { now.mineInk }
        @MainActor static var bubble: NSColor { now.bubbleInk }
        @MainActor static var muted: NSColor { now.mutedInk }
        @MainActor static var link: NSColor { now.linkInk }
    }
    static func color(_ light: OKLCH, _ dark: OKLCH) -> Color { Color(nsColor: .pair(light, dark)) }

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
    static var vivid: Color { now.vivid }
    /// La même, assez foncée pour un mot.
    static var vividText: Color { now.vividText }

    static var chat: Color { Look.shared.ground.chat }
    static var lining: Color { Look.shared.ground.lining }
    static var bubble: Color { now.bubble }
    static var mine: Color { now.mine }
    static var onMine: Color { now.onMine }
    static var mineMuted: Color { now.mineMuted }
    static var signal: Color { now.signal }
    static var onSignal: Color { now.onSignal }
    /// Sur un fond clair, une bille de cette couleur se perd : un filet plus foncé la tient.
    static var signalEdge: Color { now.signalEdge }
    static var shadow: Color { now.shadow }
    static var ink: Color { now.ink }
    static var deep: Color { now.deep }

    /// Ce qu'on ne peut pas encore faire : la même pâleur partout.
    static let off = 0.5

    // Un danger ou une étoile se reconnaissent d'un thème à l'autre.
    static let destructive = color(.init(0.53, 0.2, 25), .init(0.735, 0.165, 24))
    static let star = color(.init(0.55, 0.125, 65), .init(0.82, 0.15, 85))
    /// Ce qui arrive, dans un dessin. Il se distingue de `vivid` dans les trois thèmes, daltonisme compris.
    static let incoming = color(.init(0.65, 0.17, 47), .init(0.72, 0.17, 50))

    /// La barre latérale reste sombre dans les deux apparences, mais pas de la même encre : ses couleurs suivent celle de la fenêtre.
    struct Side {
        let background, text, accent, lining: Color
        @MainActor static func of(_ scheme: ColorScheme) -> Side { scheme == .dark ? now.night : now.day }
    }

    /// Une couleur refaite n'est jamais égale à la précédente : SwiftUI redessinerait la pastille pour rien.
    private static var hues: [[Double]: Color] = [:]
    private static func kept(_ use: Double, _ hue: Double, _ make: () -> Color) -> Color {
        if let known = hues[[use, hue]] { return known }
        let made = make()
        hues[[use, hue]] = made
        return made
    }
    /// Chaque personne garde sa teinte : fond de pastille et nom dans les groupes.
    static func tint(_ hue: Double) -> Color { kept(0, hue) { color(.init(0.87, 0.075, hue), .init(0.78, 0.085, hue)) } }
    static func onTint(_ hue: Double) -> Color { kept(1, hue) { color(.init(0.36, 0.1, hue), .init(0.27, 0.07, hue)) } }
    /// Le titre d'un sujet : en sombre, une encre teintée plutôt qu'un aplat clair.
    static func band(_ hue: Double) -> Color { kept(2, hue) { color(.init(0.87, 0.075, hue), .init(0.37, 0.055, hue)) } }
    static func onBand(_ hue: Double) -> Color { kept(3, hue) { color(.init(0.36, 0.1, hue), .init(0.88, 0.08, hue)) } }
    static func name(_ hue: Double) -> Color { kept(4, hue) { color(.init(0.46, 0.12, hue), .init(0.82, 0.09, hue)) } }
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
    private struct Cut: Hashable { var size, weight: CGFloat; var display, italic: Bool }
    /// Fabriquer une graisse coûte cher, et chaque texte de l'écran en demande une.
    private static let cuts = OSAllocatedUnfairLock(uncheckedState: [Cut: NSFont]())
    static func font(_ size: CGFloat, _ weight: CGFloat = 400, display: Bool = false, italic: Bool = false) -> NSFont {
        let cut = Cut(size: size, weight: weight, display: display, italic: italic)
        if let known = cuts.withLockUnchecked({ $0[cut] }) { return known }
        let made = make(size, weight, display: display, italic: italic)
        cuts.withLockUnchecked { $0[cut] = made }
        return made
    }
    private static func make(_ size: CGFloat, _ weight: CGFloat, display: Bool, italic: Bool) -> NSFont {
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
    /// Mes messages sont écrits sur un papier clair, même de nuit : ce qu'ils contiennent prend les couleurs du jour.
    func onPaper(_ mine: Bool = true) -> some View { transformEnvironment(\.colorScheme) { if mine { $0 = .light } } }
    /// Une pastille d'information posée sur la discussion.
    func chip() -> some View {
        padding(.horizontal, 10).padding(.vertical, 4).background(Theme.bubble, in: .capsule).bubbleShadow()
    }
}
