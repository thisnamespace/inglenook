import Foundation
import InglenookCore
@testable import InglenookSpeech
import Testing

// The pacing settled with Michael at 17:30 UTC, 26 Dec 2026: a greeting stands alone with about
// 0.25 s after it, an opener runs on into what follows, and about 0.4 s between sentences.

@Suite struct PhrasePlanTests {
    @Test func aGreetingStandsAloneAndAnOpenerRunsOn() {
        let phrases = PhrasePlan.phrases(in: "Good morning! Now then, swimming is at half five. Bring a towel.")
        #expect(phrases.map(\.text) == ["Good morning!", "Now then, swimming is at half five.", "Bring a towel."])
        #expect(phrases.map(\.pause) == [0.25, 0.4, 0])
    }

    @Test func aGreetingMayCarryAName() {
        let phrases = PhrasePlan.phrases(in: "Good morning, Sam! It is a busy day.")
        #expect(phrases.first?.text == "Good morning, Sam!")
        #expect(phrases.first?.ending == .greeting)
        #expect(phrases.count == 2)
    }

    @Test func anOpenerIsNeverSplitOff() {
        #expect(PhrasePlan.phrases(in: "Now then the party is on Saturday.").map(\.text) == ["Now then the party is on Saturday."])
        #expect(PhrasePlan.phrases(in: "Right, three things today.").count == 1)
        #expect(PhrasePlan.phrases(in: "Oh, and bring a coat.").count == 1)
    }

    @Test func aWordThatOnlyLooksLikeAGreetingIsNotSplit() {
        #expect(PhrasePlan.phrases(in: "Morning swim is at seven.").count == 1)
        #expect(PhrasePlan.phrases(in: "Hiking is on Sunday.").count == 1)
    }

    @Test func aGreetingAloneIsStillAGreeting() {
        let phrases = PhrasePlan.phrases(in: "Good morning!")
        #expect(phrases.map(\.text) == ["Good morning!"])
        #expect(phrases.first?.ending == .greeting)
        #expect(phrases.first?.pause == 0)
    }

    @Test func aGreetingIsSaidAsIfAWordFollows() {
        #expect(PhrasePlan.carried("Good morning!") == "Good morning, please.")
        #expect(PhrasePlan.carried("Good morning, Sam!") == "Good morning, Sam, please.")
        #expect(PhrasePlan.carried("Hello,") == "Hello, please.")
    }

    /// "Hey" has no gap before the next word, so it is said plainly.
    @Test func heyIsSaidPlainly() throws {
        #expect(PhrasePlan.carried("Hey!") == nil)
        #expect(PhrasePlan.carried("Hey Sam,") == nil)
        let parts = SpokenPlan.parts(of: "Hey! Swimming is at five.", accent: .british, style: .crispAndCheerful,
                                     phonemizer: Fixtures.phonemizer, vocabulary: Fixtures.vocabulary)
        let greeting = try #require(parts.first)
        #expect(greeting.text == "Hey!")
        #expect(greeting.carried == nil)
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
        #expect(parts.first?.ending == .other)
    }

    @Test func onlyAGreetingIsGivenTheWordAfterIt() throws {
        let parts = SpokenPlan.parts(of: "Good morning! Now then, swimming is at half past five.", accent: .british,
                                     style: .crispAndCheerful, phonemizer: Fixtures.phonemizer, vocabulary: Fixtures.vocabulary)
        #expect(parts.map(\.text) == ["Good morning!", "Now then, swimming is at half past five."])
        let greeting = try #require(parts.first)
        let carried = try #require(greeting.carried)
        // The greeting's own sounds, then the carrier's.
        let please = Fixtures.vocabulary.tokens(for: "plˈiːz")
        #expect(carried.count > greeting.tokens.count)
        #expect(Array(carried.dropLast(2).suffix(please.count - 2)) == Array(please.dropFirst().dropLast()))
        #expect(parts[1].carried == nil)
    }

    @Test func theAnswerIsStyledOnce() {
        let parts = SpokenPlan.parts(of: "Hello! It's here! Isn't it?", accent: .british, style: .crispAndCheerful,
                                     phonemizer: Fixtures.phonemizer, vocabulary: Fixtures.vocabulary)
        #expect(parts.map(\.text) == ["Hello!", "It is here.", "Is it not?"])
    }
}

@Suite struct SpeechTailTests {
    static let rate = 24_000.0

    /// A voiced vowel (a 180 Hz buzz with harmonics up to about 1.5 kHz) for so many seconds, dying
    /// away over its last 40 ms.
    static func vowel(_ seconds: Double) -> [Float] {
        let count = Int(seconds * rate), decay = Int(0.04 * rate)
        return (0..<count).map { n in
            let t = Double(n) / rate
            var value = 0.0
            for harmonic in 1...8 { value += sin(2 * .pi * 180 * Double(harmonic) * t) / Double(harmonic) }
            let envelope = n < count - decay ? 1.0 : Double(count - n) / Double(decay)
            return Float(0.25 * value * envelope)
        }
    }

    /// Quiet, with the faint noise a model leaves between words.
    static func gap(_ seconds: Double, seed: UInt64 = 5) -> [Float] {
        var noise = SeededNoise(seed: seed)
        return (0..<Int(seconds * rate)).map { _ in noise.next() * 0.002 }
    }

    @Test func theEndingIsReadFromTheLastSound() {
        #expect(SpeechTail.ending(of: "mˈɔːnɪŋ!") == .other)
        #expect(SpeechTail.ending(of: "fˈIv.") == .other)
        #expect(SpeechTail.ending(of: "hˈɑːf pˈɑːst") == .stop)
        #expect(SpeechTail.ending(of: "ɹˈɛd") == .stop)
        #expect(SpeechTail.ending(of: "bˈʊks") == .other)
    }

    @Test func aGreetingIsCutInTheQuietGapBeforeTheWordAfterIt() throws {
        // "Good morning", a comma's gap, then "please".
        let greeting = Self.vowel(0.5), quiet = Self.gap(0.14)
        let samples = greeting + quiet + Self.vowel(0.3)
        let cut = try #require(SpeechTail.cutAtGap(samples, sampleRate: Self.rate))
        // The whole greeting is kept, and none of the word after it.
        #expect(cut >= greeting.count)
        #expect(cut < greeting.count + quiet.count)
        // On a zero crossing, so the cut can't click.
        #expect(samples[cut - 1] <= 0 && samples[cut] > 0)
    }

    @Test func withANameItIsCutBeforeTheLastWord() throws {
        // "Good morning, Sam, please.": the cut is in the second gap.
        let first = Self.vowel(0.5) + Self.gap(0.12), name = Self.vowel(0.3)
        let samples = first + name + Self.gap(0.12, seed: 9) + Self.vowel(0.3)
        let cut = try #require(SpeechTail.cutAtGap(samples, sampleRate: Self.rate))
        #expect(cut >= first.count + name.count)
        #expect(cut < first.count + name.count + Int(0.12 * Self.rate))
    }

    @Test func theLongestQuietInTheSecondPartWins() throws {
        // A short stop late in the speech, and the longer gap before it: the longer one is cut.
        let before = Self.vowel(0.4) + Self.gap(0.04, seed: 3) + Self.vowel(0.3)
        let long = Self.gap(0.16, seed: 4)
        let samples = before + long + Self.vowel(0.2) + Self.gap(0.06, seed: 6) + Self.vowel(0.15)
        let cut = try #require(SpeechTail.cutAtGap(samples, sampleRate: Self.rate))
        #expect(cut >= before.count && cut < before.count + long.count)
    }

    @Test func quietOnlyInTheFirstPartIsNotAGap() {
        // A pause near the start, then a long run of voice with none: nothing to cut.
        let samples = Self.vowel(0.1) + Self.gap(0.2) + Self.vowel(1.2)
        #expect(SpeechTail.cutAtGap(samples, sampleRate: Self.rate) == nil)
    }

    @Test func quietIsMeasuredAgainstTheLoudest() throws {
        // Loud speech, with a hiss between the words louder than the old fixed floor but under 4%
        // of the loudest: still a gap.
        var noise = SeededNoise(seed: 11)
        let loud = Self.vowel(0.5).map { $0 * 3 }
        let hiss = (0..<Int(0.12 * Self.rate)).map { _ in noise.next() * 0.025 }
        #expect(SpeechTail.rms(hiss[...]) > SpeechTail.quiet)
        let samples = loud + hiss + Self.vowel(0.3).map { $0 * 3 }
        let cut = try #require(SpeechTail.cutAtGap(samples, sampleRate: Self.rate))
        #expect(cut >= loud.count && cut < loud.count + hiss.count)
        // The same hiss between quiet speech is not quiet enough to be a gap.
        let soft = Self.vowel(0.5).map { $0 * 0.1 } + hiss + Self.vowel(0.3).map { $0 * 0.1 }
        #expect(SpeechTail.cutAtGap(soft, sampleRate: Self.rate) == nil)
    }

    @Test func noGapMeansNoCut() {
        #expect(SpeechTail.cutAtGap(Self.vowel(0.8), sampleRate: Self.rate) == nil)
        #expect(SpeechTail.cutAtGap(Self.gap(0.5), sampleRate: Self.rate) == nil)
        #expect(SpeechTail.cutAtGap([], sampleRate: Self.rate) == nil)
    }

    @Test func nothingIsFilteredOrFaded() {
        // A vowel with the model's hiss after it is left exactly as it was.
        var noise = SeededNoise(seed: 7)
        let original = Self.vowel(0.5) + (0..<Int(0.2 * Self.rate)).map { _ in noise.next() * 0.03 }
        var samples = original
        SpeechTail.finish(&samples, sampleRate: Self.rate, ending: .other)
        #expect(samples == original)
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
        // Softer, but still there, and the length is the same.
        #expect(after < before)
        #expect(after > before / 10)
        #expect(samples.count == original.count)
    }

    @Test func thePauseIsCountedFromWhereTheVoiceStops() {
        let voice = Self.vowel(0.54) + [Float](repeating: 0, count: Int(0.1 * Self.rate))
        let voiceEnd = Int(0.54 * Self.rate)
        let quiet = voice.count - SpeechTail.audibleEnd(voice, sampleRate: Self.rate)
        #expect(quiet > 0)
        #expect(abs(SpeechTail.audibleEnd(voice, sampleRate: Self.rate) - voiceEnd) < Int(0.04 * Self.rate))
        let add = SpeechTail.silenceToAdd(after: voice, pause: PhrasePlan.betweenSentences, sampleRate: Self.rate)
        #expect(add + quiet == Int(PhrasePlan.betweenSentences * Self.rate))
        // Already quieter than the pause: nothing is added.
        #expect(SpeechTail.silenceToAdd(after: voice + [Float](repeating: 0, count: 24_000), pause: 0.4, sampleRate: Self.rate) == 0)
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
