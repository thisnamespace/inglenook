import Foundation

/// A place's name for the screen, from a statement's words for it. What is kept and compared is still the statement's
/// own words (`PaymentKey.payee`).
public enum PlaceName {
    /// "CORNER SHOP" for "CORNER SHOP card ending 1111", and "GREENGROCER" for "GREENGROCER REFUND": which card paid
    /// and that money came back are not who it was. The words as they are when nothing else is left.
    public static func shown(_ payee: String) -> String {
        let words = payee.split(whereSeparator: \.isWhitespace).map(String.init)
        var kept: [String] = [], index = 0
        while index < words.count {
            if let length = cardEnding(words[index...]) {
                index += length
            } else {
                if !PaymentKey.refunds.contains(plain(words[index])) { kept.append(words[index]) }
                index += 1
            }
        }
        // "REFUND FROM HEARTHSTONE", and a dash left behind by what went.
        if kept.count < words.count {
            while let first = kept.first, plain(first).isEmpty || ["from", "for"].contains(plain(first)) { kept.removeFirst() }
            while let last = kept.last, plain(last).isEmpty { kept.removeLast() }
        }
        return kept.isEmpty ? payee : kept.joined(separator: " ")
    }

    /// How many words from the first say "card ending 1111", as `CardNumber.redact` writes it and some banks do.
    private static func cardEnding(_ words: ArraySlice<String>) -> Int? {
        let said = words.prefix(3).map(plain)
        guard said.count == 3, said[0] == "card", said[1] == "ending", said[2].count == 4, said[2].allSatisfy(\.isNumber) else { return nil }
        return 3
    }

    private static func plain(_ word: String) -> String { word.lowercased().filter { $0.isLetter || $0.isNumber } }
}
