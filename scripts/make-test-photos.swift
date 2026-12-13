// Writes photos for the UI tests, so Clean up has something to find on a simulator.
//
// Usage: swift scripts/make-test-photos.swift FOLDER
//
// - Two near-identical photos, taken a minute ago, a minute apart: a sharp pattern of coloured
//   squares, the same in both but for one corner. A phone finds them as near-duplicates. The
//   simulator can't run Vision's feature prints, so there Find shows them as taken today.
// - One screenshot from 60 days ago, which Photos marks as a screenshot from its EXIF comment,
//   and Clean up offers as an old screenshot.
// Made from a fixed seed, so no real photos (AGENTS.md rule 7).
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let folder = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : ".")
try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

let size = 400, block = 20
var seed: UInt64 = 27
func next() -> CGFloat {
    seed = seed &* 6364136223846793005 &+ 1442695040888963407
    return CGFloat(seed >> 56) / 255
}
let colours = (0..<(size / block) * (size / block)).map { _ in (next(), next(), next()) }

let stamp = DateFormatter()
stamp.locale = Locale(identifier: "en_US_POSIX")
stamp.dateFormat = "yyyy:MM:dd HH:mm:ss"

/// Index 3 is the screenshot.
for index in 1...3 {
    guard let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { exit(1) }
    for (n, colour) in colours.enumerated() {
        context.setFillColor(red: colour.0, green: colour.1, blue: colour.2, alpha: 1)
        context.fill(CGRect(x: (n % (size / block)) * block, y: (n / (size / block)) * block, width: block, height: block))
    }
    if index == 2 {
        context.setFillColor(red: 1, green: 1, blue: 1, alpha: 1)
        context.fill(CGRect(x: 0, y: 0, width: block, height: block))
    }
    guard let image = context.makeImage() else { exit(1) }
    let screenshot = index == 3
    let url = folder.appendingPathComponent(screenshot ? "old-screenshot.png" : "near-duplicate-\(index).jpg")
    let type = screenshot ? UTType.png : UTType.jpeg
    guard let file = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil) else { exit(1) }
    let taken = stamp.string(from: Date().addingTimeInterval(screenshot ? -60 * 86_400 : TimeInterval(-120 + 60 * index)))
    var exif: [CFString: Any] = [kCGImagePropertyExifDateTimeOriginal: taken, kCGImagePropertyExifDateTimeDigitized: taken]
    if screenshot { exif[kCGImagePropertyExifUserComment] = "Screenshot" }
    let properties: [CFString: Any] = [
        kCGImageDestinationLossyCompressionQuality: 0.95,
        kCGImagePropertyExifDictionary: exif
    ]
    CGImageDestinationAddImage(file, image, properties as CFDictionary)
    guard CGImageDestinationFinalize(file) else { exit(1) }
    print(url.path)
}
