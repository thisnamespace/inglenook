import Foundation
import InglenookCore
@testable import InglenookSpeech
import Testing

@Suite struct PhrasePlanTests {
    @Test func aGreetingAndAnOpenerGoOnTheirOwn() {
        let phrases = PhrasePlan.phrases(in: "Good morning! Now then, swimming is at half five. Bring a towel.")
        #expect(phrases.map(\.text) == ["Good morning!", "Now then,", "Swimming is at half five.", "Bring a towel."])
        #expect(phrases.map(\.pause) == [0.36, 0.24, 0.43, 0])
    }

    @Test func aGreetingMayCarryAName() {
        let phrases = PhrasePlan.phrases(in: "Good morning, Sam! It is a busy day.")
        #expect(phrases.first?.text == "Good morning, Sam!")
        #expect(phrases.first?.ending == .greeting)
        #expect(phrases.count == 2)
    }

    @Test func nowThenNeedsNoComma() {
        let phrases = PhrasePlan.phrases(in: "Now then the party is on Saturday.")
        #expect(phrases.map(\.text) == ["Now then", "The party is on Saturday."])
    }

    @Test func aWordThatOnlyLooksLikeAGreetingIsNotSplit() {
        #expect(PhrasePlan.phrases(in: "Morning swim is at seven.").count == 1)
        #expect(PhrasePlan.phrases(in: "Sorting the shed is on Sunday.").count == 1)
        #expect(PhrasePlan.phrases(in: "Nowhere is open.").count == 1)
    }

    @Test func commasStayInsideTheSentence() {
        let phrases = PhrasePlan.phrases(in: "Sam has swimming, Ella has piano, and Joe has football.")
        #expect(phrases.count == 1)
    }

    @Test func aSentenceGoesWholeUnlessItIsTooLongForOnePass() {
        let phrase = Phrase(text: "Sam has swimming at five, Ella has piano at six, and Joe has football at seven.", ending: .sentence)
        // Counting letters stands in for the model's ids.
        #expect(PhrasePlan.fit(phrase, limit: 510, count: { $0.count }) == [phrase])
        let pieces = PhrasePlan.fit(phrase, limit: 50, count: { $0.count })
        #expect(pieces.count > 1)
        #expect(pieces.allSatisfy { $0.text.count <= 50 })
        // Cut after a comma, with a comma's pause, and the last piece keeps the sentence's own.
        #expect(pieces[0].text.hasSuffix(","))
        #expect(pieces[0].pause == PhrasePlan.atComma)
        #expect(pieces.last?.pause == PhrasePlan.betweenSentences)
        // No word lost or repeated.
        #expect(pieces.map(\.text).joined(separator: " ") == phrase.text)
    }

    @Test func thePartsOfAnAnswerFitTheModel() {
        let text = "Good morning! " + String(repeating: "Swimming is at half past five on Tuesday, ", count: 12) + "and that is all."
        let parts = SpokenPlan.parts(of: text, accent: .british, style: .crispAndCheerful, phonemizer: Fixtures.phonemizer,
                                     vocabulary: Fixtures.vocabulary, limit: 128)
        #expect(parts.count > 2)
        #expect(parts.allSatisfy { $0.tokens.count <= 128 && $0.tokens.first == 0 && $0.tokens.last == 0 })
        #expect(parts.first?.pause == PhrasePlan.afterGreeting)
        #expect(parts.last?.pause == 0)
        #expect(parts.first?.ending == .soft)
    }

    @Test func theAnswerIsStyledOnce() {
        let parts = SpokenPlan.parts(of: "Hello! It's here! Isn't it?", accent: .british, style: .crispAndCheerful,
                                     phonemizer: Fixtures.phonemizer, vocabulary: Fixtures.vocabulary)
        #expect(parts.map(\.text) == ["Hello!", "It is here.", "Is it not?"])
    }
}

@Suite struct SpeechTailTests {
    static let rate = 24_000.0

    /// Half a second of a voiced vowel (a 180 Hz buzz with harmonics up to about 1.5 kHz) that dies away
    /// over 40 ms, then 0.2 s of the hiss the model leaves after it.
    static func vowelThenHiss(hiss: Float = 0.03) -> (samples: [Float], voiceEnd: Int) {
        var generator = SeededNoise(seed: 7)
        let voiced = Int(0.5 * rate), decay = Int(0.04 * rate), tail = Int(0.2 * rate)
        var samples: [Float] = []
        for n in 0..<(voiced + decay) {
            let t = Double(n) / rate
            var value = 0.0
            for harmonic in 1...8 { value += sin(2 * .pi * 180 * Double(harmonic) * t) / Double(harmonic) }
            let envelope = n < voiced ? 1.0 : 1.0 - Double(n - voiced) / Double(decay)
            samples.append(Float(0.25 * value * envelope))
        }
        for _ in 0..<tail { samples.append(generator.next() * hiss) }
        return (samples, voiced + decay)
    }

    @Test func theEndingIsReadFromTheLastSound() {
        #expect(SpeechTail.ending(of: "mˈɔːnɪŋ!") == .soft)
        #expect(SpeechTail.ending(of: "ðˈɛn,") == .soft)
        #expect(SpeechTail.ending(of: "fˈIv.") == .soft)
        #expect(SpeechTail.ending(of: "hˈɑːf pˈɑːst") == .stop)
        #expect(SpeechTail.ending(of: "ɹˈɛd") == .stop)
        #expect(SpeechTail.ending(of: "bˈʊks") == .other)
    }

    @Test func theHissAfterASoftEndingIsFilteredAway() {
        var (samples, voiceEnd) = Self.vowelThenHiss()
        let before = SpeechTail.bandPower(samples[voiceEnd...], sampleRate: Self.rate, from: 4000, to: 10_000)
        SpeechTail.finish(&samples, sampleRate: Self.rate, ending: .soft)
        let after = SpeechTail.bandPower(samples[voiceEnd...], sampleRate: Self.rate, from: 4000, to: 10_000)
        #expect(before > 0)
        // At least 30 dB less between 4 and 10 kHz once the voice has stopped.
        #expect(after < before / 1000, "4 to 10 kHz after the voice: \(before) before, \(after) after")
    }

    @Test func aPhraseIsLetFadeNeverCut() {
        let (original, voiceEnd) = Self.vowelThenHiss(hiss: 0)
        var samples = original
        SpeechTail.finish(&samples, sampleRate: Self.rate, ending: .soft)
        #expect(samples.count == original.count)
        // The vowel is untouched until well into its decay: nothing of the word is cut.
        let sure = voiceEnd - Int(0.03 * Self.rate)
        let changed = zip(original[..<sure], samples[..<sure]).map { abs($0 - $1) }.max() ?? 0
        #expect(changed < 0.02)
        // And it ends in silence, with no step: every sample after the fade is zero.
        #expect(samples.suffix(Int(0.05 * Self.rate)).allSatisfy { $0 == 0 })
    }

    @Test func aRealFinalTIsSoftenedALittle() {
        var generator = SeededNoise(seed: 3)
        // A burst of noise, as a final t is.
        var samples = (0..<Int(0.3 * Self.rate)).map { n -> Float in n < Int(0.24 * Self.rate) ? generator.next() * 0.3 : 0 }
        let original = samples
        let burst = (Int(0.18 * Self.rate))..<(Int(0.24 * Self.rate))
        let before = SpeechTail.bandPower(original[burst], sampleRate: Self.rate, from: 5000, to: 11_000)
        SpeechTail.finish(&samples, sampleRate: Self.rate, ending: .stop)
        let after = SpeechTail.bandPower(samples[burst], sampleRate: Self.rate, from: 5000, to: 11_000)
        // Softer, but still there.
        #expect(after < before)
        #expect(after > before / 10)
    }

    @Test func thePauseIsCountedFromWhereTheVoiceStops() {
        let (voice, voiceEnd) = Self.vowelThenHiss(hiss: 0)
        let quiet = voice.count - SpeechTail.audibleEnd(voice, sampleRate: Self.rate)
        #expect(quiet > 0)
        #expect(abs(SpeechTail.audibleEnd(voice, sampleRate: Self.rate) - voiceEnd) < Int(0.04 * Self.rate))
        let add = SpeechTail.silenceToAdd(after: voice, pause: 0.43, sampleRate: Self.rate)
        #expect(add + quiet == Int(0.43 * Self.rate))
        // Already quieter than the pause: nothing is added.
        #expect(SpeechTail.silenceToAdd(after: voice + [Float](repeating: 0, count: 24_000), pause: 0.43, sampleRate: Self.rate) == 0)
    }
}

/// The same noise every run.
struct SeededNoise {
    var state: UInt64
    init(seed: UInt64) { state = seed }
    mutating func next() -> Float {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Float(Double(state >> 33) / Double(1 << 31)) * 2 - 1
    }
}
