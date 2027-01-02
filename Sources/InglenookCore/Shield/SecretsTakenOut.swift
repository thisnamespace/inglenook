import Foundation

// A password, a code or a sign-in link never leaves the device, and the words round it do (rule 13, agreed 2 Jan 2027).
// "How do I reset my password?" holds none and goes as it is. "My password is sunshine22, is that strong?" goes without the
// password. Anything shared into Inglenook is stricter: there the whole line goes (`SecurityCodes.screen`).

extension SecurityCodes {
    public struct Secretless: Sendable, Equatable {
        public var text: String
        /// How many passwords, codes and links were taken out.
        public var takenOut: Int
        /// There is something left to ask, beyond words that only bring in a code.
        public var isUseful: Bool { takenOut == 0 || SecurityCodes.isUseful(text) }
    }

    /// These words without the passwords, codes and sign-in links in them. Every other word stays as it was.
    public static func takingOutCodes(_ text: String) -> Secretless {
        var count = 0
        let lines = text.components(separatedBy: "\n")
        // The nearest lines with words, so "Your code:", a gap and "482913" is a code.
        func near(_ index: Int) -> [String] {
            let isBlank = { (line: String) in line.trimmingCharacters(in: .whitespaces).isEmpty }
            return [lines[..<index].last { !isBlank($0) }, lines[(index + 1)...].first { !isBlank($0) }].compactMap { $0 }
        }
        let kept = lines.enumerated().map { index, line -> String in
            guard line.contains(where: { $0.isLetter || $0.isNumber }) else { return line }
            var line = line
            for pattern in [links, googles].compactMap({ $0 }) { line = removing(ranges(of: pattern, in: line), from: line, &count) }
            line = removing(passwords(in: line), from: line, &count)
            let lower = line.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            let isMessage = phrases.contains { contains(lower, phrase: $0) } && !asksAboutCodes(lower)
            let words = codeWordRanges(in: line)
            let isAlone = isOnlyACode(line.trimmingCharacters(in: .whitespaces)) && near(index).contains(where: talksOfACode)
            let going = codes(in: line).filter { code in
                isMessage || isAlone || words.contains { distanceInWords(line, code, $0) <= 6 && !isOrdinaryNumber(code, in: line) }
            }
            return removing(going, from: line, &count)
        }
        return Secretless(text: count == 0 ? text : kept.joined(separator: "\n"), takenOut: count)
    }

    /// True when these words say something by themselves: more than "Your code is" and the like.
    static func isUseful(_ text: String) -> Bool {
        let bare = text.replacingOccurrences(of: takenOut, with: " ").replacingOccurrences(of: #"\[[a-z ]+ \d+\]"#, with: " ", options: .regularExpression)
        let words = bare.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split { !$0.isLetter && !$0.isNumber && $0 != "'" && $0 != "-" }.map(String.init)
        return words.contains { !labelWords.contains($0) && $0.contains(where: \.isLetter) }
    }

    // MARK: What is taken out

    private static let links = try? NSRegularExpression(pattern: linkWords)
    private static let googles = try? NSRegularExpression(pattern: #"\bG-\d{6}\b"#)
    private static let named = try? NSRegularExpression(
        pattern: #"\b(?:pass(?:word|code|phrase)|pwd|pin|log-?in)s?(?: (?:number|code))?(?: (?:for|to|on) (?:[\p{L}\p{N}'\u2019-]+ ){0,4}?[\p{L}\p{N}'\u2019-]+)?\s*(\b(?:is|was|as|to)\b\s*[:=]?|[:=])\s*["'\u201C\u2018]?([^\s"'\u201D\u2019]+)(["'\u201D\u2019]?)"#,
        options: [.caseInsensitive])

    /// Words that follow "password is" and aren't one.
    private static let ordinary: Set<String> = [
        "wrong", "right", "correct", "incorrect", "weak", "strong", "secure", "safe", "expired", "missing", "needed", "required", "invalid",
        "blocked", "locked", "saved", "lost", "gone", "forgotten", "working", "not", "too", "the", "a", "an", "my", "our", "his", "her", "their",
        "on", "in", "at", "for", "to", "it", "this", "that", "what", "how", "why", "when", "where", "who", "being", "no", "never", "always", "still",
        "now", "there", "here", "and", "or", "if", "same", "different", "something", "anything", "long", "short", "enough", "good", "bad", "ok", "okay",
        "fine", "stored", "written", "case", "sensitive", "changed", "reset", "set", "unknown", "compromised", "hacked", "leaked", "stolen", "shared",
        "used", "reused", "accepted", "rejected", "protected", "up", "out", "going", "better", "best", "hard", "easy", "work", "works", "is", "was", "be"
    ]

    /// "password is sunshine22", "PIN: 0417", "password for the wifi is \u{201C}sunshine\u{201D}", not "password is wrong".
    private static func passwords(in line: String) -> [Range<String.Index>] {
        guard let named else { return [] }
        return named.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { match in
            guard let found = Range(match.range(at: 2), in: line) else { return nil }
            let end = line[found].reversed().prefix { ".,;:!?)".contains($0) }.count
            let range = found.lowerBound..<line.index(found.upperBound, offsetBy: -end)
            guard !range.isEmpty else { return nil }
            let word = String(line[range]), plain = word.lowercased()
            guard !ordinary.contains(plain), !word.hasPrefix("[") else { return nil }
            let isQuoted = match.range(at: 3).length > 0
            let looksMade = word.contains { !$0.isLetter && $0 != "-" } || word.dropFirst().contains(where: \.isUppercase)
            let rest = line[range.upperBound...].drop { $0 == " " }
            let endsThere = rest.first.map { !$0.isLetter && !$0.isNumber } ?? true
            // "Change my password to" may lead to anything, so only what looks like one goes there.
            let saysIs = Range(match.range(at: 1), in: line).map { !["as", "to"].contains(line[$0].lowercased().trimmingCharacters(in: .whitespaces)) } ?? true
            return isQuoted || looksMade || (endsThere && saysIs) ? range : nil
        }
    }

    /// "What is a one-time code?" and "how do two-factor codes work": a question about codes, so a number in it isn't one by that alone.
    private static func asksAboutCodes(_ line: String) -> Bool {
        line.range(of: #"^(?:what|how|why|when|where|who|can|could|should|do|does|did|is|are|i |i'|we )"#, options: .regularExpression) != nil
    }

    /// A number with a word after it that says what it counts: "8 characters", "4000 points".
    private static func isOrdinaryNumber(_ code: Range<String.Index>, in line: String) -> Bool {
        guard line[code].allSatisfy(\.isNumber) else { return false }
        let next = line[code.upperBound...].split(whereSeparator: { !$0.isLetter }).first.map { $0.lowercased() } ?? ""
        return ["characters", "character", "digits", "letters", "combinations", "points", "miles", "users", "people", "times", "years"].contains(next)
    }

    private static func ranges(of pattern: NSRegularExpression, in line: String) -> [Range<String.Index>] {
        pattern.matches(in: line, range: NSRange(line.startIndex..., in: line)).compactMap { Range($0.range, in: line) }
    }

    private static func removing(_ ranges: [Range<String.Index>], from line: String, _ count: inout Int) -> String {
        guard !ranges.isEmpty else { return line }
        var out = line
        for range in ranges.sorted(by: { $0.lowerBound > $1.lowerBound }) {
            out.replaceSubrange(range, with: takenOut)
            count += 1
        }
        return out
    }

    /// What stands where one was, so the AI knows something was there and doesn't ask for it.
    static let takenOut = "(taken out)"
}
