import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Prépare une image reçue pour tenir dans un avatar : carrée, petite, sans rien d'autre que ses points.
enum Portrait {
    /// Le plus grand avatar fait 72 points : cette taille reste nette sur un écran Retina.
    static let side = 144
    private static let kinds = Set([UTType.png, .jpeg, .gif, .webP, .ico, .heic, .bmp].map(\.identifier))

    /// La plus grande image du fichier. Une image démesurée est refusée avant d'être dépliée en mémoire.
    private static func open(_ data: Data, atLeast smallest: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let kind = CGImageSourceGetType(source) as String?, kinds.contains(kind) else { return nil }
        let sizes = (0..<min(CGImageSourceGetCount(source), 24)).map { index -> Int in
            let facts = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let (width, height) = (facts?[kCGImagePropertyPixelWidth] as? Int ?? 0, facts?[kCGImagePropertyPixelHeight] as? Int ?? 0)
            return max(width, height) > 4096 ? 0 : min(width, height)
        }
        guard let best = sizes.indices.max(by: { sizes[$0] < sizes[$1] }), sizes[best] >= smallest else { return nil }
        let options = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: 512] as CFDictionary
        return CGImageSourceCreateThumbnailAtIndex(source, best, options)
    }
    private static func canvas(_ draw: (CGContext, CGRect) -> Void) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        draw(context, CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage()
    }
    /// Où poser l'image pour qu'elle couvre le carré, ou pour qu'elle y tienne en entier.
    private static func place(_ image: CGImage, in box: CGRect, covers: Bool) -> CGRect {
        let (width, height) = (CGFloat(image.width), CGFloat(image.height))
        let scale = covers ? max(box.width / width, box.height / height) : min(box.width / width, box.height / height)
        return CGRect(x: box.midX - width * scale / 2, y: box.midY - height * scale / 2, width: width * scale, height: height * scale)
    }

    /// Un logo. Découpé sur du vide, il lui faut un fond et une marge ; déjà posé sur le sien, il remplit tout.
    static func logo(_ data: Data) -> Drawn? {
        guard let image = open(data, atLeast: 32), let look = Look(image) else { return nil }
        // Trop allongé pour un carré : ce n'est pas une icône.
        guard max(image.width, image.height) <= 2 * min(image.width, image.height) else { return nil }
        // Une petite icône reste petite, au milieu du carré : agrandie, elle serait floue.
        let sharp = CGFloat(min(image.width, image.height)) * 2.25 / CGFloat(side)
        let isSmall = sharp < 1
        let drawn = canvas { context, box in
            let back = (isSmall && look.isTile ? nil : look.edge) ?? (look.isPale ? (0.13, 0.13, 0.13) : (1, 1, 1))
            context.setFillColor(red: back.red, green: back.green, blue: back.blue, alpha: 1)
            context.fill(box)
            // L'avatar est rond : le dessin s'arrête avant le bord du cercle, coins compris.
            let round = 0.46 / max(look.reach, 0.01)
            let share = isSmall ? min(sharp, 0.7, round) : look.edge == nil ? min(0.7, round) : look.isTile ? look.share : min(1, round)
            context.draw(image, in: place(image, in: box.insetBy(dx: box.width * (1 - share) / 2, dy: box.height * (1 - share) / 2), covers: look.edge != nil && !isSmall))
        }
        return drawn.map { Drawn(image: $0, sharpness: min(sharp, 1)) }
    }
    /// `sharpness` vaut 1 quand l'icône reçue était assez grande pour rester nette.
    struct Drawn { var image: CGImage; var sharpness: CGFloat }

    /// Ce qu'il faut savoir d'un logo avant de le poser dans son carré.
    private struct Look {
        typealias Shade = (red: CGFloat, green: CGFloat, blue: CGFloat)
        /// La couleur de ses bords, quand il a déjà son propre fond. Des coins arrondis ne comptent pas.
        var edge: Shade?
        /// La part du carré à lui donner quand il est plein jusqu'aux bords.
        var share: CGFloat = 1
        /// Du centre à son point le plus éloigné, en parts de son côté : 0,5 pour un cercle, 0,71 pour un carré.
        var reach: CGFloat = 0
        /// Une couleur pleine jusqu'aux bords : le réduire laisserait un cadre autour.
        var isTile = false
        /// Dessiné en clair : il disparaîtrait sur du blanc.
        var isPale = false

        private static let side = 48
        init?(_ image: CGImage) {
            let side = Self.side
            var points = [UInt8](repeating: 0, count: side * side * 4)
            let drawn = points.withUnsafeMutableBytes { bytes -> Bool in
                guard let space = CGColorSpace(name: CGColorSpace.sRGB),
                      let context = CGContext(data: bytes.baseAddress, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return false }
                context.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
                return true
            }
            guard drawn else { return nil }
            func point(_ x: Int, _ y: Int) -> [CGFloat] { (0..<4).map { CGFloat(points[(y * side + x) * 4 + $0]) / 255 } }
            let (width, height) = (CGFloat(image.width), CGFloat(image.height))
            /// `unit` : le côté qui servira de mesure, le grand s'il doit tenir en entier, le petit s'il couvre tout.
            func far(_ x: Int, _ y: Int, _ unit: CGFloat) -> CGFloat {
                let half = CGFloat(side) / 2
                return hypot((abs(CGFloat(x) + 0.5 - half) + 0.5) * width / unit, (abs(CGFloat(y) + 0.5 - half) + 0.5) * height / unit) / CGFloat(side)
            }
            var (light, weight): (CGFloat, CGFloat) = (0, 0)
            for y in 0..<side { for x in 0..<side {
                let dot = point(x, y)
                light += 0.2126 * dot[0] + 0.7152 * dot[1] + 0.0722 * dot[2]
                weight += dot[3]
                if dot[3] > 0.3 { reach = max(reach, far(x, y, max(width, height))) }
            } }
            // Rien de dessiné.
            guard weight > CGFloat(side * side) * 0.02 else { return nil }
            isPale = light / weight > 0.86

            /// Le milieu de chaque côté, sur le tiers de sa longueur, à `depth` points du bord.
            func ring(_ depth: Int) -> [[CGFloat]] {
                (side / 3..<side - side / 3).flatMap { [point($0, depth), point($0, side - 1 - depth), point(depth, $0), point(side - 1 - depth, $0)] }
            }
            func mean(_ dots: [[CGFloat]]) -> Shade { func of(_ channel: Int) -> CGFloat { dots.reduce(0) { $0 + $1[channel] } / CGFloat(dots.count) }; return (of(0), of(1), of(2)) }
            func gap(_ dot: [CGFloat], _ shade: Shade) -> CGFloat { max(abs(dot[0] - shade.red), abs(dot[1] - shade.green), abs(dot[2] - shade.blue)) }
            let border = ring(2)
            guard border.allSatisfy({ $0[3] > 0.95 }) else { return }
            let shade = mean(border)
            edge = shade
            isTile = true
            // Des bords de plusieurs couleurs : une image pleine, à laisser telle quelle.
            guard border.allSatisfy({ gap($0, shade) < 0.08 }) else { return }
            // Un filet tout autour, que l'avatar a déjà : on le laisse dépasser.
            let outside = mean(ring(0))
            if gap([outside.red, outside.green, outside.blue], shade) > 0.12 { share = 1.08; return }
            // Le dessin posé sur ce fond. Ses parties vides en prendront la couleur : elles ne comptent pas.
            func isDrawn(_ dot: [CGFloat]) -> Bool { gap(dot, (shade.red * dot[3], shade.green * dot[3], shade.blue * dot[3])) > 0.2 * dot[3] }
            var (low, high, count, most): (Int, Int, Int, CGFloat) = (side, 0, 0, 0)
            for y in 1..<side - 1 { for x in 1..<side - 1 where point(x, y)[3] > 0.3 && isDrawn(point(x, y)) {
                (low, high, count, most) = (min(low, x, y), max(high, x, y), count + 1, max(most, far(x, y, min(width, height))))
            } }
            guard count > 0 else { return }
            isTile = CGFloat(count) > 0.8 * pow(CGFloat(high - low + 1), 2)
            if !isTile { reach = most }
        }
    }

    /// Le fichier gardé sur ce Mac : redessiné, il ne contient plus rien de ce que le site y avait mis.
    static func file(_ image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let out = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(out, image, nil)
        return CGImageDestinationFinalize(out) ? data as Data : nil
    }
    static func read(_ data: Data) -> CGImage? {
        CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary) }
    }
}
