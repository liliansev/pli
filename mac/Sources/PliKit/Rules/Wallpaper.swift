import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Une photo choisie comme fond : redressée, à une taille raisonnable, sans le lieu ni la date de prise de vue.
public struct Wallpaper: Sendable {
    public static let longest = 2560
    public let jpeg: Data
    /// Rouge, vert, bleu, de 0 à 1 : la couleur moyenne, là où la photo ne peut pas être dessinée.
    public let average: [Double]

    /// `nil` : ce fichier n'est pas une image.
    public init?(_ file: Data) {
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true, kCGImageSourceThumbnailMaxPixelSize: Self.longest]
        guard let source = CGImageSourceCreateWithData(file as CFData, nil), let read = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let image = [.none, .noneSkipFirst, .noneSkipLast].contains(read.alphaInfo) ? read : Self.onWhite(read, read.width, read.height),
              let average = Self.average(image) else { return nil }
        let out = NSMutableData()
        guard let target = CGImageDestinationCreateWithData(out, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(target, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(target) else { return nil }
        (jpeg, self.average) = (out as Data, average)
    }

    private static func average(_ image: CGImage) -> [Double]? {
        guard let point = onWhite(image, 1, 1), let data = point.dataProvider?.data as Data?, data.count >= 3 else { return nil }
        return data.prefix(3).map { Double($0) / 255 }
    }
    /// Une image transparente se pose sur du blanc, comme dans une page.
    private static func onWhite(_ image: CGImage, _ width: Int, _ height: Int) -> CGImage? {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        let all = CGRect(x: 0, y: 0, width: width, height: height)
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(all)
        context.interpolationQuality = .high
        context.draw(image, in: all)
        return context.makeImage()
    }
}
