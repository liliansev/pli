import AppKit
import Observation
import SwiftUI

/// Ce que chacun règle à son goût : le thème, le fond, la liste des discussions et la taille du texte.
/// Une vue qui lit une de ces valeurs, même à travers `Theme`, se redessine quand elle change.
@MainActor @Observable final class Look {
    static let shared = Look()

    var theme: ThemeChoice { didSet { save(theme.rawValue, "theme"); palette = theme.palette(isFirm); paint() } }
    var motif: Motif { didSet { if motif == .photo { loadPhoto() }; save(motif.rawValue, "motif"); paint() } }
    var paper: Paper { didSet { save(paper.rawValue, "paper"); paint() } }
    /// Une photo contrastée se calme sous un voile : les bulles restent devant.
    var softensPhoto: Bool { didSet { save(softensPhoto, "softensPhoto"); paint() } }
    /// `nil` tant qu'elle n'a pas servi, ou s'il n'y en a pas.
    private(set) var photo: NSImage?
    var showsPhoto: Bool { motif == .photo && photo != nil }
    @ObservationIgnored private var photoColor: [Double]
    var density: Density { didSet { save(density.rawValue, "density") } }
    var textSize: Double { didSet { save(textSize, "textSize") } }
    /// En sombre, les e-mails mis en page prennent les couleurs de la discussion.
    var darkensMail: Bool { didSet { save(darkensMail, "darkensMail") } }
    private(set) var palette: Palette
    /// Le fond des discussions et son motif.
    private(set) var ground: Ground
    private func paint() { ground = Self.ground(palette, paper, motif == .photo ? photoColor : nil, softensPhoto) }
    /// Sous une photo, sa couleur moyenne : on ne la voit que là où la photo ne passe pas.
    private static func ground(_ palette: Palette, _ paper: Paper, _ photo: [Double]?, _ soft: Bool) -> Ground {
        let plain = paper.ground(palette)
        guard let photo, photo.count == 3 else { return plain }
        func mix(_ to: Double, _ part: Double) -> NSColor { let c = photo.map { $0 + (to - $0) * (soft ? part : 0) }; return NSColor(srgbRed: c[0], green: c[1], blue: c[2], alpha: 1) }
        let (day, night) = (mix(1, 0.35), mix(0, 0.5))
        return Ground(chat: Color(nsColor: NSColor(name: nil) { $0.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? night : day }), lining: plain.lining)
    }

    /// Le Mac demande d'augmenter le contraste. Une couleur ne peut pas le savoir seule : macOS lui passe l'apparence ordinaire.
    var isFirm = NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast {
        didSet { if isFirm != oldValue { palette = theme.palette(isFirm); paint() } }
    }
    /// Il demande de réduire la transparence.
    var isOpaque = NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency

    /// Relue au premier besoin : au lancement si elle sert, sinon à l'ouverture des réglages.
    func loadPhoto() { if photo == nil { photo = BackdropPhoto.load() } }
    /// `false` : ce fichier n'est pas une image.
    func usePhoto(_ url: URL) async -> Bool {
        guard let kept = await BackdropPhoto.keep(url) else { return false }
        (photo, photoColor) = (kept.image, kept.average)
        save(photoColor, "photoColor")
        motif = .photo
        return true
    }
    func removePhoto() {
        motif = .varied
        photo = nil
        BackdropPhoto.remove()
    }

    /// Les lignes de la liste suivent la taille du texte, sans jamais devenir énormes.
    var scale: Double { min(max(textSize / 14, 0.9), 1.16) }

    static let sizes: [(name: String, value: Double)] = [("Petite", 12.5), ("Normale", 14), ("Grande", 16), ("Très grande", 18.5)]
    /// La taille voisine, plus grande ou plus petite.
    func step(_ by: Int) {
        let now = Self.sizes.firstIndex { $0.value == textSize } ?? 1
        textSize = Self.sizes[min(max(now + by, 0), Self.sizes.count - 1)].value
    }

    /// La photo choisie reste sur le Mac : la reprendre dans Apparence la retrouve.
    func reset() { (theme, motif, paper, softensPhoto, density, textSize, darkensMail) = (.postal, .varied, .theme, true, .comfort, 14, true) }

    @ObservationIgnored private let defaults = UserDefaults.standard
    private func save(_ value: Any, _ key: String) { defaults.set(value, forKey: key) }

    private init() {
        let theme = ThemeChoice(rawValue: defaults.string(forKey: "theme") ?? "") ?? .postal
        let size = defaults.double(forKey: "textSize")
        let paper = Paper(rawValue: defaults.string(forKey: "paper") ?? "") ?? .theme
        let soft = defaults.object(forKey: "softensPhoto") as? Bool ?? true
        let color = defaults.array(forKey: "photoColor") as? [Double] ?? []
        var motif = Motif(rawValue: defaults.string(forKey: "motif") ?? "") ?? .varied
        let photo = motif == .photo ? BackdropPhoto.load() : nil
        if motif == .photo, photo == nil { motif = .varied }
        let palette = theme.palette(NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast)
        (self.theme, self.palette) = (theme, palette)
        (self.motif, self.paper, self.photo, softensPhoto, photoColor) = (motif, paper, photo, soft, color)
        ground = Self.ground(palette, paper, motif == .photo ? color : nil, soft)
        darkensMail = defaults.object(forKey: "darkensMail") as? Bool ?? true
        density = Density(rawValue: defaults.string(forKey: "density") ?? "") ?? .comfort
        textSize = Self.sizes.map(\.value).min { abs($0 - size) < abs($1 - size) }.flatMap { size > 0 ? $0 : nil } ?? 14
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.accessibilityDisplayOptionsDidChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { (Look.shared.isFirm, Look.shared.isOpaque) = (NSWorkspace.shared.accessibilityDisplayShouldIncreaseContrast, NSWorkspace.shared.accessibilityDisplayShouldReduceTransparency) }
        }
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
        case .compact: "Plus de discussions à l’écran"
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
    var hue: Double { switch self { case .postal: 264; case .sapin: 168; case .figue: 332 } }
    @MainActor var palette: Palette { palette(Look.shared.isFirm) }
    @MainActor func palette(_ firm: Bool) -> Palette {
        let all = firm ? Self.firm : Self.plain
        return switch self {
        case .postal: all.postal
        case .sapin: all.sapin
        case .figue: all.figue
        }
    }
    @MainActor private static let plain = all(false)
    @MainActor private static let firm = all(true)
    private static func all(_ firm: Bool) -> (postal: Palette, sapin: Palette, figue: Palette) { (
        postal: Palette(hue: Self.postal.hue, firm: firm, ink: 0.12, side: 0.085, night: 0.002, mine: (.init(0.91, 0.125, 95), .init(0.875, 0.12, 92)), signal: (.init(0.86, 0.17, 92), .init(0.86, 0.15, 92)), warm: 80),
        sapin: Palette(hue: Self.sapin.hue, firm: firm, ink: 0.075, side: 0.05, night: 0.006, mine: (.init(0.91, 0.105, 122), .init(0.86, 0.1, 124)), signal: (.init(0.87, 0.175, 122), .init(0.86, 0.16, 122)), warm: 128),
        figue: Palette(hue: Self.figue.hue, firm: firm, ink: 0.115, side: 0.075, night: 0.006, mine: (.init(0.895, 0.075, 62), .init(0.84, 0.085, 60)), signal: (.init(0.83, 0.125, 62), .init(0.83, 0.12, 62)), warm: 50)) }
}

/// Toutes les couleurs d'un thème, en clair et en sombre, à partir d'une teinte de fond et de la couleur de mes messages.
struct Palette {
    let background, foreground, muted, fill, accent, selection, secondary, border, primary, onPrimary: Color
    let chat, lining, bubble, mine, onMine, mineMuted, signal, signalEdge, onSignal, shadow: Color
    /// La couleur du thème, franche : ce que j'ai traité, sur les graphiques.
    let vivid, vividText: Color
    let day, night: Theme.Side
    let mineInk, bubbleInk, mutedInk, linkInk: NSColor
    /// Encre foncée posée sur du blanc, même en sombre : le bas d'un e-mail, un message bref.
    let ink, deep: Color

    /// De nuit, le fond est un anthracite presque sans teinte (`n`), et mes messages gardent un papier clair écrit à l'encre foncée :
    /// un jaune assombri vire au kaki.
    /// `strong` : les mêmes, quand le Mac demande d'augmenter le contraste.
    init(hue h: Double, firm: Bool, ink c: Double, side s: Double, night n: Double, mine: (OKLCH, OKLCH), signal: (OKLCH, OKLCH), warm: Double) {
        func shade(_ light: OKLCH, _ dark: OKLCH, strong: (OKLCH, OKLCH)) -> NSColor { firm ? .pair(strong.0, strong.1) : .pair(light, dark) }
        func pair(_ light: OKLCH, _ dark: OKLCH) -> Color { Color(nsColor: .pair(light, dark)) }
        func pair(_ light: OKLCH, _ dark: OKLCH, strong: (OKLCH, OKLCH)) -> Color { Color(nsColor: shade(light, dark, strong: strong)) }
        func fixed(_ l: Double, _ c: Double) -> Color { Color(nsColor: OKLCH(l, c, h).nsColor) }
        mineInk = OKLCH(0.26, 0.05, warm - 5).nsColor
        bubbleInk = .pair(.init(0.24, 0.045, h), .init(0.95, n, h))
        mutedInk = shade(.init(0.49, 0.032, h), .init(0.735, n, h), strong: (.init(0.37, 0.04, h), .init(0.87, n, h)))
        linkInk = .pair(.init(0.42, c + 0.02, h - 2), .init(0.8, 0.09, h - 2))
        (foreground, muted, onMine) = (Color(nsColor: bubbleInk), Color(nsColor: mutedInk), Color(nsColor: mineInk))

        background = pair(.init(0.995, 0.002, h), .init(0.225, n, h))
        fill = pair(.init(0.96, 0.01, h), .init(0.275, n, h), strong: (.init(0.915, 0.02, h), .init(0.35, n, h)))
        accent = pair(.init(0.948, 0.017, h), .init(1, 0, 0, 0.1)) // Un voile : il ressort sur la page comme sur une bulle.
        selection = pair(.init(0.915, 0.035, h), .init(0.335, n, h), strong: (.init(0.82, 0.07, h), .init(0.45, n, h)))
        secondary = pair(.init(0.95, 0.014, h), .init(0.3, n, h))
        border = pair(.init(0.905, 0.014, h), .init(0.31, n, h), strong: (.init(0.58, 0.03, h), .init(0.62, n, h)))
        primary = pair(.init(0.36, c, h), .init(0.86, 0.035, h))
        onPrimary = pair(.init(0.99, 0.004, h), .init(0.22, 0.01, h))

        vivid = pair(.init(0.55, 0.16, h), .init(0.73, 0.13, h))
        vividText = pair(.init(0.47, 0.15, h), .init(0.76, 0.13, h))

        chat = pair(.init(0.935, 0.02, h - 4), .init(0.195, n, h))
        lining = pair(.init(0.8, 0.055, h - 4, 0.42), .init(0.34, n, h, 0.32))
        bubble = pair(.init(1, 0, 0), .init(0.3, n, h))
        self.mine = pair(mine.0, mine.1)
        mineMuted = Color(nsColor: OKLCH(0.44, 0.06, warm).nsColor)
        self.signal = pair(signal.0, signal.1)
        signalEdge = pair(.init(0.55, 0.11, signal.0.h - 12), .init(0, 0, 0, 0))
        onSignal = pair(.init(0.27, 0.07, h), .init(0.24, 0.03, h))
        shadow = pair(.init(0.3, 0.06, h, 0.13), .init(0, 0, 0, 0.35))
        day = Theme.Side(background: fixed(0.29, s), text: fixed(0.9, 0.025), accent: fixed(0.4, s + 0.015), lining: fixed(0.36, s + 0.005))
        night = Theme.Side(background: fixed(0.18, n), text: fixed(0.84, n), accent: fixed(0.29, n), lining: fixed(0.225, n))
        (ink, deep) = (fixed(0.36, c), pair(.init(0.29, s, h), .init(0.36, n, h)))
    }
}
