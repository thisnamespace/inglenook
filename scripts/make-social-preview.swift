// Writes docs/design/logos/social-preview.png: the 1280 by 640 image GitHub and other sites show
// when someone shares a link to Inglenook. Upload it in the repository's Settings, General,
// Social preview.
//
// Run from the repository root: swift scripts/make-social-preview.swift
//
// The layout follows docs/design/logos/README.md: the app icon, then the name in the serif at
// weight 600 in `ink`, and one sentence in the sans in `ink-muted`, on `plaster`. The colours are
// the light values in docs/design/tokens.json.
import AppKit
import Foundation

func colour(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
}

let plaster = colour(0xF2F2F7)
let ink = colour(0x000000)
let inkMuted = colour(0x636366)
let markGround = colour(0x0E5A61)
let markArch = colour(0xF4F2ED)
let markEmber = colour(0xFF8656)

let width = 1280, height = 640
let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8,
    samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
    bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
let context = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = context
let cg = context.cgContext

plaster.setFill()
CGRect(x: 0, y: 0, width: width, height: height).fill()

// The app icon, 240 points, as the system draws it: a rounded square with the arch and the ember.
let iconSize: CGFloat = 240
let iconRect = CGRect(x: 120, y: (CGFloat(height) - iconSize) / 2, width: iconSize, height: iconSize)
cg.saveGState()
cg.addPath(CGPath(roundedRect: iconRect, cornerWidth: iconSize * 0.225, cornerHeight: iconSize * 0.225, transform: nil))
cg.clip()
markGround.setFill()
iconRect.fill()
// The shapes of app-icon.svg, in its 1024 box with y running downwards.
cg.translateBy(x: iconRect.minX, y: iconRect.maxY)
cg.scaleBy(x: iconSize / 1024, y: -iconSize / 1024)
let arch = CGMutablePath()
arch.move(to: CGPoint(x: 288, y: 800))
arch.addLine(to: CGPoint(x: 288, y: 496))
arch.addArc(center: CGPoint(x: 512, y: 496), radius: 224, startAngle: .pi, endAngle: 0, clockwise: false)
arch.addLine(to: CGPoint(x: 736, y: 800))
cg.addPath(arch)
cg.setStrokeColor(markArch.cgColor)
cg.setLineWidth(96)
cg.setLineCap(.round)
cg.strokePath()
cg.setFillColor(markEmber.cgColor)
cg.fillEllipse(in: CGRect(x: 432, y: 584, width: 160, height: 160))
cg.restoreGState()

// The name and one sentence, left aligned beside the icon.
func font(size: CGFloat, weight: NSFont.Weight, serif: Bool) -> NSFont {
    let base = NSFont.systemFont(ofSize: size, weight: weight)
    guard serif, let descriptor = base.fontDescriptor.withDesign(.serif) else { return base }
    return NSFont(descriptor: descriptor, size: size) ?? base
}

let textLeft = iconRect.maxX + 64
let textWidth = CGFloat(width) - textLeft - 96
let name = NSAttributedString(string: "Inglenook", attributes: [
    .font: font(size: 112, weight: .semibold, serif: true), .foregroundColor: ink,
])
let paragraph = NSMutableParagraphStyle()
paragraph.lineSpacing = 6
let line = NSAttributedString(
    string: "A family assistant for iPhone, iPad and Mac. It lives on your devices, and you choose the AI.",
    attributes: [
        .font: font(size: 34, weight: .regular, serif: false), .foregroundColor: inkMuted,
        .paragraphStyle: paragraph,
    ])
let nameHeight = name.size().height
let lineHeight = line.boundingRect(with: CGSize(width: textWidth, height: 400),
                                   options: [.usesLineFragmentOrigin, .usesFontLeading]).height
let gap: CGFloat = 16
let blockTop = (CGFloat(height) + nameHeight + gap + lineHeight) / 2
name.draw(at: CGPoint(x: textLeft, y: blockTop - nameHeight))
line.draw(with: CGRect(x: textLeft, y: blockTop - nameHeight - gap - lineHeight, width: textWidth, height: lineHeight),
          options: [.usesLineFragmentOrigin, .usesFontLeading])

NSGraphicsContext.restoreGraphicsState()
let out = URL(fileURLWithPath: "docs/design/logos/social-preview.png")
try rep.representation(using: .png, properties: [:])!.write(to: out)
print("Wrote \(out.path)")
