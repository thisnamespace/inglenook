import Foundation

// Security codes are never kept (Michael's decision of 26 Dec 2026). Before anything shared is
// sealed to Capture's inbox, read from a chat or a screenshot, or read in an email, plain code looks
// for one-time codes, password resets, sign-in links and bank security messages. A message with one
// is dropped whole; in a longer chat only that message goes. Nothing about what it said is logged or
// counted: these functions return the text that stays, and nothing else.
//
// This file is compiled into the share extension as well as InglenookCore, so it uses Foundation only.

public enum SecurityCodes {
    /// Words that make a message a security message wherever they appear.
    static let phrases: [String] = [
        "verification code", "verify code", "security code", "one-time code", "one time code", "onetime code",
        "one-time passcode", "one time passcode", "one-time password", "one time password", "otp", "passcode",
        "login code", "log in code", "log-in code", "sign-in code", "sign in code", "signin code", "authentication code",
        "auth code", "access code", "2fa", "two-factor", "two factor", "2-step", "two-step", "multi-factor",
        "don't share this code", "do not share this code", "never share this code", "don't share it with anyone",
        "do not share it with anyone", "never share it with anyone", "will never ask for this code",
        "won't ask for this code", "will never ask you for", "is your code", "your code is", "enter this code",
        "use this code to", "password reset", "reset your password", "reset password", "forgot your password",
        "change your password", "new password", "sign-in link", "sign in link", "login link", "log in link",
        "magic link", "tap to sign in", "click to sign in", "tap to log in", "click to log in", "confirm it's you",
        "confirm it is you", "was this you", "new sign-in", "new sign in", "unusual sign-in", "unusual activity",
        "suspicious activity", "approve this sign-in", "approve the sign-in", "approve this payment",
        "approve the payment", "authorise this payment", "authorize this payment", "confirm this payment",
        "did you make this payment", "did you just try", "card reader", "pinsentry", "secure key", "3d secure",
        "your pin", "pin number", "security alert", "fraud team", "fraud alert", "your bank will never",
        "we will never ask", "we'll never ask"
    ]

    /// Words before "code" that make it something ordinary: "promo code", "dress code", "postcode".
    static let ordinaryCodes: Set<String> = [
        "promo", "promotional", "discount", "voucher", "offer", "referral", "dress", "post", "area", "zip", "qr", "bar",
        "tax", "colour", "color", "source", "morse", "highway", "sort", "dialling", "dialing", "country", "product",
        "style", "booking", "reference", "gift"
    ]

    /// A code: 4 to 8 digits, maybe in groups with spaces or dashes ("123 456", "12-34-56"), or
    /// 5 to 10 letters and numbers mixed with at least two digits and two letters ("A7K-9QX").
    static let codePattern = #"(?<![\p{L}\p{N}£$€.,:/])(?:\d{4,8}|\d{2,4}(?:[ -]\d{2,4}){1,3})(?![\p{L}\p{N}]|[.,:/]\d)"#
        + #"|(?<![\p{L}\p{N}-])(?=[A-Za-z0-9-]*\d[A-Za-z0-9-]*\d)(?=[A-Za-z0-9-]*[A-Za-z][A-Za-z0-9-]*[A-Za-z])"#
        + #"[A-Za-z0-9]{2,5}(?:-?[A-Za-z0-9]{2,5})?(?![\p{L}\p{N}-])"#

    /// Words near a code that make it a security code.
    static let codeWords = #"\b(?:code|codes|pin|otp|passcode|password|verify|verification|verifying|login|log in|log-in|sign in|sign-in|signin|authenticate|authentication|confirm your|2fa|g-)\b"#

    /// Parts of a link that make it a sign-in or reset link.
    static let linkWords = #"(?i)https?://\S*(?:sign-?in|log-?in|magic|reset|password|passwd|verify|verification|auth|otp|token=|code=|one-?time)\S*"#

    /// True when this one message is a security message, and must not be kept.
    public static func isSecurityMessage(_ text: String) -> Bool {
        let lower = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if phrases.contains(where: { contains(lower, phrase: $0) }) { return true }
        if lower.range(of: linkWords, options: .regularExpression) != nil { return true }
        // Google's "G-123456".
        if text.range(of: #"\bG-\d{6}\b"#, options: .regularExpression) != nil { return true }
        return hasCodeNearCodeWord(text)
    }

    /// The words that stay of something shared. A single message with a code goes whole, so this is
    /// nil; in a chat of several messages, only the messages with a code go.
    public static func kept(_ text: String) -> String? {
        let messages = self.messages(in: text)
        guard messages.count > 1 else { return isSecurityMessage(text) ? nil : text }
        let staying = messages.filter { !isSecurityMessage($0) }
        guard !staying.isEmpty else { return nil }
        return staying.count == messages.count ? text : staying.joined(separator: "\n")
    }

    /// A chat's messages. A line that opens with a time, a date or "Name:" starts a new one, as in
    /// exported chats and screenshots of them; any other line carries on the message before. Text
    /// with no such lines is one message.
    public static func messages(in text: String) -> [String] {
        let lines = text.split(whereSeparator: \.isNewline).map(String.init)
        let opening = #"^\s*(?:\[?\d{1,2}[/.-]\d{1,2}[/.-]\d{2,4},?\s+\d{1,2}[:.]\d{2}(?::\d{2})?\]?\s*(?:-\s*)?|\[?\d{1,2}[:.]\d{2}\]?\s+|[\p{L}][\p{L}' .-]{0,30}:\s)"#
        let starts = lines.map { $0.range(of: opening, options: .regularExpression) != nil }
        // Without at least two message openings, it's one message, however many lines.
        guard starts.filter({ $0 }).count >= 2 else { return [text] }
        var messages: [String] = []
        for (line, starts) in zip(lines, starts) {
            if starts || messages.isEmpty { messages.append(line) } else { messages[messages.count - 1] += "\n" + line }
        }
        return messages
    }

    /// A code and, within a few words of it, "code", "PIN", "verify", "sign in" and the like, not
    /// "promo code" or "dress code".
    static func hasCodeNearCodeWord(_ text: String) -> Bool {
        guard let codes = try? NSRegularExpression(pattern: codePattern),
              let words = try? NSRegularExpression(pattern: codeWords, options: [.caseInsensitive]) else { return false }
        let range = NSRange(text.startIndex..., in: text)
        let wordRanges = words.matches(in: text, range: range).compactMap { Range($0.range, in: text) }.filter { word in
            // "promo code", "post code": the word before "code" makes it ordinary.
            let before = text[..<word.lowerBound].split(whereSeparator: { !$0.isLetter }).last.map { $0.lowercased() } ?? ""
            return !(text[word].lowercased().hasPrefix("code") && ordinaryCodes.contains(before))
        }
        guard !wordRanges.isEmpty else { return false }
        for match in codes.matches(in: text, range: range) {
            guard let code = Range(match.range, in: text) else { continue }
            for word in wordRanges where distanceInWords(text, code, word) <= 6 { return true }
        }
        return false
    }

    static func distanceInWords(_ text: String, _ a: Range<String.Index>, _ b: Range<String.Index>) -> Int {
        let between = a.upperBound <= b.lowerBound ? text[a.upperBound..<b.lowerBound]
            : b.upperBound <= a.lowerBound ? text[b.upperBound..<a.lowerBound] : ""
        return between.split(whereSeparator: { $0.isWhitespace }).count
    }

    static func contains(_ lower: String, phrase: String) -> Bool {
        var start = lower.startIndex
        while let range = lower.range(of: phrase, range: start..<lower.endIndex) {
            let before = range.lowerBound == lower.startIndex ? nil : lower[lower.index(before: range.lowerBound)]
            let after = range.upperBound == lower.endIndex ? nil : lower[range.upperBound]
            if !(before?.isLetter ?? false) && !(before?.isNumber ?? false) && !(after?.isLetter ?? false) { return true }
            start = range.upperBound
        }
        return false
    }
}
