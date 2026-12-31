import Foundation

// Jobs the conversation doesn't take on (Michael, 31 Dec 2026: "for expensive tasks like create me a game or coding etc
// block it and recommend claude directly"). Building a game, an app or a website takes many long answers on the family's
// key, and the Claude app can build it, run it and fix it. Plain code reads the words and nothing is sent. A question
// about code, a formula, homework or a game to play with the children is still answered.

public enum EverydayTooBig: String, CaseIterable, Sendable {
    /// Something that runs: a game, an app, a website, a program.
    case building
    /// A book, or thousands of words.
    case longWriting

    public static func read(_ said: String) -> EverydayTooBig? {
        let line = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        // "How do I make an app?" and "What is a website?" are questions, and are answered.
        if has(#"^(?:how|what|why|when|where|who|which|is|are|does|do|did|should|has|have)\b"#, line) { return nil }
        let make = #"\b(?:create|make|build|code|program|develop|design|write|generate)(?: up)? (?:me |us )?(?:a|an|my|our|some|the)?\s?(?:[\w-]+ ){0,4}?"#
        if has(make + #"(?:apps?|website|web ?site|web ?page|web ?app|webpage|software|program|script|plug-?in|browser extension|chat ?bot|bot|dashboard|database|api|macro|source code|simulator|video game|computer game)\b"#, line),
           !has(#"\b(?:tv|television|training|exercise|workout|fitness|reading|play|drama|theatre|radio|speech|film|movie|video) (?:script|program)\b|\bdress code\b|\bqr code\b|\b(?:exercise|training|workout|running|study|revision) program\b|\bscript for\b|\b(?:list|names?|ideas?|poster|email|letter|review|advert|post|message|picture|drawing) (?:\w+ )?(?:of|for|to|about)\b"#, line) { return .building }
        if has(make + #"game\b"#, line), !has(playedByPeople, line) { return .building }
        if has(#"\b(?:write|create|generate)\b.*\b(?:novel|whole book|entire book|full book|full-length)\b"#, line) { return .longWriting }
        if let words = thousands(in: line), words >= 3_000, has(#"\b(?:write|create|generate|give me|make)\b"#, line) { return .longWriting }
        return nil
    }

    /// A game people play with each other, and nothing to run.
    private static let playedByPeople = #"\b(?:make up|party|board|card|drinking|outdoor|indoor|garden|rainy|treasure|word|guessing|memory|team|playground|car|travel|christmas|family|quiz|maths|spelling|reading|kids to play|children to play|to play (?:with|in|at|on)|at home|for (?:the|my|our) (?:kids|children|son|daughter|class|toddler|party))\b"#

    private static func thousands(in line: String) -> Int? {
        guard let range = line.range(of: #"\b\d{1,3}(?:,\d{3})+(?=[ -]words?\b)|\b\d{4,}(?=[ -]words?\b)"#, options: .regularExpression) else { return nil }
        return Int(line[range].filter(\.isNumber))
    }

    private static func has(_ pattern: String, _ line: String) -> Bool { line.range(of: pattern, options: .regularExpression) != nil }

    /// What is said in place of an answer. Nothing has been sent.
    public var words: String {
        switch self {
        case .building:
            "That's one for the Claude app. It can build it, run it and fix it with you, and here it would cost a lot on your key for a worse result. "
                + "I can help you plan it first, or explain a piece of code."
        case .longWriting:
            "That's a very long piece, so it's one for the Claude app, where you can work on it over time. Here it would cost a lot on your key. "
                + "I can write an outline, or one short part of it."
        }
    }
}
