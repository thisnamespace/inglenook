import Foundation

/// What the family calls the assistant (Michael, 27 Dec 2026): the app is Inglenook, and the assistant in
/// it may be Mary. Only a name. The badge under an answer still says which model gave it, and Siri still
/// needs "Inglenook" or "Ingle", which are the only names iOS knows the app by.
public enum AssistantName {
    public static let standard = "Inglenook"
    public static let maxLength = 20

    public enum Problem: Error, Equatable, Sendable {
        case tooLong, notAName, someoneHere(String), anotherAssistant(String)

        public var message: String {
            switch self {
            case .tooLong: "Keep it to \(AssistantName.maxLength) letters."
            case .notAName: "Use letters only, such as Mary or Mr Finch."
            case .someoneHere(let name): "\(name) is in your family, so Inglenook couldn't tell who you meant."
            case .anotherAssistant(let name): "\(name) is another company's assistant. The name mustn't suggest that it is the one answering."
            }
        }
    }

    /// Names that would say something untrue about who is answering.
    private static let taken: Set<String> = ["claude", "anthropic", "chatgpt", "gpt", "openai", "gemini", "google", "copilot", "siri", "alexa", "cortana", "bixby", "grok", "llama", "ollama", "apple", "amazon", "microsoft"]

    /// The name as it is kept, or nil to go back to Inglenook.
    /// - Parameter family: the names in Settings, People and invites. "Mary swims on Tuesday" must mean one Mary.
    public static func checked(_ typed: String, family: [String]) throws -> String? {
        let name = ProfileText.oneLine(typed)
        guard !name.isEmpty, ProfileText.folded(name) != ProfileText.folded(standard) else { return nil }
        guard name.count <= maxLength else { throw Problem.tooLong }
        guard name.contains(where: \.isLetter),
              name.allSatisfy({ $0.isLetter || $0 == " " || $0 == "-" || $0 == "'" || $0 == "\u{2019}" || $0 == "." }) else { throw Problem.notAName }
        let words = ProfileText.folded(name).split { !$0.isLetter }.map(String.init)
        if let word = words.first(where: taken.contains) { throw Problem.anotherAssistant(word.prefix(1).uppercased() + word.dropFirst()) }
        if let person = family.first(where: { ProfileText.folded($0).split(separator: " ").first.map(String.init) == words.first }) {
            throw Problem.someoneHere(person)
        }
        return name
    }

    /// Words a request starts with, so "Mary what's on today" is spoken to Mary and "Mary needs new shoes"
    /// is about her.
    private static let starts: Set<String> = ["what", "whats", "when", "whens", "where", "wheres", "who", "whos", "why", "how", "hows", "which", "can", "could", "would", "will", "should",
                                              "shall", "is", "are", "was", "were", "do", "does", "did", "have", "has", "am", "add", "remind", "tell", "show", "find", "plan", "make", "put", "move", "change",
                                              "cancel", "delete", "set", "start", "stop", "turn", "play", "search", "look", "please", "read", "write", "help", "give", "let", "lets", "book", "order", "check", "any"]

    /// The question without the name it was addressed to: "Hey Mary, what's on?" is "what's on?". So a name
    /// said to the assistant is never taken for a person, by a brain or the shield.
    public static func removingAddress(from question: String, name: String?) -> String {
        for called in [name, standard, "Ingle"].compactMap({ $0 }) {
            let pattern = #"^\s*((?:hey|hi|hello|ok|okay)[\s,]+)?"# + NSRegularExpression.escapedPattern(for: called) + #"(?![\p{L}'\x{2019}])\s*([,.!?:]*)\s*"#
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
                  let match = regex.firstMatch(in: question, range: NSRange(question.startIndex..., in: question)),
                  let whole = Range(match.range, in: question) else { continue }
            let rest = String(question[whole.upperBound...])
            guard !rest.isEmpty else { return question }
            let next = rest.lowercased().replacingOccurrences(of: "\u{2019}", with: "").replacingOccurrences(of: "'", with: "").prefix { $0.isLetter }
            let addressed = match.range(at: 1).location != NSNotFound || match.range(at: 2).length > 0 || starts.contains(String(next))
            return addressed ? rest.prefix(1).uppercased() + rest.dropFirst() : question
        }
        return question
    }

    /// The first line of the brain's instructions.
    static func introduction(_ name: String?) -> String {
        guard let name else { return "You are Inglenook, a family assistant." }
        return "You are \(name), the family's assistant in an app called Inglenook. If asked your name, say \(name). If asked which AI or company you are, say the app shows that under each answer."
    }
}
