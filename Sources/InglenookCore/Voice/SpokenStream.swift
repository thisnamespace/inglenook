import Foundation

/// An answer read aloud while it is still being written (Michael, 27 Dec 2026): what to say next, each
/// time there are more words and each time the voice has finished what it had. Everything new goes as
/// one piece, so there are few joins to hear.
public struct SpokenStream: Equatable, Sendable {
    /// What has been given to the voice so far.
    private var said = ""
    /// What there is to say so far.
    private var words = ""
    /// The answer is whole, so once this is said it is over.
    public private(set) var isWhole = false
    public private(set) var isSaying = false

    public init() {}

    /// More of the answer has been written. `sofar` is all of it from the start.
    public mutating func add(_ sofar: String) {
        guard !isWhole else { return }
        words = sofar
    }

    /// The answer is here. It may not start with the words that were said, as when a change was refused
    /// and its own words were replaced: then all of it is said.
    /// - Parameter closing: the voice's own few words after an answer.
    public mutating func finish(_ answer: String, closing: String = "") {
        if !answer.hasPrefix(said) { said = "" }
        words = answer + closing
        isWhole = true
    }

    /// The next piece to say, or nil when there is nothing yet or something is still being said.
    public mutating func next() -> String? {
        guard !isSaying else { return nil }
        let rest = words.hasPrefix(said) ? String(words.dropFirst(said.count)) : ""
        guard rest.contains(where: { $0.isLetter || $0.isNumber }) else { return nil }
        said = words
        isSaying = true
        return rest.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The voice has finished what `next` gave it.
    public mutating func pieceSaid() { isSaying = false }

    /// All of it has been said.
    public var isOver: Bool { isWhole && !isSaying }
}
