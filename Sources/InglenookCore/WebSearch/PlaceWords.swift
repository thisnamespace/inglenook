import Foundation

// A place web search's shield took for a name (Michael's decision, 30 Dec 2026). The user marks it as a place,
// once, and the search is checked again from the start. It is a correction and not a "send anyway": every
// check still runs, and only the one for names knows better about that word.
//
// Where it counts: a web search, and nowhere else. There it stops a word that is only near a family name
// ("Elba" for Ella), and one Apple's on-device model points at as somebody's. It never lets through a name
// the family has, since that is looked for first and exactly. `CloudShield` isn't told of it, so a question to
// a brain off the device is labelled as before. The weather needs no telling: it holds back only the family's
// own names, and no marked word can be one.

/// The words marked as places, kept in the vault and listed in What Inglenook knows (rule 6).
public struct PlaceWords: Codable, Sendable, Equatable {
    public static let none = PlaceWords()
    public static let maxWords = 200
    public static let maxLength = 60

    /// Newest first, as they were written.
    public private(set) var words: [String] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case words }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let kept = (try? c.decodeIfPresent([Lenient<String>].self, forKey: .words))?.compactMap(\.value) ?? []
        for word in kept.reversed() { add(word) }
    }

    /// Only for a word `Vault.placeRefusal` has nothing against: use `Vault.markPlace`.
    mutating func add(_ word: String) {
        let word = String(ProfileText.oneLine(word).prefix(Self.maxLength)), key = Self.key(word)
        guard !key.isEmpty else { return }
        words.removeAll { Self.key($0) == key }
        words.insert(word, at: 0)
        if words.count > Self.maxWords { words.removeLast(words.count - Self.maxWords) }
    }

    public mutating func remove(_ word: String) { words.removeAll { Self.key($0) == Self.key(word) } }

    /// The same words with those no longer allowed left out.
    func allowed(_ isAllowed: (String) -> Bool) -> PlaceWords {
        var copy = self
        copy.words = words.filter(isAllowed)
        return copy
    }

    /// Whether these are the whole of something marked, in any case and with or without "'s".
    func holds(_ text: String) -> Bool {
        guard !words.isEmpty else { return false }
        let key = Self.key(text)
        return !key.isEmpty && words.contains { Self.key($0) == key }
    }

    /// "Market Sampleton's" as "market sampleton".
    private static func key(_ text: String) -> String {
        var parts = SearchShield.words(in: SearchShield.normalised(text)).map(SearchShield.folded)
        if let last = parts.popLast() { parts.append(SearchShield.stripPossessive(last, allowBareS: false).0) }
        return parts.joined(separator: " ")
    }

    /// Why a word can't be marked as a place.
    public enum Refusal: Sendable, Hashable {
        /// Someone the family knows has it as a name.
        case someonesName
        /// It has a number in it, or reads as an address, an email or a phone number.
        case detail

        public func message(for word: String) -> String {
            switch self {
            case .someonesName: "\u{201C}\(word)\u{201D} is the name of someone you know, so it stays out of searches and can't be marked as a place."
            case .detail: "\u{201C}\(word)\u{201D} reads like an address, a number or an email, so it stays out of searches and can't be marked as a place."
            }
        }
    }

    /// Said after why a search was held back, when a word of it could be marked. Nil when none could.
    public static func offer(_ held: [HeldWord]) -> String? {
        let words = held.filter { $0.refusal == nil }.map(\.text)
        guard let first = words.first else { return nil }
        return words.count == 1 ? "If \(first) is a place, tap to say so and I'll check the search again."
            : "If one of those words is a place, tap to say so and I'll check the search again."
    }
}

/// A word that held a search back because it was taken for a name.
public struct HeldWord: Sendable, Hashable, Identifiable {
    public var text: String
    /// Why it can't be marked as a place, or nil when it can.
    public var refusal: PlaceWords.Refusal?

    public var id: String { text }

    public init(text: String, refusal: PlaceWords.Refusal?) {
        self.text = text
        self.refusal = refusal
    }
}

extension SearchShield {
    /// The words of a search that step 1 takes for a name the family knows, as they were written.
    static func takenForNames(in query: String, people: [ShieldPerson], places: [String], now: Date, calendar: Calendar, ownWords: Bool,
                              placeWords: PlaceWords) -> [String] {
        // Read as `scrub` reads it: with contact details, named places and health words out first.
        let cleaned = removingDetails(from: normalised(query), places: places, now: now, calendar: calendar, ownWords: ownWords).text
        let words = words(in: removingHealth(from: generalisingPlaces(in: cleaned).text).text)
        let entries = nameEntries(people)
        var found: [String] = []
        var index = 0
        while index < words.count {
            guard let match = longestMatch(at: index, words: words, entries: entries, placeWords: placeWords) else {
                index += 1
                continue
            }
            found.append(withoutPossessive(words[index..<(index + match.length)].joined(separator: " ")))
            index += match.length
        }
        return found
    }

    /// "Elba's" as "Elba", for saying it back.
    static func withoutPossessive(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .punctuationCharacters)
        return text.lowercased().hasSuffix("'s") ? String(text.dropLast(2)) : text
    }
}

extension Vault {
    /// Everyone known here by name: People, whose a calendar or a list is, linked family, visitors, gifts,
    /// collections and stars.
    private var everyKnownName: [String] {
        var names = familyNames
        names += family?.replica?.members.map(\.name) ?? []
        names += visitors.people.map(\.name)
        names += gifts.people.map(\.name)
        names += collections.collections.map(\.owner)
        names += stars.people
        return names
    }

    /// Why a word can't be marked as a place, or nil when it can. A phrase with a known name in it can't be.
    public func placeRefusal(_ word: String) -> PlaceWords.Refusal? {
        let text = SearchShield.normalised(word), parts = SearchShield.words(in: text)
        guard !parts.isEmpty, word.count <= PlaceWords.maxLength, !text.contains(where: \.isNumber), !text.contains("@"), !SearchShield.isHouseOrCode(text),
              SearchShield.removingDetails(from: text, places: webSearchPlaces, now: Date(), calendar: .current).found.isEmpty else { return .detail }
        // Not "and" or "the" in the middle of a name, such as in a collection's owner.
        let names = Set(everyKnownName.flatMap { SearchShield.words(in: SearchShield.normalised($0)).map(SearchShield.folded) })
            .filter { $0.count >= NameMask.shortestName && !SearchShield.generalWords.contains($0) }
        let isName = parts.contains { part in
            [part, SearchShield.stripPossessive(part, allowBareS: true).0].contains { names.contains(SearchShield.folded($0)) }
        }
        return isName ? .someonesName : nil
    }

    /// Marks a word as a place. Nothing for one that can't be.
    public mutating func markPlace(_ word: String) {
        guard placeRefusal(word) == nil else { return }
        placeWords.add(word)
    }

    /// The marked words web search's shield goes by. One that has since become someone's name is left out.
    public var webSearchPlaceWords: PlaceWords { placeWords.allowed { placeRefusal($0) == nil } }

    /// The words that held a search back as names, each with why it can't be marked as a place, if it can't.
    public func heldWords(_ block: ShieldBlock) -> [HeldWord] {
        var seen = Set<String>()
        return block.heldNames.filter { seen.insert(SearchShield.folded($0)).inserted }.map { HeldWord(text: $0, refusal: placeRefusal($0)) }
    }
}
