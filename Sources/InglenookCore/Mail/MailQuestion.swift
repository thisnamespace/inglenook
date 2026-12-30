import Foundation

/// "Has the school emailed about the trip?", read by plain code and answered from Gmail on this device,
/// whatever brain is chosen: no brain is asked, and the answer is never history for one. It takes a
/// question only when it is wholly one of these shapes, as `DiaryQuestion` does.
public struct MailQuestion: Hashable, Sendable {
    /// "the school", as it was said, or nil for anyone.
    public var who: String?
    /// "the trip", or nil for anything.
    public var about: String?

    public init(who: String? = nil, about: String? = nil) {
        self.who = who
        self.about = about
    }

    /// "Did I get an email about the trip?" comes before "Did Gran email?", or the asker would be the sender.
    private static let shapes: [(pattern: String, who: Int, about: Int)] = [
        // "Is there an email from the school about the trip?", "Any emails from Gran?"
        ("^(?:(?:is|are|was|were) there )?(?:any|an|some)(?: new)? e-?mails? from (.+?)(?: (?:about|regarding) (.+?))?$", 1, 2),
        ("^(?:have|did) (?:i|we) (?:had|have|got|get|received|receive) (?:any|an)(?: new)? e-?mails? from (.+?)(?: (?:about|regarding) (.+?))?$", 1, 2),
        // "Are there any emails about the trip?"
        ("^(?:(?:is|are|was|were) there |(?:have|did) (?:i|we) (?:had|have|got|get|received|receive) )?(?:any|an)(?: new)? e-?mails? (?:about|regarding) (.+?)$", 0, 1),
        // "Has the school emailed me about the trip?", "Did Gran email?"
        ("^(?:has|have|did) (.+?) (?:emailed|e-mailed|email|e-mail|sent (?:me |us )?(?:an |any )?e-?mails?)(?: (?:me|us))?(?: (?:about|regarding) (.+?))?$", 1, 2),
        // "When did the school email about the trip?", "What did the school email about?"
        ("^(?:when|what) did (.+?) e-?mail(?: (?:me|us))?(?: about(?: (.+?))?)?$", 1, 2)
    ]

    private static let anyone: Set<String> = ["anyone", "anybody", "someone", "somebody", "they", "he", "she", "it", "you", "i", "we", "who"]

    public static func read(_ text: String) -> MailQuestion? {
        guard text.count <= 120, text.filter({ $0 == "?" }).count <= 1 else { return nil }
        var line = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ?.!,"))
        for ending in [" yet", " lately", " recently", " please"] where line.hasSuffix(ending) { line.removeLast(ending.count) }
        for shape in shapes {
            guard let match = MailDates.matches(shape.pattern, in: line).first else { continue }
            let who = shape.who == 0 ? nil : words(MailDates.text(match, shape.who, line))
            let about = words(MailDates.text(match, shape.about, line))
            let question = MailQuestion(who: who.flatMap { anyone.contains($0) ? nil : $0 }, about: about)
            // "Has anyone emailed?" would be the whole inbox.
            return question.who == nil && question.about == nil ? nil : question
        }
        return nil
    }

    /// Only plain words, so nothing said becomes one of Gmail's search instructions.
    private static func words(_ text: String?) -> String? {
        guard let text else { return nil }
        let kept = String(text.map { $0.isLetter || $0.isNumber || $0 == "'" || $0 == "-" || $0 == "@" || $0 == "." ? $0 : " " })
        let line = kept.split(separator: " ").joined(separator: " ")
        return line.isEmpty || line.count > 60 ? nil : line
    }

    private static let small: Set<String> = ["the", "a", "an", "my", "our", "his", "her", "their", "your", "this", "that", "next", "last", "on", "for",
                                             "in", "at", "to", "of", "and", "about", "from", "week", "day"]

    static func terms(_ text: String?) -> [String] {
        (text ?? "").split(separator: " ").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: "-.'")) }
            .filter { !$0.isEmpty && !small.contains($0) }
    }

    /// The search for Gmail: from any sender on the list whose name has the words, or anyone whose name
    /// or address does, with every word it is about. Nil when nothing is left to look for.
    public func query(senders: [KnownSender]) -> String? {
        let from = Self.terms(who), topic = Self.terms(about)
        guard !from.isEmpty || !topic.isEmpty else { return nil }
        var parts = ["newer_than:\(MailLook.days)d"]
        if !from.isEmpty {
            let name = SenderChecks.squash(from.joined())
            let known = senders.filter { MailLook.isDomain($0.domain) && SenderChecks.squash($0.name).contains(name) }.map { "from:\($0.domain)" }
            parts.append("{" + (known + ["from:(\(from.joined(separator: " ")))"]).joined(separator: " ") + "}")
        }
        parts += topic.map { "\"\($0)\"" }
        return parts.joined(separator: " ")
    }

    /// "from the school about the trip".
    var phrase: String {
        [who.map { "from \($0)" }, about.map { "about \($0)" }].compactMap { $0 }.joined(separator: " ")
    }
}

/// The words for an answer to `MailQuestion`.
public enum MailAnswer {
    /// How many emails are fetched for one question, and how many of them are named.
    public static let most = 5
    static let named = 3

    /// Built from the headers alone: who, when and the subject, with a warning when the sender isn't who
    /// it says. A security message is never read out: it is counted, and that is all.
    public static func words(_ question: MailQuestion, found: [MailSummary], senders: [KnownSender], calendar: Calendar) -> String {
        let shown = found.filter { !$0.isSecurityMessage }.sorted { $0.date > $1.date }
        guard !shown.isEmpty else {
            if !found.isEmpty { return "There is an email \(question.phrase), but it looks like a security message, so Inglenook left it alone. Look for it in Gmail." }
            return "No email \(question.phrase) in the last \(MailLook.days) days that Inglenook can see."
        }
        var lines = [shown.count == 1 ? "Yes, one email \(question.phrase)." : "Yes, \(shown.count == most ? "at least " : "")\(shown.count) emails \(question.phrase)."]
        for message in shown.prefix(named) {
            let subject = message.subject.isEmpty ? "with no subject" : "\u{201C}\(String(message.subject.prefix(120)))\u{201D}"
            var line = "\(day(message.date, calendar: calendar)), \(message.sender): \(subject)."
            let warnings = SenderChecks.warnings(for: message, knownSenders: senders)
            if !warnings.isEmpty { line += " Take care: " + warnings.map(\.text).joined(separator: " ") }
            lines.append(line)
        }
        return lines.joined(separator: "\n")
    }

    static func day(_ date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: date)
    }
}
