import Foundation

// Voices people make themselves (Michael, 26 Dec 2026): a mix of the voices that come with Inglenook,
// with its accent, pace and pitch. A mix is a few numbers, so it is made, kept and spoken on the device.
// "Make a voice" has no recording step, and a voice made there is never a copy of a real person's: that
// is Apple's Personal Voice, which asks that person to record it themselves.
//
// The one exception is a private voice (`Kind.family` and `Kind.familyMale`, "Family voice 1" and
// "Family voice 2"): a style row made on a Mac, outside the app, from a recording a person made for it
// and agreed to be a voice in Inglenook. It is for one family's devices only, so it is never in the repository and never
// ships: it sits in the git-ignored `VoiceModel/private/`, only a debug build reads it, and
// `scripts/private-voices.sh` stops a TestFlight or App Store build while it is there. Deleting the file
// and building again takes it back, and a voice whose file is gone speaks as Crisp and cheerful.
//
// A voice pack (`Kind.pack`, `VoicePack`) is one the user brings in a file and confirms they may use.
// Inglenook ships none, hosts none, and still can't make one from a recording.

/// One of the voices that come with Inglenook. The four the model's own notes grade lowest are left out.
public enum BuiltInVoice: String, Codable, Sendable, CaseIterable, Identifiable {
    case emma = "bf_emma", isabella = "bf_isabella"
    case george = "bm_george", fable = "bm_fable", lewis = "bm_lewis"
    case heart = "af_heart", bella = "af_bella", nicole = "af_nicole", sarah = "af_sarah"
    case michael = "am_michael", fenrir = "am_fenrir", puck = "am_puck"

    public var id: String { rawValue }
    public var name: String { String(describing: self).prefix(1).uppercased() + String(describing: self).dropFirst() }
    public var accent: VoiceAccent { rawValue.hasPrefix("b") ? .british : .american }
    /// The second letter of the model's own name for it: "bf" is a British woman, "am" an American man.
    public var sex: VoiceSex { rawValue.dropFirst().hasPrefix("f") ? .woman : .man }
}

/// How words are said: which pronunciations are used, whatever voices are in the mix.
public enum VoiceAccent: String, Codable, Sendable, CaseIterable, Identifiable {
    case british, american
    public var id: String { rawValue }
    public var label: String { self == .british ? "British" : "American" }
    public var language: String { self == .british ? "en-GB" : "en-US" }
}

/// A voice someone made. Kept in the vault and listed in Look and voice, Voice, to change or delete (rule 6).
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
        /// The Robot, taken out for now (Michael, 26 Dec 2026, 19:35 UTC). Kept so a voice saved as one
        /// still loads: it speaks as Crisp and cheerful.
        case robot
        /// The private voice in `VoiceModel/private/family.json`, "Family voice 1", in a debug build only.
        /// See the top of this file.
        case family
        /// The second private voice, `VoiceModel/private/family-male.json`, "Family voice 2". The same rules.
        case familyMale
        /// A voice brought in a file (`VoicePack`). It speaks with the pack's own numbers.
        case pack

        /// The file in `VoiceModel/private/` this kind may use, without ".json".
        public var privateFile: String? {
            switch self {
            case .mix, .robot, .pack: nil
            case .family: "family"
            case .familyMale: "family-male"
            }
        }

        /// True for a voice that speaks only with its own row from `VoiceModel/private/`.
        public var isPrivate: Bool { privateFile != nil }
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
    /// How it carries itself, chosen in Make a voice. Nil uses the one its starter comes with (`speakingManner`).
    public var manner: VoiceManner?
    /// What the pack holds, for a voice brought in a file. Deleted with the voice.
    public internal(set) var pack: VoicePack?

    /// Nil with no voice in it.
    public init?(id: UUID = UUID(), name: String, parts: [Part], accent: VoiceAccent? = nil, pace: Double = 1, pitch: Double = 1,
                 kind: Kind = .mix, manner: VoiceManner? = nil, pack: VoicePack? = nil) {
        guard kind != .pack || pack != nil else { return nil }
        self.kind = kind
        self.pack = kind == .pack ? pack : nil
        self.manner = manner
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

    enum CodingKeys: String, CodingKey { case id, name, parts, accent, pace, pitch, kind, manner, pack }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // A voice this build doesn't have is left out of the mix, and one with none left is dropped.
        let parts = try c.decode([Lenient<Part>].self, forKey: .parts).compactMap(\.value)
        guard let voice = MadeVoice(id: try c.decode(UUID.self, forKey: .id), name: try c.decode(String.self, forKey: .name), parts: parts,
                                    accent: try? c.decode(VoiceAccent.self, forKey: .accent),
                                    pace: (try? c.decode(Double.self, forKey: .pace)) ?? 1,
                                    pitch: (try? c.decode(Double.self, forKey: .pitch)) ?? 1,
                                    // A kind from a newer build is a plain mix here.
                                    kind: (try? c.decode(Kind.self, forKey: .kind)) ?? .mix,
                                    manner: try? c.decodeIfPresent(VoiceManner.self, forKey: .manner),
                                    pack: try? c.decodeIfPresent(VoicePack.self, forKey: .pack)) else {
            throw DecodingError.dataCorruptedError(forKey: .parts, in: c, debugDescription: "No voice in the mix")
        }
        self = voice
    }

    /// Each voice's share, adding up to 1.
    public var shares: [(voice: BuiltInVoice, share: Double)] {
        let total = Double(parts.map(\.amount).reduce(0, +))
        return parts.map { ($0.voice, Double($0.amount) / total) }
    }

    /// Whose voice it sounds like: the larger share of the mix. Nil for a voice brought in a file, which
    /// doesn't say.
    public var sex: VoiceSex? {
        switch kind {
        case .mix: shares.filter { $0.voice.sex == .woman }.map(\.share).reduce(0, +) >= 0.5 ? .woman : .man
        case .robot, .family: .woman
        case .familyMale: .man
        case .pack: nil
        }
    }

    /// The numbers the speech model is given for this voice. Nil when a voice is missing, the sizes
    /// differ, it is a private voice whose row isn't here, or it is a Robot (see `speaking(with:)`).
    /// - Parameter privateRows: the rows found in `VoiceModel/private/`, by kind. Empty in a release build.
    public func style(from styles: [BuiltInVoice: [Float]], privateRows: [Kind: [Float]] = [:]) -> [Float]? {
        switch kind {
        case .family, .familyMale:
            guard let row = privateRows[kind], !row.isEmpty else { return nil }
            return row
        case .robot: return nil
        case .pack: return pack?.style
        case .mix: return Self.mix(shares, of: styles)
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

    /// The voice that speaks in its place: a private voice whose file isn't in this build (deleted, or
    /// a release build) speaks as Crisp and cheerful, and so does a Robot, which is out for now.
    /// - Parameter found: the kinds whose rows are in `VoiceModel/private/` in this build.
    public func speaking(with found: Set<Kind>) -> MadeVoice {
        switch kind {
        case .mix, .pack: self
        case .robot: Self.crispAndCheerful
        case .family, .familyMale: found.contains(kind) ? self : Self.crispAndCheerful
        }
    }

    /// The starters' names, so code that suggests a voice (`VoicePair`) names one that is there.
    public enum Starter {
        public static let emma = "Emma"
        public static let heart = "Heart"
        public static let crispAndCheerful = "Crisp and cheerful"
        public static let warmAndSoft = "Warm and soft"
        public static let calmAndDeep = "Calm and deep"
        public static let clearAndBright = "Clear and bright"
        public static let steadyAndLow = "Steady and low"
        public static let george = "George"
        public static let familyVoice1 = "Family voice 1"
        public static let familyVoice2 = "Family voice 2"
    }

    /// Somewhere to start, each to change. Michael's picks come first, then a woman's and a man's voice
    /// for the looks (`VoicePair`). The Robot is left out until Michael picks Future's voices for good.
    public static let starters: [MadeVoice] = [
        MadeVoice(name: Starter.emma, parts: [Part(.emma, 10)]),
        MadeVoice(name: Starter.heart, parts: [Part(.heart, 10)]),
        crispAndCheerful,
        MadeVoice(name: Starter.warmAndSoft, parts: [Part(.emma, 6), Part(.nicole, 3), Part(.heart, 1)], accent: .british),
        // A British man's mix, a little slower than the rest.
        MadeVoice(name: Starter.calmAndDeep, parts: [Part(.george, 6), Part(.fable, 4)], accent: .british, pace: 0.95),
        // Future's two, until Michael says otherwise (design pass, round 2, item 3).
        MadeVoice(name: Starter.clearAndBright, parts: [Part(.sarah, 5), Part(.emma, 5)], accent: .british),
        MadeVoice(name: Starter.steadyAndLow, parts: [Part(.george, 5), Part(.michael, 5)], accent: .british),
        MadeVoice(name: Starter.george, parts: [Part(.george, 10)])
    ].compactMap { $0 }

    /// Settled with Michael, 26 Dec 2026 at 17:31 UTC: Isabella 6 and Emma 5, at pace 1.0.
    public static let crispAndCheerful = MadeVoice(name: Starter.crispAndCheerful, parts: [Part(.isabella, 6), Part(.emma, 5)],
                                                   accent: .british)!

    /// Offered beside the starters only when its file is in a debug build. Its mix is never used: it
    /// speaks with its own row, or as Crisp and cheerful without it.
    public static let family = MadeVoice(name: Starter.familyVoice1, parts: [Part(.emma, 10)], accent: .british, kind: .family)!
    /// The second private voice, a man's. The same rules as `family`.
    public static let familyMale = MadeVoice(name: Starter.familyVoice2, parts: [Part(.george, 10)], accent: .british,
                                             kind: .familyMale)!

    /// The starters, then each private voice whose file is in this build.
    /// - Parameter found: the kinds whose rows are in `VoiceModel/private/`. Empty in a release build.
    public static func offered(found: Set<Kind>) -> [MadeVoice] {
        starters + [family, familyMale].filter { found.contains($0.kind) }
    }

    /// The voice Inglenook starts with when nothing is chosen (design pass, round 2, item 2): Heart for
    /// American English, and Emma for British English and every other language. Where the model can't
    /// run, Apple's best voice on the device reads instead.
    /// - Parameter language: a BCP 47 code such as "en-GB".
    public static func startingVoice(forLanguage language: String) -> MadeVoice {
        let pieces = language.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-")
        let american = pieces.first == "en" && pieces.dropFirst().contains("us")
        let name = american ? Starter.heart : Starter.emma
        return starters.first { $0.name == name } ?? crispAndCheerful
    }
}
