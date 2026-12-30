import Foundation

/// What a brain is asked in the two parts of Shaping the day it can help with (`TaskSplitter` does them without one): "Break this down" on a to-do, and sorting
/// everything on your mind into tasks. Each is a question put through Ask in the user's name, so
/// the same rules hold: the brain proposes, and every reminder it drafts waits for a tap (rule 4).
public enum DayShaping {
    /// The longest text handed over. A brain dump can be long; a to-do's title is cut much sooner.
    public static let longestDump = 4000
    public static let longestTitle = 200

    /// "Break this down" on a to-do. The title may be someone else's words, from a shared list,
    /// so it is quoted, cut short and kept on one line, and the turn is handed over as text that
    /// must be confirmed.
    public static func breakDown(title: String) -> String? {
        let clean = oneLine(title, limit: longestTitle)
        guard !clean.isEmpty else { return nil }
        return "Break this to-do down into small steps, each one thing I can do in 15 minutes or less, in the order to do them. "
            + "Draft each step as a reminder for me to confirm, and say roughly how many minutes each takes. "
            + "The to-do is: \"\(clean)\""
    }

    /// Everything on your mind, as typed or said in Ask. Nil when there is nothing to sort.
    public static func brainDump(_ text: String) -> String? {
        let clean = String(text.trimmingCharacters(in: .whitespacesAndNewlines).prefix(longestDump))
        guard !clean.isEmpty else { return nil }
        return "Here is everything on my mind. Sort it into separate tasks. "
            + "Draft each task as a reminder for me to confirm, with a rough time in minutes, and leave out anything that isn't something to do. "
            + "Don't judge it or add tasks I didn't mention.\n\n\(clean)"
    }

    /// One line, with quotes made plain so the title can't close its own quotation.
    static func oneLine(_ text: String, limit: Int) -> String {
        let flat = text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .replacingOccurrences(of: "\"", with: "'")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(flat.prefix(limit))
    }
}
