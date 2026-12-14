// Writes the classic AppIcon sets in the iOS and macOS asset catalogues, from the same shapes and
// colours as Assets/AppIcon.icon (scripts/make-icon.py).
//
// Run from the repository root: swift scripts/make-icon-sets.swift
//
// The built apps take their icon from AppIcon.icon. Xcode's own panels, such as a target's General
// tab and the Xcode Cloud product list, only draw a classic icon set, so without these they show a
// blank placeholder.
import AppKit
import Foundation

let ground = NSColor(srgbRed: 0x0E / 255, green: 0x5A / 255, blue: 0x61 / 255, alpha: 1)
let arch = NSColor(srgbRed: 0xF4 / 255, green: 0xF2 / 255, blue: 0xED / 255, alpha: 1)
let ember = NSColor(srgbRed: 0xFF / 255, green: 0x86 / 255, blue: 0x56 / 255, alpha: 1)

/// Draws the mark on a 1024 canvas, as docs/design/logos/app-icon.svg does. `inset` and
/// `cornerRadius` give the macOS shape: the artwork sits inside a rounded square with clear space
/// around it. iOS uses the full square and applies its own mask.
func drawIcon(size: Int, inset: CGFloat, cornerRadius: CGFloat) -> Data {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
        samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
        bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    let context = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = context
    let cg = context.cgContext
    cg.scaleBy(x: CGFloat(size) / 1024, y: CGFloat(size) / 1024)
    // SVG coordinates run downwards.
    cg.translateBy(x: 0, y: 1024)
    cg.scaleBy(x: 1, y: -1)

    let tile = CGRect(x: inset, y: inset, width: 1024 - 2 * inset, height: 1024 - 2 * inset)
    cg.addPath(CGPath(roundedRect: tile, cornerWidth: cornerRadius, cornerHeight: cornerRadius, transform: nil))
    cg.clip()
    cg.setFillColor(ground.cgColor)
    cg.fill(tile)

    // Scale the artwork into the tile.
    let scale = tile.width / 1024
    cg.translateBy(x: inset, y: inset)
    cg.scaleBy(x: scale, y: scale)

    // The arch: a 96 wide stroke with round ends along M288 800 V496 A224 224 0 0 1 736 496 V800.
    let archPath = CGMutablePath()
    archPath.move(to: CGPoint(x: 288, y: 800))
    archPath.addLine(to: CGPoint(x: 288, y: 496))
    archPath.addArc(center: CGPoint(x: 512, y: 496), radius: 224, startAngle: .pi, endAngle: 0, clockwise: false)
    archPath.addLine(to: CGPoint(x: 736, y: 800))
    cg.addPath(archPath)
    cg.setStrokeColor(arch.cgColor)
    cg.setLineWidth(96)
    cg.setLineCap(.round)
    cg.strokePath()

    cg.setFillColor(ember.cgColor)
    cg.fillEllipse(in: CGRect(x: 432, y: 584, width: 160, height: 160))

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

func writeSet(at path: String, images: [[String: String]], files: [(String, Data)]) throws {
    let folder = URL(fileURLWithPath: path)
    try? FileManager.default.removeItem(at: folder)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for (name, data) in files {
        try data.write(to: folder.appendingPathComponent(name))
    }
    let contents: [String: Any] = ["images": images, "info": ["author": "xcode", "version": 1]]
    let json = try JSONSerialization.data(withJSONObject: contents, options: [.prettyPrinted, .sortedKeys])
    try (json + Data("\n".utf8)).write(to: folder.appendingPathComponent("Contents.json"))
    print("Wrote \(path)")
}

// iOS: one 1024 image, which Xcode scales for every size.
try writeSet(
    at: "Assets/iOS/Assets.xcassets/AppIcon.appiconset",
    images: [["filename": "AppIcon-1024.png", "idiom": "universal", "platform": "ios", "size": "1024x1024"]],
    files: [("AppIcon-1024.png", drawIcon(size: 1024, inset: 0, cornerRadius: 0))])

// macOS: each size at 1x and 2x, in the rounded square with 100 points of clear space at 1024.
var macImages: [[String: String]] = []
var macFiles: [(String, Data)] = []
for points in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = points * scale
        let name = "AppIcon-\(points)@\(scale)x.png"
        macImages.append(["filename": name, "idiom": "mac", "scale": "\(scale)x", "size": "\(points)x\(points)"])
        macFiles.append((name, drawIcon(size: pixels, inset: 100, cornerRadius: 185)))
    }
}
try writeSet(at: "Assets/macOS/Assets.xcassets/AppIcon.appiconset", images: macImages, files: macFiles)
