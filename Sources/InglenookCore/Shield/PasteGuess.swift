import Foundation

/// Words pasted into Ask's box are treated like a capture (Michael's answer 109, 28 Dec 2026): they
/// may be someone else's, so the question goes as handed over. Its amounts come out before a brain or
/// a web search sees it, and any change it brings waits for a tap (rule 4).
///
/// iOS doesn't tell a text field that a paste happened, so this looks at each change to the box: a
/// keyboard puts in a letter, or a word from a suggestion or autocorrect, at a time. More than one word
/// at once, not from Dictate or Talk, is taken as pasted. The keyboard's own dictation puts in several
/// words too, and those are the person's own, but only when iOS says the keyboard is dictating. When it
/// doesn't say so, they are taken as pasted: the stricter reading.
public enum PasteGuess {
    /// What iOS calls the keyboard's input mode while it dictates, in place of a language such as "en-GB".
    static let dictating = "dictation"

    /// Passed by a UI test that is about pasting.
    public static let testArgument = "-InglenookGuessesPastes"

    /// Whether the change from `old` to `new` is taken as pasted.
    /// - Parameter inputMode: the keyboard's input mode as the words arrived. Nil when it isn't known.
    public static func isPasted(from old: String, to new: String, inputMode: String?) -> Bool {
        inputMode != dictating && looksPasted(from: old, to: new)
    }

    /// Whether to look at all. A UI test types faster than anyone, and several words can land as one change, so there
    /// it is off unless the test is about pasting.
    public static func isOn(isUITest: Bool, arguments: [String]) -> Bool {
        !isUITest || arguments.contains(testArgument)
    }

    /// Whether going from `old` to `new` put in more than a keyboard does at once.
    static func looksPasted(from old: String, to new: String) -> Bool {
        let inserted = insertion(from: old, to: new)
        let words = inserted.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        return words.count >= 2 && inserted.trimmingCharacters(in: .whitespacesAndNewlines).count >= 6
    }

    /// What `new` has in place of `old`'s middle: what is left once the start and end they share are taken off.
    static func insertion(from old: String, to new: String) -> Substring {
        let a = Array(old), b = Array(new)
        var start = 0
        while start < a.count, start < b.count, a[start] == b[start] { start += 1 }
        var end = 0
        while end < a.count - start, end < b.count - start, a[a.count - 1 - end] == b[b.count - 1 - end] { end += 1 }
        let from = new.index(new.startIndex, offsetBy: start)
        let to = new.index(new.endIndex, offsetBy: -end)
        return new[from..<to]
    }
}
