import Foundation

// Voices people make themselves (Michael, 26 Dec 2026): a mix of the voices that come with Inglenook,
// with its accent, pace and pitch. A mix is a few numbers, so it is made, kept and spoken on the device.
// "Make a voice" has no recording step, and a voice made there is never a copy of a real person's: that
// is Apple's Personal Voice, which asks that person to record it themselves.
//
// The one exception is a private voice (`Kind.family`, and the row `Kind.robot` uses when it has one):
// a style row made on a Mac, outside the app, from a recording a person made for it and agreed to be a
// voice in Inglenook. It is for one family's devices only, so it is never in the repository and never
// ships: it sits in the git-ignored `VoiceModel/private/`, only a debug build reads it, and
// `scripts/private-voices.sh` stops a TestFlight or App Store build while it is there. Deleting the file
// and building again takes it back, and a voice whose file is gone speaks as Crisp and cheerful.

/// One of the voices that come with Inglenook. The four the model's own notes grade lowest are left out.
public enum BuiltInVoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case emma = "bf_emma", isabella = "bf_isabella"
    case george = "bm_george", fable = "bm_fable", lewis = "bm_lewis"
    case heart = "af_heart", bella = "af_bella", nicole = "af_nicole", sarah = "af_sarah"
    case michael = "am_michael", fenrir = "am_fenrir", puck = "am_puck"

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

    /// Where a voice's numbers come from, beside its mix.
    public enum Kind: String, Codable, Sendable, CaseIterable {
        /// Its mix, and nothing else.
        case mix
        /// A machine of our own (design pass, group 7): its mix's tone with a flat stock prosody, then
        /// `RobotEffect`. With `VoiceModel/private/robot.json` in a debug build, that row instead.
        case robot
        /// The private voice in `VoiceModel/private/family.json`, in a debug build only. See the top of this file.
        case family

        /// The file in `VoiceModel/private/` this kind may use, without ".json".
        public var privateFile: String? {
            switch self {
            case .mix: nil
            case .robot: "robot"
            case .family: "family"
            }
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
    public var kind: Kind

    /// Nil with no voice in it.
    public init?(id: UUID = UUID(), name: String, parts: [Part], accent: VoiceAccent? = nil, pace: Double = 1, pitch: Double = 1,
                 kind: Kind = .mix) {
        self.kind = kind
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

    enum CodingKeys: String, CodingKey { case id, name, parts, accent, pace, pitch, kind }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A voice this build doesn't have is left out of the mix, and one with none left is dropped.
        let parts = try c.decode([Lenient<Part>].self, forKey: .parts).compactMap(\.value)
        guard let voice = MadeVoice(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), parts: parts,
                                    accent: try? c.decode(VoiceAccent.self, forKey: .accent),
                                    pace: (try? c.decode(Double.self, forKey: .pace)) ?? 1,
                                    pitch: (try? c.decode(Double.self, forKey: .pitch)) ?? 1,
                                    // A kind from a newer build is a plain mix here.
                                    kind: (try? c.decode(Kind.self, forKey: .kind)) ?? .mix) else {
            throw DecodingError.dataCorruptedError(forKey: .parts, in: c, debugDescription: "No voice in the mix")
        }
        self = voice
    }

    /// Each voice's share, adding up to 1.
    public var shares: [(voice: BuiltInVoice, share: Double)] {
        let total = Double(parts.map(\.amount).reduce(0, +))
        return parts.map { ($0.voice, Double($0.amount) / total) }
    }

    /// The numbers the speech model is given for this voice. Nil when a voice is missing, the sizes
    /// differ, or it is the family voice and its row isn't here (see `speaking(with:)`).
    /// - Parameter privateRows: the rows found in `VoiceModel/private/`, by kind. Empty in a release build.
    public func style(from styles: [BuiltInVoice: [Float]], privateRows: [Kind: [Float]] = [:]) -> [Float]? {
        if kind != .mix, let row = privateRows[kind], !row.isEmpty { return row }
        switch kind {
        case .family: return nil
        case .mix: return Self.mix(shares, of: styles)
        case .robot:
            guard let tone = Self.mix(shares, of: styles) else { return nil }
            return Self.flattened(tone, styles: styles)
        }
    }

    /// The voices mixed by their shares. Nil when one is missing or the sizes differ.
    static func mix(_ shares: [(voice: BuiltInVoice, share: Double)], of styles: [BuiltInVoice: [Float]]) -> [Float]? {
        guard let first = shares.first, let length = styles[first.voice]?.count, length > 0 else { return nil }
        var mixed = [Float](repeating: 0, count: length)
        for (voice, share) in shares {
            guard let numbers = styles[voice], numbers.count == length else { return nil }
            for index in mixed.indices { mixed[index] += numbers[index] * Float(share) }
        }
        return mixed
    }

    /// The flat stock voice a Robot takes its prosody from: two thirds Emma, one third Nicole.
    public static let flatProsody: [(voice: BuiltInVoice, share: Double)] = [(.emma, 2.0 / 3), (.nicole, 1.0 / 3)]

    /// A style row with its tone kept and its prosody flattened. Kokoro's row is 256 numbers: the first
    /// half shapes the tone and the last half the prosody, so the last half comes from `flatProsody`.
    public static func flattened(_ tone: [Float], styles: [BuiltInVoice: [Float]]) -> [Float]? {
        guard let flat = mix(flatProsody, of: styles), flat.count == tone.count, tone.count > 1 else { return nil }
        let half = tone.count / 2
        return Array(tone[..<half]) + Array(flat[half...])
    }

    /// The voice that speaks in its place when its private row isn't in this build: the family voice
    /// whose file was deleted speaks as Crisp and cheerful. A Robot always has its own mix to fall back on.
    /// - Parameter found: the kinds whose rows are in `VoiceModel/private/` in this build.
    public func speaking(with found: Set<Kind>) -> MadeVoice {
        guard kind == .family, !found.contains(.family) else { return self }
        return Self.crispAndCheerful
    }

    /// Somewhere to start, each to change. Michael's picks come first.
    public static let starters: [MadeVoice] = [
        MadeVoice(name: "Emma", parts: [Part(.emma, 10)]),
        MadeVoice(name: "Heart", parts: [Part(.heart, 10)]),
        crispAndCheerful,
        MadeVoice(name: "Warm and soft", parts: [Part(.emma, 6), Part(.nicole, 3), Part(.heart, 1)], accent: .british),
        MadeVoice(name: "Calm and deep", parts: [Part(.george, 4), Part(.michael, 4), Part(.fable, 2)], accent: .british),
        // Looks, Future, suggests it by this name (design pass, group 7).
        MadeVoice(name: robotName, parts: [Part(.emma, 5), Part(.george, 5)], accent: .british, kind: .robot)
    ].compactMap { $0 }

    /// Settled with Michael, 26 Dec 2026 at 17:31 UTC: Isabella 6 and Emma 5, at pace 1.0.
    public static let crispAndCheerful = MadeVoice(name: "Crisp and cheerful", parts: [Part(.isabella, 6), Part(.emma, 5)],
                                                   accent: .british)!

    public static let robotName = "Robot"

    /// Offered beside the starters only when its file is in a debug build. Its mix is never used: it
    /// speaks with its own row, or as Crisp and cheerful without it.
    public static let family = MadeVoice(name: "Family voice", parts: [Part(.emma, 10)], accent: .british, kind: .family)!
}
