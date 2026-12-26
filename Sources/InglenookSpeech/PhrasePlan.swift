import Foundation
import InglenookCore

/// A piece of an answer spoken in one pass of the model, and the quiet after it.
public struct Phrase: Equatable, Sendable {
    public enum Ending: Equatable, Sendable {
        case greeting, comma, sentence, end
    }

    public var text: String
    public var ending: Ending
    /// Seconds of quiet after the last word stops being heard.
    public var pause: Double

    public init(text: String, ending: Ending) {
        self.text = text
        self.ending = ending
        self.pause = PhrasePlan.pause(after: ending)
    }
}

/// Splits an answer where a person would pause, and nowhere else (Michael, 26 Dec 2026; the pacing
/// settled at 17:30 UTC). A whole sentence goes to the model at a time, commas included, and is cut
/// further only where the model can't take it in one pass. A greeting stands alone, with a short
/// quiet after it. An opener that leads into something ("Now then", "Right", "Oh, and") is said in
/// one breath with what follows, so it is never split off.
public enum PhrasePlan {
    public static let afterGreeting = 0.25
    /// Only between the pieces of a sentence too long for one pass.
    public static let atComma = 0.11
    public static let betweenSentences = 0.4
    /// Kokoro's own limit for one pass, boundaries included.
    public static let modelLimit = 510

    public static func pause(after ending: Phrase.Ending) -> Double {
        switch ending {
        case .greeting: afterGreeting
        case .comma: atComma
        case .sentence: betweenSentences
        case .end: 0
        }
    }

    /// The word a greeting is said before, so it is said whole, as if the sentence went on, and is
    /// then cut off in the quiet gap (`SpeechTail.cutAtGap`). Measured on the model's voices
    /// (26 Dec 2026, 19:35 UTC): it starts with a p, which leaves a real gap before it.
    public static let carrier = "please"

    /// "Good morning!" as the model is given it: "Good morning, please." Nil for "Hey", which the
    /// model runs into the next word with no gap, so it is said plainly.
    public static func carried(_ greeting: String) -> String? {
        var trimmed = Substring(greeting.trimmingCharacters(in: .whitespaces))
        guard !trimmed.lowercased().hasPrefix("hey") else { return nil }
        while let last = trimmed.last, !last.isLetter, !last.isNumber { trimmed = trimmed.dropLast() }
        return "\(trimmed), \(carrier)."
    }

    private static let greetings = ["good morning", "good afternoon", "good evening", "good night", "morning",
                                    "afternoon", "evening", "hello there", "hi there", "hello", "hiya", "hi", "hey"]

    /// The phrases of an answer, in order. The last has no pause.
    public static func phrases(in text: String) -> [Phrase] {
        var result: [Phrase] = []
        for (index, sentence) in SpeechPacing.sentences(in: text).enumerated() {
            var rest = sentence.text
            if index == 0, let (greeting, after) = splitGreeting(rest) {
                result.append(Phrase(text: greeting, ending: .greeting))
                rest = after
            }
            if rest.contains(where: { $0.isLetter || $0.isNumber }) {
                result.append(Phrase(text: rest, ending: .sentence))
            } else if let last = result.indices.last {
                // "Good morning!" alone: the greeting ends the sentence.
                result[last].text += rest.trimmingCharacters(in: .whitespaces)
            }
        }
        if let last = result.indices.last {
            // A greeting stays a greeting, so it is still said before the carrier and cut in the gap.
            if result[last].ending != .greeting { result[last].ending = .end }
            result[last].pause = 0
        }
        return result
    }

    /// Splits off a greeting at the start, with what follows it, if a mark ends it or the sentence
    /// carries on with a name and a mark: "Good morning, Sam!".
    private static func splitGreeting(_ text: String) -> (String, String)? {
        let lower = text.lowercased()
        for start in greetings.sorted(by: { $0.count > $1.count }) where lower.hasPrefix(start) {
            var end = text.index(text.startIndex, offsetBy: start.count)
            let afterStart = text[end...]
            guard afterStart.first.map({ !$0.isLetter && !$0.isNumber }) ?? true else { continue }
            // A name after a greeting: "Hello Sam," or "Good morning, Sam!".
            let trimmed = afterStart.drop { $0 == " " || $0 == "," }
            let name = trimmed.prefix { $0.isLetter }
            if let first = name.first, first.isUppercase, name.count > 1,
               let mark = trimmed.dropFirst(name.count).first, ",!.".contains(mark) {
                end = trimmed.index(trimmed.startIndex, offsetBy: name.count)
            }
            let markIndex = text[end...].firstIndex { $0 != " " }
            guard let markIndex, ",!.;:—".contains(text[markIndex]) else { continue }
            end = text.index(after: markIndex)
            let head = String(text[..<end]).trimmingCharacters(in: .whitespaces)
            let tail = String(text[end...]).trimmingCharacters(in: .whitespaces)
            guard tail.contains(where: { $0.isLetter || $0.isNumber }) else { return (head, tail) }
            return (head, tail.prefix(1).uppercased() + tail.dropFirst())
        }
        return nil
    }

    /// A phrase cut into pieces that each fit one pass, at the best place in each: the last
    /// clause mark (; : — ,) that fits, then the last space. The pieces between take a comma's pause;
    /// the last keeps the phrase's own.
    /// - Parameter count: how many model ids some text takes.
    public static func fit(_ phrase: Phrase, limit: Int = modelLimit, count: (String) -> Int) -> [Phrase] {
        guard count(phrase.text) > limit else { return [phrase] }
        var pieces: [Phrase] = []
        var rest = phrase.text
        while count(rest) > limit {
            let words = rest.split(separator: " ", omittingEmptySubsequences: true).map(String.init)
            guard words.count > 1 else { break }
            // The longest run of words that fits.
            var fits = 1
            while fits < words.count, count(words[0...fits].joined(separator: " ")) <= limit { fits += 1 }
            // Prefer to cut after a clause mark within it, if that keeps at least a third of it.
            let clause = (1...fits).reversed().first { words[$0 - 1].last.map { ",;:—".contains($0) } ?? false }
            let take = clause.flatMap { $0 * 3 >= fits ? $0 : nil } ?? fits
            pieces.append(Phrase(text: words[..<take].joined(separator: " "), ending: .comma))
            rest = words[take...].joined(separator: " ")
        }
        var last = Phrase(text: rest, ending: phrase.ending)
        last.pause = phrase.pause
        pieces.append(last)
        return pieces
    }
}
