import Foundation

/// Sorting what's on your mind, and steps typed for a to-do, with no brain (rule 12): plain code takes the
/// words apart where a person would and tidies each piece. It adds nothing, drops nothing it can't read,
/// and what it finds is shown to be ticked before anything is added.
public enum TaskSplitter {
    /// The most taken from one go. More than anyone wants to look through.
    public static let most = 30

    /// Steps, one on each line. Typed on one line, they are taken apart at its commas.
    public static func steps(_ text: String) -> [String] {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        return tidied(lines.count == 1 ? atCommas(lines[0]) : lines)
    }

    /// Everything on your mind, taken apart at lines, commas, semicolons and the ends of sentences.
    public static func tasks(_ text: String) -> [String] {
        let cut = String(text.prefix(DayShaping.longestDump))
        return tidied(cut.split { $0.isNewline || $0 == ";" }.flatMap { atSentences(String($0)) }.flatMap(atCommas))
    }

    /// At a comma with a space or nothing after it, so "£1,200" stays whole.
    private static func atCommas(_ text: String) -> [String] {
        var pieces = [""]
        var before: Character?
        for character in text + " " {
            if before == ",", character.isWhitespace {
                pieces[pieces.count - 1].removeLast()
                pieces.append("")
            }
            pieces[pieces.count - 1].append(character)
            before = character
        }
        return pieces
    }

    /// Words before a full stop that don't end a sentence.
    private static let shortened: Set<String> = ["dr", "mr", "mrs", "ms", "st", "no", "rd", "ave", "e.g", "i.e", "etc", "vs"]

    private static func atSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current: [Substring] = []
        for word in text.split(separator: " ") {
            current.append(word)
            guard let last = word.last, ".!?".contains(last), !shortened.contains(word.dropLast().lowercased()) else { continue }
            sentences.append(current.joined(separator: " "))
            current = []
        }
        if !current.isEmpty { sentences.append(current.joined(separator: " ")) }
        return sentences
    }

    /// Ways into a task that aren't part of it. Tried again after each, for "and I need to".
    private static let waysIn = ["and ", "also ", "then ", "oh ", "i need to ", "i have to ", "i've got to ", "i must ", "i should ", "i want to ",
                                 "we need to ", "we have to ", "we've got to ", "we must ", "we should ", "need to ", "remember to ", "don't forget to ",
                                 "must "]

    /// A word on its own that starts a thought and isn't one.
    private static let fillers: Set<String> = ["oh", "and", "also", "then", "so", "ok", "okay", "um", "yes", "no"]

    private static func tidied(_ pieces: [String]) -> [String] {
        var seen = Set<String>()
        var found: [String] = []
        for piece in pieces {
            var words = piece.replacingOccurrences(of: "\u{2019}", with: "'").trimmingCharacters(in: .whitespaces)
            words = withoutBullet(words)
            while let start = waysIn.first(where: { words.lowercased().hasPrefix($0) }) {
                words = String(words.dropFirst(start.count)).trimmingCharacters(in: .whitespaces)
            }
            while let last = words.last, ".,!".contains(last) { words.removeLast() }
            words = String(words.prefix(ReminderDraft.maxTitleLength)).trimmingCharacters(in: .whitespaces)
            guard words.contains(where: \.isLetter), !fillers.contains(words.lowercased()), seen.insert(words.lowercased()).inserted else { continue }
            found.append(words.prefix(1).uppercased() + words.dropFirst())
            if found.count == most { break }
        }
        return found
    }

    /// Without "- ", "• ", "1. " or "2) " in front.
    private static func withoutBullet(_ words: String) -> String {
        if let first = words.first, "-*•·–".contains(first) { return String(words.dropFirst()).trimmingCharacters(in: .whitespaces) }
        let number = words.prefix(while: \.isNumber)
        let after = words.dropFirst(number.count)
        guard !number.isEmpty, number.count <= 2, let mark = after.first, ".)".contains(mark), after.dropFirst().first?.isWhitespace == true else { return words }
        return String(after.dropFirst()).trimmingCharacters(in: .whitespaces)
    }
}
