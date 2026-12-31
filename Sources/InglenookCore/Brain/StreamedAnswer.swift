import Foundation

// An answer shown as it is written (Michael, 27 Dec 2026). The brain writes one JSON object with the
// words first and any changes after them, so three things happen here, all plain code: a provider's
// events are put back together into that text (`BrainStream`), the words are read out of the half of
// it that has come (`PartialReply`), and only whole sentences that claim nothing are let through
// (`StreamedWords`). The whole answer is still read by `BrainReply.parse` once it has all come, and
// every change still goes through `ActionValidator` (rule 4): nothing here reads an action.

/// One provider's answer, put together line by line from what it streams.
public struct BrainStream: Sendable {
    public let kind: BrainKind
    /// Everything the brain has written so far.
    public private(set) var text = ""
    /// The provider said this is all of it. Without that, the connection ended part-way.
    public private(set) var finished = false
    /// It stopped for want of room: see `BrainRequest.wasCutOff`.
    public private(set) var cutOff = false
    /// What the provider says it has used so far (`CostBook`).
    public private(set) var usage: UsageMeter

    public init(kind: BrainKind) {
        self.kind = kind
        usage = UsageMeter(kind: kind)
    }

    /// Reads one line. True when it added words.
    public mutating func read(_ line: String) throws -> Bool {
        var line = line.trimmingCharacters(in: .whitespacesAndNewlines)
        if kind != .ollama {
            // Server-sent events: only the data lines matter, and each holds one JSON object.
            guard line.hasPrefix("data:") else { return false }
            line = line.dropFirst(5).trimmingCharacters(in: .whitespaces)
            if line == "[DONE]" {
                finished = true
                return false
            }
        }
        guard !line.isEmpty, let data = line.data(using: .utf8),
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return false }
        usage.read(json)
        if let problem = Self.problem(in: json) { throw problem }
        let added: String?
        switch kind {
        case .onDevice, .privateCloud:
            added = nil
        case .claude:
            let delta = json["delta"] as? [String: Any]
            switch json["type"] as? String {
            case "content_block_delta" where delta?["type"] as? String == "text_delta":
                added = delta?["text"] as? String
            case "message_delta":
                if delta?["stop_reason"] as? String == "max_tokens" { cutOff = true }
                added = nil
            case "message_stop":
                finished = true
                added = nil
            default:
                added = nil
            }
        case .openAI:
            let choice = (json["choices"] as? [[String: Any]])?.first
            if let reason = choice?["finish_reason"] as? String {
                finished = true
                if reason == "length" { cutOff = true }
            }
            added = (choice?["delta"] as? [String: Any])?["content"] as? String
        case .gemini:
            let candidate = (json["candidates"] as? [[String: Any]])?.first
            if let reason = candidate?["finishReason"] as? String {
                finished = true
                if reason == "MAX_TOKENS" { cutOff = true }
            }
            let parts = (candidate?["content"] as? [String: Any])?["parts"] as? [[String: Any]]
            added = parts?.compactMap { $0["text"] as? String }.joined()
        case .ollama:
            if json["done"] as? Bool == true {
                finished = true
                if json["done_reason"] as? String == "length" { cutOff = true }
            }
            added = (json["message"] as? [String: Any])?["content"] as? String
        }
        guard let added, !added.isEmpty else { return false }
        text += added
        return true
    }

    /// The whole answer, once the lines have ended.
    public func whole() throws -> String {
        guard finished else { throw BrainError.unreadableResponse("the answer stopped part-way. Try asking again.") }
        guard !text.isEmpty else { throw BrainError.unreadableResponse("no text in reply") }
        return text
    }

    /// An error sent in place of the rest of the answer, after it had started well.
    private static func problem(in json: [String: Any]) -> BrainError? {
        guard let error = json["error"] else { return nil }
        let details = error as? [String: Any]
        let message = details?["message"] as? String ?? error as? String ?? ""
        let busy = ["overloaded_error", "rate_limit_error"].contains(details?["type"] as? String ?? "")
        return .provider(status: busy ? 429 : details?["code"] as? Int ?? 500, message: String(message.prefix(300)))
    }
}

/// The words of an answer that is only half here.
public struct PartialReply: Equatable, Sendable {
    public let words: String
    /// The words are all here, though changes may still be coming after them.
    public let finished: Bool

    public init(words: String, finished: Bool) {
        self.words = words
        self.finished = finished
    }

    /// Reads them out of what the brain has written so far. Nil unless it is the object Inglenook
    /// asked for with "reply" first: anything else waits for `BrainReply.parse`, which reads the whole.
    public init?(in raw: String) {
        var rest = Substring(raw).drop(while: \.isWhitespace)
        if rest.hasPrefix("```") {
            guard let brace = rest.firstIndex(of: "{"), rest[..<brace].allSatisfy({ $0 == "`" || $0.isLetter || $0.isWhitespace }) else { return nil }
            rest = rest[brace...]
        }
        for mark in ["{", "\"reply\"", ":", "\""] {
            guard rest.hasPrefix(mark) else { return nil }
            rest = rest.dropFirst(mark.count)
            if mark != "\"" { rest = rest.drop(while: \.isWhitespace) }
        }
        // As far as the closing quote, or as far as it has come, less an escape cut in half.
        var inside = ""
        var pending = ""
        var closed = false
        for character in rest.unicodeScalars {
            if pending.isEmpty {
                if character == "\"" { closed = true; break }
                if character == "\\" { pending = "\\" } else { inside.unicodeScalars.append(character) }
                continue
            }
            pending.unicodeScalars.append(character)
            let isUnicode = pending.hasPrefix("\\u")
            if !isUnicode || pending.unicodeScalars.count == 6 {
                inside += pending
                pending = ""
            }
        }
        guard let words = Self.decoded(inside) ?? Self.decoded(Self.withoutHalfAPair(inside)) else { return nil }
        // JSON written inside the words is read whole, at the end.
        let start = words.drop(while: \.isWhitespace)
        guard !start.hasPrefix("{"), !start.hasPrefix("```") else { return nil }
        self.init(words: words, finished: closed)
    }

    private static func decoded(_ inside: String) -> String? {
        // A brain sometimes writes a real line break where JSON wants "\n".
        let tidy = inside.replacingOccurrences(of: "\r", with: "").replacingOccurrences(of: "\n", with: "\\n")
            .replacingOccurrences(of: "\t", with: "\\t")
        guard let data = "[\"\(tidy)\"]".data(using: .utf8) else { return nil }
        return (try? JSONDecoder().decode([String].self, from: data))?.first
    }

    /// An emoji written as two escapes, with only the first here, can't be read yet.
    private static func withoutHalfAPair(_ inside: String) -> String {
        guard let last = inside.range(of: "\\u", options: .backwards) else { return inside }
        return String(inside[..<last.lowerBound])
    }
}

/// Which of the words so far may show before the answer is whole.
public enum StreamedWords {
    /// Whole sentences only, so a label such as "Child B" is never cut in half and nothing reads as
    /// a broken thought. It stops before the first sentence that could be claiming a change, such as
    /// "Adding it now.": whether that is so is decided once the whole answer is here (rule 4).
    /// - Parameter canChange: false for an answer that can't change anything, such as an everyday one. "Put the pan on."
    ///   claims nothing there, so every whole sentence shows.
    public static func safe(_ partial: PartialReply, canChange: Bool = true) -> String {
        var shown = ""
        for sentence in sentences(in: partial.words, finished: partial.finished) {
            guard !canChange || !mayClaimAChange(sentence) else { break }
            shown += sentence
        }
        return shown.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The sentences that have ended, each with the space after it. A full stop has ended one only
    /// once a space follows, so "5.30" isn't cut at "5.".
    static func sentences(in text: String, finished: Bool) -> [String] {
        var result: [String] = []
        var current = ""
        var ended = false
        for character in text {
            if ended, !character.isWhitespace {
                result.append(current)
                current = ""
                ended = false
            }
            if character.isNewline || (character.isWhitespace && endsASentence(current)) { ended = true }
            current.append(character)
        }
        if ended || finished { result.append(current) }
        return result.filter { !$0.isEmpty }
    }

    private static func endsASentence(_ text: String) -> Bool {
        let words = text.trimmingCharacters(in: CharacterSet(charactersIn: "\"'\u{201D}\u{2019})"))
        guard let last = words.last, ".!?".contains(last) else { return false }
        guard last == "." else { return true }
        let word = words.dropLast().split(whereSeparator: \.isWhitespace).last.map { $0.lowercased() } ?? ""
        return !["mr", "mrs", "ms", "dr", "st", "vs", "etc", "approx", "e.g", "i.e"].contains(word)
    }

    /// Words an answer says it has done something with, or is about to: "Added.", "I'm moving it",
    /// "I'll book it", "That's in the calendar now." Broad on purpose, since a sentence held back
    /// shows a moment later, and one shown too soon could say a change was made when it was refused.
    /// Not "address" or "movie", so an ordinary answer isn't held.
    private static let claims: Set<String> = {
        var words: Set<String> = ["i'll", "i've", "i'm", "now", "done", "sent", "sending", "set", "setting", "put", "putting",
                                  "made", "making", "planned", "planning", "logged", "logging", "swapped", "swapping"]
        for verb in ["add", "create", "delete", "remove", "move", "change", "update", "cancel", "book", "schedule", "save",
                     "tick", "mark", "propose", "confirm", "rename", "record", "remember", "note", "sort", "clear", "remind"] {
            let stem = verb.hasSuffix("e") ? String(verb.dropLast()) : verb
            words.formUnion([stem + "ed", stem + "ing"])
        }
        return words.union(["cancelled", "cancelling"])
    }()

    static func mayClaimAChange(_ sentence: String) -> Bool {
        let words = sentence.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split { !$0.isLetter && $0 != "'" }.map(String.init)
        if words.contains(where: claims.contains) { return true }
        return zip(words, words.dropFirst()).contains { $0 == "i" && ["will", "have", "am"].contains($1) }
    }
}
