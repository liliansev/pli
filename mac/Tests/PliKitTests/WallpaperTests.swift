import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import PliKit

@Suite struct WallpaperTests {
    /// Une image d'une seule couleur, avec son sens de prise de vue et un lieu.
    private func picture(_ width: Int, _ height: Int, _ color: CGColor?, type: UTType = .jpeg, turned: Int = 1) throws -> Data {
        let context = try #require(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        if let color { context.setFillColor(color); context.fill(CGRect(x: 0, y: 0, width: width, height: height)) }
        let out = NSMutableData()
        let target = try #require(CGImageDestinationCreateWithData(out, type.identifier as CFString, 1, nil))
        let place: [CFString: Any] = [kCGImagePropertyGPSLatitude: 48.85, kCGImagePropertyGPSLatitudeRef: "N"]
        CGImageDestinationAddImage(target, try #require(context.makeImage()), [kCGImagePropertyOrientation: turned, kCGImagePropertyGPSDictionary: place] as CFDictionary)
        try #require(CGImageDestinationFinalize(target))
        return out as Data
    }
    private func facts(_ data: Data) throws -> [CFString: Any] {
        let source = try #require(CGImageSourceCreateWithData(data as CFData, nil))
        return try #require(CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any])
    }

    @Test func bigPhotosShrinkAndForgetWhereTheyWereTaken() throws {
        let file = try picture(4000, 3000, CGColor(srgbRed: 0.8, green: 0.4, blue: 0.2, alpha: 1))
        #expect(try facts(file)[kCGImagePropertyGPSDictionary] != nil)
        let photo = try #require(Wallpaper(file))
        let kept = try facts(photo.jpeg)
        #expect(kept[kCGImagePropertyPixelWidth] as? Int == 2560)
        #expect(kept[kCGImagePropertyPixelHeight] as? Int == 1920)
        #expect(kept[kCGImagePropertyGPSDictionary] == nil)
        for (value, wanted) in zip(photo.average, [0.8, 0.4, 0.2]) { #expect(abs(value - wanted) < 0.03) }
    }

    @Test func aPhotoTakenUprightStaysUpright() throws {
        let kept = try facts(try #require(Wallpaper(try picture(400, 300, CGColor(gray: 0.5, alpha: 1), turned: 6))).jpeg)
        #expect(kept[kCGImagePropertyPixelWidth] as? Int == 300)
        #expect(kept[kCGImagePropertyPixelHeight] as? Int == 400)
        #expect(kept[kCGImagePropertyOrientation] as? Int ?? 1 == 1)
    }

    @Test func aTransparentImageSitsOnWhite() throws {
        let photo = try #require(Wallpaper(try picture(40, 40, nil, type: .png)))
        #expect(photo.average.allSatisfy { $0 > 0.97 })
        #expect(try #require(Wallpaper(photo.jpeg)).average.allSatisfy { $0 > 0.97 })
    }

    @Test func onlyImagesAreAccepted() {
        #expect(Wallpaper(Data("bonjour".utf8)) == nil)
        #expect(Wallpaper(Data()) == nil)
    }
}
