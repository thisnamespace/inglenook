import Foundation

/// "What's on on Saturday?", "What's on this week for Ella?", "What's left to do today?" and then "And
/// Sunday?", read and answered by plain code from the family's own calendars and reminders, so the
/// commonest questions need no AI and no wait (Michael, 27 Dec 2026). It takes a question only when it
/// understands every word of it. Anything else goes on to the brain as before.
public struct DiaryQuestion: Hashable, Sendable {
    public enum About: Hashable, Sendable { case events, toDo }

    public enum Part: Hashable, Sendable {
        case morning, afternoon, evening

        /// The hours it covers. An evening runs to midnight.
        var hours: Range<Int> {
            switch self {
            case .morning: 0..<12
            case .afternoon: 12..<17
            case .evening: 17..<24
            }
        }
    }

    public var about: About
    /// The days, from the start of the first to the start of the day after the last.
    public var days: DateInterval
    public var part: Part?
    /// Whose, in the family's own spelling. Nil for everyone.
    public var person: String?

    public init(about: About, days: DateInterval, part: Part? = nil, person: String? = nil) {
        self.about = about
        self.days = days
        self.part = part
        self.person = person
    }

    // MARK: Reading

    private static let eventOpenings = [
        "what is on", "what is happening", "what is planned", "what is going on", "what is coming up", "what is in", "what do we have",
        "what do i have", "what have we got", "what have i got", "what have we", "what are we doing", "what am i doing", "is there anything",
        "is anything", "anything", "do we have anything", "do i have anything", "have we got anything", "have i got anything",
        "what does our", "show me what is on", "tell me what is on"
    ]
    private static let toDoOpenings = [
        "what is left to do", "what is left", "what is there to do", "what do i need to do", "what do we need to do", "what have i got to do",
        "what have we got to do", "what do i have to do", "what do we have to do", "what needs doing", "what is on my to do list",
        "what is on the to do list", "what is on our to do list", "what are my to dos", "what is overdue"
    ]
    private static let followOns = ["and", "what about", "how about", "and what about", "and then"]

    /// Words that may sit round the days and the person without changing what is asked.
    private static let small: Set<String> = [
        "on", "in", "for", "the", "our", "my", "at", "of", "calendar", "calendars", "diary", "got", "have", "happening", "planned",
        "going", "coming", "up", "else", "please", "a", "all", "everyone", "everybody", "us", "we", "me", "i", "do", "to", "be"
    ]
    private static let dayWords: Set<String> = [
        "today", "tomorrow", "tonight", "weekend", "week", "month", "this", "next", "day", "after", "coming",
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "may", "june", "july", "august", "september", "october", "november", "december",
        "jan", "feb", "mar", "apr", "jun", "jul", "aug", "sep", "sept", "oct", "nov", "dec"
    ]
    private static let parts: [String: Part] = ["morning": .morning, "afternoon": .afternoon, "evening": .evening, "tonight": .evening]

    /// - Parameters:
    ///   - before: what the last answer was about, so "And Sunday?" and "And Ella?" follow on.
    ///   - people: the family's names, and what else each is called.
    public static func read(_ text: String, after before: DiaryQuestion? = nil, people: [String: [String]], now: Date,
                            calendar: Calendar) -> DiaryQuestion? {
        // Long questions ask for more than a list, and so does a line with two of them.
        guard text.count <= 120, text.filter({ $0 == "?" }).count <= 1 else { return nil }
        var line = " " + words(in: text).joined(separator: " ") + " "
        var person: String?
        for (name, called) in people.sorted(by: { $0.key < $1.key }) {
            for form in ([name] + called).sorted(by: { $0.count > $1.count }) {
                let spoken = " " + words(in: form).joined(separator: " ") + " "
                guard spoken.count > 2, line.contains(spoken) else { continue }
                // Two people in one question is one for the brain.
                guard person == nil || person == name else { return nil }
                person = name
                line = line.replacingOccurrences(of: spoken, with: " @ ")
            }
        }
        line = line.trimmingCharacters(in: .whitespaces)

        var about: About?
        var rest = ""
        func opens(_ openings: [String]) -> Bool {
            guard let match = openings.filter({ line == $0 || line.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return false }
            rest = String(line.dropFirst(match.count))
            return true
        }
        let overdueOnly = line == "what is overdue"
        if opens(toDoOpenings) {
            about = .toDo
        } else if opens(["what is @ doing", "what does @ have", "what has @ got", "what is @ got", "what has @", "does @ have anything", "has @ got anything", "is @ doing anything"])
                    || opens(eventOpenings) {
            about = .events
        } else if let before, opens(followOns) {
            about = before.about
        }
        guard let about else { return nil }

        let left = rest.split(separator: " ").map(String.init)
        guard left.allSatisfy({ $0 == "@" || small.contains($0) || dayWords.contains($0) || parts[$0] != nil || isDayNumber($0) }) else { return nil }
        let named = AskDates.ranges(in: rest, now: now, calendar: calendar)
        let saysADay = left.contains { dayWords.subtracting(["this", "next", "day", "after", "coming"]).contains($0) || isDayNumber($0) }
        // A day it can't place, or two of them.
        guard saysADay ? named.count == 1 : named.isEmpty else { return nil }
        let part = left.compactMap { parts[$0] }.first
        let follows = before != nil && (line.hasPrefix("and") || line.hasPrefix("what about") || line.hasPrefix("how about"))
        // "And?" says nothing new, and neither does "what about the".
        if follows, !saysADay, person == nil, part == nil { return nil }

        let start = calendar.startOfDay(for: now)
        let today = DateInterval(start: start, end: calendar.date(byAdding: .day, value: 1, to: start) ?? start)
        let days = named.first ?? (follows ? before?.days : nil) ?? today
        // What was on is for the brain: this says what is to come.
        guard days.end > now, !overdueOnly || about == .toDo else { return nil }
        return DiaryQuestion(about: about, days: days, part: part ?? (follows && !saysADay ? before?.part : nil),
                             person: person ?? (follows ? before?.person : nil))
    }

    private static func isDayNumber(_ word: String) -> Bool {
        let digits = word.prefix(while: \.isNumber)
        guard let day = Int(digits), (1...31).contains(day) else { return false }
        return ["", "st", "nd", "rd", "th"].contains(String(word.dropFirst(digits.count)))
    }

    /// Lower case, "what's" as "what is", and no punctuation.
    private static func words(in text: String) -> [String] {
        text.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: "what's", with: "what is").replacingOccurrences(of: "whats ", with: "what is ")
            .replacingOccurrences(of: "'s", with: "").replacingOccurrences(of: "to-do", with: "to do")
            .replacingOccurrences(of: "todo", with: "to do")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}

/// The words for an answer to `DiaryQuestion`.
public enum DiaryAnswer {
    /// The most named one by one. Past that it says how many more.
    static let most = 12

    /// The events to answer from: in the days and hours asked about, that person's, still to come, and
    /// happening. In the order they start.
    public static func events(_ question: DiaryQuestion, in events: [FamilyEvent], now: Date, calendar: Calendar) -> [FamilyEvent] {
        events.filter { event in
            guard event.takesTime, event.start < question.days.end, event.end > question.days.start || event.start >= question.days.start,
                  event.end > now || event.start >= now else { return false }
            if let person = question.person, !event.people.contains(person) { return false }
            guard let part = question.part, !event.isAllDay else { return true }
            return part.hours.contains(calendar.component(.hour, from: max(event.start, question.days.start)))
        }
        .sorted { ($0.start, $0.isAllDay ? 0 : 1, $0.title) < ($1.start, $1.isAllDay ? 0 : 1, $1.title) }
    }

    /// - Parameter hidden: how many were left out because they are Only me and this is said aloud.
    public static func words(_ question: DiaryQuestion, events: [FamilyEvent], hidden: Int = 0, now: Date, calendar: Calendar) -> String {
        let when = when(question, now: now, calendar: calendar)
        let whose = question.person.map { " for \($0)" } ?? ""
        let private_ = hidden == 0 ? "" : hidden == 1 ? " One more is only yours, so it's on the screen." : " \(hidden) more are only yours, so they're on the screen."
        guard !events.isEmpty else { return (hidden > 0 ? "" : "Nothing\(whose) \(when).") + private_.trimmingCharacters(in: hidden > 0 ? .whitespaces : []) }
        let shown = Array(events.prefix(most))
        let count = events.count == 1 ? "One thing" : "\(events.count) things"
        var lines: [String] = []
        if calendar.date(byAdding: .day, value: 1, to: question.days.start) ?? question.days.end >= question.days.end {
            lines.append("\(count)\(whose) \(when): " + list(shown.map { phrase($0, question: question, day: question.days.start, calendar: calendar) }) + ".")
        } else {
            lines.append("\(count)\(whose) \(when).")
            let byDay = Dictionary(grouping: shown) { calendar.startOfDay(for: max($0.start, question.days.start, calendar.startOfDay(for: now))) }
            for (day, theirs) in byDay.sorted(by: { $0.key < $1.key }) {
                lines.append(capitalised(dayName(day, now: now, calendar: calendar)) + ": "
                    + list(theirs.map { phrase($0, question: question, day: day, calendar: calendar) }) + ".")
            }
        }
        if events.count > most { lines.append("And \(events.count - most) more, in the calendar.") }
        for clash in ClashDetector.clashes(in: events).prefix(2) {
            lines.append("\(clash.person) is double booked: \(title(clash.first)) and \(title(clash.second)) overlap at \(Briefing.time(clash.second.start, calendar)).")
        }
        let separator = lines.count > 2 ? "\n" : " "
        return lines.joined(separator: separator) + private_
    }

    /// Reminders due by the end of the days asked about, the overdue ones first.
    public static func reminders(_ question: DiaryQuestion, in reminders: [FamilyReminder], calendar: Calendar) -> [FamilyReminder] {
        reminders.filter { reminder in
            guard !reminder.isDone, let due = reminder.due, due < question.days.end else { return false }
            return question.person == nil || reminder.person == question.person
        }
        .sorted { ($0.due ?? .distantPast, $0.title) < ($1.due ?? .distantPast, $1.title) }
    }

    public static func words(_ question: DiaryQuestion, reminders: [FamilyReminder], hidden: Int = 0, now: Date, calendar: Calendar) -> String {
        let when = when(question, now: now, calendar: calendar)
        let whose = question.person.map { " for \($0)" } ?? ""
        let more = hidden == 0 ? "" : " \(hidden) more \(hidden == 1 ? "is" : "are") only yours, so \(hidden == 1 ? "it's" : "they're") on the screen."
        let today = calendar.startOfDay(for: now)
        let late = reminders.filter { ($0.due ?? now) < today }, ahead = reminders.filter { ($0.due ?? now) >= today }
        var lines: [String] = []
        if !late.isEmpty { lines.append("\(late.count) overdue\(whose): " + list(late.prefix(most).map { title($0.title) }) + ".") }
        if ahead.isEmpty {
            lines.append(late.isEmpty ? "Nothing to do\(whose) \(when)." : "Nothing else\(whose) \(when).")
        } else {
            lines.append("\(ahead.count) to do\(whose) \(when): " + list(ahead.prefix(most).map { title($0.title) }) + ".")
        }
        return lines.joined(separator: " ") + more
    }

    // MARK: Pieces

    /// "Vet at 10:00 for Ella", "School fair all day".
    private static func phrase(_ event: FamilyEvent, question: DiaryQuestion, day: Date, calendar: Calendar) -> String {
        var words = title(event)
        if event.isAllDay {
            words += " all day"
        } else if event.start < day {
            words += " until " + Briefing.time(event.end, calendar)
        } else {
            words += " at " + Briefing.time(event.start, calendar)
        }
        if question.person == nil, !event.people.isEmpty { words += " for " + list(event.people) }
        return words
    }

    private static func title(_ event: FamilyEvent) -> String { title(event.title) }

    /// One line, with no full stop of its own to end the sentence early.
    private static func title(_ text: String) -> String {
        let line = text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        return line.isEmpty ? "Something with no title" : line
    }

    /// "today", "tomorrow evening", "on Saturday", "this week", "from Monday 4 January to Sunday 10 January".
    private static func when(_ question: DiaryQuestion, now: Date, calendar: Calendar) -> String {
        let part: String = switch question.part {
        case .morning: " morning"
        case .afternoon: " afternoon"
        case .evening: " evening"
        case nil: ""
        }
        let start = question.days.start, last = question.days.end.addingTimeInterval(-1)
        let today = calendar.startOfDay(for: now)
        if calendar.isDate(last, inSameDayAs: start) {
            if calendar.isDate(start, inSameDayAs: today) { return part.isEmpty ? "today" : "this" + part }
            let name = dayName(start, now: now, calendar: calendar)
            return (name == "tomorrow" ? name : "on " + name) + part
        }
        if let week = calendar.dateInterval(of: .weekOfYear, for: now), week.start == start, week.end == question.days.end { return "this week" }
        let length = calendar.dateComponents([.day], from: start, to: question.days.end).day ?? 0
        if length == 2, calendar.component(.weekday, from: start) == 7 {
            return (calendar.dateComponents([.day], from: today, to: start).day ?? 9) < 7 ? "this weekend" : "on the weekend of \(dayName(start, now: now, calendar: calendar))"
        }
        return "from \(dayName(max(start, today), now: now, calendar: calendar)) to \(dayName(last, now: now, calendar: calendar))"
    }

    /// "today", "tomorrow", "Saturday" within the week, then "Saturday 9 January".
    static func dayName(_ date: Date, now: Date, calendar: Calendar) -> String {
        let away = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? 0
        if away == 0 { return "today" }
        if away == 1 { return "tomorrow" }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = (0..<7).contains(away) ? "EEEE"
            : calendar.component(.year, from: date) == calendar.component(.year, from: now) ? "EEEE d MMMM" : "EEEE d MMMM yyyy"
        return formatter.string(from: date)
    }

    private static func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }

    /// "a", "a and b", "a, b and c".
    private static func list(_ items: [String]) -> String {
        guard let last = items.last else { return "" }
        return items.count == 1 ? last : items.dropLast().joined(separator: ", ") + " and " + last
    }
}
