import CoreGraphics
import CoreImage
import Foundation
import ImageIO
import InglenookCore
import UniformTypeIdentifiers
import Vision

/// What happens on this device to a picture someone chose to pin at home: it is drawn again, straightened, turned and
/// cropped as they ask, and looked over. Nothing here writes a file, reaches the network or asks a model.
enum HomePinOnDevice {
    typealias Drawn = FoodPhotoOnDevice.Drawn

    /// The longer side of the copy it is cropped from, larger than what goes so that small print stays sharp.
    private static let wholeSide = 2_400

    /// The picture's pixels in a new picture, the right way up. Nothing else of it is carried over.
    static func redraw(_ photo: Data) async -> Drawn? {
        await Task.detached(priority: .userInitiated) { () -> Drawn? in
            guard let opened = PictureSizing.image(from: photo, longestSide: wholeSide), let drawn = draw(opened, crop: .whole, longestSide: wholeSide) else { return nil }
            return Drawn(image: drawn)
        }.value
    }

    /// The same for one already opened, such as a picture found again in Photos.
    static func redraw(_ image: Drawn) async -> Drawn? {
        await Task.detached(priority: .userInitiated) { () -> Drawn? in
            draw(image.image, crop: .whole, longestSide: wholeSide).map { Drawn(image: $0) }
        }.value
    }

    /// A quarter turn to the right.
    static func turned(_ whole: Drawn) async -> Drawn? {
        await Task.detached(priority: .userInitiated) { () -> Drawn? in
            let image = whole.image
            guard let context = paper(width: image.height, height: image.width) else { return nil }
            context.translateBy(x: 0, y: CGFloat(image.width))
            context.rotate(by: -.pi / 2)
            context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
            return context.makeImage().map { Drawn(image: $0) }
        }.value
    }

    /// The page in the picture, flattened as if seen from straight above. Nil when no page can be made out.
    static func straightened(_ whole: Drawn) async -> Drawn? {
        await Task.detached(priority: .userInitiated) { () -> Drawn? in
            let request = VNDetectDocumentSegmentationRequest()
            do { try VNImageRequestHandler(cgImage: whole.image, options: [:]).perform([request]) } catch { return nil }
            guard let page = request.results?.first, page.confidence > 0.6 else { return nil }
            let width = CGFloat(whole.image.width), height = CGFloat(whole.image.height)
            // Vision and Core Image both measure from the bottom left.
            func corner(_ point: CGPoint) -> CIVector { CIVector(x: point.x * width, y: point.y * height) }
            let flat = CIImage(cgImage: whole.image).applyingFilter("CIPerspectiveCorrection", parameters: [
                "inputTopLeft": corner(page.topLeft), "inputTopRight": corner(page.topRight),
                "inputBottomLeft": corner(page.bottomLeft), "inputBottomRight": corner(page.bottomRight)
            ])
            guard flat.extent.width >= 100, flat.extent.height >= 100, let made = CIContext().createCGImage(flat, from: flat.extent),
                  let drawn = draw(made, crop: .whole, longestSide: wholeSide) else { return nil }
            return Drawn(image: drawn)
        }.value
    }

    /// The part kept, small enough to go and rebuilt as pixels only, with the picture those very bytes open as.
    static func picture(from whole: Drawn, crop: CropBox) async -> (picture: HomePinPicture, shown: Drawn)? {
        await Task.detached(priority: .userInitiated) { () -> (picture: HomePinPicture, shown: Drawn)? in
            for drawing in HomePinPicture.drawings {
                guard let small = draw(whole.image, crop: crop, longestSide: drawing.side), let file = jpeg(small, quality: drawing.quality) else { return nil }
                guard let picture = HomePinPicture(drawn: file) else { continue }
                guard let source = CGImageSourceCreateWithData(picture.bytes as CFData, nil),
                      let back = CGImageSourceCreateImageAtIndex(source, 0, nil) else { return nil }
                return (picture, Drawn(image: back))
            }
            return nil
        }.value
    }

    /// Faces, codes and words in the very bytes that would go. A check that fails is nil, which is said on the screen.
    static func check(_ picture: HomePinPicture) async -> HomePinFindings {
        let bytes = picture.bytes
        var findings = HomePinFindings(picture: picture.id)
        findings.faces = (try? await DetectFaceRectanglesRequest().perform(on: bytes))?.count
        findings.codes = (try? await DetectBarcodesRequest().perform(on: bytes))?.map { $0.payloadString ?? "" }
        do {
            findings.text = try await CaptureImageText.text(in: bytes)
        } catch CaptureImageText.Failure.noText {
            findings.text = ""
        } catch {
            findings.text = nil
        }
        return findings
    }

    // MARK: Drawing

    private static func draw(_ image: CGImage, crop: CropBox, longestSide: Int) -> CGImage? {
        let box = crop.pixels(width: image.width, height: image.height)
        guard let part = image.cropping(to: CGRect(x: box.x, y: box.y, width: box.width, height: box.height)) else { return nil }
        let scale = min(1, Double(longestSide) / Double(max(part.width, part.height)))
        let width = max(1, Int((Double(part.width) * scale).rounded(.down))), height = max(1, Int((Double(part.height) * scale).rounded(.down)))
        guard let context = paper(width: width, height: height) else { return nil }
        context.draw(part, in: CGRect(x: 0, y: 0, width: width, height: height))
        return context.makeImage()
    }

    /// White, for a picture with see-through parts.
    private static func paper(width: Int, height: Int) -> CGContext? {
        guard let colours = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: colours,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue) else { return nil }
        context.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.interpolationQuality = .high
        return context
    }

    static func jpeg(_ image: CGImage, quality: Double) -> Data? {
        let made = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(made, UTType.jpeg.identifier as CFString, 1, nil) else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        return CGImageDestinationFinalize(destination) ? made as Data : nil
    }
}
