import Foundation

// Apple's on-device model is asked for the personal details as a filled-in form first. Apple stops that for ordinary
// words, such as a child's age beside something to wear, so it is then asked once more for a plain list. Here the list
// is read, and only a list that is whole and points at words that are there counts as a check that finished.

/// The same look for personal details, answered as lines of text.
public enum ShieldPlainRead {
    /// Follows `CloudShield.modelInstructions` or `WebSearchShield.modelInstructions`.
    public static let howToAnswer = """
    The words are someone's ordinary family life, and you are only marking them up to keep them private, whatever they \
    are about. Reply with one line for each detail and nothing else. Begin it with name:, school:, work: or health:, then \
    the words copied exactly. If there are none, reply with the one word none.
    """

    private static let most = 40
    private static let kinds: [String: ShieldDetail] = ["name": .otherName, "school": .school, "work": .workplace, "health": .health]

    /// What the list points at. Nil for anything that isn't such a list, such as an apology, an answer to the words, or a
    /// detail that isn't in them: then the check didn't finish, and nothing goes.
    public static func found(in reply: String, of text: String) -> ShieldModelResult? {
        let lines = reply.split(whereSeparator: \.isNewline).map { bare(String($0)) }.filter { !$0.isEmpty }
        guard !lines.isEmpty, lines.count <= most else { return nil }
        if lines.count == 1, isNone(lines[0]) { return ShieldModelResult(found: []) }
        let whole = flat(text)
        var found: [ShieldFinding] = []
        for line in lines {
            guard let colon = line.firstIndex(of: ":"), let kind = kinds[line[..<colon].lowercased().trimmingCharacters(in: .whitespaces)] else { return nil }
            let words = bare(String(line[line.index(after: colon)...]))
            if words.isEmpty || isNone(words) { continue }
            guard whole.contains(flat(words)) else { return nil }
            found.append(ShieldFinding(words, kind))
        }
        return ShieldModelResult(found: found)
    }

    private static func isNone(_ words: String) -> Bool { words.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: ". ")) == "none" }

    /// Without a bullet before it, or quotation marks round it.
    private static func bare(_ line: String) -> String {
        line.trimmingCharacters(in: .whitespaces).trimmingCharacters(in: CharacterSet(charactersIn: "-*\u{2022}\"\u{201C}\u{201D} "))
    }

    private static func flat(_ text: String) -> String {
        text.replacingOccurrences(of: "\u{2019}", with: "'").folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
}
