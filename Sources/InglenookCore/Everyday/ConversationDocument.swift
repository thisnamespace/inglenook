import Foundation

// A conversation as a document (Michael's decision, 1 Jan 2027). Put together here by plain code, each question as a
// heading with its answer under it. Claude writes it up instead only when every word of it is an everyday one that
// Claude has already seen, so nothing goes that hasn't gone before. Nothing here is kept.

public enum ConversationDocument {
    /// One answered turn of the conversation, as the screen has it.
    public struct Turn: Sendable, Equatable {
        /// As the screen shows it (`ShownAsk`).
        public var question: String
        public var reply: String
        public var sources: [AnswerSource]
        /// It went to the everyday lane, and Claude wrote its answer.
        public var isEverydayClaude: Bool
        /// It may hold a figure from Apple Health.
        public var sawHealth: Bool
        /// A change it proposed is still waiting for a tap.
        public var isWaiting: Bool
        /// A picture or a file went with it.
        public var hasFile: Bool

        public init(question: String, reply: String, sources: [AnswerSource] = [], isEverydayClaude: Bool = false,
                    sawHealth: Bool = false, isWaiting: Bool = false, hasFile: Bool = false) {
            self.question = question
            self.reply = reply
            self.sources = sources
            self.isEverydayClaude = isEverydayClaude
            self.sawHealth = sawHealth
            self.isWaiting = isWaiting
            self.hasFile = hasFile
        }
    }

    public struct Gathered: Sendable, Equatable {
        public var title: String
        public var text: String
        public var leftOutHealth: Bool
        public var isEmpty: Bool { text.isEmpty }
    }

    /// What Claude is asked, in place of a question. Fixed words.
    public static let instruction = "Write up our conversation above as one document to keep: a title as a # heading, then what we found under headings, with lists and tables where they help. Use only what was said above, and don't search for more. Don't mention this request."

    public static func gathered(turns: [Turn]) -> Gathered {
        let kept = turns.filter { !$0.sawHealth && !$0.isWaiting }
        let text = kept.map { turn in
            var parts = ["## " + turn.question.split(whereSeparator: \.isWhitespace).joined(separator: " "), under(turn.reply)]
            if !turn.sources.isEmpty { parts.append("Sources: " + turn.sources.map { "[\($0.title.filter { !"[]".contains($0) })](\($0.url))" }.joined(separator: ", ")) }
            return parts.joined(separator: "\n\n")
        }.joined(separator: "\n\n")
        return Gathered(title: kept.first.map { ConversationTitle.of($0.question) } ?? "", text: text,
                        leftOutHealth: turns.contains(where: \.sawHealth))
    }

    /// An answer's own headings sit under its question's. Not inside code.
    private static func under(_ reply: String) -> String {
        var inCode = false
        return reply.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: "\n", omittingEmptySubsequences: false).map { line -> String in
            if line.hasPrefix("```") { inCode.toggle() }
            return !inCode && line.hasPrefix("#") ? "##" + line : String(line)
        }.joined(separator: "\n")
    }

    /// Only an everyday conversation, answered by Claude from end to end, with Claude still the AI asked.
    /// - Parameters:
    ///   - history: how many earlier turns would go with the request.
    ///   - leftOut: anything on the screen wouldn't go with it.
    public static func mayBeWrittenUp(_ turns: [Turn], claudeNow: Bool, history: Int, leftOut: Bool) -> Bool {
        claudeNow && !leftOut && !turns.isEmpty && history <= EverydayRequest.maxHistoryTurns
            && turns.allSatisfy { $0.isEverydayClaude && !$0.sawHealth && !$0.isWaiting && !$0.hasFile }
    }

    /// Whether words say how much money, for the money lock.
    public static func saysAmounts(_ text: String) -> Bool {
        text.range(of: #"[£$€]\s?\d|\d\s?(?:pounds?\b|pence\b|p\b|GBP\b|euros?\b|dollars?\b)"#, options: [.regularExpression, .caseInsensitive]) != nil
    }

    // MARK: What Inglenook says

    public static let nothingYet = "There's nothing to put in a document yet. Ask me something first."
    public static let moneyLocked = "Money is locked. Unlock it to put amounts into a document."
    public static let healthLeftOut = "Answers with your health figures are left out."

    private static func name(_ kind: DocumentRequest.Kind) -> String {
        switch kind {
        case .pdf: "a PDF"
        case .word: "a Word document"
        case .markdown: "a Markdown file"
        }
    }

    public static func wroteUp(_ kind: DocumentRequest.Kind) -> String {
        "I've made \(name(kind)) of what we've found. Have a look before you share it."
    }

    /// - Parameter sent: Claude was asked and its answer wasn't used, so it can't say nothing was sent.
    public static func madeHere(_ kind: DocumentRequest.Kind, scope: DocumentRequest.Scope, sent: Bool, leftOutHealth: Bool) -> String {
        let what = scope == .conversation ? "this conversation together as \(name(kind))" : "that answer into \(name(kind))"
        var words = "I've put \(what)" + (sent ? ". Put together on this device." : " on this device. Nothing was sent.")
        if leftOutHealth { words += " " + healthLeftOut }
        return words
    }
}
