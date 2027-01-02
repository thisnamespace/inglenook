import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

/// Reads the text in a PDF on this device. A PDF with a text layer is read as it is; a scanned one
/// is drawn page by page and read with Vision. No network, no brain. Held in memory only (rule 6).
/// Compiled into the share extension too, so it uses nothing from InglenookCore.
enum CapturePDFText {
    enum Failure: LocalizedError {
        case unreadable, tooLong(Int)

        var errorDescription: String? {
            switch self {
            case .unreadable: "Inglenook couldn't open that PDF."
            case .tooLong(let most): "That PDF has more than \(most) pages, so it wasn't read. Your bank may give you a CSV file, or a shorter PDF."
            }
        }
    }

    /// The pages Capture reads of one, the same as `CaptureHandover.maxPDFPages`.
    static let mostPages = 10

    /// - Parameter wholeUpTo: for a statement, where a page left out would leave out payments: this many pages
    ///   are read, and a longer PDF is refused. Nil reads the first few, as Capture does.
    static func text(in pdf: Data, wholeUpTo most: Int? = nil) async throws -> String {
        guard let document = PDFDocument(data: pdf) else { throw Failure.unreadable }
        if let most, document.pageCount > most { throw Failure.tooLong(most) }
        let pages = (0..<min(document.pageCount, most ?? mostPages)).compactMap { document.page(at: $0) }
        let layer = pages.compactMap(\.string).joined(separator: "\n")
        if layer.rangeOfCharacter(from: .alphanumerics) != nil { return layer }

        var scanned: [String] = []
        for page in pages {
            guard let image = render(page) else { continue }
            if let text = try? await CaptureImageText.text(in: image) { scanned.append(text) }
        }
        guard !scanned.isEmpty else { throw CaptureImageText.Failure.noText }
        return scanned.joined(separator: "\n")
    }

    /// The page as a PNG, 2,000 pixels on the long side, on white.
    static func render(_ page: PDFPage) -> Data? {
        guard let ref = page.pageRef else { return nil }
        let box = ref.getBoxRect(.mediaBox)
        guard box.width > 0, box.height > 0 else { return nil }
        let scale = 2000 / max(box.width, box.height)
        // Turned as the PDF says it is shown, or a sideways scan can't be read.
        let turned = ((Int(ref.rotationAngle) % 360) + 360) % 360
        let isSideways = turned == 90 || turned == 270
        let width = Int((isSideways ? box.height : box.width) * scale), height = Int((isSideways ? box.width : box.height) * scale)
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.scaleBy(x: scale, y: scale)
        switch turned {
        case 90:
            context.translateBy(x: 0, y: box.width)
            context.rotate(by: -.pi / 2)
        case 180:
            context.translateBy(x: box.width, y: box.height)
            context.rotate(by: .pi)
        case 270:
            context.translateBy(x: box.height, y: 0)
            context.rotate(by: .pi / 2)
        default: break
        }
        context.translateBy(x: -box.minX, y: -box.minY)
        context.drawPDFPage(ref)
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.png.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
