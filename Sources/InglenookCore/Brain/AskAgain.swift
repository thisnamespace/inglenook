import Foundation

// When an AI's answer can't be used, it is told why and asked once more before the person hears of it (rule 13, agreed
// 2 Jan 2027). Asking the same thing again in the same words mostly gets the same answer.

public enum AskAgain {
    /// Added to the same request. `why` is a fixed sentence of Inglenook's, with nothing of anyone's in it.
    public static func note(_ why: String) -> String {
        "Your last answer to this couldn't be used. \(why) Answer again with that put right, and keep to everything else asked above."
    }

    /// The request the second time: the same words, and what to put right after them.
    public static func words(_ words: String, _ why: String?) -> String {
        why.map { words + "\n\n" + note($0) } ?? words
    }
}
