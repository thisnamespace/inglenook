import Foundation
import InglenookCore

/// An answer made ready for the speech model: its phrases, each as the model's ids, with the pause
/// after it and how its last sound ends. Everything here is plain code, so it is tested on Linux;
/// the app hands each part to the model and plays what comes back.
public struct SpokenPart: Equatable, Sendable {
    public var text: String
    public var sounds: String
    public var tokens: [Int]
    /// For a greeting: the ids of it said before `PhrasePlan.carrier` ("please"), to be cut in the quiet gap
    /// before that word (`SpeechTail.cutAtGap`). `tokens` is the greeting alone, for when there is no gap.
    public var carried: [Int]?
    public var pause: Double
    public var ending: SpeechTail.Ending
}

public enum SpokenPlan {
    /// The parts of an answer for one voice.
    /// - Parameters:
    ///   - limit: the most ids one pass of the model takes, boundaries included.
    ///   - tagger: what each word is doing, if the platform can tell (Apple's NaturalLanguage can). It is
    ///     given a phrase with its numbers written out, and answers for each of `Phonemizer.words(in:)`.
    public static func parts(
        of text: String, accent: VoiceAccent, style: SpeakingStyle, phonemizer: Phonemizer,
        vocabulary: SpeechVocabulary, limit: Int = PhrasePlan.modelLimit,
        tagger: ((String) -> [WordTag?])? = nil
    ) -> [SpokenPart] {
        let styled = style.text(text)
        // The style is applied once, here, and not again to each phrase.
        var once = style
        once.fullWords = false
        once.oneExclamation = false
        once.dashBeforeTurn = false
        func sounds(_ phrase: String) -> String {
            phonemizer.sounds(for: phrase, accent: accent, style: once, tags: tagger?(SpokenNumbers.expand(phrase)) ?? [])
        }
        func fitted(_ tokens: [Int]) -> [Int] {
            tokens.count > limit ? Array(tokens.prefix(limit - 1)) + [SpeechVocabulary.boundary] : tokens
        }
        var parts: [SpokenPart] = []
        for phrase in PhrasePlan.phrases(in: styled) {
            for piece in PhrasePlan.fit(phrase, limit: limit, count: { vocabulary.count(sounds($0)) }) {
                let said = sounds(piece.text)
                let tokens = vocabulary.tokens(for: said)
                guard tokens.count > 2 else { continue }
                var carried: [Int]?
                if piece.ending == .greeting, let carriedText = PhrasePlan.carried(piece.text) {
                    let withCarrier = vocabulary.tokens(for: sounds(carriedText))
                    if withCarrier.count > tokens.count, withCarrier.count <= limit { carried = withCarrier }
                }
                parts.append(SpokenPart(text: piece.text, sounds: said, tokens: fitted(tokens), carried: carried,
                                        pause: piece.pause, ending: SpeechTail.ending(of: said)))
            }
        }
        return parts
    }
}
