import Foundation
import InglenookCore

/// The system's date detector, for the forms `CaptureReader` doesn't read itself ("tomorrow at 4").
enum CaptureDetector {
    static func dates(in line: String) -> [DetectedDate] {
        guard let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.date.rawValue) else { return [] }
        return detector.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
            guard let date = match.date, let range = Range(match.range, in: line) else { return nil }
            return DetectedDate(text: String(line[range]), date: date, duration: match.duration > 0 ? match.duration : nil)
        }
    }
}
