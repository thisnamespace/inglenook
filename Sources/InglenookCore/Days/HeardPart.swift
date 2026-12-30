import Foundation

/// A part of the day to be heard and not read, from a tap, a notification or a few plain words. Answered by plain code
/// from what is read live (rule 12), said aloud whatever Read answers aloud says, and stopped with a word or a tap.
public enum HeardPart: String, Codable, Sendable, CaseIterable {
    case morning, tomorrow

    /// The words that ask for it, which are also what a tap says for you, so the conversation shows what was asked.
    public var phrase: String {
        switch self {
        case .morning: "Good morning"
        case .tomorrow: "Tell me about tomorrow"
        }
    }

    private var ways: Set<String> {
        switch self {
        case .morning: ["good morning", "morning", "good morning everyone", "good morning all", "read me the day", "tell me the day", "hear the day"]
        case .tomorrow: ["tell me about tomorrow", "what about tomorrow", "read me tomorrow", "tomorrow in a line"]
        }
    }

    /// Only when that is all that was said: "Good morning, what's the weather?" is a question about the weather.
    /// - Parameter name: the assistant's own, so "Good morning Mary" is a good morning.
    public static func read(_ text: String, name: String? = nil) -> HeardPart? {
        var line = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split { !($0.isLetter || $0.isNumber || $0 == "'") }.joined(separator: " ")
        for called in ["inglenook", "ingle", name?.lowercased() ?? ""] where !called.isEmpty && line.hasSuffix(" " + called) {
            line.removeLast(called.count + 1)
            break
        }
        return allCases.first { $0.ways.contains(line) }
    }
}
