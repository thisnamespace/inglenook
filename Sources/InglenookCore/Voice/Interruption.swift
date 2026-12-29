import Foundation

// Talking over Inglenook (Michael, 29 Dec 2026: a conversation "lets you respond while talking so can
// interrupt etc"). The microphone stays on while it thinks and speaks, so this decides whether what was
// heard is you. The phone takes its own voice out of the microphone first; what gets through anyway is
// Inglenook's own words, which this knows. Plain code: nothing heard here is kept or sent.

public enum Interruption {
    /// What to do about words heard while Inglenook is thinking or speaking.
    public enum Heard: Equatable, Sendable {
        /// Its own voice, a noise, or a "mm" that means carry on.
        case carryOn
        /// Stop talking and listen, with nothing to answer: "stop", "hang on".
        case hush
        /// You have started saying something.
        case yours
    }

    /// - Parameters:
    ///   - heard: everything heard since the last turn ended.
    ///   - saying: what Inglenook has been saying since then. Empty while it thinks.
    public static func read(_ heard: String, over saying: String) -> Heard {
        let words = spoken(yours(heard, over: saying))
        guard !words.isEmpty else { return .carryOn }
        let own = Set(spoken(saying))
        // Said on its own, a word that asks for quiet. Not when it is one Inglenook just said.
        if words.count <= 4, let ask = hushing.first(where: { $0 == words }), !ask.allSatisfy(own.contains) { return .hush }
        if words.allSatisfy(nodding.contains) { return .carryOn }
        let new = words.filter { !own.contains($0) && !nodding.contains($0) }
        // Two words of your own, and most of what was heard. One word is as likely a door or the telly.
        return new.count >= 2 && new.count * 2 >= words.count ? .yours : .carryOn
    }

    /// What was heard less Inglenook's own words at the front of it, for a turn that began over its voice.
    /// Only a run of three or more that it said in that order: "is it" is in most sentences.
    public static func yours(_ heard: String, over saying: String) -> String {
        let pieces = heard.split(whereSeparator: \.isWhitespace).map(String.init)
        let words = pieces.map { spoken($0).joined() }, own = spoken(saying)
        var longest = 0
        for start in own.indices {
            var length = 0
            while length < words.count, start + length < own.count, words[length] == own[start + length] { length += 1 }
            longest = max(longest, length)
        }
        return longest >= 3 ? pieces.dropFirst(longest).joined(separator: " ") : heard
    }

    /// What to answer when you added to a question before it was answered: both halves, as one.
    public static func joined(_ first: String, _ more: String) -> String {
        let first = first.trimmingCharacters(in: .whitespacesAndNewlines), more = more.trimmingCharacters(in: .whitespacesAndNewlines)
        return first.isEmpty ? more : more.isEmpty ? first : "\(first) \(more)"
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
