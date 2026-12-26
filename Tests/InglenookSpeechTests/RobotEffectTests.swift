import Foundation
@testable import InglenookSpeech
import Testing

// The Robot voice's effect (design pass, group 7, step 6), measured on invented sound.

@Suite struct RobotEffectTests {
    static let rate = 24_000.0

    static func impulse(_ seconds: Double = 0.1) -> [Float] {
        var samples = [Float](repeating: 0, count: Int(seconds * rate))
        samples[0] = 1
        return samples
    }

    @Test func twoFeedbackDelaysAt6Point1And9Point3Milliseconds() {
        var sound = Self.impulse()
        for delay in RobotEffect.delays {
            RobotEffect.feedbackDelay(&sound, seconds: delay.seconds, feedback: delay.feedback, sampleRate: Self.rate)
        }
        let first = Int((0.0061 * Self.rate).rounded()), second = Int((0.0093 * Self.rate).rounded())
        #expect(first == 146 && second == 223)
        #expect(sound[0] == 1)
        #expect(abs(sound[first] - 0.55) < 1e-6)
        #expect(abs(sound[second] - 0.42) < 1e-6)
        // Each comes round again, smaller each time.
        #expect(abs(sound[2 * first] - 0.55 * 0.55) < 1e-6)
        #expect(abs(sound[first + second] - 0.55 * 0.42) < 1e-6)
        // Nothing between the echoes.
        #expect(sound[1..<first].allSatisfy { $0 == 0 })
    }

    @Test func aQuiet62HertzRingUnderTheWords() {
        // A steady sound shows the ring plainly: it swings 0.12 either side of 0.88, 62 times a second.
        var steady = [Float](repeating: 1, count: Int(Self.rate))
        RobotEffect.ring(&steady, sampleRate: Self.rate)
        #expect(abs((steady.max() ?? 0) - 1) < 1e-3)
        #expect(abs((steady.min() ?? 0) - 0.76) < 1e-3)
        let quarter = Int((Self.rate / 62 / 4).rounded())
        #expect(abs(steady[quarter] - 1) < 1e-2)
        // Silence stays silent: the ring is only ever under the words.
        var quiet = [Float](repeating: 0, count: 2400)
        RobotEffect.ring(&quiet, sampleRate: Self.rate)
        #expect(quiet.allSatisfy { $0 == 0 })
    }

    @Test func aSlowChorusAround12Milliseconds() {
        // The delay swings 10 to 14 ms, once every 3.3 s.
        let delays = stride(from: 0, to: Int(4 * Self.rate), by: 240).map { RobotEffect.chorusDelay(at: $0, sampleRate: Self.rate) }
        #expect(abs((delays.max() ?? 0) - 0.014) < 1e-5)
        #expect(abs((delays.min() ?? 0) - 0.010) < 1e-5)
        // An impulse comes back 12 ms later at the chorus's level, under the dry sound.
        let out = RobotEffect.chorus(Self.impulse(), sampleRate: Self.rate)
        #expect(out[0] == 0.75)
        let echo = Int(0.012 * Self.rate)
        let heard = out[(echo - 2)...(echo + 2)].reduce(0, +)
        // Within half a percent: the delay is still moving, so the two samples it falls between differ a little.
        #expect(abs(heard - 0.35) < 5e-3, "\(Array(out[(echo - 2)...(echo + 2)]))")
    }

    @Test func itIsAsLoudAsBeforeAndNeverClips() {
        var noise = SeededNoise(seed: 11)
        // Loud speech-like sound: a buzz near full scale with noise on it.
        let loud = (0..<Int(0.5 * Self.rate)).map { n -> Float in
            Float(0.95 * sin(2 * .pi * 140 * Double(n) / Self.rate)) + noise.next() * 0.05
        }
        let out = RobotEffect.apply(loud, sampleRate: Self.rate)
        #expect(out.count == loud.count)
        #expect(out.allSatisfy { abs($0) <= RobotEffect.ceiling })
        let quiet = loud.map { $0 * 0.1 }
        let soft = RobotEffect.apply(quiet, sampleRate: Self.rate)
        let before = SpeechTail.rms(quiet[...]), after = SpeechTail.rms(soft[...])
        #expect(abs(after - before) / before < 0.01, "\(before) in, \(after) out")
        #expect(RobotEffect.apply([Float](repeating: 0, count: 100), sampleRate: Self.rate).allSatisfy { $0 == 0 })
        #expect(RobotEffect.apply([], sampleRate: Self.rate).isEmpty)
    }

    @Test func theLimiterIsSmoothAndLeavesTheVoiceAlone() {
        #expect(RobotEffect.limit(0.5) == 0.5)
        #expect(RobotEffect.limit(-0.8) == -0.8)
        #expect(RobotEffect.limit(5) <= RobotEffect.ceiling && RobotEffect.limit(5) > 0.95)
        #expect(RobotEffect.limit(-5) >= -RobotEffect.ceiling)
        #expect(RobotEffect.limit(0.85) < 0.85 && RobotEffect.limit(0.85) > 0.84)
    }

    @Test func theSameSoundEveryTime() {
        var noise = SeededNoise(seed: 2)
        let sound = (0..<4800).map { _ in noise.next() * 0.3 }
        #expect(RobotEffect.apply(sound, sampleRate: Self.rate) == RobotEffect.apply(sound, sampleRate: Self.rate))
    }
}
