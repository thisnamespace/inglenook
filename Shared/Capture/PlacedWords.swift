import CoreGraphics
import Foundation
import InglenookCore
import Vision

/// The words in a picture with where each line is, read on this device. For matching words to the things
/// beside them: a scanned catalogue's page, or a photo of a shelf. Held in memory only (rule 6).
enum PlacedWords {
    /// The lines in the picture's own pixels, from the top left.
    static func lines(in image: CGImage) -> [PlacedLine] {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        // Codes and makers' own names aren't in a dictionary, so none of them is "corrected".
        request.usesLanguageCorrection = false
        do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { return [] }
        return (request.results ?? []).compactMap { line in
            guard let words = line.topCandidates(1).first?.string else { return nil }
            return PlacedLine(words, box: box(line.boundingBox, in: image))
        }
    }

    /// Where things stand in a photo: the faces of boxes, and whatever else stands out.
    static func things(in image: CGImage) -> [PageBox] {
        let faces = VNDetectRectanglesRequest()
        faces.maximumObservations = 40
        faces.minimumSize = 0.05
        faces.minimumAspectRatio = 0.2
        faces.minimumConfidence = 0.6
        faces.quadratureTolerance = 25
        let standing = VNGenerateObjectnessBasedSaliencyImageRequest()
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        // Each on its own, so one that can't run here doesn't lose the other.
        try? handler.perform([faces])
        try? handler.perform([standing])
        let found = (faces.results ?? []).map(\.boundingBox) + (standing.results?.first?.salientObjects ?? []).map(\.boundingBox)
        return found.map { box($0, in: image) }
    }

    /// Vision measures from the bottom left, from 0 to 1.
    private static func box(_ part: CGRect, in image: CGImage) -> PageBox {
        let width = Double(image.width), height = Double(image.height)
        return PageBox(x: Double(part.minX) * width, y: (1 - Double(part.maxY)) * height,
                       width: Double(part.width) * width, height: Double(part.height) * height)
    }
}
