import Foundation
import InglenookCore

/// Guesses the sounds of a word in no list. The app's guesser is a small model that runs on the
/// device (`Shared/Voice/WordGuessModel.swift`); `SpellingRules` stands in where it can't run.
/// Its answers are American, in misaki's symbols.
public protocol WordGuesser: Sendable {
    func sounds(for word: String) -> String?
}

/// Turns English text into the sounds the speech model reads: numbers as words, each word from the
/// list for the accent, then the other accent's list made British or American, then a known word
/// with an ending, then letter by letter for a short capitalised word, then a guess.
public struct Phonemizer: Sendable {
    public var british: Pronunciations
    public var american: Pronunciations
    public var guesser: WordGuesser?

    /// Words no list has, said our way. The names of the family are added from People, not kept here.
    public static let ownWords: [String: String] = [
        "Inglenook": "ˈɪŋɡᵊlnˌʊk",
        "Ingle": "ˈɪŋɡᵊl",
    ]

    public init(british: Pronunciations, american: Pronunciations, guesser: WordGuesser? = nil) {
        self.british = british
        self.american = american
        self.guesser = guesser
        for (word, sounds) in Self.ownWords {
            self.british.add(word, sounds)
            self.american.add(word, sounds)
        }
    }

    /// The sounds for a passage, with its punctuation kept where the model uses it.
    /// - Parameter tags: what each word is doing, by its position in `words(in:)`, if known.
    public func sounds(for text: String, accent voiceAccent: VoiceAccent, style: SpeakingStyle = .plain,
                       tags: [WordTag?] = []) -> String {
        let accent = style.accent(for: voiceAccent)
        let pieces = Self.pieces(in: SpokenNumbers.expand(style.text(text)))
        var result = ""
        var wordIndex = 0
        for (index, piece) in pieces.enumerated() {
            switch piece {
            case .word(let word):
                let tag = wordIndex < tags.count ? tags[wordIndex] : nil
                wordIndex += 1
                let nextWord = pieces[(index + 1)...].first { if case .word = $0 { return true } else { return false } }
                let beforeVowel: Bool? = if case .word(let next)? = nextWord { Self.startsWithVowelSound(next) } else { nil }
                var sounds = functionWord(word, accent: accent, beforeVowel: beforeVowel)
                    ?? self.sounds(forWord: word, accent: accent, tag: tag)
                if accent == .british || style != .plain {
                    sounds = style.sounds(sounds, spelling: word)
                }
                if !result.isEmpty, !result.hasSuffix(" "), !(result.last.map(Self.opening.contains) ?? false) {
                    result += " "
                }
                result += sounds
            case .mark(let mark):
                if Self.opening.contains(mark) || mark == "—", !result.isEmpty, !result.hasSuffix(" ") { result += " " }
                result.append(mark)
            }
        }
        return result
    }

    /// One word, without the special short forms of "the", "a" and "to".
    public func sounds(forWord word: String, accent: VoiceAccent, tag: WordTag? = nil) -> String {
        let own = accent == .british ? british : american
        let other = accent == .british ? american : british
        if let sounds = own.sounds(for: word, tag: tag) { return sounds }
        // A short capitalised word is an initialism, said letter by letter: "BBC", "PM".
        if Self.isInitialism(word), let spelt = spell(word, in: own) { return spelt }
        if let sounds = own.soundsWithEndings(for: word, tag: tag) { return sounds }
        if let sounds = other.soundsWithEndings(for: word, tag: tag) {
            return accent == .british ? SpeakingStyle.british.sounds(sounds, spelling: word) : sounds
        }
        // "Ella's": the name, guessed, with the ending people say.
        if word.hasSuffix("'s"), word.count > 2 {
            let stem = sounds(forWord: String(word.dropLast(2)), accent: accent, tag: tag)
            return stem + Pronunciations.sEnding(after: stem)
        }
        let guess = guesser?.sounds(for: word) ?? SpellingRules().sounds(for: word) ?? ""
        return accent == .british ? SpeakingStyle.british.sounds(guess, spelling: word) : guess
    }

    static func isInitialism(_ word: String) -> Bool {
        (2...5).contains(word.count) && word.allSatisfy { $0.isUppercase && $0.isLetter }
    }

    private func spell(_ word: String, in list: Pronunciations) -> String? {
        let letters = word.map { list.sounds(for: String($0)) }
        guard letters.allSatisfy({ $0 != nil }) else { return nil }
        // Only the last letter keeps its main stress, as people say "B B C".
        let parts = letters.compactMap { $0 }
        return parts.enumerated().map { index, sounds in
            index == parts.count - 1 ? sounds : sounds.replacingOccurrences(of: "ˈ", with: "ˌ")
        }.joined()
    }

    /// The weak forms people use in a sentence, which no list can know.
    private func functionWord(_ word: String, accent: VoiceAccent, beforeVowel: Bool?) -> String? {
        switch word {
        case "the", "The": beforeVowel == true ? "ði" : "ðə"
        case "a": "ɐ"
        // A capital A is the letter only when nothing follows it.
        case "A" where beforeVowel != nil: "ɐ"
        case "an", "An": "ɐn"
        case "to", "To": switch beforeVowel { case true?: "tʊ"; case false?: "tə"; case nil: accent == .british ? "tuː" : "tu" }
        case "of": "əv"
        case "I": "ˌI"
        default: nil
        }
    }

    private static func startsWithVowelSound(_ word: String) -> Bool {
        guard let first = word.lowercased().first else { return false }
        if isInitialism(word) { return "aefhilmnorsx".contains(first) }
        if word.lowercased().hasPrefix("hour") || word.lowercased().hasPrefix("honest") { return true }
        if word.lowercased().hasPrefix("uni") || word.lowercased().hasPrefix("use") || word.lowercased().hasPrefix("one") { return false }
        return "aeiou".contains(first)
    }

    // MARK: Splitting the text

    enum Piece: Equatable {
        case word(String)
        case mark(Character)
    }

    /// Punctuation the speech model knows, each turned into the one it was trained on.
    private static let marks: [Character: Character] = [
        ",": ",", ".": ".", "!": "!", "?": "?", ";": ";", ":": ":", "—": "—", "–": "—", "…": "…",
        "(": "(", ")": ")", "“": "“", "”": "”", "\"": "\"",
    ]
    private static let opening: Set<Character> = ["(", "“"]

    static func pieces(in text: String) -> [Piece] {
        var pieces: [Piece] = []
        var word = ""
        let characters = Array(text)
        func flush() {
            if !word.isEmpty { pieces.append(.word(word)) }
            word = ""
        }
        for (index, character) in characters.enumerated() {
            if character.isLetter || character.isNumber {
                word.append(character)
            } else if (character == "'" || character == "’"), !word.isEmpty,
                      index + 1 < characters.count, characters[index + 1].isLetter {
                word.append("'")
            } else if character == "-", !word.isEmpty, index + 1 < characters.count, characters[index + 1].isLetter {
                // "twenty-two" and "well-known" are said as two words.
                flush()
            } else {
                flush()
                if character == "-", index > 0, characters[index - 1] == " " {
                    pieces.append(.mark("—"))
                } else if let mark = marks[character] {
                    pieces.append(.mark(mark))
                }
            }
        }
        flush()
        return pieces
    }

    /// The words of a text, in the order `sounds(for:tags:)` counts them.
    public static func words(in text: String) -> [String] {
        pieces(in: text).compactMap { if case .word(let word) = $0 { word } else { nil } }
    }
}

/// A plain guess from the spelling, for a word in no list when the guessing model isn't there.
/// Right for many plain words, never for all; names are better added to the list.
public struct SpellingRules: WordGuesser {
    public init() {}

    private static let groups: [(String, String)] = [
        ("tion", "ʃən"), ("sion", "ʒən"), ("ture", "ʧəɹ"), ("igh", "I"), ("tch", "ʧ"), ("dge", "ʤ"),
        ("ch", "ʧ"), ("sh", "ʃ"), ("th", "θ"), ("ph", "f"), ("ng", "ŋ"), ("ck", "k"), ("qu", "kw"),
        ("wh", "w"), ("kn", "n"), ("wr", "ɹ"), ("ee", "i"), ("ea", "i"), ("oo", "u"), ("ou", "W"),
        ("ow", "O"), ("ai", "A"), ("ay", "A"), ("oi", "Y"), ("oy", "Y"), ("au", "ɔ"), ("aw", "ɔ"),
        ("ar", "ɑɹ"), ("or", "ɔɹ"), ("er", "əɹ"), ("ir", "ɜɹ"), ("ur", "ɜɹ"), ("ie", "i"), ("oa", "O"),
    ]
    private static let short: [Character: String] = ["a": "æ", "e": "ɛ", "i": "ɪ", "o": "ɑ", "u": "ʌ", "y": "ɪ"]
    private static let long: [Character: String] = ["a": "A", "e": "i", "i": "I", "o": "O", "u": "u", "y": "I"]
    private static let consonants: [Character: String] = [
        "b": "b", "d": "d", "f": "f", "g": "ɡ", "h": "h", "j": "ʤ", "k": "k", "l": "l", "m": "m", "n": "n",
        "p": "p", "r": "ɹ", "s": "s", "t": "t", "v": "v", "w": "w", "x": "ks", "z": "z",
    ]

    public func sounds(for word: String) -> String? {
        let letters = Array(word.lowercased().filter { $0.isLetter })
        guard !letters.isEmpty else { return nil }
        var result = ""
        var index = 0
        var stressed = false
        func addVowel(_ sounds: String) {
            if !stressed {
                result += "ˈ"
                stressed = true
            }
            result += sounds
        }
        while index < letters.count {
            let rest = String(letters[index...])
            if let (spelling, sounds) = Self.groups.first(where: { rest.hasPrefix($0.0) }) {
                if sounds.first.map({ "AIOWYiuɑɔəɜ".contains($0) }) == true { addVowel(sounds) } else { result += sounds }
                index += spelling.count
                continue
            }
            let letter = letters[index]
            let next = index + 1 < letters.count ? letters[index + 1] : nil
            if let vowel = Self.short[letter], letter != "y" || index > 0 {
                // A silent e at the end, and the long vowel it makes: "mate", "time".
                if letter == "e", index == letters.count - 1, index > 0 { break }
                let afterNext = index + 2 < letters.count ? letters[index + 2] : nil
                let magicE = next.map { Self.consonants[$0] != nil } == true && afterNext == "e" && index + 3 == letters.count
                if letter == "y", index == letters.count - 1 {
                    result += stressed ? "i" : "ˈI"
                } else {
                    addVowel(magicE ? Self.long[letter]! : vowel)
                }
            } else if letter == "c" {
                result += next.map { "eiy".contains($0) } == true ? "s" : "k"
            } else if letter == "g", next.map({ "eiy".contains($0) }) == true {
                result += "ʤ"
            } else if let sounds = Self.consonants[letter] ?? (letter == "y" ? "j" : nil) {
                if result.hasSuffix(sounds) == false || sounds.count > 1 { result += sounds }
            }
            index += 1
        }
        return result.isEmpty ? nil : result
    }
}

/// The speech model's own numbering of the sounds (its `vocab_index.json`).
public struct SpeechVocabulary: Sendable {
    private let ids: [String: Int]
    /// Kokoro starts and ends every input with this.
    public static let boundary = 0

    public init(ids: [String: Int]) {
        self.ids = ids
    }

    /// Reads `{"vocab": {"symbol": id}}` or a plain `{"symbol": id}`.
    public init(json: Data) throws {
        let object = try JSONSerialization.jsonObject(with: json)
        if let nested = (object as? [String: Any])?["vocab"] as? [String: Int] {
            ids = nested
        } else if let flat = object as? [String: Int] {
            ids = flat
        } else {
            throw PronunciationsError.notAList
        }
    }

    /// The ids for some sounds, between two boundaries. A sound the model doesn't know is left out.
    public func tokens(for sounds: String) -> [Int] {
        var result = [Self.boundary]
        for character in sounds {
            if let id = ids[String(character)] {
                result.append(id)
            } else {
                // A vowel with a combining mark may be two symbols to the model.
                let each = character.unicodeScalars.compactMap { ids[String($0)] }
                if each.count == character.unicodeScalars.count { result.append(contentsOf: each) }
            }
        }
        result.append(Self.boundary)
        return result
    }

    /// How many ids some sounds take, boundaries included.
    public func count(_ sounds: String) -> Int { tokens(for: sounds).count }
}
