import Foundation

/// An event or reminder found in something you captured. Held in memory until you add or skip it,
/// and in the vault across a lock (`KeptCapture`, rule 6).
public struct CaptureDraft: Codable, Sendable, Equatable, Identifiable {
    /// Shopping goes on Inglenook's own list, and never has a date.
    public enum Kind: String, Codable, Sendable { case event, reminder, shopping }

    public var kind: Kind
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// A family member's name, when the line says "for Ella" and Ella is in People.
    public var person: String?
    /// The line it came from, shown under the draft so you can check it.
    public var line: String
    /// A link found with it. Never fetched: it goes in the event's notes.
    public var link: String?
    /// The text named a weekday the date doesn't fall on, such as "Friday 9 January" in 2027.
    /// The date wins; the sheet points it out.
    public var weekdayDiffers = false
    /// The brain that read it, such as "Claude (Anthropic)". Nil when plain code read it.
    public var readBy: String?
    /// Who the email it was read from is from (`SavedEmail`). Nil for anything else, and never kept.
    public var sentBy: String?
    /// What the words around it ask for: what to wear, bring, pay or sign, when to be there and where. Nil on a
    /// draft kept by an older version, and when they ask for nothing.
    public var details: DayDetails?
    /// Siri or a Shortcut gave each field (`SavedDetails`), so it can be an event or a reminder. Nil for anything else.
    public var handedOver: Bool?
    /// Nothing says when: a thing to do, or shopping. `start` and `end` then mean nothing (`CaptureDraft.noDate`).
    public var undated: Bool?
    /// Why it isn't ticked to start with, where the words themselves say (`CaptureTicks`).
    public var doubt: Doubt?

    public var id: String { "\(kind.rawValue)|\(title.lowercased())|\(start.timeIntervalSince1970)" }

    public init(kind: Kind, title: String, start: Date, end: Date, isAllDay: Bool, person: String? = nil, line: String,
                link: String? = nil, weekdayDiffers: Bool = false, readBy: String? = nil, details: DayDetails? = nil) {
        self.kind = kind
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.person = person
        self.line = line
        self.link = link
        self.weekdayDiffers = weekdayDiffers
        self.readBy = readBy
        self.details = details
    }

    /// The event form's draft, for Add: the form opens filled in, and nothing is added until Save.
    public var eventDraft: EventDraft {
        EventDraft(title: title, start: start, end: isAllDay ? end : max(end, start.addingTimeInterval(60)),
                   isAllDay: isAllDay, person: person, location: "", notes: link ?? "")
    }

    /// What Inglenook is asked to do if you tap Add. It still passes `ActionValidator` as `.capture`.
    public var action: ProposedAction {
        let iso = ISO8601DateFormatter()
        var arguments = ["title": title]
        switch kind {
        case .event:
            arguments["start"] = iso.string(from: start)
            arguments["end"] = iso.string(from: end)
            if let person { arguments["person"] = person }
            if let link { arguments["notes"] = link }
        case .reminder:
            if isDated { arguments["due"] = iso.string(from: start) }
        case .shopping:
            return ProposedAction(tool: MealProposal.shopTool, arguments: ["text": title])
        }
        if isAllDay, isDated { arguments["allDay"] = "true" }
        return ProposedAction(tool: kind == .event ? "calendar.create" : "reminders.create", arguments: arguments)
    }
}

/// A date the platform's detector found in a line, passed in by the app. `NSDataDetector` isn't
/// available on Linux, so the reader takes its matches rather than calling it.
public struct DetectedDate: Sendable, Equatable {
    public var text: String
    public var date: Date
    public var duration: TimeInterval?

    public init(text: String, date: Date, duration: TimeInterval? = nil) {
        self.text = text
        self.date = date
        self.duration = duration
    }
}

/// Turns captured text, such as a school letter read from a photo, into dated drafts. Plain code
/// with no brain (rule 12). It reads British dates itself ("Friday 9 January", "9/1/2027" as
/// 9 January) and falls back on the app's date detector for the rest ("tomorrow").
public enum CaptureReader {
    /// The most drafts one capture gives.
    public static let maxDrafts = 20
    /// The most text read from one capture. Anything after it is ignored.
    public static let maxCharacters = 20_000
    /// Words that make a dated line a reminder rather than an event. "by" counts only just before the date.
    public static let reminderWords = ["bring", "return", "deadline"]

    /// - Parameter readCodes: the person tapped Read it anyway, so a line with a code is read too.
    public static func read(_ text: String, people: [String] = [], now: Date, calendar: Calendar,
                            detect: (String) -> [DetectedDate] = { _ in [] }, readCodes: Bool = false) -> [CaptureDraft] {
        // Shared chats, screenshots' text and pastes: a line with a security code isn't read.
        let cut = String(text.prefix(maxCharacters))
        guard let text = readCodes ? cut : SecurityCodes.kept(cut) else { return [] }
        let allLinks = links(in: text)
        let onlyLink = allLinks.count == 1 ? allLinks.first : nil
        var drafts: [CaptureDraft] = []
        var seen: Set<String> = []
        var previous: String?

        for line in lines(in: text) {
            defer { previous = line }
            guard var draft = draft(from: line, previous: previous, people: people, now: now,
                                    calendar: calendar, detect: detect) else { continue }
            if draft.link == nil, draft.kind == .event { draft.link = onlyLink }
            guard seen.insert(draft.id).inserted else { continue }
            drafts.append(draft)
            if drafts.count == maxDrafts { break }
        }
        return DayDetailsReader.adding(to: drafts, from: text, calendar: calendar)
    }

    /// Lines, with each sentence on its own line, so a pasted paragraph gives one draft per date.
    public static func lines(in text: String) -> [String] {
        text.split(whereSeparator: \.isNewline).flatMap { line -> [String] in
            let line = String(line)
            var parts: [String] = []
            var rest = line[...]
            // A full stop, question or exclamation mark, a space, then a capital letter.
            while let range = rest.range(of: "[.!?]\\s+(?=[A-Z])", options: .regularExpression) {
                parts.append(String(rest[..<range.lowerBound]) + String(rest[range].prefix(1)))
                rest = rest[range.upperBound...]
            }
            parts.append(String(rest))
            return parts
        }
        .map { $0.trimmingCharacters(in: .whitespaces) }
        .filter { !$0.isEmpty }
    }

    public static func links(in text: String) -> [String] {
        let pattern = "https?://[^\\s<>\"]+"
        var found: [String] = []
        var rest = text[...]
        while let range = rest.range(of: pattern, options: [.regularExpression, .caseInsensitive]) {
            let link = String(rest[range]).trimmingCharacters(in: CharacterSet(charactersIn: ".,;:)]!?'"))
            if !found.contains(link) { found.append(link) }
            rest = rest[range.upperBound...]
        }
        return found
    }

    // MARK: One line

    static func draft(from line: String, previous: String?, people: [String], now: Date, calendar: Calendar,
                      detect: (String) -> [DetectedDate]) -> CaptureDraft? {
        let link = links(in: line).first
        var text = line
        for found in links(in: line) { text = text.replacingOccurrences(of: found, with: " ") }

        // Several days, "Mon 3 to Fri 7 March": one all-day event over them, or a reminder due by the last.
        if let span = findDayRange(in: text, now: now, calendar: calendar) {
            let before = String(text[..<span.range.lowerBound])
            var rest = text
            rest.replaceSubrange(span.range, with: " ")
            // A time with a span of days doesn't make it one long timed event: it stays all day.
            if let time = findTime(in: rest) { rest.replaceSubrange(time.range, with: " ") }
            var draft = make(rest: rest, before: before, line: line, previous: previous, link: link,
                             start: span.first, duration: nil, timeText: nil, people: people, now: now, calendar: calendar,
                             lastDay: span.last)
            draft?.weekdayDiffers = span.weekdayDiffers
            return draft
        }

        // The date: British forms first, then the detector, but never a bare time ("doors open at 3pm").
        let day: Date
        let dayRange: Range<String.Index>
        var weekdayDiffers = false
        if let match = findDay(in: text, now: now, calendar: calendar) {
            day = match.date
            dayRange = match.range
            weekdayDiffers = match.weekdayDiffers
        } else if let match = detect(text).first(where: { !isTimeOnly($0.text) }),
                  let range = text.range(of: match.text) {
            day = calendar.startOfDay(for: match.date)
            dayRange = range
            if QuickEntry.mentionsTime(match.text) {
                // The detector already worked out the time; keep it.
                var rest = text
                rest.replaceSubrange(range, with: " ")
                let before = String(text[..<range.lowerBound])
                return make(rest: rest, before: before, line: line, previous: previous, link: link,
                            start: match.date, duration: match.duration, timeText: match.text,
                            people: people, now: now, calendar: calendar)
            }
        } else {
            return nil
        }

        let before = String(text[..<dayRange.lowerBound])
        var rest = text
        rest.replaceSubrange(dayRange, with: " ")

        // "Please arrive by 9.45 for a 10am start" starts at 10: the time to be there is read on its own.
        rest = ArriveBy.without(rest)
        var start = day
        var duration: TimeInterval?
        var timeText: String?
        if let time = findTime(in: rest) {
            start = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: day) ?? day
            if let endTime = time.end,
               let end = calendar.date(bySettingHour: endTime.hour, minute: endTime.minute, second: 0, of: day), end > start {
                duration = end.timeIntervalSince(start)
            }
            timeText = String(rest[time.range])
            rest.replaceSubrange(time.range, with: " ")
        }
        var draft = make(rest: rest, before: before, line: line, previous: previous, link: link,
                         start: start, duration: duration, timeText: timeText, people: people, now: now, calendar: calendar)
        draft?.weekdayDiffers = weekdayDiffers
        return draft
    }

    /// - Parameter lastDay: the last of several days, for a span such as "3 to 7 March".
    private static func make(rest: String, before: String, line: String, previous: String?, link: String?,
                             start: Date, duration: TimeInterval?, timeText: String?,
                             people: [String], now: Date, calendar: Calendar, lastDay: Date? = nil) -> CaptureDraft? {
        let lower = line.lowercased()
        let isReminder = reminderWords.contains { lower.range(of: "\\b\($0)\\b", options: .regularExpression) != nil }
            || before.range(of: "\\bby\\s*$", options: [.regularExpression, .caseInsensitive]) != nil

        // The title is the first clause with words in it once the date and time are gone:
        // "Year 4 trip to the Science Museum, Thursday 15 January, coaches leave 08:45".
        let clauses = rest.components(separatedBy: CharacterSet(charactersIn: ",;:|()\u{2013}\u{2014}"))
            .flatMap { $0.components(separatedBy: " - ") }
        var phrase = clauses.first { hasWords(QuickEntry.tidy($0)) }
        if phrase == nil, let previous, findDay(in: previous, now: now, calendar: calendar) == nil,
           hasWords(QuickEntry.tidy(previous)) {
            // A date on a line of its own takes the line above as its title.
            phrase = previous
        }
        guard let phrase else { return nil }

        // QuickEntry makes the title and finds "for Ella". The time text decides all day or not.
        let entry = QuickEntry.draft(from: phrase, dateText: timeText, start: start, duration: duration,
                                     people: people, now: now, calendar: calendar)
        guard hasWords(entry.title) else { return nil }
        let allDay = timeText == nil
        var begin = allDay ? calendar.startOfDay(for: start) : start
        var end = allDay ? begin : begin.addingTimeInterval((duration ?? 0) > 0 ? duration! : 3600)
        if let lastDay {
            if isReminder {
                // "Return forms 3 to 7 March": due by the last day.
                begin = calendar.startOfDay(for: lastDay)
                end = begin
            } else {
                // An all-day event's end is the start of its last day, as Calendar keeps it.
                end = max(calendar.startOfDay(for: lastDay), begin)
            }
        }
        return CaptureDraft(kind: isReminder ? .reminder : .event, title: entry.title, start: begin, end: end,
                            isAllDay: allDay, person: entry.person, line: line, link: link)
    }

    private static func hasWords(_ text: String) -> Bool {
        text.rangeOfCharacter(from: .letters) != nil
    }

    static func isTimeOnly(_ text: String) -> Bool {
        var rest = text.lowercased()
        for pattern in ["\\b\\d{1,2}([:.]\\d{2})?\\s*(am|pm)\\b", "\\b\\d{1,2}:\\d{2}\\b", "\\b(noon|midday|midnight)\\b",
                        "o['\u{2019}]clock", "\\b(at|from|to|until|till)\\b", "\\d+", "[-\u{2013}]"] {
            rest = rest.replacingOccurrences(of: pattern, with: " ", options: .regularExpression)
        }
        return !hasWords(rest)
    }

    // MARK: Days

    struct DayMatch {
        var date: Date
        var range: Range<String.Index>
        var weekdayDiffers = false
    }

    static let months = ["january", "february", "march", "april", "may", "june", "july", "august",
                         "september", "october", "november", "december"]
    static let monthPattern = "(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"
    static let weekdayPattern = "(mon(?:day)?|tue(?:s(?:day)?)?|wed(?:nesday)?|thu(?:r(?:s(?:day)?)?)?|fri(?:day)?|sat(?:urday)?|sun(?:day)?)"

    /// Finds a day in British forms: "Friday 9 January", "Thu 15th Jan 2027", "9 January",
    /// "January 9", "9/1/2027" (day first), "tomorrow", "Friday". With no year, the next such day
    /// from today. A weekday that doesn't fit is flagged, not used to pick a later year.
    static func findDay(in text: String, now: Date, calendar: Calendar) -> DayMatch? {
        let weekday = weekdayPattern + ",?\\s+"
        let dayFirst = "\\b(?:\(weekday))?(?:the\\s+)?(\\d{1,2})(?:st|nd|rd|th)?(?:\\s+of)?\\s+\(monthPattern)\\b\\.?(?:,?\\s+(\\d{4}))?"
        let monthFirst = "\\b(?:\(weekday))?\(monthPattern)\\.?\\s+(\\d{1,2})(?:st|nd|rd|th)?\\b(?:,?\\s+(\\d{4}))?"
        let numeric = "\\b(?:\(weekday))?(\\d{1,2})[/.](\\d{1,2})[/.](\\d{4}|\\d{2})\\b"

        // "Year 2 may bring a toy" is not 2 May: a month in lower case must not be "may".
        if let m = match(dayFirst, in: text), m.string(3) != "may",
           let found = resolve(day: m.int(2), month: monthNumber(m.string(3)), year: m.int(4),
                               weekday: m.string(1), now: now, calendar: calendar) {
            return DayMatch(date: found.date, range: m.range, weekdayDiffers: found.weekdayDiffers)
        }
        if let m = match(monthFirst, in: text), m.string(2) != "may",
           let found = resolve(day: m.int(3), month: monthNumber(m.string(2)), year: m.int(4),
                               weekday: m.string(1), now: now, calendar: calendar) {
            return DayMatch(date: found.date, range: m.range, weekdayDiffers: found.weekdayDiffers)
        }
        if let m = match(numeric, in: text), var year = m.int(4) {
            if year < 100 { year += 2000 }
            if let found = resolve(day: m.int(2), month: m.int(3), year: year, weekday: m.string(1), now: now, calendar: calendar) {
                return DayMatch(date: found.date, range: m.range, weekdayDiffers: found.weekdayDiffers)
            }
        }
        if let m = match("\\b(today|tomorrow)\\b", in: text) {
            let today = calendar.startOfDay(for: now)
            let offset = m.string(1)?.lowercased() == "tomorrow" ? 1 : 0
            if let date = calendar.date(byAdding: .day, value: offset, to: today) {
                return DayMatch(date: date, range: m.range)
            }
        }
        // Full names only on their own, so "sat" and "sun" stay words.
        let fullDay = "(monday|tuesday|wednesday|thursday|friday|saturday|sunday)"
        if let m = match("\\b(?:(next|this)\\s+)?\(fullDay)\\b", in: text),
           let target = weekdayNumber(m.string(2)) {
            let today = calendar.startOfDay(for: now)
            let current = calendar.component(.weekday, from: today)
            var ahead = (target - current + 7) % 7
            if m.string(1)?.lowercased() == "next" && ahead == 0 { ahead = 7 }
            if let date = calendar.date(byAdding: .day, value: ahead, to: today) {
                return DayMatch(date: date, range: m.range)
            }
        }
        return nil
    }

    struct DaySpan {
        var first: Date
        var last: Date
        var range: Range<String.Index>
        var weekdayDiffers = false
    }

    /// The longest span of days read as one: a term is a set of dates, not one event.
    static let maxSpanDays = 62

    /// Several days written as one: "Mon 3 to Fri 7 March", "3-7 March 2027", "28 February to
    /// 3 March", "Monday 3 March until Friday 7 March", "3/3 to 7/3/2027". Nil for a single day.
    static func findDayRange(in text: String, now: Date, calendar: Calendar) -> DaySpan? {
        let weekday = "(?:" + weekdayPattern + ",?\\s+)?"
        let separator = "\\s*(?:-|\u{2013}|\u{2014}|to|until|till|through)\\s*"
        let ordinal = "(?:st|nd|rd|th)?"
        let words = "(?<![\\d.:/£])\\b\(weekday)(?:the\\s+)?(\\d{1,2})\(ordinal)(?:\\s+(?:of\\s+)?\(monthPattern)\\b\\.?)?(?:,?\\s+(\\d{4}))?"
            + separator + "\(weekday)(?:the\\s+)?(\\d{1,2})\(ordinal)(?:\\s+of)?\\s+\(monthPattern)\\b\\.?(?:,?\\s+(\\d{4}))?"
        // Groups: 1 first weekday, 2 first day, 3 first month, 4 first year, 5 last weekday, 6 last day,
        // 7 last month, 8 last year.
        if let m = match(words, in: text), m.string(7) != "may", m.string(3) != "may",
           let span = span(firstDay: m.int(2), firstMonth: monthNumber(m.string(3)), firstYear: m.int(4), firstWeekday: m.string(1),
                           lastDay: m.int(6), lastMonth: monthNumber(m.string(7)), lastYear: m.int(8), lastWeekday: m.string(5),
                           range: m.range, now: now, calendar: calendar) {
            return span
        }
        let numeric = "(?<![\\d.:/£])\\b\(weekday)(\\d{1,2})[/.](\\d{1,2})(?:[/.](\\d{4}|\\d{2}))?"
            + separator + "\(weekday)(\\d{1,2})[/.](\\d{1,2})[/.](\\d{4}|\\d{2})\\b"
        if let m = match(numeric, in: text),
           let span = span(firstDay: m.int(2), firstMonth: m.int(3), firstYear: m.int(4).map { $0 < 100 ? $0 + 2000 : $0 },
                           firstWeekday: m.string(1), lastDay: m.int(6), lastMonth: m.int(7),
                           lastYear: m.int(8).map { $0 < 100 ? $0 + 2000 : $0 }, lastWeekday: m.string(5),
                           range: m.range, now: now, calendar: calendar) {
            return span
        }
        return nil
    }

    private static func span(firstDay: Int?, firstMonth: Int?, firstYear: Int?, firstWeekday: String?,
                             lastDay: Int?, lastMonth: Int?, lastYear: Int?, lastWeekday: String?,
                             range: Range<String.Index>, now: Date, calendar: Calendar) -> DaySpan? {
        guard let firstDay, let lastDay, let lastMonth,
              let last = resolve(day: lastDay, month: lastMonth, year: lastYear, weekday: lastWeekday, now: now, calendar: calendar)
        else { return nil }
        let lastYearFound = calendar.component(.year, from: last.date)
        // "3 to 7 March": the same month. "28 to 3 March": the month before.
        var month = firstMonth ?? (firstDay <= lastDay ? lastMonth : lastMonth - 1)
        var year = firstYear ?? lastYearFound
        if month < 1 {
            month = 12
            if firstYear == nil { year -= 1 }
        }
        guard var first = resolve(day: firstDay, month: month, year: year, weekday: firstWeekday, now: now, calendar: calendar)
        else { return nil }
        // "28 December to 3 January": the first day is in the year before.
        if first.date > last.date, firstYear == nil,
           let earlier = resolve(day: firstDay, month: month, year: year - 1, weekday: firstWeekday, now: now, calendar: calendar) {
            first = earlier
        }
        guard first.date < last.date,
              let days = calendar.dateComponents([.day], from: first.date, to: last.date).day, days <= maxSpanDays
        else { return nil }
        return DaySpan(first: first.date, last: last.date, range: range,
                       weekdayDiffers: first.weekdayDiffers || last.weekdayDiffers)
    }

    private static func resolve(day: Int?, month: Int?, year: Int?, weekday: String?,
                                now: Date, calendar: Calendar) -> (date: Date, weekdayDiffers: Bool)? {
        guard let day, let month, (1...12).contains(month), (1...31).contains(day) else { return nil }
        func make(_ year: Int) -> Date? {
            let date = calendar.date(from: DateComponents(year: year, month: month, day: day))
            // Rejects 31 June and 30 February, which `date(from:)` would roll over.
            guard let date, calendar.component(.day, from: date) == day else { return nil }
            return date
        }
        let date: Date?
        if let year {
            date = make(year)
        } else {
            // The next one from today. Four years ahead covers 29 February.
            let today = calendar.startOfDay(for: now)
            let thisYear = calendar.component(.year, from: now)
            date = (thisYear...thisYear + 4).lazy.compactMap(make).first { $0 >= today }
        }
        guard let date else { return nil }
        let differs = weekdayNumber(weekday).map { $0 != calendar.component(.weekday, from: date) } ?? false
        return (date, differs)
    }

    private static func monthNumber(_ text: String?) -> Int? {
        guard let text = text?.lowercased(), text.count >= 3 else { return nil }
        return months.firstIndex { $0.hasPrefix(String(text.prefix(3))) }.map { $0 + 1 }
    }

    /// Sunday is 1, as in `Calendar`.
    private static func weekdayNumber(_ text: String?) -> Int? {
        guard let text = text?.lowercased(), text.count >= 2 else { return nil }
        let names = ["sun", "mon", "tue", "wed", "thu", "fri", "sat"]
        return names.firstIndex { text.hasPrefix($0) }.map { $0 + 1 }
    }

    // MARK: Times

    struct TimeMatch {
        var hour: Int
        var minute: Int
        var end: (hour: Int, minute: Int)?
        var range: Range<String.Index>
    }

    /// Not a price: "£3.30", "3.30p", "12.50 each". Put before and after a time's pattern.
    static let notMoneyBefore = "(?<![£$€\\d.,])"
    static let notMoneyAfter = "(?!\\s*(?:p\\b|pence\\b|pounds?\\b|each\\b|per\\b|a (?:week|day|month|term|head)\\b))"

    /// "08:45", "8.45am", "3pm", "noon", and a range such as "3.30 to 5pm" or "18:00-20:00". A time
    /// with no am or pm from 1 to 6 o'clock is in the afternoon ("3.30" is 15:30), as a school day
    /// runs; 7 is in the evening unless the words on the line say morning (`afternoon`); one written
    /// with a leading nought ("07:30") or from 8 to 12 stays as it is. A price is never a time.
    static func findTime(in text: String) -> TimeMatch? {
        let morning = soundsLikeMorning(text)
        let one = "(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)?"
        let range = "\\b\(notMoneyBefore)\(one)\\s*(?:-|\u{2013}|to|until|till)\\s*\(one)(?![\\w:.]\\d)\(notMoneyAfter)"
        if let m = match(range, in: text),
           var first = clock(m.int(1), m.int(2), m.string(3)), var second = clock(m.int(4), m.int(5), m.string(6)),
           m.string(2) != nil || m.string(3) != nil || m.string(5) != nil || m.string(6) != nil {
            if m.string(3) == nil, m.string(6) == nil {
                // "3.30 to 5": both in the afternoon, as a time on its own would be.
                let asWritten = first
                first = afternoon(first, written: m.string(1), morning: morning)
                second = afternoon(second, written: m.string(4), morning: morning)
                // "7 to 8.30" in the evening: the end is in the evening too, not the next morning.
                if first.hour != asWritten.hour, second.hour < 12,
                   second.hour * 60 + second.minute <= first.hour * 60 + first.minute {
                    second.hour += 12
                }
            }
            // "3.30 to 5pm": the first takes the second's pm.
            if m.string(3) == nil, m.string(6)?.lowercased().hasPrefix("p") == true, first.hour < 12, first.hour + 12 <= second.hour {
                first.hour += 12
            }
            return TimeMatch(hour: first.hour, minute: first.minute, end: second, range: m.range)
        }
        if let m = match("\\b\(notMoneyBefore)(\\d{1,2})(?:[:.](\\d{2}))?\\s*(am|pm|a\\.m\\.|p\\.m\\.)(?!\\w)", in: text),
           let time = clock(m.int(1), m.int(2), m.string(3)) {
            return TimeMatch(hour: time.hour, minute: time.minute, end: nil, range: m.range)
        }
        if let m = match("\\b\(notMoneyBefore)(\\d{1,2})[:.](\\d{2})\\b(?![:.]\\d)\(notMoneyAfter)", in: text),
           let time = clock(m.int(1), m.int(2), nil) {
            let shown = afternoon(time, written: m.string(1), morning: morning)
            return TimeMatch(hour: shown.hour, minute: shown.minute, end: nil, range: m.range)
        }
        if let m = match("\\b(noon|midday)\\b", in: text) {
            return TimeMatch(hour: 12, minute: 0, end: nil, range: m.range)
        }
        return nil
    }

    /// A time with no am or pm from 1 to 6 o'clock is in the afternoon: "3.30" is 15:30. 7 and 7.30
    /// are in the evening, unless `morning` (the words nearby say breakfast, school, nursery, a
    /// train or a flight; answer 38), when they stay as they are. "07:30", written with a nought,
    /// stays in the morning.
    static func afternoon(_ time: (hour: Int, minute: Int), written: String?,
                          morning: Bool = false) -> (hour: Int, minute: Int) {
        guard (1...7).contains(time.hour), written?.hasPrefix("0") != true else { return time }
        if time.hour == 7 && morning { return time }
        return (time.hour + 12, time.minute)
    }

    /// Words that put 7 o'clock in the morning: breakfast, school, nursery, a club before school,
    /// a train or a flight.
    static let morningWords = "(?i)\\b(?:breakfasts?|schools?|nurser(?:y|ies)|trains?|flights?)\\b"

    /// True when the words around a time say morning: "Breakfast club 7.30", "Train at 7.15".
    static func soundsLikeMorning(_ text: String) -> Bool {
        text.range(of: morningWords, options: .regularExpression) != nil
    }

    private static func clock(_ hour: Int?, _ minute: Int?, _ suffix: String?) -> (hour: Int, minute: Int)? {
        guard var hour else { return nil }
        let minute = minute ?? 0
        guard minute < 60 else { return nil }
        if let suffix = suffix?.lowercased() {
            guard (1...12).contains(hour) else { return nil }
            if suffix.hasPrefix("p") && hour < 12 { hour += 12 }
            if suffix.hasPrefix("a") && hour == 12 { hour = 0 }
        }
        guard hour < 24 else { return nil }
        return (hour, minute)
    }

    // MARK: Matching

    struct Match {
        let text: String
        let result: NSTextCheckingResult
        var range: Range<String.Index> { Range(result.range, in: text)! }

        func string(_ group: Int) -> String? {
            guard group < result.numberOfRanges, let range = Range(result.range(at: group), in: text) else { return nil }
            return String(text[range])
        }

        func int(_ group: Int) -> Int? { string(group).flatMap { Int($0) } }
    }

    static func match(_ pattern: String, in text: String) -> Match? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]),
              let result = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) else { return nil }
        return Match(text: text, result: result)
    }
}
