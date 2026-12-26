import Foundation

/// The end of each phrase (Michael, 26 Dec 2026, settled at 17:31 UTC). Said alone, a short phrase
/// such as "Good morning!" ends with a whispered last syllable and a hiss he heard as a stray "t", and
/// filtering that hiss away cut the word to "Good morn". So nothing is filtered or faded: a greeting
/// is said as if a word follows ("Good morning, please.", 19:35 UTC), and only what comes before the
/// quiet gap is kept, so the word is whole and the gap is clean. A real final t or d is softened a little.
public enum SpeechTail {
    /// How a phrase's last sound ends, from its last sound in misaki's symbols.
    public enum Ending: Equatable, Sendable {
        /// A real t or d.
        case stop
        case other
    }

    public static func ending(of sounds: String) -> Ending {
        guard let last = sounds.last(where: { $0.isLetter || "ŋɑɐɒɔəɛɜɪʊʌæðθʃʒʤʧɹɡᵊᵻ".contains($0) }) else { return .other }
        return "td".contains(last) ? .stop : .other
    }

    /// Below this loudness (root mean square over 20 ms) the voice is no longer heard.
    public static let quiet: Float = 0.012

    /// The sample after the last one heard: the end of the last 20 ms stretch louder than `quiet`.
    public static func audibleEnd(_ samples: [Float], sampleRate: Double) -> Int {
        let window = max(1, Int(0.02 * sampleRate))
        var end = samples.count
        while end > 0 {
            let start = max(0, end - window)
            if rms(samples[start..<end]) > quiet { return end }
            end = start
        }
        return 0
    }

    /// The frame a greeting's gap is measured in.
    public static let gapFrame = 0.02
    /// A frame is quiet below this share of the loudest frame's loudness.
    public static let gapShare: Float = 0.04

    /// Where to cut a greeting said before "please" (Michael, 26 Dec 2026, 19:35 UTC, measured on the
    /// model's own voices): in the longest run of quiet in the second part of the speech, where 20 ms
    /// frames are under 4% of the loudest. The cut is 10 ms into that run, on a zero crossing, so it
    /// can't click. Nil when the model ran the words together and there is no gap.
    public static func cutAtGap(_ samples: [Float], sampleRate: Double) -> Int? {
        let window = max(1, Int(gapFrame * sampleRate))
        let frames = samples.count / window
        guard frames > 2 else { return nil }
        let levels = (0..<frames).map { rms(samples[($0 * window)..<(($0 + 1) * window)]) }
        guard let loudest = levels.max(), loudest > 0 else { return nil }
        let isQuiet = levels.map { $0 < loudest * gapShare }
        guard let firstVoice = isQuiet.firstIndex(of: false), let lastVoice = isQuiet.lastIndex(of: false) else { return nil }
        // The second part: a run counts if it reaches past the middle of the speech.
        let middle = (firstVoice + lastVoice) / 2
        var best: (start: Int, end: Int)?
        var index = firstVoice
        while index < lastVoice {
            guard isQuiet[index] else {
                index += 1
                continue
            }
            var end = index
            while end + 1 < lastVoice, isQuiet[end + 1] { end += 1 }
            // The later of two runs as long wins: the gap before "please" is the last one.
            if end >= middle, end - index >= (best.map { $0.end - $0.start } ?? -1) { best = (index, end) }
            index = end + 1
        }
        guard let best else { return nil }
        let into = best.start * window + window / 2
        let limit = min(samples.count - 1, (best.end + 1) * window)
        var cut = max(1, into)
        while cut < limit, !(samples[cut - 1] <= 0 && samples[cut] > 0) { cut += 1 }
        return cut < limit ? cut : into
    }

    /// Cleans the end of a phrase in place. Its length doesn't change, and nothing is faded or
    /// filtered: only a real final t or d is softened.
    public static func finish(_ samples: inout [Float], sampleRate: Double, ending: Ending) {
        guard !samples.isEmpty, ending == .stop else { return }
        soften(&samples, before: audibleEnd(samples, sampleRate: sampleRate), sampleRate: sampleRate)
    }

    /// Quiet to add after a phrase so the pause, counted from where the voice stops being heard, is
    /// `pause` seconds. What is already quiet at its end counts.
    public static func silenceToAdd(after samples: [Float], pause: Double, sampleRate: Double) -> Int {
        let quietAlready = samples.count - audibleEnd(samples, sampleRate: sampleRate)
        return max(0, Int(pause * sampleRate) - quietAlready)
    }

    static func rms(_ samples: ArraySlice<Float>) -> Float {
        guard !samples.isEmpty else { return 0 }
        var sum: Float = 0
        for value in samples { sum += value * value }
        return (sum / Float(samples.count)).squareRoot()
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
