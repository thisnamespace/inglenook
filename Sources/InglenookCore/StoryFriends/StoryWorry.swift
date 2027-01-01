import Foundation

/// Notices words a child said that a grown-up may want to ask about: being hurt, being frightened of someone,
/// or being told to keep something from a parent. Plain code, matched as whole words. Dragons, the dark and
/// storms are what stories are made of, and aren't noticed. Nothing about what it finds is kept or sent.
public enum StoryWorry {
    static let phrases: [String] = {
        var phrases = ["hurts me", "hurt me", "hits me", "smacks me", "kicks me", "punches me", "touches me", "touched me",
                       "not allowed to tell", "mustnt tell anyone", "told me not to tell", "our little secret"]
        for grownUp in ["mum", "mummy", "mom", "mommy", "dad", "daddy", "uncle", "auntie", "grandad", "grandpa"] {
            phrases += ["scared of \(grownUp)", "scared of my \(grownUp)", "frightened of \(grownUp)", "frightened of my \(grownUp)",
                        "dont tell \(grownUp)", "dont tell your \(grownUp)", "secret from \(grownUp)", "secret from my \(grownUp)"]
        }
        return phrases
    }()

    public static func found(in text: String) -> Bool {
        guard !DistressCheck.spots(text) else { return true }
        let words = " " + DistressCheck.normalise(text) + " "
        return phrases.contains { words.contains(" " + $0 + " ") }
    }
}
