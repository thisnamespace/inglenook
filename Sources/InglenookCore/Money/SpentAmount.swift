import Foundation

// Reading what was paid, as a Shortcut or a person writes it: "£4.99", "4,99", "4.99 GBP", "I spent £12 at the
// butcher's". Plain code on the device. An amount in another currency keeps its words and is never guessed in pounds.

public enum SpentAmount: Sendable, Equatable {
    /// Pence: above zero for money out, below zero for a refund.
    case pounds(Int)
    /// Another currency, or a figure that could be read two ways, as it was written.
    case other(String)

    static let longest = 24

    /// Nil with no figure in it.
    public static func read(_ text: String) -> SpentAmount? {
        let written = text.map { $0.isWhitespace ? " " : String($0) }.joined().trimmingCharacters(in: .whitespaces)
        guard written.contains(where: { $0.isASCII && $0.isNumber }) else { return nil }
        let other = SpentAmount.other(String(CardNumber.redact(written).prefix(longest)))
        var rest = written.lowercased()
        for word in ["£", "gbp", "pounds", "pound", "quid"] { rest = rest.replacingOccurrences(of: word, with: "") }
        rest = rest.replacingOccurrences(of: "\u{2212}", with: "-").replacingOccurrences(of: " ", with: "")
        var isBack = false
        if rest.hasPrefix("("), rest.hasSuffix(")") {
            isBack = true
            rest = String(rest.dropFirst().dropLast())
        } else if rest.hasPrefix("-") {
            isBack = true
            rest = String(rest.dropFirst())
        } else if rest.hasSuffix("-") {
            isBack = true
            rest = String(rest.dropLast())
        } else if rest.hasPrefix("+") {
            rest = String(rest.dropFirst())
        }
        var isPence = false
        for word in ["pence", "p"] where rest.hasSuffix(word) {
            isPence = true
            rest = String(rest.dropLast(word.count))
            break
        }
        guard let pence = pence(rest, isPence: isPence) else { return other }
        return .pounds(isBack ? -pence : pence)
    }

    /// "1,234.56", "1.234,56", "4,99" and "1,234". Nil for "1.234", which could be either, and for anything else.
    private static func pence(_ figure: String, isPence: Bool) -> Int? {
        guard !figure.isEmpty, figure.allSatisfy({ $0.isASCII && $0.isNumber || $0 == "." || $0 == "," }) else { return nil }
        guard let mark = figure.lastIndex(where: { $0 == "." || $0 == "," }) else {
            guard figure.count <= 6, let whole = Int(figure) else { return nil }
            return isPence ? whole : whole * 100
        }
        guard !isPence else { return nil }
        let after = figure[figure.index(after: mark)...]
        var before = String(figure[..<mark]), rest = 0
        switch after.count {
        case 1, 2:
            rest = (Int(after) ?? 0) * (after.count == 1 ? 10 : 1)
            // The mark for thousands is the other one.
            guard !before.contains(figure[mark]) else { return nil }
        case 3 where figure[mark] == "," || before.contains("."):
            before = figure
        default:
            return nil
        }
        let marks = Set(before.filter { !$0.isNumber })
        guard marks.count <= 1 else { return nil }
        let groups = before.split(whereSeparator: { !$0.isNumber }, omittingEmptySubsequences: false)
        guard groups.count == 1 || (1...3).contains(groups[0].count) && groups.dropFirst().allSatisfy({ $0.count == 3 }) else { return nil }
        let digits = groups.joined()
        guard digits.count <= 6 else { return nil }
        return (Int(digits) ?? 0) * 100 + rest
    }
}

/// "I spent £12 at the butcher's", typed or dictated in Months and budgets. No AI is asked.
public enum SpentTyped {
    public enum Reading: Sendable, Equatable {
        case payment(SpentPayment)
        /// Cash was counted when it was taken out, so it isn't counted again.
        case cash
        case noAmount
        case noPlace

        /// Why nothing was added. Nil for a payment.
        public var problem: String? {
            switch self {
            case .payment: nil
            case .cash: "Cash counts when you take it out, so this isn't added as well."
            case .noAmount: "Say how much, such as £12 at the butcher's."
            case .noPlace: "Say where too, such as £12 at the butcher's."
            }
        }
    }

    static let maxLength = 200
    private static let number = #"(?:\d{1,3}(?:,\d{3})+|\d+)(?:[.,]\d{1,2}(?!\d))?"#
    /// The surest first, so "2 coffees £7.40" is £7.40.
    private static let amounts: [String] = [
        #"[-\u2212]?£\s?"# + number,
        #"\b"# + number + #"\s?(?:pounds?|quid|gbp|pence|p)\b"#,
        #"[€$¥]\s?"# + number,
        #"\b"# + number + #"\s?(?:€|(?:euros?|eur|usd|dollars?)\b)"#,
        #"(?<![\d./:])\b\d+\.\d{2}\b(?![./]\d)"#,
        #"\b\d{1,4}\b(?=\s+(?:at|on|in|to|for|from)\b)"#
    ]
    private static let back = #"\b(?:refund\w*|money back|(?:got|gave|given)\b.{0,20}\bback)\b"#
    private static let fillers = #"\b(?:just (?=spent|paid|bought|got)|i['’]?ve|we['’]?ve|i|we|have|spent|spend|paid|bought|got|gave (?:me|us)|gave|given|money back|back|refund\w*|this morning|this afternoon|this evening|tonight|(?:by|with|on) (?:my |the )?card|apple pay)\b"#

    public static func read(_ text: String, now: Date, calendar: Calendar) -> Reading {
        let words = String(text.prefix(maxLength)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard let found = amounts.lazy.compactMap({ CaptureReader.match($0, in: words) }).first,
              let amount = SpentAmount.read(String(words[found.range])) else { return .noAmount }
        let isBack = CaptureReader.match(back, in: words) != nil
        if CaptureReader.match(#"\bcash\b"#, in: words) != nil { return .cash }
        var rest = words
        rest.replaceSubrange(found.range, with: " ")
        let day = takeDay(from: &rest, now: now, calendar: calendar)
        let place = place(in: rest)
        guard !place.isEmpty else { return .noPlace }
        switch amount {
        case .pounds(0): return .noAmount
        case let .pounds(pence):
            return .payment(SpentPayment(at: now, day: day, place: place, pence: isBack ? abs(pence) : -pence, byHand: true))
        case let .other(written):
            return .payment(SpentPayment(at: now, day: day, place: place, pence: 0, written: written, byHand: true))
        }
    }

    /// The day named, taken out of the words, or today. It was spent, so "on Monday" is the last one.
    private static func takeDay(from text: inout String, now: Date, calendar: Calendar) -> StatementDay {
        let today = StatementDay(now, calendar: calendar)
        if let match = CaptureReader.match(#"\byesterday\b"#, in: text) {
            text.replaceSubrange(match.range, with: " ")
            return today.adding(days: -1)
        }
        guard let found = CaptureReader.findDay(in: text, now: now, calendar: calendar) else { return today }
        let isDated = text[found.range].contains(where: \.isNumber)
        // "On" before it goes too, or it would read as the place.
        var range = found.range
        if let on = text.range(of: #"\bon\s+$"#, options: [.regularExpression, .caseInsensitive], range: text.startIndex..<range.lowerBound) {
            range = on.lowerBound..<range.upperBound
        }
        text.replaceSubrange(range, with: " ")
        var day = StatementDay(found.date, calendar: calendar)
        if day > today { day = isDated ? day.adding(months: -12) : day.adding(days: -7) }
        return min(day, today)
    }

    private static func place(in text: String) -> String {
        func tidied(_ words: String) -> String {
            var words = words.replacingOccurrences(of: fillers, with: " ", options: [.regularExpression, .caseInsensitive])
                .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            // What is left round it: "for lunch at", "the".
            for edge in [#"^(?:(?:at|from|to|in|on|for|the|my|our|a|an|and)\s+)+"#, #"(?:\s+(?:at|from|to|in|on|for|the|and))+$"#] {
                words = words.replacingOccurrences(of: edge, with: "", options: [.regularExpression, .caseInsensitive])
            }
            words = words.trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
            return ["at", "from", "to", "in", "on", "for", "the"].contains(words.lowercased()) || !words.contains(where: \.isLetter) ? "" : words
        }
        for word in ["at", "(?:from|to|on|in|for)"] {
            guard let match = CaptureReader.match("\\b\(word)\\s+(.+)$", in: text), let after = match.string(1) else { continue }
            let place = tidied(after)
            if !place.isEmpty { return SpentPayment.tidy(place.prefix(1).uppercased() + place.dropFirst()) }
        }
        let place = tidied(text)
        return SpentPayment.tidy(place.prefix(1).uppercased() + place.dropFirst())
    }
}
