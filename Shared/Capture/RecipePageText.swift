import CoreGraphics
import Foundation
import InglenookCore
import Vision

/// The words on a photo of a cookery book's page, with where each line is, read on this device. The photo goes as this
/// returns: nothing of it is held, kept or sent, and only the words are handed on (rule 6).
enum RecipePageText {
    static func lines(in photo: Data) async -> [PrintedLine] {
        await Task.detached(priority: .userInitiated) { () -> [PrintedLine] in
            autoreleasepool { () -> [PrintedLine] in
                // Large enough for small print, and the right way up.
                guard let image = PictureSizing.image(from: photo, longestSide: 3_000) else { return [] }
                let request = VNRecognizeTextRequest()
                request.recognitionLevel = .accurate
                request.recognitionLanguages = ["en-GB"]
                request.usesLanguageCorrection = true
                do { try VNImageRequestHandler(cgImage: image, options: [:]).perform([request]) } catch { return [] }
                let width = Double(image.width), height = Double(image.height)
                return (request.results ?? []).compactMap { line -> PrintedLine? in
                    guard let words = line.topCandidates(1).first else { return nil }
                    // Vision measures from the bottom left, from 0 to 1.
                    let part = line.boundingBox
                    let box = PageBox(x: Double(part.minX) * width, y: (1 - Double(part.maxY)) * height,
                                      width: Double(part.width) * width, height: Double(part.height) * height)
                    return PrintedLine(words.string, box: box, isSure: words.confidence > 0.4)
                }
            }
        }.value
    }
}
