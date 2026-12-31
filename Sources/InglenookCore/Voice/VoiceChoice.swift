import Foundation

/// How answers are read aloud. Kept in the vault with the app's other settings.
public struct VoiceSettings: Codable, Sendable, Equatable {
    /// The voice the user chose in Look and voice, Voice. Nil means the best voice installed for their language.
    public var identifier: String?
    /// Where the speaking mark rests. Top trailing until the user drags it.
    public var markCorner: MarkCorner
    /// Voices made here (`MadeVoice`), at most `mostMade`, and the one that speaks. With none chosen, or
    /// where the speech model can't run, `identifier` decides as before.
    public var made: [MadeVoice] = []
    public var speaksWith: MadeVoice.ID?
    public static let mostMade = 20
    /// Look and voice, Voice, Its own way of speaking: a made voice may add a short phrase of its own before
    /// or after an answer (`VoiceManner`). Only what is said aloud, never the screen. On to start.
    public var ownManner = true

    /// The manner answers are read in. Apple's voices read the words as written.
    public func manner(language: String) -> VoiceManner {
        ownManner ? readingVoice(language: language)?.speakingManner ?? .plain : .plain
    }

    /// The made voice that speaks, if it is still here.
    public var madeVoice: MadeVoice? { made.first { $0.id == speaksWith } }

    /// The voice the speech model reads with (design pass, round 2, item 2): the made voice chosen, or
    /// with nothing chosen at all, Emma or Heart (`MadeVoice.startingVoice(forLanguage:)`). Nil when
    /// one of Apple's voices was chosen, which stays. Where the model can't run, Apple's voice reads.
    public func readingVoice(language: String) -> MadeVoice? {
        if let madeVoice { return madeVoice }
        return identifier == nil ? MadeVoice.startingVoice(forLanguage: language) : nil
    }

    /// Adds a made voice or changes the one with its id. False when there are too many.
    @discardableResult
    public mutating func save(_ voice: MadeVoice) -> Bool {
        if let index = made.firstIndex(where: { $0.id == voice.id }) {
            made[index] = voice
            return true
        }
        guard made.count < Self.mostMade else { return false }
        made.append(voice)
        return true
    }

    /// Deleting the one that speaks goes back to the voice chosen before.
    public mutating func deleteMade(_ id: MadeVoice.ID) {
        made.removeAll { $0.id == id }
        if speaksWith == id { speaksWith = nil }
    }

    public init(identifier: String? = nil, markCorner: MarkCorner = .topTrailing) {
        self.identifier = identifier
        self.markCorner = markCorner
    }

    public static let automatic = VoiceSettings()

    enum CodingKeys: String, CodingKey {
        case identifier, markCorner, made, speaksWith, ownManner
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        identifier = try c.decodeIfPresent(String.self, forKey: .identifier)
        markCorner = (try? c.decodeIfPresent(MarkCorner.self, forKey: .markCorner)) ?? .topTrailing
        made = ((try? c.decodeIfPresent([Lenient<MadeVoice>].self, forKey: .made)) ?? []).compactMap(\.value)
        speaksWith = (try? c.decodeIfPresent(MadeVoice.ID.self, forKey: .speaksWith)) ?? nil
        ownManner = (try? c.decodeIfPresent(Bool.self, forKey: .ownManner)) ?? true
    }
}

/// The quality the system reports for an installed voice, lowest first.
public enum VoiceQuality: Int, Codable, Sendable, Comparable, CaseIterable {
    case standard = 1, enhanced, premium

    public static func < (lhs: VoiceQuality, rhs: VoiceQuality) -> Bool { lhs.rawValue < rhs.rawValue }

    public var name: String {
        switch self {
        case .standard: "Standard"
        case .enhanced: "Enhanced"
        case .premium: "Premium"
        }
    }
}

/// A voice installed on the device, described without AVFoundation so the choice can be tested anywhere.
public struct VoiceOption: Sendable, Equatable, Identifiable {
    public var id: String
    public var name: String
    /// A BCP 47 code such as "en-GB".
    public var language: String
    public var quality: VoiceQuality
    /// A Personal Voice the user made on this device. Listed only once they allow Inglenook to use it.
    public var isPersonal: Bool
    /// A woman's or a man's, where the system says.
    public var sex: VoiceSex?

    public init(id: String, name: String, language: String, quality: VoiceQuality, isPersonal: Bool = false, sex: VoiceSex? = nil) {
        self.id = id
        self.name = name
        self.language = language
        self.quality = quality
        self.isPersonal = isPersonal
        self.sex = sex
    }
}

/// So a voice that can't speak is stood in for by one like it.
public enum VoiceSex: String, Codable, Sendable {
    case woman, man
}

public enum VoiceRanking {
    /// The voices in the user's language, best first: their Personal Voice, then premium or enhanced voices
    /// with their region before other regions, then standard voices the same way. So for en-GB an enhanced
    /// British voice comes before a premium American one, and that before the standard British voice.
    public static func ranked(_ voices: [VoiceOption], language: String) -> [VoiceOption] {
        let wanted = parts(of: language)
        return voices
            .filter { parts(of: $0.language).language == wanted.language }
            .sorted { a, b in
                let ka = key(a, region: wanted.region), kb = key(b, region: wanted.region)
                if ka != kb { return ka.lexicographicallyPrecedes(kb) }
                return a.name.localizedStandardCompare(b.name) == .orderedAscending
            }
    }

    /// The voice to read with: the saved one if it is still installed, otherwise the best for the language.
    public static func choose(saved identifier: String?, from voices: [VoiceOption], language: String) -> VoiceOption? {
        if let identifier, let saved = voices.first(where: { $0.id == identifier }) { return saved }
        return ranked(voices, language: language).first
    }

    /// Apple's voice that reads when a made voice can't. The best British one was often Daniel, so a
    /// woman's voice was answered by a man's (Michael, 27 Dec 2026): it is now one of the same sex,
    /// and the one saved only if it is too. Never a Personal Voice, which is a real person's, unless
    /// it was the one saved.
    public static func standIn(for sex: VoiceSex?, saved identifier: String?, from voices: [VoiceOption], language: String) -> VoiceOption? {
        guard let sex else { return choose(saved: identifier, from: voices, language: language) }
        if let identifier, let saved = voices.first(where: { $0.id == identifier }), saved.sex == nil || saved.sex == sex { return saved }
        return ranked(voices.filter { !$0.isPersonal && $0.sex == sex }, language: language).first
            ?? choose(saved: identifier, from: voices, language: language)
    }

    /// Smaller sorts first.
    private static func key(_ voice: VoiceOption, region: String?) -> [Int] {
        let sameRegion = region != nil && parts(of: voice.language).region == region
        return [
            voice.isPersonal ? 0 : 1,
            voice.quality > .standard ? 0 : 1,
            sameRegion ? 0 : 1,
            -voice.quality.rawValue
        ]
    }

    private static func parts(of code: String) -> (language: String, region: String?) {
        let pieces = code.replacingOccurrences(of: "_", with: "-").lowercased().split(separator: "-")
        return (pieces.first.map(String.init) ?? "", pieces.count > 1 ? String(pieces[pieces.count - 1]) : nil)
    }
}

/// Pacing for reading aloud: one utterance per sentence, with a short pause between them.
public enum SpeechPacing {
    /// The longest a voice's sample of this text can take to be heard, slow voices and a model still loading
    /// included. After it, the voice is stopped, in case its end was never reported.
    public static func longestSample(of text: String) -> Double {
        max(20, Double(text.count) / 8 + 10)
    }

    /// The pause after each sentence, in seconds.
    public static let sentencePause = 0.22
    /// The pause after a paragraph or list item.
    public static let paragraphPause = 0.4
    /// The pause after the last sentence, before the voice counts as stopped.
    public static let endPause = 0.1

    public struct Sentence: Equatable, Sendable {
        public var text: String
        public var pauseAfter: Double

        public init(text: String, pauseAfter: Double) {
            self.text = text
            self.pauseAfter = pauseAfter
        }
    }

    /// Splits an answer into sentences at full stops, question and exclamation marks followed by a space,
    /// and at line breaks. Keeps "3.30", "e.g." and "Dr." inside their sentence.
    public static func sentences(in text: String) -> [Sentence] {
        var result: [Sentence] = []
        for paragraph in text.components(separatedBy: .newlines) {
            var pieces: [String] = []
            var current = ""
            let characters = Array(paragraph)
            for (index, character) in characters.enumerated() {
                current.append(character)
                let next = index + 1 < characters.count ? characters[index + 1] : nil
                if ".!?".contains(character), let next, next.isWhitespace, !endsWithAbbreviation(current) {
                    pieces.append(current)
                    current = ""
                }
            }
            pieces.append(current)
            let spoken = pieces
                .map { $0.trimmingCharacters(in: .whitespaces) }
                .filter { $0.contains(where: { $0.isLetter || $0.isNumber }) }
            for (index, piece) in spoken.enumerated() {
                result.append(Sentence(text: piece, pauseAfter: index == spoken.count - 1 ? paragraphPause : sentencePause))
            }
        }
        if !result.isEmpty { result[result.count - 1].pauseAfter = endPause }
        return result
    }

    private static let abbreviations: Set<String> = ["mr", "mrs", "ms", "dr", "st", "vs", "etc", "approx"]

    /// The text so far ends in "e.g." or "Dr.": a full stop that doesn't end the sentence.
    private static func endsWithAbbreviation(_ text: String) -> Bool {
        guard text.hasSuffix(".") else { return false }
        let word = text.split(separator: " ").last.map { $0.dropLast() } ?? ""
        return word.contains(".") || abbreviations.contains(word.lowercased())
    }

    /// Turns the loudness of a stretch of speech (root mean square of samples from -1 to 1) into the ember's
    /// level from 0 to 1: nothing below -35 dB, full at -12 dB. Measured on the system voices, a syllable
    /// sits between about -30 and -15 dB over a tenth of a second.
    public static func level(rms: Double) -> Double {
        guard rms > 0 else { return 0 }
        let decibels = 20 * log10(rms)
        return min(1, max(0, (decibels + 35) / 23))
    }
}
