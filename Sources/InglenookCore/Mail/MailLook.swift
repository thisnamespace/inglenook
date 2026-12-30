import Foundation

/// A date found in email, with every message that gives the same one, so Add or Skip settles them all.
/// In memory only, like the suggestion in it.
public struct MailFind: Sendable, Equatable, Identifiable {
    public var suggestion: MailSuggestion
    /// The display name on the email, for offering its sender afterwards. Never shown on its own.
    public var fromName: String?
    public var messageIDs: [String]

    public var id: String { suggestion.id }

    public init(suggestion: MailSuggestion, fromName: String? = nil, messageIDs: [String]? = nil) {
        self.suggestion = suggestion
        self.fromName = fromName
        self.messageIDs = messageIDs ?? [suggestion.id]
    }
}

/// Which emails to look at for dates, and when. Gmail does the searching, so only the emails that match
/// are ever fetched: those from a sender on the user's list, and those with one of `MailDates.keywords`.
public enum MailLook {
    public static let days = 30
    /// The most emails read at one look, newest first.
    public static let most = 25
    /// How long after a look, opening Inglenook doesn't look again.
    public static let pause: TimeInterval = 30 * 60

    public static func isDue(last: Date?, now: Date) -> Bool {
        guard let last else { return true }
        return now.timeIntervalSince(last) >= pause || now < last
    }

    /// Gmail searches, the senders on the list first. Sales and social mail is left out of the second:
    /// "party" and "club" are in most of it.
    public static func queries(senders: [KnownSender]) -> [String] {
        let recent = "in:inbox newer_than:\(days)d"
        let from = senders.map(\.domain).filter(isDomain).map { "from:\($0)" }
        let words = MailDates.keywords.map { "\"\($0.replacingOccurrences(of: "\"", with: ""))\"" }
        return (from.isEmpty ? [] : ["\(recent) {\(from.joined(separator: " "))}"])
            + ["\(recent) -category:promotions -category:social {\(words.joined(separator: " "))}"]
    }

    static func isDomain(_ text: String) -> Bool {
        text.contains(".") && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "." || $0 == "-") }
    }

    /// The emails to fetch, from what the searches found, in order: each once, and none dealt with before.
    public static func toRead(_ found: [[String]], handled: Set<String>) -> [String] {
        var seen = handled
        return Array(found.flatMap { $0 }.filter { seen.insert($0).inserted }.prefix(most))
    }

    /// Adds a find, or joins it to one already there for the same thing at the same time. The one with
    /// fewer warnings is shown, so a forged copy of the school's email never stands in for the school's.
    public static func adding(_ find: MailFind, to finds: [MailFind]) -> [MailFind] {
        var finds = finds
        guard let index = finds.firstIndex(where: { sameThing($0.suggestion, find.suggestion) }) else {
            finds.append(find)
            return finds.sorted { $0.suggestion.draft.start < $1.suggestion.draft.start }
        }
        let ids = finds[index].messageIDs + find.messageIDs.filter { !finds[index].messageIDs.contains($0) }
        if risk(find.suggestion) < risk(finds[index].suggestion) { finds[index] = find }
        finds[index].messageIDs = ids
        return finds
    }

    private static func sameThing(_ a: MailSuggestion, _ b: MailSuggestion) -> Bool {
        a.kind == b.kind && a.draft.start == b.draft.start && a.draft.isAllDay == b.draft.isAllDay
            && SenderChecks.squash(a.draft.title) == SenderChecks.squash(b.draft.title)
    }

    private static func risk(_ suggestion: MailSuggestion) -> Int {
        suggestion.provenance.warnings.count * 2 + (suggestion.provenance.senderCheck == .passed ? 0 : 1)
    }

    /// "2 dates in your email", on Home.
    public static func title(_ count: Int) -> String { "\(count) date\(count == 1 ? "" : "s") in your email" }
}
