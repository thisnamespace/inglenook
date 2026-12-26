import Foundation

/// The Robot voice's sound (design pass, group 7, step 6). Unused for now: Michael heard it and wanted
/// it off (26 Dec 2026, 19:35 UTC), so nothing that speaks calls it. It is kept, with its tests, for
/// when Future's voices are picked again. Two short feedback
/// delays give it a metal body, a quiet 62 Hz ring sits under the words, and a slow chorus around
/// 12 ms widens it. It is a machine of our own, never named or shaped after a film's.
public enum RobotEffect {
    /// Each delay's length in seconds and how much of it comes round again.
    public static let delays: [(seconds: Double, feedback: Float)] = [(0.0061, 0.55), (0.0093, 0.42)]
    public static let ringFrequency = 62.0
    public static let ringMix: Float = 0.12
    /// The chorus's delay swings `chorusDepth` either side of `chorusCentre`, `chorusRate` times a second.
    public static let chorusCentre = 0.012
    public static let chorusDepth = 0.002
    public static let chorusRate = 0.3
    public static let dryMix: Float = 0.75
    public static let chorusMix: Float = 0.35
    /// Past this the limiter bends the sound smoothly, so nothing ever reaches full scale.
    public static let limitFrom: Float = 0.8

    /// A phrase with the effect, the same length as it came in: as loud as before, and never clipped.
    public static func apply(_ samples: [Float], sampleRate: Double) -> [Float] {
        guard !samples.isEmpty else { return samples }
        var sound = samples
        for delay in delays { feedbackDelay(&sound, seconds: delay.seconds, feedback: delay.feedback, sampleRate: sampleRate) }
        ring(&sound, sampleRate: sampleRate)
        sound = chorus(sound, sampleRate: sampleRate)
        // As loud as the voice was before, then limited.
        let before = SpeechTail.rms(samples[...]), after = SpeechTail.rms(sound[...])
        let gain = after > 0 ? before / after : 1
        return sound.map { limit($0 * gain) }
    }

    /// A comb: each sample has the sound from `seconds` ago added to it, times `feedback`.
    public static func feedbackDelay(_ samples: inout [Float], seconds: Double, feedback: Float, sampleRate: Double) {
        let length = max(1, Int((seconds * sampleRate).rounded()))
        guard samples.count > length else { return }
        for index in length..<samples.count { samples[index] += feedback * samples[index - length] }
    }

    /// The sound, with `ringMix` of it multiplied by a 62 Hz sine under it.
    public static func ring(_ samples: inout [Float], sampleRate: Double) {
        let step = 2 * Double.pi * ringFrequency / sampleRate
        for index in samples.indices {
            let carrier = Float(sin(step * Double(index)))
            samples[index] = samples[index] * (1 - ringMix) + samples[index] * carrier * ringMix
        }
    }

    /// How far back the chorus reads at a sample, in seconds.
    public static func chorusDelay(at index: Int, sampleRate: Double) -> Double {
        chorusCentre + chorusDepth * sin(2 * Double.pi * chorusRate * Double(index) / sampleRate)
    }

    /// `dryMix` of the sound with `chorusMix` of itself from a slowly swinging moment before.
    public static func chorus(_ samples: [Float], sampleRate: Double) -> [Float] {
        samples.indices.map { index in
            let back = chorusDelay(at: index, sampleRate: sampleRate) * sampleRate
            let position = Double(index) - back
            // Between two samples, read in a straight line; before the start is silence.
            let whole = position.rounded(.down)
            let fraction = Float(position - whole)
            let earlier = Int(whole), later = earlier + 1
            let first = earlier >= 0 ? samples[earlier] : 0
            let second = later >= 0 && later < samples.count ? samples[later] : 0
            return dryMix * samples[index] + chorusMix * (first * (1 - fraction) + second * fraction)
        }
    }

    /// The loudest the limiter lets through.
    public static let ceiling: Float = 0.99

    /// Untouched up to `limitFrom`, then bent smoothly towards `ceiling` without passing it.
    public static func limit(_ value: Float) -> Float {
        let size = abs(value)
        guard size > limitFrom else { return value }
        let room = ceiling - limitFrom
        let bent = limitFrom + room * Float(tanh(Double((size - limitFrom) / room)))
        return value < 0 ? -bent : bent
    }
}
