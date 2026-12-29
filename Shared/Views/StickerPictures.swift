import CoreGraphics
import ImageIO
import InglenookCore
import SwiftUI

/// The sticker sheet in the app (`Assets/Stickers`), and the pictures cut from it. The sheet is read the
/// first time one is needed, and each sticker is cut out when it is shown, not before.
@MainActor
enum StickerArt {
    static let pack: StickerPack = {
        guard let url = file("stickers", "json"), let data = try? Data(contentsOf: url) else { return .empty }
        return (try? StickerPack(json: data)) ?? .empty
    }()

    private static let sheet: CGImage? = {
        guard let url = file("stickers", "webp"), let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        // Decoded once, so cutting one out is only a crop.
        return CGImageSourceCreateImageAtIndex(source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
    }()

    private static var cut: [String: CGImage] = [:]

    /// Nil for a name that isn't in the pack: its spot is left blank.
    static func picture(_ name: String) -> CGImage? {
        if let made = cut[name] { return made }
        guard let place = pack.place(of: name), let sheet else { return nil }
        let side = StickerPack.side
        let made = sheet.cropping(to: CGRect(x: place.column * side, y: place.row * side, width: side, height: side))
        cut[name] = made
        return made
    }

    /// Microsoft's notice for the stickers, as it came with them.
    static let notice: String = {
        guard let url = file("stickers-LICENSE", "txt"), let text = try? String(contentsOf: url, encoding: .utf8) else { return "" }
        return text
    }()

    private static func file(_ name: String, _ type: String) -> URL? {
        Bundle.main.url(forResource: name, withExtension: type, subdirectory: "Stickers")
    }
}

/// One sticker: from the pack, or drawn for the family. A name that is neither is blank. Says nothing to
/// VoiceOver: what it is on does.
struct StickerPicture: View {
    @Environment(AppModel.self) private var model
    let name: String

    var body: some View {
        Group {
            if let picture = StickerArt.picture(name) {
                Image(decorative: picture, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .scaledToFit()
            } else if let drawn = model.vault.stickers.drawing(name) {
                StickerDrawingView(drawing: drawn.drawing)
            } else {
                Color.clear.aspectRatio(1, contentMode: .fit)
            }
        }
        .accessibilityHidden(true)
    }
}

/// A drawing's plain shapes, drawn on this device in their order.
struct StickerDrawingView: View {
    let drawing: StickerDrawing

    var body: some View {
        Canvas { context, size in
            let scale = min(size.width, size.height) / CGFloat(StickerDrawing.side)
            context.scaleBy(x: scale, y: scale)
            for shape in drawing.shapes {
                let path = shape.path
                if let fill = shape.fill { context.fill(path, with: .color(fill.colour)) }
                if let line = shape.line, shape.lineWidth > 0 {
                    context.stroke(path, with: .color(line.colour), style: StrokeStyle(lineWidth: shape.lineWidth, lineCap: .round, lineJoin: .round))
                }
            }
        }
        .aspectRatio(1, contentMode: .fit)
        .clipped()
        .accessibilityHidden(true)
    }
}

private extension StickerColour {
    var colour: Color { Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255) }
}

private extension StickerPoint {
    var point: CGPoint { CGPoint(x: x, y: y) }
}

private extension StickerShape {
    var path: Path {
        switch form {
        case .ellipse(let centre, let across, let down):
            return Path(ellipseIn: CGRect(x: centre.x - across, y: centre.y - down, width: across * 2, height: down * 2))
        case .rectangle(let corner, let width, let height, let rounded):
            // More than half a side would be no rounder.
            let radius = min(rounded, width / 2, height / 2)
            return Path(roundedRect: CGRect(x: corner.x, y: corner.y, width: width, height: height), cornerRadius: radius)
        case .polygon(let corners):
            var path = Path()
            path.addLines(corners.map(\.point))
            path.closeSubpath()
            return path
        case .path(let steps):
            var path = Path()
            for step in steps {
                switch step {
                case .move(let to): path.move(to: to.point)
                case .line(let to): path.addLine(to: to.point)
                case .curve(let one, let two, let to): path.addCurve(to: to.point, control1: one.point, control2: two.point)
                case .bend(let one, let to): path.addQuadCurve(to: to.point, control: one.point)
                case .close: path.closeSubpath()
                }
            }
            return path
        }
    }
}
