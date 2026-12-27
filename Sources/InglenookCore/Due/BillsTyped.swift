import Foundation

/// Bills and renewals typed or said in a sentence (Michael, 26 Dec 2026): "Netflix £10.99 a month on the
/// 14th, car insurance runs out 3 March". Plain code, unlike the other screens' "Ask AI to build it":
/// no AI sees a price, so this is read on the device and works with no brain at all. It only proposes.
public enum BillsTyped {
    public static let maxBills = 30
    public static let maxLength = 2_000

    static let billWords = "\\b(council tax|rent|mortgage|water|gas|electric\\w*|energy|broadband|internet|wi-?fi|phone|mobile|tv licence|loan|credit card|nursery|childcare|school (?:fees|dinners)|service charge|ground rent|car finance)\\b"
    static let endWords = "\\b(runs? out|expir\\w+|renew\\w*|licence|license|membership)\\b"
    static let pricePattern = "£\\s?\\d[\\d,]*(?:\\.\\d{1,2})?|\\b\\d[\\d,]*(?:\\.\\d{1,2})?\\s?(?:pounds|quid)\\b|(?<![\\d./:])\\b\\d{1,5}\\.\\d{2}\\b(?![./]\\d)"
    static let periodPattern = "\\b(?:(?:a|per|each|every)\\s+(?:3 months|three months|month|quarter|year|week|annum)|monthly|quarterly|weekly|yearly|annual(?:ly)?)\\b"
    static let dayOfMonth = "\\b(?:the\\s+)?(\\d{1,2})(?:st|nd|rd|th)\\b"
    static let filler = "\\b(?:we|i|pay|paid|pays|costs?|cost|it'?s|is|are|at|about|around|on|by|from|due|the|of(?=\\s*$)|our|my|for(?=\\s*$)|in(?=\\s*$)|and(?=\\s*$)|every|each|runs? out|expires?|expiring|renews?|renewing|renewal|ends?|comes? out|goes out|starting|starts?|next)\\b"

    public static func read(_ text: String, now: Date, calendar: Calendar) -> [DueProposal] {
        var found: [DueProposal] = []
        for line in String(text.prefix(maxLength)).split(whereSeparator: { $0.isNewline || $0 == ";" }) {
            for piece in pieces(String(line), now: now, calendar: calendar) where found.count < maxBills {
                if let bill = bill(piece, id: found.count, now: now, calendar: calendar) { found.append(bill) }
            }
        }
        return found
    }

    /// A line cut where one bill ends and the next begins: at a comma, a full stop or "and", but only
    /// once what came before has a price or a date and what follows names something. "Home and contents
    /// insurance" stays whole, and so does "council tax £180 a month, from 1 April".
    static func pieces(_ line: String, now: Date, calendar: Calendar) -> [String] {
        let marks = "(?<!\\d),|,(?!\\d)|\\.(?=\\s|$)|\\s+and\\s+|\\s+then\\s+"
        guard let regex = try? NSRegularExpression(pattern: marks, options: .caseInsensitive) else { return [line] }
        var pieces: [String] = []
        var current = "", mark = ""
        var start = line.startIndex
        func take(_ next: String) {
            guard !next.trimmingCharacters(in: .whitespaces).isEmpty else { return }
            if current.isEmpty {
                current = next
            } else if isDated(current, now: now, calendar: calendar), !name(next, now: now, calendar: calendar).isEmpty {
                pieces.append(current)
                current = next
            } else {
                current += mark + next
            }
        }
        for match in regex.matches(in: line, range: NSRange(line.startIndex..., in: line)) {
            guard let range = Range(match.range, in: line), range.lowerBound >= start else { continue }
            take(String(line[start..<range.lowerBound]))
            mark = String(line[range])
            start = range.upperBound
        }
        take(String(line[start...]))
        if !current.isEmpty { pieces.append(current) }
        return pieces
    }

    private static func isDated(_ text: String, now: Date, calendar: Calendar) -> Bool {
        CaptureReader.match(pricePattern, in: text) != nil || day(in: text, now: now, calendar: calendar) != nil
    }

    /// The day named, or for "the 14th" alone the next one, or for "in March" its first.
    static func day(in text: String, now: Date, calendar: Calendar) -> (date: Date, range: Range<String.Index>)? {
        if let found = CaptureReader.findDay(in: text, now: now, calendar: calendar) { return (found.date, found.range) }
        let today = calendar.startOfDay(for: now)
        if let match = CaptureReader.match(dayOfMonth, in: text), let day = match.int(1), (1...31).contains(day) {
            if calendar.component(.day, from: today) == day { return (today, match.range) }
            let next = calendar.nextDate(after: today, matching: DateComponents(day: day), matchingPolicy: .strict)
            return next.map { ($0, match.range) }
        }
        if let match = CaptureReader.match("\\b(?:in|end of|next)\\s+\(CaptureReader.monthPattern)\\b(?:\\s+(\\d{4}))?", in: text),
           let first = CaptureReader.findDay(in: "1 \((match.string(1) ?? "").capitalized) \(match.int(2).map(String.init) ?? "")", now: now, calendar: calendar) {
            return (first.date, match.range)
        }
        return nil
    }

    static func price(in text: String) -> Price? {
        guard let match = CaptureReader.match("(\(pricePattern))", in: text), let written = match.string(1) else { return nil }
        let digits = written.filter { $0.isNumber || $0 == "." || $0 == "," }
        guard let pence = Bills.pence(from: digits) else { return nil }
        return Price(pence: pence, period: DueReader.period(in: text) ?? (CaptureReader.match("\\binsurance\\b", in: text) == nil ? .monthly : .yearly))
    }

    /// What is left once the price, the date and the words around them are taken out.
    static func name(_ text: String, now: Date, calendar: Calendar) -> String {
        var rest = text
        if let day = day(in: rest, now: now, calendar: calendar) { rest.replaceSubrange(day.range, with: " ") }
        for pattern in [pricePattern, periodPattern, filler] {
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: [.regularExpression, .caseInsensitive])
        }
        // Once more: taking a date out can leave "for" or "in" at the end.
        rest = rest.replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.:-"))
            .replacingOccurrences(of: #"\s+(?:for|in|of|and|to)$"#, with: "", options: [.regularExpression, .caseInsensitive])
        guard rest.contains(where: \.isLetter) else { return "" }
        return String((rest.prefix(1).uppercased() + rest.dropFirst()).prefix(ReminderDraft.maxTitleLength))
    }

    private static func bill(_ text: String, id: Int, now: Date, calendar: Calendar) -> DueProposal? {
        func has(_ pattern: String) -> Bool { CaptureReader.match(pattern, in: text) != nil }
        var title = name(text, now: now, calendar: calendar)
        guard !title.isEmpty else { return nil }
        let price = price(in: text)
        let due = day(in: text, now: now, calendar: calendar)?.date
        guard price != nil || due != nil else {
            // Only a name: kept, with no date yet, when it is plainly a bill or a renewal.
            guard has("\(billWords)|\\b(mot|passport|insurance)\\b") else { return nil }
            return DueProposal(id: id, title: title, due: nil, extras: DueExtras(kind: kind(text, price: nil)), from: text)
        }
        let kind = kind(text, price: price)
        if kind == .mot { title = title.replacingOccurrences(of: #"\bmot\b"#, with: "MOT", options: [.regularExpression, .caseInsensitive]) }
        return DueProposal(id: id, title: title, due: due, extras: DueExtras(kind: kind, price: price, service: kind == .subscription ? title : nil),
                           from: text.trimmingCharacters(in: .whitespaces))
    }

    private static func kind(_ text: String, price: Price?) -> DueKind {
        func has(_ pattern: String) -> Bool { CaptureReader.match(pattern, in: text) != nil }
        if has("\\bmot\\b") { return .mot }
        if has("\\bpassport\\b") { return .passport }
        if has("\\binsurance\\b") { return .insurance }
        if has("\\btrial\\b") { return .trial }
        if has(billWords) { return .bill }
        // A price that comes round is most often a subscription.
        if price != nil, has(periodPattern) { return .subscription }
        return has(endWords) ? .renewal : .bill
    }
}
