import Foundation

// Voices people make themselves (Michael, 26 Dec 2026): a mix of the voices that come with Inglenook,
// with its accent, pace and pitch. A mix is a few numbers, so it is made, kept and spoken on the device
// and nothing is recorded. It is never a copy of a real person's voice: that is Apple's Personal Voice,
// which asks that person to record it themselves.

/// One of the voices that come with Inglenook.
public enum BuiltInVoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case emma = "bf_emma", isabella = "bf_isabella", alice = "bf_alice", lily = "bf_lily"
    case george = "bm_george", fable = "bm_fable", daniel = "bm_daniel", lewis = "bm_lewis"
    case heart = "af_heart", bella = "af_bella", nicole = "af_nicole", sarah = "af_sarah"
    case michael = "am_michael", fenrir = "am_fenrir", puck = "am_puck", echo = "am_echo"

    public var id: String { rawValue }
    public var name: String { String(describing: self).prefix(1).uppercased() + String(describing: self).dropFirst() }
    public var accent: VoiceAccent { rawValue.hasPrefix("b") ? .british : .american }
}

/// How words are said: which pronunciations are used, whatever voices are in the mix.
public enum VoiceAccent: String, Codable, Sendable, CaseIterable, Identifiable {
    case british, american
    public var id: String { rawValue }
    public var label: String { self == .british ? "British" : "American" }
    public var language: String { self == .british ? "en-GB" : "en-US" }
}

/// A voice someone made. Kept in the vault and listed in Settings, Voice, to change or delete (rule 6).
public struct MadeVoice: Codable, Sendable, Hashable, Identifiable {
    public struct Part: Codable, Sendable, Hashable, Identifiable {
        public var voice: BuiltInVoice
        /// 1 to 10: how much of it, beside the others.
        public var amount: Int
        public var id: String { voice.rawValue }

        public init(_ voice: BuiltInVoice, _ amount: Int) {
            self.voice = voice
            self.amount = min(max(amount, 1), 10)
        }
    }

    public static let mostParts = 3
    public static let maxNameLength = 30
    public static let paces = 0.8...1.25
    /// Past these a voice starts to sound squeaky or slowed down.
    public static let pitches = 0.92...1.08

    public var id: UUID
    public var name: String
    /// 1 to 3 voices, each once.
    public private(set) var parts: [Part]
    public var accent: VoiceAccent
    public private(set) var pace: Double
    public private(set) var pitch: Double

    /// Nil with no voice in it.
    public init?(id: UUID = UUID(), name: String, parts: [Part], accent: VoiceAccent? = nil, pace: Double = 1, pitch: Double = 1) {
        var seen: Set<BuiltInVoice> = []
        let kept = parts.filter { seen.insert($0.voice).inserted }.prefix(Self.mostParts).map { Part($0.voice, $0.amount) }
        guard let first = kept.first else { return nil }
        self.id = id
        let name = String(ProfileText.oneLine(name).prefix(Self.maxNameLength))
        self.name = name.isEmpty ? "My voice" : name
        self.parts = kept
        self.accent = accent ?? first.voice.accent
        self.pace = pace.isFinite ? min(max(pace, Self.paces.lowerBound), Self.paces.upperBound) : 1
        self.pitch = pitch.isFinite ? min(max(pitch, Self.pitches.lowerBound), Self.pitches.upperBound) : 1
    }

    enum CodingKeys: String, CodingKey { case id, name, parts, accent, pace, pitch }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A voice this build doesn't have is left out of the mix, and one with none left is dropped.
        let parts = try c.decode([Lenient<Part>].self, forKey: .parts).compactMap(\.value)
        guard let voice = MadeVoice(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), parts: parts,
                                    accent: try? c.decode(VoiceAccent.self, forKey: .accent),
                                    pace: (try? c.decode(Double.self, forKey: .pace)) ?? 1,
                                    pitch: (try? c.decode(Double.self, forKey: .pitch)) ?? 1) else {
            throw DecodingError.dataCorruptedError(forKey: .parts, in: c, debugDescription: "No voice in the mix")
        }
        self = voice
    }

    /// Each voice's share, adding up to 1.
    public var shares: [(voice: BuiltInVoice, share: Double)] {
        let total = Double(parts.map(\.amount).reduce(0, +))
        return parts.map { ($0.voice, Double($0.amount) / total) }
    }

    /// The numbers the speech model is given for this mix. Nil when a voice is missing or the sizes differ.
    public func style(from styles: [BuiltInVoice: [Float]]) -> [Float]? {
        guard let length = styles[parts[0].voice]?.count, length > 0 else { return nil }
        var mixed = [Float](repeating: 0, count: length)
        for (voice, share) in shares {
            guard let numbers = styles[voice], numbers.count == length else { return nil }
            for index in mixed.indices { mixed[index] += numbers[index] * Float(share) }
        }
        return mixed
    }

    /// Somewhere to start, each to change. Michael's picks come first.
    public static let starters: [MadeVoice] = [
        MadeVoice(name: "Emma", parts: [Part(.emma, 10)]),
        MadeVoice(name: "Heart", parts: [Part(.heart, 10)]),
        MadeVoice(name: "Crisp and cheerful", parts: [Part(.isabella, 6), Part(.emma, 4)], accent: .british, pace: 1.08),
        MadeVoice(name: "Warm and soft", parts: [Part(.emma, 6), Part(.nicole, 3), Part(.heart, 1)], accent: .british),
        MadeVoice(name: "Calm and deep", parts: [Part(.george, 4), Part(.michael, 4), Part(.fable, 2)], accent: .british)
    ].compactMap { $0 }
}
