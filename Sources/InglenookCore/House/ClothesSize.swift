import Foundation

// Clothes the children are in (30 Dec 2026). A size is only a size: what is on a label, to buy by. There is no
// height, weight, chart or percentile here, no place for one, and nothing sets one child beside another.

/// A size as a label has it. Kept as its words, so one this can't read ("medium", "104") is kept as it was typed.
enum ClothesSize: Hashable, Sendable {
    /// "6 to 9 months".
    case months(Int, Int)
    /// "age 4 to 5".
    case years(Int, Int)
    /// "age 5".
    case age(Int)
    /// "9", "9.5".
    case shoe(Double)
    case other(String)

    static let maxLength = 24
    private static let small: Set<String> = ["age", "ages", "aged", "size", "sizes", "a", "an", "year", "years", "yrs", "yr", "y", "old", "uk", "clothes", "clothing"]
    private static let monthWords: Set<String> = ["month", "months", "mths", "mth", "m"]
    private static let monthSizes = [(0, 3), (3, 6), (6, 9), (9, 12), (12, 18), (18, 24)]

    init(_ text: String, shoes: Bool) {
        let typed = String(MealText.oneLine(text).prefix(Self.maxLength))
        self = Self.read(typed, shoes: shoes) ?? .other(typed)
    }

    /// Nil for anything but a size of a kind it knows.
    static func read(_ text: String, shoes: Bool) -> ClothesSize? {
        var tokens = pieces(text)
        let isMonths = tokens.contains { monthWords.contains($0) }
        tokens.removeAll { small.contains($0) || monthWords.contains($0) }
        let numbers = tokens.compactMap { Double($0) }
        if shoes {
            if numbers.count == 1, tokens.count == 1, isShoe(numbers[0]) { return .shoe(numbers[0]) }
            // "9 and a half".
            return tokens.count == 3 && numbers.count == 1 && tokens[1] == "and" && tokens[2] == "half" && isShoe(numbers[0]) ? .shoe(numbers[0].rounded(.down) + 0.5) : nil
        }
        let whole = numbers.compactMap { Int(exactly: $0) }
        guard whole.count == numbers.count else { return nil }
        if tokens.count == 3, tokens[1] == "to", whole.count == 2, whole[0] < whole[1] {
            if isMonths { return whole[1] <= 36 ? .months(whole[0], whole[1]) : nil }
            return whole[1] <= 18 ? .years(whole[0], whole[1]) : nil
        }
        return tokens.count == 1 && whole.count == 1 && !isMonths && (1...18).contains(whole[0]) ? .age(whole[0]) : nil
    }

    private static func isShoe(_ size: Double) -> Bool { (0...50).contains(size) && (size * 2).rounded() == size * 2 }

    /// Numbers and words apart, so "4-5y" and "4 to 5 years" are the same.
    private static func pieces(_ text: String) -> [String] {
        var found: [String] = [], word = ""
        func isNumber(_ character: Character) -> Bool { character.isASCII && (character.isNumber || character == ".") }
        for character in MealText.folded(text) {
            if "-\u{2010}\u{2011}\u{2012}\u{2013}\u{2014}/".contains(character) {
                if !word.isEmpty { found.append(word) }
                word = ""
                found.append("to")
            } else if !(character.isLetter || isNumber(character)) {
                if !word.isEmpty { found.append(word) }
                word = ""
            } else {
                if let last = word.last, isNumber(last) != isNumber(character) {
                    found.append(word)
                    word = ""
                }
                word.append(character)
            }
        }
        if !word.isEmpty { found.append(word) }
        return found.map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }
    }

    var words: String {
        switch self {
        case .months(let from, let to): "\(from) to \(to) months"
        case .years(let from, let to): "age \(from) to \(to)"
        case .age(let age): "age \(age)"
        case .shoe(let size): MealText.amount(size)
        case .other(let text): text
        }
    }

    /// The next one up on the rail, or nil when it can't be told.
    var next: ClothesSize? {
        switch self {
        case .months(let from, let to):
            guard let place = Self.monthSizes.firstIndex(where: { $0 == (from, to) }) else { return nil }
            return place + 1 < Self.monthSizes.count ? .months(Self.monthSizes[place + 1].0, Self.monthSizes[place + 1].1) : .years(2, 3)
        case .years(let from, let to):
            let step = to - from
            return to + step <= 18 ? .years(from + step, to + step) : nil
        case .age(let age):
            return age < 18 ? .age(age + 1) : nil
        case .shoe(let size):
            // A child's 13 is followed by a 1.
            return size.rounded(.down) == 13 ? .shoe(1) : .shoe(size.rounded(.down) + 1)
        case .other:
            return nil
        }
    }

    /// Whether this is a bigger one of the same sort, so what was worn before has been grown out of.
    func isAfter(_ other: ClothesSize) -> Bool {
        if case .shoe(let mine) = self, case .shoe(let theirs) = other { return mine > theirs || (theirs >= 10 && theirs < 14 && mine < 7) }
        guard let mine = startsAt, let theirs = other.startsAt else { return false }
        return mine > theirs
    }

    /// Where it starts, in months of the label's own scale, only to put two sizes in order.
    private var startsAt: Int? {
        switch self {
        case .months(let from, _): from
        case .years(let from, _), .age(let from): from * 12
        case .shoe, .other: nil
        }
    }
}

/// The kinds a look through goes by. No counting of what is in the drawer.
public enum ClothesKind: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case tops, trousers, pyjamas, underwear, coat, shoes, swim, school

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .tops: "Tops"
        case .trousers: "Trousers"
        case .pyjamas: "Pyjamas"
        case .underwear: "Underwear"
        case .coat: "Coat"
        case .shoes: "Shoes"
        case .swim: "Swim things"
        case .school: "School or nursery things"
        }
    }

    private static let byWord: [String: ClothesKind] = {
        let groups: [(ClothesKind, [String])] = [
            (.tops, ["top", "shirt", "tshirt", "jumper", "hoodie", "cardigan", "sweatshirt", "dress", "fleece", "polo"]),
            (.trousers, ["trouser", "legging", "jean", "short", "skirt", "jogger", "dungaree", "bottom"]),
            (.pyjamas, ["pyjama", "pjs", "pj", "nightie", "sleepsuit", "babygrow", "onesie"]),
            (.underwear, ["underwear", "pant", "sock", "tight", "vest", "knicker", "boxer", "bodysuit"]),
            (.coat, ["coat", "jacket", "anorak", "raincoat", "snowsuit", "puddlesuit", "waterproof"]),
            (.shoes, ["shoe", "trainer", "boot", "welly", "sandal", "slipper", "plimsoll", "pump"]),
            (.swim, ["swimsuit", "costume", "trunk", "wetsuit", "swimwear"]),
            (.school, ["uniform"])
        ]
        return Dictionary(groups.flatMap { kind, words in words.map { ($0, kind) } }, uniquingKeysWith: { first, _ in first })
    }()

    private static func split(_ text: String) -> [String] {
        MealText.folded(text).split { !$0.isLetter }.map { MealText.singular(String($0)) }
    }

    /// The kind something is, by its last word: "school shoes" are shoes. Nil when it is none of them.
    public static func of(_ text: String) -> ClothesKind? {
        let words = split(text)
        if let last = words.last, let kind = byWord[last] { return kind }
        guard let last = words.last, ["thing", "kit", "clothe"].contains(last) else { return nil }
        if words.contains(where: { $0.hasPrefix("swim") }) { return .swim }
        return words.contains("school") || words.contains("nursery") ? .school : nil
    }

    /// Whether plain code knows it as something to wear, for a sentence that could be about anything.
    static func isWorn(_ text: String) -> Bool {
        let words = split(text)
        guard (1...4).contains(words.count), let last = words.last else { return false }
        return of(text) != nil || ["hat", "glove", "mitten", "scarf", "clothe", "belt"].contains(last)
    }
}
