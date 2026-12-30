import Foundation

// What is taken out of an email before it is sealed (30 Dec 2026): bank account numbers, sort codes and card numbers
// from any email, and links from one that asks for money. Someone who wants to pay goes to the company themselves, never by
// what an email says. Plain code, on the device.

public enum EmailScrub {
    static let gone = "[left out]"

    /// Said beside anything in an email that asks for money.
    public static let caution = "Inglenook can't check who sent this. Before you pay, look at the email in Mail, and pay on the company's own website or app."

    static func clean(_ text: String) -> String {
        var text = CardNumber.redact(text)
        for pattern in [
            // "GB29 HRTH 6016 1331 9268 19".
            #"\b[A-Z]{2}\d{2}(?:\s?[A-Z0-9]{4}){3,7}(?:\s?[A-Z0-9]{1,3})?\b"#,
            #"(?i)\bsort[\s-]*code\b[^\d\n]{0,12}\d{2}[- ]?\d{2}[- ]?\d{2}\b"#,
            #"(?i)\b(?:account|acct|acc|a/c)\b(?:\s*(?:number|num|no|is|[:#.]))*\s*\d[\d -]{4,}\d"#
        ] {
            text = text.replacingOccurrences(of: pattern, with: gone, options: .regularExpression)
        }
        text = replacing(#"(?<![\d-])\d{2}-\d{2}-\d{2}(?![\d-])"#, in: text) { found, _, after in
            // "14-01-27" is a day, unless an account number follows it.
            !isDay(found) || after.range(of: #"^\W{0,4}(?:\d{8}(?!\d)|left out)"#, options: .regularExpression) != nil
        }
        return replacing(#"(?<![\d£€$.,/-])\d{8}(?![\d/-]|[.,]\d)"#, in: text) { found, before, _ in
            if MealDay.date("\(found.prefix(4))-\(found.dropFirst(4).prefix(2))-\(found.suffix(2))", calendar: Calendar(identifier: .gregorian)) != nil { return false }
            // A booking's own number is worth having.
            let label = #"(?i)\b(?:ref|reference|booking|order|ticket|invoice)\b\W*(?:number|no\.?|is)?\W*$"#
            return before.range(of: label, options: .regularExpression) == nil
        }
    }

    /// "https://...", an app's own such as "shortcuts://...", "www.club.example" and "club.example/pay". A web name on its own
    /// stays, since it is what some companies are called.
    private static let link = #"(?i)(?<![\w@.+-])(?:[a-z][a-z0-9+.-]*://\S*|www\.\S+|(?:[\p{L}0-9-]+\.)+\p{L}{2,}(?::\d+)?(?:/|[?#]\S)\S*)"#

    static func withoutLinks(_ text: String, leaving mark: String = gone) -> String {
        text.replacingOccurrences(of: link, with: mark, options: .regularExpression)
    }

    static func asksForMoney(_ text: String) -> Bool {
        let words = #"(?i)\b(?:pay|paying|payable|payments?|invoice|overdue|amount due|balance due|direct debit|bank details|bank transfer|card details|account details|billing|renew(?:s|al|als|ing)?)\b"#
        return text.range(of: words, options: .regularExpression) != nil || text.range(of: #"£\s?\d"#, options: .regularExpression) != nil
    }

    private static func isDay(_ text: String) -> Bool {
        let parts = text.split(separator: "-").compactMap { Int($0) }
        return parts.count == 3 && StatementDay(year: 2000 + parts[2], month: parts[1], day: parts[0]) != nil
    }

    /// Takes out each match that `isOne` agrees to, given the words just before and after it.
    private static func replacing(_ pattern: String, in text: String, where isOne: (_ found: String, _ before: String, _ after: String) -> Bool) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return text }
        var result = text
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text) else { continue }
            let before = String(text[..<range.lowerBound].suffix(30)), after = String(text[range.upperBound...].prefix(40))
            guard isOne(String(text[range]), before, after), let here = Range(match.range, in: result) else { continue }
            result.replaceSubrange(here, with: gone)
        }
        return result
    }
}
