import Foundation

/// The end of each phrase, made clean (Michael, 26 Dec 2026). He heard a stray "t" at the end of
/// phrases, and the spectrum showed two causes: a phrase cut off before it had faded, and a hiss of
/// about 0.2 s the model adds after a last n, ng, v, m or vowel. So a phrase is let fade, never cut;
/// after those sounds everything above about 2 kHz goes once the voice stops; and a real final t
/// or d is softened a little.
public enum SpeechTail {
    /// How a phrase's last sound ends, from its last sound in misaki's symbols.
    public enum Ending: Equatable, Sendable {
        /// n, ng, v, m or a vowel: the model's hiss follows these.
        case soft
        /// A real t or d.
        case stop
        case other
    }

    public static func ending(of sounds: String) -> Ending {
        guard let last = sounds.last(where: { $0.isLetter || "ŋɑɐɒɔəɛɜɪʊʌæðθʃʒʤʧɹɡᵊᵻ".contains($0) }) else { return .other }
        if "nŋvm".contains(last) { return .soft }
        if "AIOQWYaeiouæɑɐɒɔəɛɜɪʊʌᵊᵻ".contains(last) { return .soft }
        if "td".contains(last) { return .stop }
        return .other
    }

    /// Above this, the end of a "soft" phrase is filtered away.
    public static let softCutoff = 2000.0
    /// How long the fade after the last audible sound lasts.
    public static let fade = 0.08
    /// Below this loudness (root mean square over 20 ms) the voice is no longer heard.
    public static let quiet: Float = 0.012

    /// The sample after the last one heard: the end of the last 20 ms stretch louder than `quiet`.
    public static func audibleEnd(_ samples: [Float], sampleRate: Double) -> Int {
        let window = max(1, Int(0.02 * sampleRate))
        var end = samples.count
        while end > 0 {
            let start = max(0, end - window)
            var sum: Float = 0
            for index in start..<end { sum += samples[index] * samples[index] }
            if (sum / Float(end - start)).squareRoot() > quiet { return end }
            end = start
        }
        return 0
    }

    /// Cleans the end of a phrase in place. Its length doesn't change: what is past the fade is quiet.
    public static func finish(_ samples: inout [Float], sampleRate: Double, ending: Ending) {
        guard !samples.isEmpty else { return }
        var heard = audibleEnd(samples, sampleRate: sampleRate)
        if ending == .soft {
            // The voice, not the hiss: where the sound below the cutoff stops being heard.
            var voice = samples
            lowPass(&voice, cutoff: softCutoff, sampleRate: sampleRate)
            heard = min(heard, audibleEnd(voice, sampleRate: sampleRate))
        }
        if ending == .stop { soften(&samples, before: heard, sampleRate: sampleRate) }
        if ending == .soft {
            // From a little before the voice stops, so the filter is settled and the join can't click.
            let lead = Int(0.01 * sampleRate)
            let from = max(0, heard - lead)
            var tail = Array(samples[from...])
            lowPass(&tail, cutoff: softCutoff, sampleRate: sampleRate)
            for (offset, filtered) in tail.enumerated() {
                let index = from + offset
                let mix = offset >= lead ? Float(1) : Float(offset) / Float(max(1, lead))
                samples[index] = samples[index] * (1 - mix) + filtered * mix
            }
        }
        // The fade starts where the voice stops being heard, so no part of the word is cut.
        let fadeLength = Int(fade * sampleRate)
        for index in heard..<samples.count {
            let step = index - heard
            if step >= fadeLength {
                samples[index] = 0
            } else {
                let gain = 0.5 * (1 + cos(Double.pi * Double(step) / Double(fadeLength)))
                samples[index] *= Float(gain)
            }
        }
    }

    /// Quiet to add after a phrase so the pause, counted from where the voice stops being heard, is
    /// `pause` seconds. What is already quiet at its end counts.
    public static func silenceToAdd(after samples: [Float], pause: Double, sampleRate: Double) -> Int {
        let quietAlready = samples.count - audibleEnd(samples, sampleRate: sampleRate)
        return max(0, Int(pause * sampleRate) - quietAlready)
    }

    /// A real final t or d, a little softer: its burst lowered by about 4 dB above 5 kHz in the last 60 ms.
    static func soften(_ samples: inout [Float], before end: Int, sampleRate: Double) {
        let length = Int(0.06 * sampleRate)
        let from = max(0, end - length)
        guard end > from else { return }
        var part = Array(samples[from..<end])
        lowPass(&part, cutoff: 5000, sampleRate: sampleRate)
        for (offset, filtered) in part.enumerated() {
            let index = from + offset
            let ramp = Float(offset) / Float(max(1, part.count))
            let mix = 0.4 * ramp
            samples[index] = samples[index] * (1 - mix) + filtered * mix
        }
    }

    /// Two second-order low-pass filters in a row (24 dB an octave), the Audio EQ Cookbook's.
    public static func lowPass(_ samples: inout [Float], cutoff: Double, sampleRate: Double) {
        let omega = 2 * Double.pi * cutoff / sampleRate
        let alpha = sin(omega) / (2 * 0.7071)
        let a0 = 1 + alpha
        let b0 = (1 - cos(omega)) / 2 / a0, b1 = (1 - cos(omega)) / a0, b2 = b0
        let a1 = -2 * cos(omega) / a0, a2 = (1 - alpha) / a0
        for _ in 0..<2 {
            var x1 = 0.0, x2 = 0.0, y1 = 0.0, y2 = 0.0
            for index in samples.indices {
                let x = Double(samples[index])
                let y = b0 * x + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
                x2 = x1; x1 = x; y2 = y1; y1 = y
                samples[index] = Float(y)
            }
        }
    }

    /// The mean power between two frequencies, by a plain Fourier transform of 512-sample frames.
    /// For tests and measurement, not for playback.
    public static func bandPower(_ samples: ArraySlice<Float>, sampleRate: Double, from low: Double, to high: Double) -> Double {
        let size = 512
        guard samples.count >= size else { return 0 }
        let first = Int((low / sampleRate * Double(size)).rounded(.up))
        let last = min(size / 2, Int(high / sampleRate * Double(size)))
        guard last >= first else { return 0 }
        var total = 0.0
        var frames = 0
        var start = samples.startIndex
        while start + size <= samples.endIndex {
            for bin in first...last {
                var real = 0.0, imaginary = 0.0
                for n in 0..<size {
                    let window = 0.5 - 0.5 * cos(2 * Double.pi * Double(n) / Double(size - 1))
                    let value = Double(samples[start + n]) * window
                    let angle = 2 * Double.pi * Double(bin * n) / Double(size)
                    real += value * cos(angle)
                    imaginary -= value * sin(angle)
                }
                total += (real * real + imaginary * imaginary) / Double(size)
            }
            frames += 1
            start += size
        }
        return total / Double(max(1, frames))
    }
}
