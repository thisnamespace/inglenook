import Foundation
import InglenookCore

/// A piece of an answer spoken in one pass of the model, and the quiet after it.
public struct Phrase: Equatable, Sendable {
    public enum Ending: Equatable, Sendable {
        case greeting, opener, comma, sentence, end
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

/// Splits an answer where a person would pause, and nowhere else (Michael, 26 Dec 2026). Left to itself
/// the model runs "Good morning! Now then" together, and one pass a sentence with no pauses sounded
/// flat. So a whole sentence goes at a time, a greeting and an opener such as "Now then" go on their
/// own, and a sentence is cut further only where the model can't take it in one pass. Commas inside
/// a sentence are left to the model.
public enum PhrasePlan {
    public static let afterGreeting = 0.36
    public static let afterOpener = 0.24
    public static let atComma = 0.11
    public static let betweenSentences = 0.43
    /// Kokoro's own limit for one pass, boundaries included.
    public static let modelLimit = 510

    public static func pause(after ending: Phrase.Ending) -> Double {
        switch ending {
        case .greeting: afterGreeting
        case .opener: afterOpener
        case .comma: atComma
        case .sentence: betweenSentences
        case .end: 0
        }
    }

    private static let greetings = ["good morning", "good afternoon", "good evening", "good night", "morning",
                                    "afternoon", "evening", "hello there", "hi there", "hello", "hiya", "hi", "hey"]
    private static let openers = ["now then", "right then", "right", "now", "well", "so", "okay", "ok", "all right",
                                  "alright", "first", "first of all", "also", "anyway", "oh", "ah", "lovely", "great"]
    /// Openers that go on their own even with no comma after them.
    private static let openersAlone = ["now then", "right then"]

    /// The phrases of an answer, in order. The last has no pause.
    public static func phrases(in text: String) -> [Phrase] {
        var result: [Phrase] = []
        for (index, sentence) in SpeechPacing.sentences(in: text).enumerated() {
            var rest = sentence.text
            if index == 0, let (greeting, after) = split(rest, at: greetings, allowName: true) {
                result.append(Phrase(text: greeting, ending: .greeting))
                rest = after
            }
            if let (opener, after) = split(rest, at: openers, allowName: false) {
                result.append(Phrase(text: opener, ending: .opener))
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
            result[last].ending = .end
            result[last].pause = 0
        }
        return result
    }

    /// Splits off a greeting or opener at the start, with what follows it, if a mark ends it (or, for
    /// a greeting, the sentence carries on with a name and a mark: "Good morning, Sam!").
    private static func split(_ text: String, at starts: [String], allowName: Bool) -> (String, String)? {
        let lower = text.lowercased()
        for start in starts.sorted(by: { $0.count > $1.count }) where lower.hasPrefix(start) {
            var end = text.index(text.startIndex, offsetBy: start.count)
            let afterStart = text[end...]
            guard afterStart.first.map({ !$0.isLetter && !$0.isNumber }) ?? true else { continue }
            // A name after a greeting: "Hello Sam," or "Good morning, Sam!".
            if allowName {
                let trimmed = afterStart.drop { $0 == " " || $0 == "," }
                let name = trimmed.prefix { $0.isLetter }
                if let first = name.first, first.isUppercase, name.count > 1,
                   let mark = trimmed.dropFirst(name.count).first, ",!.".contains(mark) {
                    end = trimmed.index(trimmed.startIndex, offsetBy: name.count)
                }
            }
            let markIndex = text[end...].firstIndex { $0 != " " }
            let hasMark = markIndex.map { ",!.;:—".contains(text[$0]) } ?? false
            guard hasMark || openersAlone.contains(start) else { continue }
            if let markIndex, hasMark { end = text.index(after: markIndex) }
            let head = String(text[..<end]).trimmingCharacters(in: .whitespaces)
            let tail = String(text[end...]).trimmingCharacters(in: .whitespaces)
            guard tail.contains(where: { $0.isLetter || $0.isNumber }) else {
                return allowName ? (head, tail) : nil
            }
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
