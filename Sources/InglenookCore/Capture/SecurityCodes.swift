import Foundation

// Security codes are never kept (Michael's decisions of 26 Dec 2026). Before anything shared is
// sealed to Capture's inbox, read from a chat or a screenshot, or read in an email, plain code looks
// for one-time codes, sign-in and reset links and bank security messages. Only the line that holds
// one is left out, and the rest is read. Capture's sheet in the app says why, and offers "Read it
// anyway", which reads the line from memory and keeps nothing. The share sheet offers nothing of the
// kind: a line with a code is never sealed into Capture's inbox (Michael's answer 36, 26 Dec 2026),
// so it says the line can be typed into Inglenook by hand instead. Years, dates, times, phone numbers, prices, reference numbers and
// room numbers are not codes. Nothing about what a line said is logged: these functions return the
// text that stays and how many lines went, and nothing else.
//
// This file is compiled into the share extension as well as InglenookCore, so it uses Foundation only.

public enum SecurityCodes {
    /// Words that only a security message uses. A line with one goes, code or not.
    static let phrases: [String] = [
        "verification code", "verify code", "security code", "one-time code", "one time code", "onetime code",
        "one-time passcode", "one time passcode", "one-time password", "one time password", "otp",
        "login code", "log in code", "log-in code", "sign-in code", "sign in code", "signin code", "authentication code",
        "auth code", "2fa", "two-factor", "two factor", "2-step verification", "two-step verification", "multi-factor",
        "don't share this code", "do not share this code", "never share this code", "don't share it with anyone",
        "do not share it with anyone", "never share it with anyone", "will never ask for this code",
        "won't ask for this code", "is your code", "your code is", "enter this code",
        "use this code to", "password reset", "reset your password", "sign-in link", "sign in link", "login link",
        "log in link", "magic link", "tap to sign in", "click to sign in", "tap to log in", "click to log in",
        "confirm it's you", "confirm it is you", "was this you", "new sign-in", "unusual sign-in",
        "suspicious activity", "approve this sign-in", "approve the sign-in", "approve this payment",
        "approve the payment", "authorise this payment", "authorize this payment", "did you make this payment",
        "did you just try", "pinsentry", "3d secure", "fraud alert", "your bank will never"
    ]

    /// Words before "code" that make it something ordinary: "promo code", "dress code", "postcode".
    static let ordinaryCodes: Set<String> = [
        "promo", "promotional", "discount", "voucher", "offer", "referral", "dress", "post", "area", "zip", "qr", "bar",
        "tax", "colour", "color", "source", "morse", "highway", "sort", "dialling", "dialing", "country", "product",
        "style", "booking", "reference", "gift", "course", "class", "subject", "exam", "school", "centre", "center",
        "uniform", "behaviour", "conduct", "payment", "parking"
    ]

    /// Words just before a number that say what it is, so it isn't a code: "Room 1204",
    /// "reference 482913", "pupil number 48213", "call 0113 496 0000".
    static let numberLabels: Set<String> = [
        "reference", "ref", "room", "rm", "order", "invoice", "account", "acct", "booking", "ticket", "tickets",
        "pupil", "student", "candidate", "member", "membership", "policy", "case", "tel", "telephone", "phone",
        "mobile", "call", "ring", "fax", "flight", "bus", "route", "page", "pages", "flat", "house", "unit",
        "block", "class", "extension", "ext", "upn", "uln", "item", "product", "catalogue", "postcode",
        "seat", "row", "platform", "train", "coach", "table", "reg", "registration", "isbn", "issue", "volume",
        "number", "no", "trip", "club", "team", "group", "price", "cost", "costs", "total", "charity", "vat"
    ]
    /// Words that make "number" or "no" ordinary when they come just before it: "phone number",
    /// "reference no". Without one, "your number is 4821" could be a code.
    static let ordinaryNumbers: Set<String> = [
        "phone", "telephone", "mobile", "reference", "ref", "pupil", "student", "candidate", "member", "membership",
        "order", "invoice", "account", "booking", "ticket", "room", "policy", "case", "contact", "house", "flat",
        "seat", "table", "registration", "charity", "company", "vat", "item", "product", "page", "bus", "route", "flight"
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

    /// A UK phone number: 0 or +44 and 9 or 10 more digits, with spaces, dashes or brackets.
    static let phonePattern = #"(?:\+44\s?\(?0?\)?\s?|\(?0)\d(?:[\s-]?\)?\s?\d){8,9}(?!\d)"#

    /// Built once: every line of every question goes through them.
    private static let codeRegex = try? NSRegularExpression(pattern: codePattern)
    private static let phoneRegex = try? NSRegularExpression(pattern: phonePattern)
    private static let codeWordRegex = try? NSRegularExpression(pattern: codeWords, options: [.caseInsensitive])

    /// What is left of something once the lines with a code are taken out.
    public struct Screened: Sendable, Equatable {
        /// The lines that stay, as they were.
        public var text: String
        /// How many lines were left out.
        public var leftOut: Int

        public init(text: String, leftOut: Int) {
            self.text = text
            self.leftOut = leftOut
        }

        /// Nothing left to read.
        public var isEmpty: Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    /// The button on Capture's sheet in the app that reads the lines left out after all, from memory.
    /// Never on the share sheet, where a line with a code would have to be sealed into the inbox.
    public static let readAnyway = "Read it anyway"

    /// Why some lines weren't read, for Capture and the share sheet.
    public static func why(_ leftOut: Int) -> String {
        leftOut == 1
            ? "Inglenook left out 1 line that looks like a one-time code or a sign-in message, so it isn't read or kept."
            : "Inglenook left out \(leftOut) lines that look like one-time codes or sign-in messages, so they aren't read or kept."
    }

    /// What the share sheet says when it left lines out. There is no Read it anyway there: the line
    /// is never sealed, so it can only be typed into Inglenook by hand.
    /// - Parameter keptRest: the other lines were sealed for Inglenook.
    public static func leftOutOfShare(_ leftOut: Int, keptRest: Bool) -> String {
        let why = leftOut == 1
            ? "Inglenook left out 1 line because it looks like a security code. Security codes are never kept or passed on."
            : "Inglenook left out \(leftOut) lines because they look like security codes. Security codes are never kept or passed on."
        let byHand = leftOut == 1
            ? "If it isn't a code, type it into Inglenook by hand."
            : "If they aren't codes, type them into Inglenook by hand."
        let rest = keptRest ? "The rest is waiting for Inglenook." : "Nothing else was shared, so nothing is kept."
        return "\(why) \(byHand) \(rest)"
    }

    /// Takes out each line that holds a code, a sign-in or reset link, or a bank security message.
    /// Every other line stays as it was, in order.
    public static func screen(_ text: String) -> Screened {
        let lines = text.components(separatedBy: .newlines)
        var going = Set<Int>()
        let blank = lines.map { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        for (index, line) in lines.enumerated() {
            // The nearest lines with words, over any blank ones: "Your code:", a gap, "482913".
            let before = lines.indices.prefix(index).last { !blank[$0] }.map { lines[$0] }
            let after = lines.indices.suffix(from: index + 1).first { !blank[$0] }.map { lines[$0] }
            if isSecurityLine(line, before: before, after: after) { going.insert(index) }
        }
        guard !going.isEmpty else { return Screened(text: text, leftOut: 0) }
        // A line just above one that goes, and that only introduces the code, goes with it:
        // "Your code:", "Verification code", "Your one-time passcode is" (answer 39).
        for index in going.sorted() {
            var above = index - 1
            while above >= 0, lines[above].trimmingCharacters(in: .whitespaces).isEmpty { above -= 1 }
            if above >= 0, !going.contains(above), isCodeLabel(lines[above]) { going.insert(above) }
        }
        let staying = lines.enumerated().filter { !going.contains($0.offset) }.map(\.element)
        return Screened(text: staying.joined(separator: "\n"), leftOut: going.count)
    }

    /// The words that stay of something shared, or nil when nothing does. Only the lines with a
    /// code go (`screen`).
    public static func kept(_ text: String) -> String? {
        let screened = screen(text)
        if screened.leftOut == 0 { return text }
        return screened.isEmpty ? nil : screened.text
    }

    /// True when any line of it is a security line: an email like this is left alone whole.
    public static func isSecurityMessage(_ text: String) -> Bool {
        screen(text).leftOut > 0
    }

    /// True when this line holds a code, a sign-in or reset link, or words only a security message
    /// uses. A line that is only a code goes when the line next to it talks of a code.
    public static func isSecurityLine(_ line: String, before: String? = nil, after: String? = nil) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return false }
        let lower = trimmed.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        if phrases.contains(where: { contains(lower, phrase: $0) }) { return true }
        if lower.range(of: linkWords, options: .regularExpression) != nil { return true }
        // Google's "G-123456".
        if trimmed.range(of: #"\bG-\d{6}\b"#, options: .regularExpression) != nil { return true }
        if hasCodeNearCodeWord(trimmed) { return true }
        // "Your verification code:" with the code on the next line, or the other way round.
        if isOnlyACode(trimmed) {
            for next in [before, after].compactMap({ $0 }) where talksOfACode(next) { return true }
        }
        return false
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
        let wordRanges = codeWordRanges(in: text)
        guard !wordRanges.isEmpty else { return false }
        for code in codes(in: text) {
            for word in wordRanges where distanceInWords(text, code, word) <= 6 { return true }
        }
        return false
    }

    /// "code", "PIN", "verify" and the like, not "promo code" or "dress code".
    static func codeWordRanges(in text: String) -> [Range<String.Index>] {
        guard let words = codeWordRegex else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return words.matches(in: text, range: range).compactMap { Range($0.range, in: text) }.filter { word in
            // "promo code", "post code": the word before "code" makes it ordinary.
            let before = text[..<word.lowerBound].split(whereSeparator: { !$0.isLetter }).last.map { $0.lowercased() } ?? ""
            return !(text[word].lowercased().hasPrefix("code") && ordinaryCodes.contains(before))
        }
    }

    /// Words a line that only introduces a code is made of: "Your code:", "Here is your
    /// verification code", "Your one-time passcode is".
    static let labelWords: Set<String> = [
        "your", "the", "a", "an", "is", "are", "here", "here's", "heres", "this", "use", "enter", "type", "below",
        "following", "new", "temporary", "single-use", "one-time", "one", "time", "onetime", "code", "codes", "pin",
        "otp", "passcode", "password", "verification", "verify", "security", "login", "log", "log-in", "in", "sign",
        "sign-in", "signin", "authentication", "auth", "access", "confirmation", "2fa", "two-factor", "two", "factor",
        "for", "to", "my", "our", "account", "number", "it", "please"
    ]

    /// True when a line does nothing but introduce a code: it talks of one, holds no code, number
    /// or date of its own, and is made of `labelWords`, with at most one other word (a name, as in
    /// "Your ParentPay code:"). "Bring your PIN to swimming on Tuesday" is not a label.
    static func isCodeLabel(_ line: String) -> Bool {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty, talksOfACode(trimmed), codes(in: trimmed).isEmpty else { return false }
        let words = trimmed.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: { $0.isWhitespace })
            .map { $0.trimmingCharacters(in: CharacterSet.punctuationCharacters.subtracting(CharacterSet(charactersIn: "-'"))) }
            .filter { !$0.isEmpty }
        guard !words.isEmpty, words.count <= 8 else { return false }
        // A number that isn't "2fa": a date or a time, so it says something of its own.
        guard !words.contains(where: { $0 != "2fa" && $0.contains(where: \.isNumber) }) else { return false }
        return words.filter { !labelWords.contains($0) }.count <= 1
    }

    /// True when a line talks of a code, so a code on the line next to it is one.
    static func talksOfACode(_ line: String) -> Bool {
        let lower = line.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        return !codeWordRanges(in: line).isEmpty || phrases.contains { contains(lower, phrase: $0) }
    }

    /// True when the line is a code and nothing else: "482913", "48 29 13.", "A7K-9QX".
    static func isOnlyACode(_ line: String) -> Bool {
        let bare = line.trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        guard !bare.isEmpty else { return false }
        return codes(in: bare).contains { bare[$0] == bare[...] }
    }

    /// The things in a line that could be a code. Not a year, a date, a time, a phone number, a
    /// price, or a number with a word before it that says what it is ("Room 1204", "ref 482913").
    static func codes(in text: String) -> [Range<String.Index>] {
        guard let regex = codeRegex else { return [] }
        let whole = NSRange(text.startIndex..., in: text)
        let phones = (phoneRegex?.matches(in: text, range: whole) ?? [])
            .compactMap { Range($0.range, in: text) }
        return regex.matches(in: text, range: whole).compactMap { Range($0.range, in: text) }.filter { range in
            !phones.contains { $0.overlaps(range) } && isCode(String(text[range]), at: range, in: text)
        }
    }

    static let monthNames = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
    static let timeWords: Set<String> = ["at", "from", "until", "till", "by", "before", "after", "to", "between", "and", "around"]
    static let money: Set<String> = ["pounds", "pound", "p", "pence", "gbp", "euros", "euro", "dollars", "quid"]

    static func isCode(_ found: String, at range: Range<String.Index>, in text: String) -> Bool {
        let digits = found.filter(\.isNumber)
        // Longer than any code: a phone or account number.
        if digits.count > 8 { return false }
        let before = text[..<range.lowerBound].split(whereSeparator: { $0.isWhitespace || $0 == "(" || $0 == "[" })
            .suffix(2).map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) }
        let after = text[range.upperBound...].split(whereSeparator: \.isWhitespace).first
            .map { $0.lowercased().trimmingCharacters(in: .punctuationCharacters) } ?? ""
        let justBefore = before.last ?? ""
        let rawBefore = text[..<range.lowerBound].trimmingCharacters(in: .whitespaces)
        // "Room 1204", "reference 482913", "pupil number 48213", but not "your number is 4821".
        if before.contains(where: { numberLabels.contains($0) && $0 != "number" && $0 != "no" }) { return false }
        if ["number", "no"].contains(justBefore), before.count == 2, ordinaryNumbers.contains(before[0]) { return false }
        // "1250 pounds".
        if money.contains(after) { return false }
        // A date in numbers: "2027-03-14", "14 03 2027".
        if isNumericDate(found) { return false }
        // Next to a month's name: "March 2027", "2027 March".
        if [justBefore, after].contains(where: { word in monthNames.contains { word.hasPrefix($0) } && word.count >= 3 }) {
            return false
        }
        if found.count == 4, let number = Int(found) {
            // A year, unless it is plainly given as a code: "Your code is 2027", "PIN: 1999".
            if (1900...2099).contains(number),
               !(["is", "code", "pin", "otp", "passcode"].contains(justBefore) || rawBefore.hasSuffix(":")) {
                return false
            }
            // A time: "at 1830", "1715 hrs".
            if number / 100 < 24, number % 100 < 60,
               timeWords.contains(justBefore) || ["hrs", "hr", "h", "hours"].contains(after) {
                return false
            }
        }
        return true
    }

    static func isNumericDate(_ found: String) -> Bool {
        let parts = found.split(whereSeparator: { $0 == "-" || $0 == " " }).compactMap { Int($0) }
        guard parts.count == 3 else { return false }
        let (a, b, c) = (parts[0], parts[1], parts[2])
        let yearFirst = (1900...2099).contains(a) && (1...12).contains(b) && (1...31).contains(c)
        let dayFirst = (1...31).contains(a) && (1...12).contains(b) && (c < 100 || (1900...2099).contains(c))
        return yearFirst || dayFirst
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
