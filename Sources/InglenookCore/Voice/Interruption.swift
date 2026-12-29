import Foundation

// Talking over Inglenook (Michael, 29 Dec 2026: a conversation "lets you respond while talking", and then
// "don't stop straight away just record what I am saying so not lost and queue send when turn over"). The
// microphone stays on while it thinks and speaks, so this decides whether what was heard is you. Yours is
// kept, and goes when it has finished. Only being asked to stop stops it. The phone takes its own voice out of the microphone first; what gets through anyway is
// Inglenook's own words, which this knows. Plain code: nothing heard here is kept or sent.

public enum Interruption {
    /// What to do about words heard while Inglenook is thinking or speaking.
    public enum Heard: Equatable, Sendable {
        /// Its own voice, a noise, or a "mm" that means carry on.
        case carryOn
        /// Stop talking and listen, with nothing to answer: "stop", "hang on".
        case hush
        /// You are saying something, to keep for when it has finished.
        case yours
    }

    /// - Parameters:
    ///   - heard: what was heard since the last pause.
    ///   - saying: what Inglenook has been saying meanwhile. Empty while it thinks.
    public static func read(_ heard: String, over saying: String) -> Heard {
        let words = spoken(less(heard, saying))
        guard !words.isEmpty else { return .carryOn }
        let own = Set(spoken(saying))
        // Said on its own, a word that asks for quiet. Not when it is one Inglenook just said.
        if words.count <= 4, let ask = hushing.first(where: { $0 == words }), !ask.allSatisfy(own.contains) { return .hush }
        if words.allSatisfy(nodding.contains) { return .carryOn }
        let new = words.filter { !own.contains($0) && !nodding.contains($0) }
        // Two words of your own, and most of what was heard. One word is as likely a door or the telly.
        return new.count >= 2 && new.count * 2 >= words.count ? .yours : .carryOn
    }

    /// What to keep of what was heard while it was Inglenook's turn: your words, or nothing.
    public static func kept(_ heard: String, over saying: String) -> String {
        read(heard, over: saying) == .yours ? less(heard, saying) : ""
    }

    /// Several things said one after another, as one question.
    public static func joined(_ parts: [String]) -> String {
        parts.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }.joined(separator: " ")
    }

    /// The words after the first few, which were dealt with at an earlier pause.
    public static func after(_ count: Int, in heard: String) -> String {
        heard.split(whereSeparator: \.isWhitespace).dropFirst(count).joined(separator: " ")
    }

    public static func count(_ heard: String) -> Int { heard.split(whereSeparator: \.isWhitespace).count }

    /// What was heard without Inglenook's own voice. Only runs of three or more words that it said in that
    /// order are taken out: "is it" is in most sentences.
    private static func less(_ heard: String, _ saying: String) -> String {
        let pieces = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = pieces.map { spoken($0).joined() }, own = spoken(saying)
        var left: [String] = [], at = 0
        while at < words.count {
            var longest = 0
            for start in own.indices where own[start] == words[at] {
                var length = 0
                while at + length < words.count, start + length < own.count, words[at + length] == own[start + length] { length += 1 }
                longest = max(longest, length)
            }
            if longest >= 3 { at += longest } else {
                left.append(pieces[at])
                at += 1
            }
        }
        return left.joined(separator: " ")
    }

    private static let hushing: [[String]] = [
        ["stop"], ["stop", "it"], ["stop", "talking"], ["wait"], ["wait", "a", "minute"], ["wait", "a", "second"], ["hang", "on"], ["hold", "on"],
        ["pause"], ["quiet"], ["be", "quiet"], ["shush"], ["enough"], ["thats", "enough"], ["never", "mind"], ["nevermind"], ["no", "stop"],
        ["okay", "stop"], ["ok", "stop"], ["one", "second"], ["one", "sec"], ["just", "a", "minute"], ["just", "a", "second"],
    ]
    private static let nodding: Set<String> = ["mm", "mmm", "mhm", "uh", "huh", "um", "er", "yeah", "yes", "yep", "ok", "okay", "right", "sure", "oh", "ah", "hmm"]

    private static func spoken(_ text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
