import Foundation

// When a question carries on in the conversation that is open, and when it starts a new one (Michael, 30 Dec
// 2026: "We are still adding all messages to the same conversation"). Until then only the New conversation
// button started one, so months of unrelated questions made one long thread. Plain code: how the words came
// and how long it has been, never what was said.

/// How a question came.
public enum ThreadWay: Sendable, Equatable, CaseIterable {
    /// Talk on home, To do or the Board, or Siri's "Talk to Inglenook".
    case talk
    /// Siri, a Shortcut, or a button on another screen handed the words over.
    case handedOver
    /// Typed, or said to Talk, in the conversation's own box: whoever it is has the conversation in front of them.
    case reply
    /// Later in the same spoken conversation, or a button under an answer.
    case sameConversation

    /// The way a turn of a spoken conversation came. However long a pause is, what is said next in the same
    /// one belongs with it.
    /// - Parameter turn: 1 for the first thing said.
    public static func spoken(turn: Int, begunBy way: ThreadWay) -> ThreadWay { turn <= 1 ? way : .sameConversation }
}

/// Which conversation a question goes in.
public enum ThreadStart: Sendable, Equatable {
    case carryOn
    case startNew
    /// A new one, though the old one was on screen: said in one line, with the way back to it.
    case startNewAndSaySo

    /// A question this soon after the last message follows on, wherever it is asked.
    public static let justNow: TimeInterval = 5 * 60
    /// A reply in the conversation this soon after follows on, whatever day it is, so midnight ends nothing.
    public static let aWhile: TimeInterval = 3 * 60 * 60

    /// - Parameters:
    ///   - last: when the last message in the open conversation was, asked or answered. Nil when it is empty.
    ///   - isPrivate: a private chat is open, which only its person or a lock ends: what is said next is never put
    ///     in an ordinary conversation because some time has passed.
    public static func decide(_ way: ThreadWay, last: Date?, now: Date, calendar: Calendar, isPrivate: Bool = false) -> ThreadStart {
        guard let last, !isPrivate else { return .carryOn }
        let age = now.timeIntervalSince(last)
        switch way {
        case .sameConversation:
            return .carryOn
        case .talk, .handedOver:
            // A clock put back leaves the last message in the future. A little is nothing; more can't be told.
            return abs(age) < justNow ? .carryOn : .startNew
        case .reply:
            return age < aWhile || calendar.isDate(last, inSameDayAs: now) ? .carryOn : .startNewAndSaySo
        }
    }
}

/// A conversation's own short title, for the list: the first thing asked, less the words everybody starts with.
public enum ConversationTitle {
    static let most = 48
    private static let openings = [
        "can you please ", "could you please ", "would you please ", "can you ", "could you ", "would you ", "will you ", "please ",
        "i need you to ", "i want you to ", "i would like you to ", "i'd like you to "
    ]

    public static func of(_ question: String) -> String {
        var line = question.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        // "Can you fix my calendar? There's lots of clashes" is about its first sentence.
        if let end = line.indices.first(where: { index in
            ".?!".contains(line[index]) && line.distance(from: line.startIndex, to: index) >= 8
                && line.index(after: index) < line.endIndex && line[line.index(after: index)] == " "
        }) { line = String(line[...end]) }
        let lowered = line.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if let opening = openings.first(where: { lowered.hasPrefix($0) }), line.count - opening.count >= 4 {
            line = String(line.dropFirst(opening.count))
            // It asks nothing any more.
            if line.hasSuffix("?") { line.removeLast() }
        }
        if line.hasSuffix(".") { line.removeLast() }
        line = line.prefix(1).uppercased() + line.dropFirst()
        guard line.count > most else { return line }
        let cut = line.prefix(most)
        let whole = cut.lastIndex(of: " ").map { cut[..<$0] } ?? cut
        return whole.trimmingCharacters(in: CharacterSet(charactersIn: " ,;:")) + "\u{2026}"
    }
}
