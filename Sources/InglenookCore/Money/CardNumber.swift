import Foundation

/// Card numbers in text from a statement or a receipt. A statement line can carry a full card
/// number, and nothing Inglenook shows, compares or keeps should: each one is cut to its last four
/// digits before anything else reads the line.
///
/// A card number here is 12 to 19 digits that pass the Luhn check, written together or in groups
/// split by single spaces or hyphens, with no letter or digit touching either end. So a sort code
/// (12-34-56), an account number (8 digits) or the digits inside an IBAN are left alone: they are
/// too short, they sit in a word, or they follow an IBAN's country and bank groups.
public enum CardNumber {
    public static let shortest = 12
    public static let longest = 19

    /// True for 12 to 19 digits, and nothing else, that pass the Luhn check.
    public static func isCardNumber(_ digits: String) -> Bool {
        let values = digits.compactMap { $0.isASCII ? $0.wholeNumberValue : nil }
        guard values.count == digits.count, (shortest...longest).contains(values.count) else { return false }
        return luhn(values)
    }

    /// The last four digits of a card number written on its own, with or without spaces or
    /// hyphens. Nil when it isn't one.
    public static func lastFour(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        let found = numbers(in: trimmed)
        guard found.count == 1, let only = found.first, only.range == trimmed.startIndex..<trimmed.endIndex else { return nil }
        return String(only.digits.suffix(4))
    }

    /// The text with each card number replaced by "card ending 1111".
    public static func redact(_ text: String) -> String {
        var result = text
        for found in numbers(in: text).reversed() {
            result.replaceSubrange(found.range, with: "card ending " + found.digits.suffix(4))
        }
        return result
    }

    /// True when the text holds a card number.
    public static func contains(_ text: String) -> Bool { !numbers(in: text).isEmpty }

    // MARK: Finding them

    struct Found {
        let range: Range<String.Index>
        let digits: String
    }

    /// Every card number in the text, in order. From each run of digit groups, the longest stretch
    /// of whole groups that is a card number is taken, so "4111 1111 1111 1111 12 Jan" finds the
    /// card and leaves the date.
    static func numbers(in text: String) -> [Found] {
        var found: [Found] = []
        var index = text.startIndex
        while index < text.endIndex {
            guard isDigit(text[index]), !touchesWord(before: index, in: text),
                  !followsHyphen(index, in: text), !followsIBANStart(index, in: text) else {
                index = text.index(after: index)
                continue
            }
            let groups = digitGroups(from: index, in: text)
            if let card = longestCard(in: groups, text: text) {
                found.append(card)
                index = card.range.upperBound
            } else {
                // Skip this whole group of digits, so its tail isn't tried as a fresh start.
                index = groups.first?.upperBound ?? text.index(after: index)
            }
        }
        return found
    }

    /// Groups of digits from `start`, each split from the next by one space or one hyphen, stopping
    /// at anything else or once there are more digits than a card can have.
    private static func digitGroups(from start: String.Index, in text: String) -> [Range<String.Index>] {
        var groups: [Range<String.Index>] = []
        var count = 0
        var index = start
        while index < text.endIndex, isDigit(text[index]) {
            var end = index
            while end < text.endIndex, isDigit(text[end]) { end = text.index(after: end) }
            groups.append(index..<end)
            count += text.distance(from: index, to: end)
            guard count < longest, end < text.endIndex, text[end] == " " || text[end] == "-" else { break }
            let next = text.index(after: end)
            guard next < text.endIndex, isDigit(text[next]) else { break }
            index = next
        }
        return groups
    }

    /// The longest run of whole groups from the first that is a card number, with no letter or
    /// digit straight after it.
    private static func longestCard(in groups: [Range<String.Index>], text: String) -> Found? {
        for last in groups.indices.reversed() {
            let range = groups[0].lowerBound..<groups[last].upperBound
            guard !touchesWord(after: range.upperBound, in: text) else { continue }
            let digits = String(text[range].filter(isDigit))
            if isCardNumber(digits) { return Found(range: range, digits: digits) }
        }
        return nil
    }

    /// True after "20-": digits joined by hyphens are one thing, such as a sort code, so a card is
    /// never looked for part-way through them.
    private static func followsHyphen(_ index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex else { return false }
        let hyphen = text.index(before: index)
        guard text[hyphen] == "-", hyphen > text.startIndex else { return false }
        return isDigit(text[text.index(before: hyphen)])
    }

    /// True after "GB29 HRTH ", the start of an IBAN written in groups: the digits that follow are
    /// its account, not a card.
    private static func followsIBANStart(_ index: String.Index, in text: String) -> Bool {
        let words = text[..<index].split(separator: " ", omittingEmptySubsequences: false)
        guard words.count >= 3, words[words.count - 1].isEmpty else { return false }
        let country = words[words.count - 3], bank = words[words.count - 2]
        return country.count == 4 && country.prefix(2).allSatisfy { $0.isASCII && $0.isUppercase }
            && country.suffix(2).allSatisfy(isDigit)
            && bank.count == 4 && bank.allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
    }

    private static func touchesWord(before index: String.Index, in text: String) -> Bool {
        guard index > text.startIndex else { return false }
        let previous = text[text.index(before: index)]
        return previous.isLetter || previous.isNumber
    }

    private static func touchesWord(after index: String.Index, in text: String) -> Bool {
        guard index < text.endIndex else { return false }
        return text[index].isLetter || text[index].isNumber
    }

    private static func isDigit(_ character: Character) -> Bool {
        character.isASCII && character.isNumber
    }

    /// The Luhn check: from the right, double every second digit, and the sum is a multiple of 10.
    private static func luhn(_ digits: [Int]) -> Bool {
        var sum = 0
        for (position, digit) in digits.reversed().enumerated() {
            if position % 2 == 1 {
                let doubled = digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            } else {
                sum += digit
            }
        }
        return sum % 10 == 0
    }
}
