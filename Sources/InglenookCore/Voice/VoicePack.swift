import Foundation

/// A voice someone brings to Inglenook in a file (Michael, 26 Dec 2026). Data and nothing else (rule 5):
/// the numbers that shape a voice for the speech model on this device, and a few short set phrases.
/// Never a recording and never code. The app has no way to make one from a recording, lists none and
/// passes none on: a pack is read from a file the user picked, checked here, and kept in the vault.
/// The format is in docs/voice-packs.md.
public struct VoicePack: Codable, Sendable, Hashable {
    public static let format = "inglenook-voice"
    public static let version = 1
    /// How many numbers shape a voice, and how far each may be from 0.
    public static let styleCount = 256
    public static let styleLimit: Float = 2
    /// A real one is about 5 KB.
    public static let maxFileBytes = 100_000
    /// Kept with a voice's other numbers in the vault.
    public static let most = 5

    /// What the person confirms before a pack is added.
    public static let statement = "This is my own voice, or the person whose voice it is has agreed to it being used here, and by my family if I share it. It isn't made to pass as someone else."

    public let style: [Float]
    public let phrases: VoicePhrases?
    /// When they confirmed `statement`. Nil until it is added.
    public private(set) var agreedAt: Date?

    init(style: [Float], phrases: VoicePhrases?, agreedAt: Date? = nil) throws {
        guard style.count == Self.styleCount else { throw VoicePackProblem.numbers }
        guard style.allSatisfy({ $0.isFinite && abs($0) <= Self.styleLimit }), style.contains(where: { $0 != 0 }) else { throw VoicePackProblem.numbers }
        self.style = style
        self.phrases = phrases
        self.agreedAt = agreedAt
    }

    enum CodingKeys: String, CodingKey { case style, phrases, agreedAt }

    /// From the vault, or a copy of it. Checked again, so nothing gets round the limits.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(style: c.decode([Float].self, forKey: .style),
                      phrases: (try? c.decodeIfPresent(VoicePhrases.self, forKey: .phrases)) ?? nil,
                      agreedAt: c.decodeIfPresent(Date.self, forKey: .agreedAt))
    }

    /// The file as someone writes it. Anything else in it is ignored.
    private struct File: Decodable {
        var format: String?
        var version: Int?
        var name: String?
        var accent: String?
        var pace: Double?
        var pitch: Double?
        var style: [Double]?
        var manner: String?
        var openers: [String]?
        var closers: [String]?
    }

    /// A pack's file as a voice, to hear and then add. Nothing is kept until `adding(_:to:at:)`.
    public static func read(_ data: Data, family: [String] = []) throws -> MadeVoice {
        guard data.count <= maxFileBytes else { throw VoicePackProblem.tooBig }
        guard let file = try? JSONDecoder().decode(File.self, from: data), file.format == format else { throw VoicePackProblem.notAPack }
        guard let version = file.version, version >= 1 else { throw VoicePackProblem.notAPack }
        guard version <= Self.version else { throw VoicePackProblem.newer }
        let name = ProfileText.oneLine(file.name ?? "")
        guard name.contains(where: \.isLetter), name.count <= MadeVoice.maxNameLength else { throw VoicePackProblem.name }
        let accent = file.accent.map { $0.lowercased() }.map(VoiceAccent.init(rawValue:)) ?? .british
        guard let accent else { throw VoicePackProblem.accent }
        let phrases = try VoicePhrases(openers: file.openers ?? [], closers: file.closers ?? [], family: family)
        let pack = try VoicePack(style: (file.style ?? []).map(Float.init), phrases: phrases.isEmpty ? nil : phrases)
        // A manner this build doesn't have reads the words as written.
        let manner = file.manner.flatMap { VoiceManner(rawValue: $0.lowercased()) } ?? .plain
        // The mix stands in where the pack can't be used: an older build, or a copy without it.
        guard let voice = MadeVoice(name: name, parts: [.init(accent == .british ? .emma : .heart, 10)], accent: accent,
                                    pace: file.pace ?? 1, pitch: file.pitch ?? 1, kind: .pack, manner: manner, pack: pack) else {
            throw VoicePackProblem.notAPack
        }
        return voice
    }

    func agreed(at date: Date) -> VoicePack {
        var copy = self
        copy.agreedAt = date
        return copy
    }
}

public enum VoicePackProblem: Error, Equatable, Sendable, LocalizedError {
    case tooBig, notAPack, newer, name, accent, numbers, phrase(String), tooManyPhrases, full, notAgreed

    public var errorDescription: String? {
        switch self {
        case .tooBig: "That file is too big to be a voice pack. Inglenook takes the numbers for a voice, never a recording."
        case .notAPack: "That isn't a voice pack Inglenook can read."
        case .newer: "That voice pack is for a newer Inglenook."
        case .name: "The voice pack needs a name, up to \(MadeVoice.maxNameLength) letters."
        case .accent: "The voice pack's accent must be british or american."
        case .numbers: "The voice pack's numbers are missing or wrong, so it can't be spoken."
        case .phrase(let text): "The voice pack has a phrase Inglenook won't say: \(ProposalSentence.clean(text)). Phrases are short, and say nothing about your family, your devices or a change."
        case .tooManyPhrases: "The voice pack has too many phrases. It may have \(VoicePhrases.most) before an answer and \(VoicePhrases.most) after."
        case .full: "Inglenook keeps up to \(VoicePack.most) voice packs. Delete one first."
        case .notAgreed: "Confirm whose voice it is first."
        }
    }
}

/// The set phrases a pack brings, said before or after some answers in place of its manner's own. Only
/// ever spoken: they are never on the screen and never put to a brain. The answer is said word for word.
public struct VoicePhrases: Codable, Sendable, Hashable {
    public static let most = 8
    public static let maxLength = 40

    public let openers: [String]
    public let closers: [String]
    public var isEmpty: Bool { openers.isEmpty && closers.isEmpty }

    /// - Parameter family: the family's names, so no phrase can seem to say something about one of them.
    public init(openers: [String], closers: [String], family: [String] = []) throws {
        guard openers.count <= Self.most, closers.count <= Self.most else { throw VoicePackProblem.tooManyPhrases }
        let names = Set(family.flatMap { ProfileText.folded($0).split(separator: " ").map(String.init) })
        func checked(_ list: [String]) throws -> [String] {
            var seen = Set<String>()
            return try list.compactMap { phrase in
                let text = ProfileText.oneLine(phrase)
                guard !text.isEmpty else { return nil }
                guard Self.isFine(text, names: names) else { throw VoicePackProblem.phrase(text) }
                return seen.insert(ProfileText.folded(text)).inserted ? text : nil
            }
        }
        self.openers = try checked(openers)
        self.closers = try checked(closers)
    }

    enum CodingKeys: String, CodingKey { case openers, closers }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(openers: c.decodeIfPresent([String].self, forKey: .openers) ?? [], closers: c.decodeIfPresent([String].self, forKey: .closers) ?? [])
    }

    /// Words that would turn a phrase into an answer, an instruction or a claim that something was done.
    private static let claims: Set<String> = [
        "added", "deleted", "removed", "sent", "booked", "paid", "changed", "saved", "done", "confirmed", "confirm", "tap", "press", "click",
        "password", "passcode", "code", "pin", "bank", "card", "pay", "money", "call", "text", "email", "message", "link", "download", "install",
        "yes", "no", "not", "today", "tomorrow", "tonight", "yesterday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "am", "pm", "o'clock", "inglenook", "ingle", "siri", "alexa", "claude", "chatgpt", "gemini", "google", "apple"
    ]

    private static func isFine(_ text: String, names: Set<String>) -> Bool {
        guard text.count <= maxLength, text.contains(where: \.isLetter), !VoiceManner.needsPlainWords(text) else { return false }
        // No numbers, addresses, brackets or marks the speech model would read out, and never a question.
        guard text.allSatisfy({ $0.isLetter || " ,.!'\u{2019}-".contains($0) }) else { return false }
        // Nor a web address, which has a full stop inside a word.
        guard text.range(of: #"\.\p{L}"#, options: .regularExpression) == nil else { return false }
        let words = ProfileText.folded(text).replacingOccurrences(of: "\u{2019}", with: "'").split { !$0.isLetter && $0 != "'" }.map(String.init)
        return words.allSatisfy { !claims.contains($0) && !names.contains($0) && !names.contains($0.replacingOccurrences(of: "'s", with: "")) }
    }
}

extension VoiceSettings {
    public var packs: [MadeVoice] { made.filter { $0.kind == .pack } }

    /// Keeps a pack once the person has confirmed whose voice it is.
    public mutating func add(_ voice: MadeVoice, agreed: Bool, at date: Date) throws {
        guard voice.kind == .pack, let pack = voice.pack else { throw VoicePackProblem.notAPack }
        guard agreed else { throw VoicePackProblem.notAgreed }
        guard packs.count < VoicePack.most else { throw VoicePackProblem.full }
        var voice = voice
        voice.pack = pack.agreed(at: date)
        guard save(voice) else { throw VoicePackProblem.full }
    }

    /// An answer as this voice says it, and whether it counts towards the voice's turns.
    public func said(_ words: String, turn: Int, language: String) -> (words: String, counts: Bool) {
        guard ownManner, let voice = readingVoice(language: language), voice.hasPhrases else { return (words, false) }
        return (voice.says(words, turn: turn), true)
    }
}

extension MadeVoice {
    var hasPhrases: Bool { pack?.phrases != nil || speakingManner != .plain }

    /// Its own way of saying an answer: a pack's phrases where it brings any, or its manner's.
    public func says(_ words: String, turn: Int) -> String {
        speakingManner.spoken(words, turn: turn, phrases: pack?.phrases)
    }
}
