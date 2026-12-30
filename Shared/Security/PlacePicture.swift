import CoreGraphics
import Foundation
import ImageIO
import InglenookCore

/// The square that stands for a place, drawn again on this device: a company's logo as its site sent it, or a photo the
/// person chose. Only the pixels are kept. When and where a photo was taken, and anything else in the file, is left behind.
enum PlacePicture {
    /// Whole, on white, as a small JPEG, with how large it came. Nil when it isn't a picture a logo could be, or there is
    /// nothing to see on white.
    static func logo(from data: Data) -> (jpeg: Data, side: Int)? {
        guard LogoHunt.isPicture(data), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        // An icon file holds several sizes: the largest.
        var index = 0, width = 0, height = 0
        for each in 0..<min(CGImageSourceGetCount(source), 16) {
            guard let facts = CGImageSourceCopyPropertiesAtIndex(source, each, nil) as? [CFString: Any],
                  let wide = facts[kCGImagePropertyPixelWidth] as? Int, let high = facts[kCGImagePropertyPixelHeight] as? Int, wide > width else { continue }
            (index, width, height) = (each, wide, high)
        }
        guard LogoHunt.isLogo(width: width, height: height),
              let image = CGImageSourceCreateThumbnailAtIndex(source, index, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceThumbnailMaxPixelSize: CompanyLogos.side,
                  kCGImageSourceShouldCacheImmediately: true
              ] as [CFString: Any] as CFDictionary) else { return nil }
        let long = max(image.width, image.height)
        guard let context = square(long) else { return nil }
        context.draw(image, in: CGRect(x: (long - image.width) / 2, y: (long - image.height) / 2, width: image.width, height: image.height))
        guard showsOnWhite(context), let jpeg = context.makeImage().flatMap({ PictureSizing.jpeg(of: $0, longestSide: CompanyLogos.side) }) else { return nil }
        return (jpeg, max(width, height))
    }

    /// The middle of it, cut square.
    static func photo(from data: Data) -> Data? {
        // The right way up, and small enough to hold, with plenty left across the narrow side.
        guard let image = PictureSizing.image(from: data, longestSide: CompanyLogos.side * 4) else { return nil }
        let short = min(image.width, image.height), side = min(short, CompanyLogos.side)
        guard let middle = image.cropping(to: CGRect(x: (image.width - short) / 2, y: (image.height - short) / 2, width: short, height: short)),
              let context = square(side) else { return nil }
        context.draw(middle, in: CGRect(x: 0, y: 0, width: side, height: side))
        return context.makeImage().flatMap { PictureSizing.jpeg(of: $0, longestSide: side) }
    }

    private static func square(_ side: Int) -> CGContext? {
        guard side > 0, let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                                                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.interpolationQuality = .high
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: side, height: side))
        return context
    }

    /// False for a white logo with nothing behind it, which would be an empty square.
    private static func showsOnWhite(_ context: CGContext) -> Bool {
        guard let start = context.data else { return false }
        let bytes = start.assumingMemoryBound(to: UInt8.self)
        var seen = 0
        for row in 0..<context.height {
            for column in 0..<context.width {
                let at = row * context.bytesPerRow + column * 4
                if min(bytes[at], bytes[at + 1], bytes[at + 2]) < 225 { seen += 1 }
            }
        }
        return seen * 50 >= context.width * context.height
    }
}
