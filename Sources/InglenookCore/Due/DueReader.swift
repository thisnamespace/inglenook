import Foundation

/// A reminder Capture proposes for one of the three lists, from a renewal letter, a library receipt
/// or a screenshot of the phone's subscriptions. Like every capture it waits for the person's tap,
/// and nothing is kept if they skip it.
public struct DueProposal: Sendable, Hashable, Identifiable {
    /// Its place among the proposals from one capture.
    public let id: Int
    public var title: String
    public var due: Date?
    public var extras: DueExtras
    /// The line the date came from, shown on the card so the person can check it.
    public var from: String

    public var kind: DueKind { extras.kind }
}

/// Reads captured text for things that are due. Plain code: the text was read on the device by
/// Vision, and nothing here needs a brain or the network. It only proposes; the person checks.
public enum DueReader {
    static let subscriptionWords = "\\b(renews|renewal|next billing date|billing date|expires|trial ends|free trial|ends on)\\b"
    static let expiryWords = "\\b(expir\\w*|runs out|valid until|due|renew\\w*|ends|until)\\b"
    /// For text that names no kind, only words that can't mean anything else: "due Friday" is
    /// homework as often as a renewal.
    static let renewalWords = "\\b(renewal date|renews on|expires on|expiry date|date of expiry|valid until)\\b"
    static let headings = "^(subscriptions|active|inactive|expired)$"

    public static func read(_ text: String, now: Date, calendar: Calendar) -> [DueProposal] {
        let lines = CaptureReader.lines(in: text)
        let all = lines.joined(separator: "\n")
        func has(_ pattern: String) -> Bool { CaptureReader.match(pattern, in: all) != nil }

        // Two or more services, each with its own date, is a list of subscriptions whatever other
        // words are on the screen, such as a link to a privacy policy.
        let found = subscriptions(lines, now: now, calendar: calendar)
        if found.count > 1 { return found }

        if has("\\bMOT\\b") {
            return one(.mot, title: "MOT", lines: lines, now: now, calendar: calendar)
        }
        if has("\\bpassport\\b") {
            return one(.passport, title: "Passport", lines: lines, now: now, calendar: calendar)
        }
        if has("\\b(insurance|insurer|policy)\\b") {
            let what = [("car", "\\b(car|motor|vehicle)\\b"), ("home", "\\b(home|buildings|contents)\\b"),
                        ("travel", "\\btravel\\b"), ("pet", "\\bpet\\b")].first { has($0.1) }?.0
            return one(.insurance, title: what.map { "\($0.prefix(1).uppercased() + $0.dropFirst()) insurance" } ?? "Insurance",
                       lines: lines, now: now, calendar: calendar)
        }
        if has("\\b(library|libraries|loans?|borrowed)\\b") {
            return library(lines, now: now, calendar: calendar)
        }
        if !found.isEmpty { return found }
        return one(.renewal, title: "Renewal", lines: lines, words: renewalWords, now: now, calendar: calendar)
    }

    /// One renewal from a letter: the first line that names an end and carries a date.
    private static func one(_ kind: DueKind, title: String, lines: [String], words: String = expiryWords,
                            now: Date, calendar: Calendar) -> [DueProposal] {
        for line in lines where CaptureReader.match(words, in: line) != nil {
            if let day = CaptureReader.findDay(in: line, now: now, calendar: calendar) {
                return [DueProposal(id: 0, title: title, due: day.date, extras: DueExtras(kind: kind), from: line)]
            }
        }
        return []
    }

    /// One loan for a whole receipt: the soonest date anything is due back, and how many lines
    /// carry a due date, or the receipt's own count ("6 items").
    private static func library(_ lines: [String], now: Date, calendar: Calendar) -> [DueProposal] {
        var dates: [(date: Date, line: String)] = []
        for line in lines where CaptureReader.match("\\b(due|return)", in: line) != nil {
            if let day = CaptureReader.findDay(in: line, now: now, calendar: calendar) { dates.append((day.date, line)) }
        }
        guard let soonest = dates.min(by: { $0.date < $1.date }) else { return [] }
        let stated = lines.compactMap { CaptureReader.match("\\b(\\d{1,2})\\s+(?:items?|books?|loans?)\\b", in: $0)?.int(1) }.max()
        let count = max(stated ?? 0, dates.count)
        return [DueProposal(id: 0, title: count == 1 ? "Library book" : "Library books", due: soonest.date,
                            extras: DueExtras(kind: .library, count: count), from: soonest.line)]
    }

    /// Subscriptions from a list such as Settings, Subscriptions: a name, perhaps a plan and a price,
    /// then a line that says when it renews or ends. Each such line closes one block, and the
    /// block's first line with no date or price in it is taken as the service's name.
    private static func subscriptions(_ lines: [String], now: Date, calendar: Calendar) -> [DueProposal] {
        var found: [DueProposal] = []
        var block: [String] = []
        for line in lines {
            block.append(line)
            guard CaptureReader.match(subscriptionWords, in: line) != nil,
                  let day = CaptureReader.findDay(in: line, now: now, calendar: calendar) else { continue }
            defer { block = [] }
            guard let name = block.first(where: { isName($0, now: now, calendar: calendar) }) else { continue }
            let words = block.joined(separator: " ")
            let isTrial = CaptureReader.match("\\btrial\\b", in: words) != nil
            let extras = DueExtras(kind: isTrial ? .trial : .subscription, price: price(in: words), service: name)
            found.append(DueProposal(id: found.count, title: isTrial ? "\(name) trial" : name, due: day.date, extras: extras, from: line))
        }
        return found
    }

    private static func isName(_ line: String, now: Date, calendar: Calendar) -> Bool {
        line.contains(where: \.isLetter)
            && CaptureReader.match(headings, in: line) == nil
            && CaptureReader.match(subscriptionWords, in: line) == nil
            && CaptureReader.match("£\\s?\\d", in: line) == nil
            && CaptureReader.findDay(in: line, now: now, calendar: calendar) == nil
    }

    /// "£9.99" with how often it is paid, taken from the words around it. With no word for the
    /// period it is read as monthly, which the person can change on the card.
    static func price(in words: String) -> Price? {
        guard let m = CaptureReader.match("£\\s?(\\d{1,5})(?:\\.(\\d{2}))?", in: words), let pounds = m.int(1) else { return nil }
        let pence = pounds * 100 + (m.int(2) ?? 0)
        return Price(pence: pence, period: period(in: words) ?? .monthly)
    }

    /// How often something is paid, from the words around its price. Nil when none says.
    static func period(in words: String) -> BillingPeriod? {
        if CaptureReader.match("\\b(year|yearly|annual|annually|annum)\\b", in: words) != nil {
            return .yearly
        } else if CaptureReader.match("\\b(quarter|quarterly|3 months|three months)\\b", in: words) != nil {
            return .quarterly
        } else if CaptureReader.match("\\b(week|weekly)\\b", in: words) != nil {
            return .weekly
        }
        return CaptureReader.match("\\b(month|monthly)\\b", in: words) == nil ? nil : .monthly
    }
}
