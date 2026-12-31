/// Return in the box sends, as the arrow on its key says. A box that grows to several lines puts a new line in
/// instead of submitting, so a new line just typed is read as Send. Words pasted in are left to be read first.
public enum ReturnToSend {
    /// The most the keyboard may put right in the word being typed as Return is pressed.
    static let correction = 6

    /// The words to send, when the change from `old` to `new` is Return being pressed. Nil otherwise.
    public static func words(from old: String, to new: String) -> String? {
        guard !old.isEmpty, lines(new) == lines(old) + 1 else { return nil }
        // One new line and nothing else, at the end or where the cursor was.
        if new.count == old.count + 1 {
            for index in new.indices where new[index] == "\n" {
                var without = new
                without.remove(at: index)
                if without == old { return old }
            }
        }
        // At the end, with the last word put right by the keyboard on the way.
        guard new.hasSuffix("\n"), abs(new.count - old.count - 1) <= correction else { return nil }
        let kept = old.lastIndex(of: " ").map { old[...$0] } ?? old.prefix(1)
        guard new.hasPrefix(kept) else { return nil }
        return String(new.dropLast())
    }

    private static func lines(_ text: String) -> Int { text.reduce(0) { $1.isNewline ? $0 + 1 : $0 } }
}
