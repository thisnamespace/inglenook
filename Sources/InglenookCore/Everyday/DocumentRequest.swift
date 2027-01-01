import Foundation

// "Make a PDF of this" (Michael's decision, 1 Jan 2027). Plain code reads it, before any brain is asked. It only takes
// words that point at what is already on the screen: anything else in them, such as a subject, a day or a list, makes it
// something to ask about, and it goes on as before.

public struct DocumentRequest: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case pdf, word, markdown }
    public enum Scope: Sendable, Equatable { case lastAnswer, conversation }

    public var kind: Kind
    public var scope: Scope

    public init(kind: Kind, scope: Scope) {
        self.kind = kind
        self.scope = scope
    }

    /// Words that ask politely and add nothing.
    private static let openings = [
        "ok ", "okay ", "and ", "now ", "then ", "so ", "right ", "please ", "can you ", "could you ", "will you ",
        "would you ", "can i have you ", "i want you to ", "i'd like you to ", "i would like you to "
    ]
    private static let making = ["make", "create", "save", "turn", "put", "export", "give me", "do me"]
    /// The words that point at what is here. Anything left over besides these and `filler` is something else.
    private static let whole: Set<String> = ["conversation", "everything", "all", "chat", "we've", "we", "our", "whole"]
    private static let filler: Set<String> = [
        "a", "an", "the", "as", "into", "in", "to", "of", "with", "for", "me", "us", "please", "thanks", "thank", "you",
        "what", "have", "found", "said", "discussed", "talked", "about", "this", "that", "it", "them", "these", "those",
        "answer", "reply", "last", "so", "far", "now", "too", "above", "up", "one", "just"
    ]

    public static func read(_ said: String) -> DocumentRequest? {
        var line = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { $0.isWhitespace || ",.!?;:".contains($0) }).joined(separator: " ")
        while let opening = openings.first(where: { line.hasPrefix($0) }) { line.removeFirst(opening.count) }
        guard let verb = making.first(where: { line == $0 || line.hasPrefix($0 + " ") }) else { return nil }
        var rest = " " + line.dropFirst(verb.count) + " "
        // Longest first, so "word document" isn't left as "word".
        var kind: Kind?
        let documents: [(String, Kind?)] = [
            ("word document", .word), ("word file", .word), ("word doc", .word), ("docx file", .word), ("docx", .word),
            ("markdown document", .markdown), ("markdown file", .markdown), ("markdown", .markdown), ("md file", .markdown), ("md", .markdown),
            ("pdf document", .pdf), ("pdf file", .pdf), ("pdf", .pdf), ("document", nil), ("file", nil), ("doc", nil),
            ("as word", .word), ("in word", .word), ("into word", .word)
        ]
        var named = false
        for (words, its) in documents where rest.contains(" " + words + " ") {
            rest = rest.replacingOccurrences(of: " " + words + " ", with: " ")
            kind = kind ?? its
            named = true
        }
        guard named else { return nil }
        let left = rest.split(separator: " ").map(String.init)
        guard left.allSatisfy({ whole.contains($0) || filler.contains($0) }) else { return nil }
        return DocumentRequest(kind: kind ?? .pdf, scope: left.contains(where: whole.contains) ? .conversation : .lastAnswer)
    }
}
