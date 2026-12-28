import Foundation

/// Words pasted into Ask's box are treated like a capture (Michael's answer 109, 28 Dec 2026): they
/// may be someone else's, so the question goes as handed over. Its amounts come out before a brain or
/// a web search sees it, and any change it brings waits for a tap (rule 4).
///
/// iOS doesn't tell a text field that a paste happened, so this looks at each change to the box: a
/// keyboard puts in a letter, or a word from a suggestion or autocorrect, at a time. More than one word
/// at once, not from Dictate or Talk, is taken as pasted. The keyboard's own dictation can put in
/// several words too, and is then treated as pasted: the stricter reading, which only takes amounts out.
public enum PasteGuess {
    /// Whether going from `old` to `new` put in more than a keyboard does at once.
    public static func looksPasted(from old: String, to new: String) -> Bool {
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
