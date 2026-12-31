import Foundation

/// "When is the next bank holiday?", "Is Monday a bank holiday?" and "Any bank holidays in May?", read and answered by
/// plain code from the holidays in the family's own calendars, so the day is never worked out by a brain (31 Dec 2026).
/// As with `DiaryQuestion`, it takes a question only when it understands all of it.
public enum HolidayQuestion: Hashable, Sendable {
    case next
    /// The days asked about, from the start of the first to the start of the day after the last.
    case within(DateInterval)

    /// How far ahead is looked, so that one is found whatever the time of year.
    public static let daysAhead = 400

    private static let openings = [
        "when is the next", "when is our next", "when is the", "when are the next", "when are the", "what is the next", "what is the date of the next", "how long until the next",
        "how long is it until the next", "how long to the next", "next", "is there a", "is there another", "are there any", "is there any", "do we have a", "do we have any", "have we got a",
        "have we got any", "any", "is", "what", "which", "show me the", "tell me the next", "tell me when the next"
    ]
    private static let kinds = ["bank holidays", "bank holiday", "public holidays", "public holiday"]
    private static let small: Set<String> = ["a", "is", "are", "there", "on", "in", "the", "coming", "up", "it", "we", "have", "do", "please", "next", "this", "one", "or", "date", "day", "uk"]

    public static func read(_ text: String, now: Date, calendar: Calendar) -> HolidayQuestion? {
        guard text.count <= 120, text.filter({ $0 == "?" }).count <= 1 else { return nil }
        let plain = text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "what's", with: "what is")
            .replacingOccurrences(of: "when's", with: "when is").replacingOccurrences(of: "'s", with: "")
        let line = plain.split { !$0.isLetter && !$0.isNumber }.joined(separator: " ")
        guard let kind = kinds.first(where: { (" " + line + " ").contains(" " + $0 + " ") }), let place = line.range(of: kind) else { return nil }
        let before = line[..<place.lowerBound].trimmingCharacters(in: .whitespaces), after = line[place.upperBound...].trimmingCharacters(in: .whitespaces)
        guard openings.contains(where: { before == $0 || before.hasPrefix($0 + " ") }) || before.isEmpty else { return nil }
        let opening = openings.filter { before == $0 || before.hasPrefix($0 + " ") }.max { $0.count < $1.count } ?? ""
        let rest = "\(before.dropFirst(opening.count)) \(after)".split(separator: " ").map(String.init)
        guard rest.allSatisfy({ small.contains($0) || DiaryQuestion.dayWords.contains($0) || DiaryQuestion.isDayNumber($0) }) else { return nil }
        let days = AskDates.ranges(in: rest.joined(separator: " "), now: now, calendar: calendar)
        let saysADay = rest.contains { DiaryQuestion.dayWords.subtracting(["this", "next", "day", "after", "coming"]).contains($0) || DiaryQuestion.isDayNumber($0) }
        guard saysADay else { return .next }
        // A day it can't place, or two of them, or one gone by.
        guard days.count == 1, days[0].end > now else { return nil }
        return .within(days[0])
    }

    /// What to read from the calendar: always from today, so that a year with no holidays in it is known for a calendar
    /// that has none.
    public func span(now: Date, calendar: Calendar) -> DateInterval {
        let today = calendar.startOfDay(for: now)
        let end = calendar.date(byAdding: .day, value: Self.daysAhead, to: today) ?? today
        if case .within(let days) = self { return DateInterval(start: min(today, days.start), end: max(end, days.end)) }
        return DateInterval(start: today, end: end)
    }
}

public enum HolidayAnswer {
    /// The days off everyone has by name. A holiday calendar also lists New Year's Eve and Valentine's Day, which aren't.
    private static let names = ["new year day", "good friday", "easter monday", "christmas day", "boxing day"]

    static func isBankHoliday(_ event: FamilyEvent) -> Bool {
        guard event.isAllDay else { return false }
        let title = event.title.lowercased().replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "'s", with: "")
        if title.contains("bank holiday") || title.contains("public holiday") { return true }
        // "Christmas Day (substitute day)", and not "Christmas Day at Gran's".
        return names.contains { name in
            guard title.hasPrefix(name) else { return false }
            let rest = title.dropFirst(name.count).trimmingCharacters(in: .whitespaces)
            return rest.isEmpty || rest.hasPrefix("(") || rest.hasPrefix("-") || rest.hasPrefix("observed") || rest.hasPrefix("substitute")
        }
    }

    /// The bank holidays among some events, in order, each day once however many calendars have it.
    public static func holidays(in events: [FamilyEvent], calendar: Calendar) -> [FamilyEvent] {
        var days = Set<Date>()
        return events.filter(isBankHoliday).sorted { ($0.start, $0.title) < ($1.start, $1.title) }.filter { days.insert(calendar.startOfDay(for: $0.start)).inserted }
    }

    /// The answer, and the holidays it names. Nil when no calendar here has any, so that it isn't said there are none.
    public static func answer(_ question: HolidayQuestion, holidays: [FamilyEvent], now: Date, calendar: Calendar) -> (words: String, events: [FamilyEvent])? {
        let today = calendar.startOfDay(for: now)
        let ahead = holidays.filter { calendar.startOfDay(for: $0.start) >= today }
        guard let first = ahead.first else { return nil }
        switch question {
        case .next:
            // On one, the one after it is what's wanted as well.
            guard calendar.isDate(first.start, inSameDayAs: now), ahead.count > 1 else {
                return ("The next bank holiday is \(when(first.start, now, calendar)): \(first.title).", [first])
            }
            return ("Today is a bank holiday: \(first.title). The next is \(when(ahead[1].start, now, calendar)): \(ahead[1].title).", [first, ahead[1]])
        case .within(let days):
            let found = ahead.filter { $0.start >= days.start && $0.start < days.end }
            let isOneDay = calendar.date(byAdding: .day, value: 1, to: days.start) == days.end
            if isOneDay {
                let day = DiaryAnswer.dayName(days.start, now: now, calendar: calendar)
                let named = day.prefix(1).uppercased() + day.dropFirst()
                guard let one = found.first else { return ("\(named) isn't a bank holiday in your calendars. The next is \(when(first.start, now, calendar)): \(first.title).", [first]) }
                return ("Yes, \(day) is a bank holiday: \(one.title).", [one])
            }
            guard !found.isEmpty else { return ("No bank holidays then in your calendars. The next is \(when(first.start, now, calendar)): \(first.title).", [first]) }
            let each = found.map { "\($0.title), \(when($0.start, now, calendar))" }
            return (found.count == 1 ? "One: \(each[0])." : "\(found.count): \(each.joined(separator: "; ")).", found)
        }
    }

    /// "tomorrow, Friday 1 January", or "on Monday 4 January": always with its weekday and its date.
    private static func when(_ date: Date, _ now: Date, _ calendar: Calendar) -> String {
        let isFar = calendar.component(.year, from: date) != calendar.component(.year, from: now)
        let full = ProposedDate.format(date, isFar && date.timeIntervalSince(now) > 60 * 24 * 60 * 60 ? "EEEE d MMMM yyyy" : "EEEE d MMMM", calendar)
        let name = DiaryAnswer.dayName(date, now: now, calendar: calendar)
        return name == "today" || name == "tomorrow" ? "\(name), \(full)" : "on \(full)"
    }
}
