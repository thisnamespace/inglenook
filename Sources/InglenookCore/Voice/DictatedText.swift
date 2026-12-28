import Foundation

/// The words in Ask's box while the mic is turning speech into text: what was typed before it was
/// tapped, then what has been heard. Nothing is sent: the box keeps the words for you to read,
/// change and send (Michael, 27 Dec 2026).
public struct DictatedText: Equatable, Sendable {
    /// What was in the box when the mic was tapped.
    public let before: String
    /// What the box should hold now.
    public private(set) var shown: String

    public init(before: String) {
        self.before = before
        shown = before
    }

    /// The box's words, now that `words` have been heard since the mic was tapped.
    public mutating func heard(_ words: String) -> String {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        if words.isEmpty {
            shown = before
        } else if before.isEmpty || before.last?.isWhitespace == true {
            shown = before + words
        } else {
            shown = before + " " + words
        }
        return shown
    }

    /// True once the box holds something else, typed or sent, so what is heard next mustn't replace it.
    public func wasChanged(to text: String) -> Bool { text != shown }
}
