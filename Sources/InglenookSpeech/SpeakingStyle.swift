import Foundation
import InglenookCore

/// Rules a voice speaks by, applied to the words before they are spoken and to their sounds after
/// they are looked up. Plain code with tests, so a voice sounds the same every time.
///
/// "Crisp and cheerful" (Michael, 26 Dec 2026) is kept to general Received Pronunciation. It is never
/// tuned towards a performer or a character, and says no lines from a film or a book.
public struct SpeakingStyle: Sendable, Equatable {
    /// British pronunciations, whatever voices are in the mix.
    public var alwaysBritish = false
    /// Every t sounded: never a tap (ɾ) or a glottal stop (ʔ).
    public var everyT = false
    /// The broad "a" of half, past and bath.
    public var broadA = false
    /// No r before a consonant or at the end of a word.
    public var nonRhotic = false
    /// "It is", not "it's".
    public var fullWords = false
    /// At most one exclamation mark in an answer: the rest become full stops.
    public var oneExclamation = false
    /// A dash, not a comma, before a brisk turn such as "but" or "so".
    public var dashBeforeTurn = false

    public init(alwaysBritish: Bool = false, everyT: Bool = false, broadA: Bool = false, nonRhotic: Bool = false,
                fullWords: Bool = false, oneExclamation: Bool = false, dashBeforeTurn: Bool = false) {
        self.alwaysBritish = alwaysBritish
        self.everyT = everyT
        self.broadA = broadA
        self.nonRhotic = nonRhotic
        self.fullWords = fullWords
        self.oneExclamation = oneExclamation
        self.dashBeforeTurn = dashBeforeTurn
    }

    /// Every voice: its accent's dictionary, and nothing changed.
    public static let plain = SpeakingStyle()

    /// Every British voice: sounds borrowed from the American list are made British.
    public static let british = SpeakingStyle(alwaysBritish: true, broadA: true, nonRhotic: true)

    public static let crispAndCheerful = SpeakingStyle(alwaysBritish: true, everyT: true, broadA: true, nonRhotic: true,
                                                        fullWords: true, oneExclamation: true, dashBeforeTurn: true)

    /// The starter's name. A voice made from it keeps its rules while it keeps the name.
    public static let crispAndCheerfulName = "Crisp and cheerful"

    /// The rules a voice speaks by.
    public static func of(_ voice: MadeVoice) -> SpeakingStyle {
        if voice.name.caseInsensitiveCompare(crispAndCheerfulName) == .orderedSame { return .crispAndCheerful }
        return voice.accent == .british ? .british : .plain
    }

    /// The accent words are looked up in.
    public func accent(for voice: VoiceAccent) -> VoiceAccent {
        alwaysBritish ? .british : voice
    }

    // MARK: The words

    /// The text as this voice says it.
    public func text(_ text: String) -> String {
        var result = text
        if fullWords { result = Self.fullWords(result) }
        if oneExclamation { result = Self.oneExclamation(result) }
        if dashBeforeTurn { result = Self.dashBeforeTurn(result) }
        return result
    }

    private static let contractions: [(String, String)] = [
        ("can't", "cannot"), ("won't", "will not"), ("shan't", "shall not"), ("ain't", "is not"),
        ("let's", "let us"), ("i'm", "I am"), ("y'all", "you all"),
    ]
    /// Words whose 's means "is" (or "has" before "been" or "got"). After a name it is a possessive.
    private static let isWords: Set<String> = ["it", "that", "there", "here", "what", "who", "where", "when", "how",
                                                "he", "she", "this", "everything", "nothing", "something", "everyone"]

    static func fullWords(_ text: String) -> String {
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        var result: [String] = []
        var index = 0
        while index < words.count {
            let raw = words[index]
            let next = index + 1 < words.count ? words[index + 1] : ""
            // A question tag: "isn't it?" is "is it not?", not "is not it?".
            let lower = raw.lowercased().replacingOccurrences(of: "’", with: "'")
            let pronoun = next.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if lower.hasSuffix("n't"), !["can't", "won't", "shan't", "ain't"].contains(lower),
               ["it", "he", "she", "they", "we", "you", "i", "there", "that"].contains(pronoun),
               let mark = next.last, "?,".contains(mark) {
                result.append(String(raw.dropLast(3)))
                result.append(String(next.dropLast()) + " not" + String(mark))
                index += 2
                continue
            }
            result.append(expand(raw, next: next.lowercased()))
            index += 1
        }
        return result.joined(separator: " ")
    }

    /// One word with its punctuation, such as "it's," or "Don't".
    private static func expand(_ raw: String, next: String) -> String {
        let normal = raw.replacingOccurrences(of: "’", with: "'")
        let lead = normal.prefix { !$0.isLetter }
        let tail = normal.reversed().prefix { !$0.isLetter && $0 != "'" }
        let core = String(normal.dropFirst(lead.count).dropLast(tail.count))
        let lower = core.lowercased()
        guard lower.contains("'") else { return raw }
        var expanded: String?
        if let pair = contractions.first(where: { $0.0 == lower }) {
            expanded = pair.1
        } else if lower.hasSuffix("n't") {
            expanded = String(core.dropLast(3)) + " not"
        } else if lower.hasSuffix("'ll") {
            expanded = String(core.dropLast(3)) + " will"
        } else if lower.hasSuffix("'re") {
            expanded = String(core.dropLast(3)) + " are"
        } else if lower.hasSuffix("'ve") {
            expanded = String(core.dropLast(3)) + " have"
        } else if lower.hasSuffix("'d") {
            let participle = next.hasSuffix("ed") || ["been", "got", "had", "gone", "done", "seen"].contains(next)
            expanded = String(core.dropLast(2)) + (participle ? " had" : " would")
        } else if lower.hasSuffix("'s"), isWords.contains(String(lower.dropLast(2))) {
            let has = ["been", "got"].contains(next.trimmingCharacters(in: .punctuationCharacters))
            expanded = String(core.dropLast(2)) + (has ? " has" : " is")
        }
        guard var words = expanded else { return raw }
        // Keeps the capital of "Don't" on "Do not", and "I" always a capital.
        if core.first?.isUppercase == true, let first = words.first {
            words = first.uppercased() + words.dropFirst()
        }
        words = words.replacingOccurrences(of: "i am", with: "I am")
        return String(lead) + words + String(tail.reversed())
    }

    static func oneExclamation(_ text: String) -> String {
        var seen = false
        return String(text.map { character -> Character in
            guard character == "!" else { return character }
            if seen { return "." }
            seen = true
            return character
        })
    }

    /// Words that turn a sentence round briskly.
    private static let turns = ["but", "so", "and then", "and now", "though", "mind you"]

    static func dashBeforeTurn(_ text: String) -> String {
        var result = text
        for turn in turns {
            for start in [turn, turn.prefix(1).uppercased() + turn.dropFirst()] {
                result = result.replacingOccurrences(of: ", \(start) ", with: " — \(start) ")
            }
        }
        return result
    }

    // MARK: The sounds

    private static let vowels: Set<Character> = Set("AIOQWYaeiouæɑɐɒɔəɛɜɪʊʌᵊᵻ")
    /// BATH words: the American short a becomes a long ɑː in British English.
    private static let bathWords: Set<String> = [
        "half", "halves", "calf", "laugh", "laughter", "past", "last", "fast", "vast", "cast", "mast", "aghast",
        "ask", "task", "mask", "basket", "bath", "path", "class", "glass", "grass", "pass", "brass", "after",
        "afterwards", "afternoon", "staff", "draught", "craft", "graft", "shaft", "raft", "can't", "shan't",
        "dance", "chance", "France", "plant", "grant", "slant", "advantage", "answer", "example", "sample",
        "castle", "rather", "master", "nasty", "plaster", "disaster", "branch", "command", "demand", "chant",
    ]

    /// One word's sounds, as this voice says them. `spelling` is the word as written, to know a BATH word.
    public func sounds(_ sounds: String, spelling: String) -> String {
        var result = sounds
        if broadA, Self.isBath(spelling) {
            result = result.replacingOccurrences(of: "æ", with: "ɑː")
        }
        if alwaysBritish {
            result = Self.britishVowels(result)
        }
        if nonRhotic { result = Self.nonRhotic(result) }
        if everyT {
            result = result.replacingOccurrences(of: "ɾ", with: "t")
                .replacingOccurrences(of: "ʔ", with: "t")
                .replacingOccurrences(of: "T", with: "t")
        }
        return result
    }

    static func isBath(_ spelling: String) -> Bool {
        let word = spelling.lowercased().replacingOccurrences(of: "’", with: "'")
        if bathWords.contains(word) { return true }
        for ending in ["s", "es", "ed", "ing", "er", "ers"] where word.hasSuffix(ending) {
            let stem = String(word.dropLast(ending.count))
            if bathWords.contains(stem) || bathWords.contains(stem + "e") { return true }
        }
        return false
    }

    /// American vowels that British English says differently: the GOAT diphthong, LOT and TRAP.
    static func britishVowels(_ sounds: String) -> String {
        sounds.replacingOccurrences(of: "O", with: "Q")
            .replacingOccurrences(of: "ɑɹ", with: "ɑːɹ")
            .replacingOccurrences(of: "ɔɹ", with: "ɔːɹ")
            .replacingOccurrences(of: "ɜɹ", with: "ɜːɹ")
            .replacingOccurrences(of: "æ", with: "a")
    }

    /// Drops every r that no vowel follows, lengthening the vowel before it as RP does.
    static func nonRhotic(_ sounds: String) -> String {
        let characters = Array(sounds)
        var result = ""
        for (index, character) in characters.enumerated() {
            guard character == "ɹ" else {
                result.append(character)
                continue
            }
            // A stress mark may sit between the r and its vowel: "kəɹˈɛkt".
            let next = characters[(index + 1)...].first { !"ˈˌ".contains($0) }
            if let next, vowels.contains(next) {
                result.append(character)
                continue
            }
            // "ɚ"-like endings: the vowel before carries on, or lengthens.
            if let last = result.last, "ɑɔɜ".contains(last) {
                result.append("ː")
            } else if let last = result.last, "ɪɛʊ".contains(last) {
                result.append("ə")
            }
        }
        return result.replacingOccurrences(of: "ːː", with: "ː")
    }
}
