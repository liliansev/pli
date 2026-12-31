import AppKit
import PliKit
import SwiftUI

/// Ce qu'on voit derrière les messages.
enum Motif: String, CaseIterable, Identifiable {
    case folds, varied, plain, cross, waves, rings, chevrons, dashes, scales, dots, mail, leaves, photo
    var id: String { rawValue }
    var title: String {
        switch self {
        case .folds: "Plis"
        case .varied: "Varié"
        case .plain: "Uni"
        case .cross: "Croisillons"
        case .waves: "Vagues"
        case .rings: "Anneaux"
        case .chevrons: "Chevrons"
        case .dashes: "Tirets"
        case .scales: "Écailles"
        case .dots: "Pois"
        case .mail: "Courrier"
        case .leaves: "Feuilles"
        case .photo: "Ma photo"
        }
    }
    /// Un dessin ou une photo qu'on a voulu voir partout.
    /// Ceux que « Varié » distribue. Leur nombre et leur ordre ne changent pas : chacun garde le sien.
    static let shared: [Motif] = [.cross, .waves, .rings, .chevrons, .dashes, .scales]
    static func of(_ seed: String) -> Motif { shared[Int(stableHash(seed) % UInt32(shared.count))] }
}

/// La couleur du fond. En sombre, elle n'est qu'un reflet sur l'anthracite.
enum Paper: String, CaseIterable, Identifiable {
    case theme, sky, mint, lime, sand, peach, rose, lilac, gray
    var id: String { rawValue }
    var title: String {
        switch self {
        case .theme: "Celle du thème"
        case .sky: "Ciel"
        case .mint: "Menthe"
        case .lime: "Tilleul"
        case .sand: "Sable"
        case .peach: "Pêche"
        case .rose: "Rose"
        case .lilac: "Lilas"
        case .gray: "Gris"
        }
    }
    private var hue: Double? {
        switch self {
        case .theme, .gray: nil
        case .sky: 228
        case .mint: 168
        case .lime: 122
        case .sand: 86
        case .peach: 52
        case .rose: 8
        case .lilac: 304
        }
    }
    @MainActor func ground(_ palette: Palette) -> Ground {
        if self == .theme { return Ground(chat: palette.chat, lining: palette.lining) }
        let (h, c) = (hue ?? 0, hue == nil ? 0.0 : 1)
        return Ground(chat: Theme.color(.init(0.94, 0.026 * c, h), .init(0.2, 0.014 * c, h)), lining: Theme.color(.init(0.78, 0.065 * c, h, 0.42), .init(0.36, 0.022 * c, h, 0.34)))
    }
    /// La pastille du réglage, plus franche que le fond lui-même.
    @MainActor func swatch(_ theme: ThemeChoice) -> Color {
        let h = self == .theme ? theme.hue : hue ?? 0
        return Theme.color(.init(0.85, self == .gray ? 0 : 0.085, h), .init(0.52, self == .gray ? 0 : 0.075, h))
    }
}

struct Ground { let chat, lining: Color }

/// La photo de fond ne quitte pas ce Mac : une copie allégée, rangée avec les réglages de l'app.
@MainActor enum BackdropPhoto {
    private static let place = URL.applicationSupportDirectory.appending(path: "Fond.jpg")

    static func load() -> NSImage? { NSImage(contentsOf: place) }
    static func remove() { try? FileManager.default.removeItem(at: place) }
    /// `nil` : ce n'est pas une image, ou le disque est plein.
    static func keep(_ url: URL) async -> (image: NSImage, average: [Double])? {
        let place = place
        let kept = await Task.detached(priority: .userInitiated) { () -> Wallpaper? in
            let open = url.startAccessingSecurityScopedResource()
            defer { if open { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url), let photo = Wallpaper(data) else { return nil }
            try? FileManager.default.createDirectory(at: place.deletingLastPathComponent(), withIntermediateDirectories: true)
            do { try photo.jpeg.write(to: place, options: .atomic); return photo } catch { return nil }
        }.value
        guard let kept, let image = NSImage(data: kept.jpeg) else { return nil }
        return (image, kept.average)
    }
}

/// Le fond des discussions et du Dashboard, tel que réglé dans Apparence.
struct Backdrop: View {
    var seed: String
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        let look = Look.shared, motif = look.motif(for: scheme)
        ZStack {
            Theme.chat
            if motif == .photo, let photo = look.photo {
                Photo(image: photo)
                if look.softensPhoto { Self.veil(scheme) }
            } else if motif == .folds {
                PaperFolds()
            } else if motif != .varied {
                Lining(motif: motif)
            } else if look.density != .zen {
                // En Zen, le fond se tait, sauf si on a choisi un motif.
                Lining(motif: .of(seed))
            }
        }
    }
    /// Le même fond d'un bord à l'autre de la fenêtre : chaque colonne en montre son morceau, et les motifs se suivent.
    struct Shared: View {
        var seed = "pli"
        /// Sur une photo, une brume en haut : le titre et le bonjour du Dashboard se lisent quelle que soit l'image.
        var isMisty = false
        @Environment(AppModel.self) private var app
        var body: some View {
            GeometryReader { area in
                let place = area.frame(in: .global), whole = app.windowSize
                Backdrop(seed: seed).frame(width: max(whole.width, place.maxX), height: max(whole.height, place.maxY)).overlay(alignment: .top) { if isMisty, Look.shared.showsPhoto { mist } }
                    .offset(x: -place.minX, y: -place.minY)
            }.clipped().ignoresSafeArea()
        }
        private var mist: some View {
            LinearGradient(stops: [.init(color: Theme.chat.opacity(0.6), location: 0), .init(color: Theme.chat.opacity(0.6), location: 0.6), .init(color: Theme.chat.opacity(0), location: 1)], startPoint: .top, endPoint: .bottom).frame(height: 210)
        }
    }
    static func veil(_ scheme: ColorScheme) -> Color { scheme == .dark ? .black.opacity(0.5) : .white.opacity(0.35) }

    struct Photo: View {
        let image: NSImage
        var body: some View {
            Color.clear.overlay { Image(nsImage: image).resizable().interpolation(.high).scaledToFill() }.clipped().allowsHitTesting(false).accessibilityHidden(true)
        }
    }
}
