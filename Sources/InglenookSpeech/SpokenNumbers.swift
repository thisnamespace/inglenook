import Foundation

/// Numbers, times, money and a few symbols, written out as words before the words are looked up.
/// How an answer words a time ("half five") is the answer's choice; this reads what is written.
public enum SpokenNumbers {
    private static let ones = ["zero", "one", "two", "three", "four", "five", "six", "seven", "eight", "nine", "ten",
                               "eleven", "twelve", "thirteen", "fourteen", "fifteen", "sixteen", "seventeen",
                               "eighteen", "nineteen"]
    private static let tens = ["", "", "twenty", "thirty", "forty", "fifty", "sixty", "seventy", "eighty", "ninety"]
    private static let ordinalWords = ["one": "first", "two": "second", "three": "third", "five": "fifth",
                                       "eight": "eighth", "nine": "ninth", "twelve": "twelfth"]

    /// "one hundred and twenty-three", in British English.
    public static func cardinal(_ number: Int) -> String {
        if number < 0 { return "minus " + cardinal(-number) }
        if number < 20 { return ones[number] }
        if number < 100 {
            let rest = number % 10
            return tens[number / 10] + (rest == 0 ? "" : "-" + ones[rest])
        }
        if number < 1000 {
            let rest = number % 100
            return ones[number / 100] + " hundred" + (rest == 0 ? "" : " and " + cardinal(rest))
        }
        for (size, name) in [(1_000_000_000, "billion"), (1_000_000, "million"), (1000, "thousand")] where number >= size {
            let rest = number % size
            let joiner = rest == 0 ? "" : (rest < 100 ? " and " : " ")
            return cardinal(number / size) + " " + name + joiner + (rest == 0 ? "" : cardinal(rest))
        }
        return String(number)
    }

    /// "first", "twenty-second", "one hundredth".
    public static func ordinal(_ number: Int) -> String {
        let words = cardinal(number)
        let splitAt = words.lastIndex { $0 == " " || $0 == "-" }.map { words.index(after: $0) } ?? words.startIndex
        let head = words[..<splitAt], last = String(words[splitAt...])
        if let special = ordinalWords[last] { return head + special }
        if last.hasSuffix("y") { return head + last.dropLast() + "ieth" }
        return head + last + "th"
    }

    /// "nineteen ninety-nine", "two thousand and five", "twenty twenty-six".
    public static func year(_ number: Int) -> String {
        if (2000...2009).contains(number) { return cardinal(number) }
        let high = number / 100, low = number % 100
        if low == 0 { return cardinal(high) + " hundred" }
        return cardinal(high) + " " + (low < 10 ? "oh " + cardinal(low) : cardinal(low))
    }

    /// "seven", "seven oh five", "seven thirty", with "a m" or "p m" if written.
    public static func time(hour: Int, minute: Int, suffix: String?) -> String {
        var hour = hour
        var marker = suffix.map { $0.lowercased().replacingOccurrences(of: ".", with: "") }
        if marker == nil, hour > 12 {
            hour -= 12
            marker = "pm"
        } else if marker == nil, hour == 0 {
            hour = 12
            marker = "am"
        }
        var words = cardinal(hour)
        if minute == 0 {
            words += marker == nil ? " o'clock" : ""
        } else {
            words += " " + (minute < 10 ? "oh " + cardinal(minute) : cardinal(minute))
        }
        if let marker { words += marker == "am" ? " A M" : " P M" }
        return words
    }

    /// The whole text, with numbers, times, money and symbols as words.
    public static func expand(_ text: String) -> String {
        var result = text
        for (pattern, replace) in rules {
            result = replacing(pattern, in: result, with: replace)
        }
        return result
    }

    private typealias Rule = (String, @Sendable ([String]) -> String)

    private static func int(_ text: String) -> Int {
        Int(text.replacingOccurrences(of: ",", with: "")) ?? 0
    }

    private static func pounds(_ whole: String, _ pence: String) -> String {
        let amount = int(whole)
        var words = cardinal(amount) + (amount == 1 ? " pound" : " pounds")
        if !pence.isEmpty, int(pence) > 0 { words += " " + cardinal(int(pence)) }
        return words
    }

    private static let rules: [Rule] = [
        // Times: 7:30, 07:30, 7.30pm, 7pm, 7 am.
        (#"\b(\d{1,2})[:.](\d{2})\s?([aApP]\.?[mM]\.?)(?![A-Za-z])"#, { time(hour: int($0[1]), minute: int($0[2]), suffix: $0[3]) }),
        (#"\b(\d{1,2}):(\d{2})\b"#, { int($0[1]) < 24 && int($0[2]) < 60 ? time(hour: int($0[1]), minute: int($0[2]), suffix: nil) : $0[0] }),
        (#"\b(\d{1,2})\s?([aApP]\.?[mM]\.?)(?![A-Za-z])"#, { time(hour: int($0[1]), minute: 0, suffix: $0[2]) }),
        // Money.
        (#"£(\d[\d,]*)(?:\.(\d{2}))?"#, { pounds($0[1], $0[2]) }),
        (#"\b(\d+)p\b"#, { cardinal(int($0[1])) + " p" }),
        (#"\$(\d[\d,]*)(?:\.(\d{2}))?"#, { m in
            let dollars = int(m[1])
            return cardinal(dollars) + (dollars == 1 ? " dollar" : " dollars") + (m[2].isEmpty || int(m[2]) == 0 ? "" : " " + cardinal(int(m[2])) + " cents")
        }),
        (#"€(\d[\d,]*)(?:\.(\d{2}))?"#, { m in
            cardinal(int(m[1])) + " euros" + (m[2].isEmpty || int(m[2]) == 0 ? "" : " " + cardinal(int(m[2])))
        }),
        // Percentages, ordinals, ranges, years, decimals and the rest.
        (#"(\d+(?:\.\d+)?)\s?%"#, { $0[1] + " per cent" }),
        (#"\b(\d+)(st|nd|rd|th)\b"#, { ordinal(int($0[1])) }),
        (#"\b(\d+)\s?[-–]\s?(\d+)\b"#, { $0[1] + " to " + $0[2] }),
        (#"(?<![\d,.])\b(1[1-9]\d\d|20\d\d)\b(?![\d,.])"#, { year(int($0[1])) }),
        (#"\b(\d[\d,]*)\.(\d+)\b"#, { m in cardinal(int(m[1])) + " point " + m[2].map { ones[Int(String($0)) ?? 0] }.joined(separator: " ") }),
        (#"\b\d{1,3}(?:,\d{3})+\b|\b\d+\b"#, { cardinal(int($0[0])) }),
        (#"\s*&\s*"#, { _ in " and " }),
        (#"\s\+\s"#, { _ in " plus " }),
    ]

    private static func replacing(_ pattern: String, in text: String, with replace: ([String]) -> String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        let source = text as NSString
        var result = ""
        var last = 0
        for match in regex.matches(in: text, range: NSRange(location: 0, length: source.length)) {
            result += source.substring(with: NSRange(location: last, length: match.range.location - last))
            let groups = (0..<match.numberOfRanges).map { index -> String in
                let range = match.range(at: index)
                return range.location == NSNotFound ? "" : source.substring(with: range)
            }
            result += replace(groups)
            last = match.range.location + match.range.length
        }
        result += source.substring(from: last)
        return result
    }
}
