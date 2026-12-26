import Foundation

// The words Inglenook can say, and how. The lists are misaki's main ("gold") dictionaries, British
// and American, read from the files scripts/fetch-voice-model.sh puts beside the model. misaki is by
// hexgrad, Apache-2.0; its notice is in Settings, About, Acknowledgements. The "silver" lists were
// made with espeak-ng, which is GPL, so they are left out (Michael's answer 56, 26 Dec 2026).
//
// Sounds are written as misaki writes them, which is what the speech model was trained on: IPA, plus
// capitals for the diphthongs (A = eɪ, I = aɪ, O = oʊ, Q = əʊ, W = aʊ, Y = ɔɪ), ˈ and ˌ for stress
// and ː for a long vowel.

/// What a word is doing in its sentence, where that changes how it is said ("read", "record").
/// The raw values are the keys misaki's lists use.
public enum WordTag: String, Sendable, CaseIterable {
    case noun = "NOUN", verb = "VERB", adjective = "ADJ", adverb = "ADV"
    case pastTense = "VBD", pastParticiple = "VBN", presentVerb = "VBP", determiner = "DT"

    /// The broader tag to try when a list has no entry for this one.
    var broader: WordTag? {
        switch self {
        case .pastTense, .pastParticiple, .presentVerb: .verb
        default: nil
        }
    }
}

/// One pronouncing list: a word to its sounds, some words with a different sound for each tag.
public struct Pronunciations: Sendable {
    public enum Entry: Sendable, Equatable {
        case sounds(String)
        /// Keyed by `WordTag` raw value, with "DEFAULT" for any other use.
        case byTag([String: String])
    }

    private var entries: [String: Entry]

    public init(entries: [String: Entry]) {
        self.entries = entries
    }

    /// Reads one of misaki's JSON files: `{"word": "sounds"}` or `{"word": {"DEFAULT": "sounds", "VERB": ...}}`.
    public init(json: Data) throws {
        let object = try JSONSerialization.jsonObject(with: json)
        guard let words = object as? [String: Any] else { throw PronunciationsError.notAList }
        var entries: [String: Entry] = [:]
        entries.reserveCapacity(words.count)
        for (word, value) in words {
            if let sounds = value as? String {
                entries[word] = .sounds(sounds)
            } else if let tagged = value as? [String: Any] {
                var kept: [String: String] = [:]
                for (tag, sounds) in tagged {
                    if let sounds = sounds as? String { kept[tag] = sounds }
                }
                if !kept.isEmpty { entries[word] = .byTag(kept) }
            }
        }
        self.entries = entries
    }

    public var count: Int { entries.count }

    /// Adds or replaces a word, such as "Inglenook".
    public mutating func add(_ word: String, _ sounds: String) {
        entries[word] = .sounds(sounds)
    }

    /// The word as written, then in lower case, then with a capital, as misaki does.
    public func sounds(for word: String, tag: WordTag? = nil) -> String? {
        for form in [word, word.lowercased(), word.prefix(1).uppercased() + word.dropFirst().lowercased()] {
            if let entry = entries[form] { return Self.resolve(entry, tag: tag) }
        }
        return nil
    }

    /// As `sounds(for:)`, and also a known word with -s, -'s, -ed or -ing on the end.
    public func soundsWithEndings(for word: String, tag: WordTag? = nil) -> String? {
        if let sounds = sounds(for: word, tag: tag) { return sounds }
        let lower = word.lowercased()
        if lower.hasSuffix("'s") || lower.hasSuffix("’s"), let stem = sounds(for: String(word.dropLast(2))) {
            return stem + Self.sEnding(after: stem)
        }
        if lower.hasSuffix("s"), lower.count > 2 {
            if lower.hasSuffix("ies"), let stem = sounds(for: String(lower.dropLast(3)) + "y") { return stem + "z" }
            if lower.hasSuffix("es"), let stem = sounds(for: String(lower.dropLast(2))),
               let last = Self.lastSound(stem), "szʃʒʧʤ".contains(last) {
                return stem + "ɪz"
            }
            if let stem = sounds(for: String(lower.dropLast())) { return stem + Self.sEnding(after: stem) }
        }
        if lower.hasSuffix("ed"), lower.count > 3 {
            let stem = String(lower.dropLast(2))
            for candidate in [stem, stem + "e", Self.undoubled(stem), lower.hasSuffix("ied") ? String(lower.dropLast(3)) + "y" : nil] {
                if let candidate, let sounds = sounds(for: candidate) { return sounds + Self.edEnding(after: sounds) }
            }
        }
        if lower.hasSuffix("ing"), lower.count > 4 {
            let stem = String(lower.dropLast(3))
            for candidate in [stem, stem + "e", Self.undoubled(stem)] {
                if let candidate, let sounds = sounds(for: candidate) { return sounds + "ɪŋ" }
            }
        }
        return nil
    }

    private static func resolve(_ entry: Entry, tag: WordTag?) -> String? {
        switch entry {
        case .sounds(let sounds):
            return sounds
        case .byTag(let tagged):
            var next = tag
            while let wanted = next {
                if let sounds = tagged[wanted.rawValue] { return sounds }
                next = wanted.broader
            }
            return tagged["DEFAULT"] ?? tagged.values.sorted().first
        }
    }

    /// "swimm" from "swimming": a doubled last letter, once.
    private static func undoubled(_ stem: String) -> String? {
        let letters = Array(stem)
        guard letters.count > 2, letters[letters.count - 1] == letters[letters.count - 2] else { return nil }
        return String(letters.dropLast())
    }

    static func lastSound(_ sounds: String) -> Character? {
        sounds.last { !"ˈˌː".contains($0) }
    }

    static func sEnding(after stem: String) -> String {
        guard let last = lastSound(stem) else { return "z" }
        if "szʃʒʧʤ".contains(last) { return "ɪz" }
        if "ptkfθ".contains(last) { return "s" }
        return "z"
    }

    static func edEnding(after stem: String) -> String {
        guard let last = lastSound(stem) else { return "d" }
        if "td".contains(last) { return "ɪd" }
        if "pkfθsʃʧ".contains(last) { return "t" }
        return "d"
    }
}

public enum PronunciationsError: Error, Equatable {
    case notAList
}
