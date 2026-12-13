import CoreGraphics
import Foundation
import ImageIO
import Vision

/// Reads the text in a photo or screenshot on this device with Vision. No network, no vault, no model.
/// The image and its text are held in memory only, for as long as the Capture sheet is open (rule 6).
/// Compiled into the share extension too, so it uses nothing from InglenookCore.
enum CaptureImageText {
    enum Failure: LocalizedError {
        case noText

        var errorDescription: String? { "Inglenook couldn't find any text in that picture." }
    }

    /// What Vision reads: the file's bytes, or a smaller copy made first.
    private enum Picture {
        case data(Data)
        case image(CGImage)
    }

    /// The text in a picture. With `longestSide`, the picture is first scaled down so its longer side
    /// is at most that many pixels: the share extension does this to stay inside its memory limit.
    static func text(in image: Data, longestSide: Int? = nil) async throws -> String {
        var picture = Picture.data(image)
        if let longestSide, let smaller = scaled(image, longestSide: longestSide) { picture = .image(smaller) }
        let text: String
        if #available(iOS 26, macOS 26, *) {
            text = try await document(picture)
        } else {
            text = try await lines(picture)
        }
        guard text.rangeOfCharacter(from: .alphanumerics) != nil else { throw Failure.noText }
        return text
    }

    /// A copy no larger than `longestSide` on its longer side, turned the right way up.
    private static func scaled(_ data: Data, longestSide: Int) -> CGImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: longestSide,
            kCGImageSourceShouldCacheImmediately: true
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    /// British English first, then the device's own language.
    private static var languages: [Locale.Language] {
        var languages = [Locale.Language(identifier: "en-GB")]
        let device = Locale.current.language
        if device.minimalIdentifier != "en" { languages.append(device) }
        return languages
    }

    /// iOS 18 to 25: lines of text, top to bottom.
    private static func lines(_ picture: Picture) async throws -> String {
        var request = RecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = languages
        request.usesLanguageCorrection = true
        let observations = switch picture {
        case .data(let data): try await request.perform(on: data)
        case .image(let image): try await request.perform(on: image)
        }
        return observations.compactMap { $0.topCandidates(1).first?.string }.joined(separator: "\n")
    }

    /// iOS 26 and later: the page's text, then each table row on one line, so a school letter's
    /// table of dates keeps each date with its event.
    @available(iOS 26, macOS 26, *)
    private static func document(_ picture: Picture) async throws -> String {
        var request = RecognizeDocumentsRequest()
        request.textRecognitionOptions.recognitionLanguages = languages
        request.textRecognitionOptions.useLanguageCorrection = true
        let observations = switch picture {
        case .data(let data): try await request.perform(on: data)
        case .image(let image): try await request.perform(on: image)
        }
        var lines: [String] = []
        for observation in observations {
            let document = observation.document
            lines.append(document.text.transcript)
            for table in document.tables {
                for row in table.rows {
                    lines.append(row.map { $0.content.text.transcript.replacingOccurrences(of: "\n", with: " ") }
                        .joined(separator: " | "))
                }
            }
        }
        return lines.joined(separator: "\n")
    }
}
