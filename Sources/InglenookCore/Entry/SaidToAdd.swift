import Foundation

// "Add dentist Friday at 9" and "Remind me to ring Gran tomorrow at 6", read by plain code into the change they ask
// for. No brain is shown anything, so what comes out is made of the person's own words alone: an invitation or a bank
// holiday in the same week has no part in it (rule 4). It reads a sentence only when every word is understood.
// Anything else goes on to the brain, as it always did. What it reads is said back before anything is added.

public enum SaidToAdd {
    static let maxLength = 160

    /// The event or the reminder asked for, or nil when it isn't all understood.
    /// - Parameter people: the family's names, for "for Ella" and "in Ella's calendar".
    public static func read(_ said: String, people: [String], now: Date, calendar: Calendar) -> ProposedAction? {
        guard said.count <= maxLength, !said.contains(where: \.isNewline) else { return nil }
        var line = tidied(said)
        // "Can you add dentist Friday at 9?" asks for it. Any other question doesn't.
        if take(#"^(?:can|could|will|would) you (?:please )?"#, from: &line) != nil, line.hasSuffix("?") { line = tidied(String(line.dropLast())) }
        guard !line.contains("?") else { return nil }
        line = line.trimmingCharacters(in: ends)
        // "Add this to the calendar: dentist Friday at 9", as Siri's own words put it.
        if take(#"^(?:please )?(?:add|put) (?:this|that|it) (?:to|in|on) (?:the |my |our )?(?:family )?(?:calendar|diary) ?: "#, with: "put ", from: &line) != nil {
            line += " in the calendar"
        }
        if take(#"^(?:please )?(?:(?:add|set|create|make|put in)(?: me)? (?:a |another )?(?:new )?reminder (?:to|for|about) |remind me (?:to|about) )"#, from: &line) != nil {
            return reminder(line, now: now, calendar: calendar)
        }
        let opening = #"^(?:please )?(?:(add|schedule)|put|pop|stick|pencil(?: in)?)(?: in)? "#
        guard let verb = CaptureReader.match(opening, in: line) else { return nil }
        // "Put the bins out on Friday" is only for the calendar when it says so.
        let plainly = verb.string(1) != nil
        line.removeSubrange(verb.range)
        return event(line, plainly: plainly, people: people, now: now, calendar: calendar)
    }

    private static func event(_ text: String, plainly: Bool, people: [String], now: Date, calendar: Calendar) -> ProposedAction? {
        var line = text, person: String?, saysCalendar = false
        for name in people.sorted(by: { $0.count > $1.count }) where !name.isEmpty {
            let escaped = NSRegularExpression.escapedPattern(for: name)
            if take(#"\s(?:to|in|into|on) "# + escaped + #"'s (?:calendar|diary)\b"#, from: &line) != nil {
                person = name
                saysCalendar = true
                break
            }
        }
        if take(#"\s(?:to|in|into|on|onto) (?:the |my |our )?(?:family )?(?:calendar|diary)\b"#, from: &line) != nil { saysCalendar = true }
        guard plainly || saysCalendar else { return nil }
        for name in people.sorted(by: { $0.count > $1.count }) where person == nil && !name.isEmpty {
            if take(#"\sfor "# + NSRegularExpression.escapedPattern(for: name) + #"\b(?!')"#, from: &line) != nil { person = name }
        }
        _ = take(#"^(?:an? |another |the |my |our )?(?:new )?(?:event|appointment)(?: called| named)? "#, from: &line)
        guard let split = when(in: line, now: now, calendar: calendar), let day = split.day, let title = Self.title(split.title) else { return nil }
        // A day with no time could be a dinner or a chore as well, so it has to say it is for the calendar.
        guard split.time != nil || saysCalendar else { return nil }
        var arguments = ["title": title]
        if let time = split.time {
            guard let start = moment(day.date, time.hour, time.minute, isWeekday: day.isWeekday, now: now, calendar: calendar) else { return nil }
            arguments["start"] = stamp(start, calendar)
            if let end = time.end {
                guard let finish = calendar.date(bySettingHour: end.hour, minute: end.minute, second: 0, of: start), finish > start else { return nil }
                arguments["end"] = stamp(finish, calendar)
            } else {
                arguments["end"] = stamp(start.addingTimeInterval(3600), calendar)
            }
        } else {
            arguments["start"] = dayStamp(day.date, calendar)
        }
        if let person { arguments["person"] = person }
        return ProposedAction(tool: "calendar.create", arguments: arguments)
    }

    private static func reminder(_ text: String, now: Date, calendar: Calendar) -> ProposedAction? {
        // No day or time at all could be "when I get home", which only a brain can say it can't do.
        guard let split = when(in: text, now: now, calendar: calendar), split.day != nil || split.time != nil, let title = Self.title(split.title) else { return nil }
        guard split.time?.end == nil else { return nil }
        var arguments = ["title": title]
        if let time = split.time {
            let day = split.day ?? Day(date: calendar.startOfDay(for: now), isWeekday: false)
            guard let due = moment(day.date, time.hour, time.minute, isWeekday: day.isWeekday, now: now, calendar: calendar) else { return nil }
            arguments["due"] = stamp(due, calendar)
        } else if let day = split.day {
            arguments["due"] = dayStamp(day.date, calendar)
        }
        return ProposedAction(tool: "reminders.create", arguments: arguments)
    }

    // MARK: Putting it right

    /// "Make it ten", "No, Thursday" or "half past nine", said to an event or a reminder just read back: the same
    /// one with that put right. Nil for anything more, which goes on to the brain.
    public static func corrected(_ said: String, _ action: ProposedAction, now: Date, calendar: Calendar) -> ProposedAction? {
        let key = action.tool == "calendar.create" ? "start" : action.tool == "reminders.create" ? "due" : nil
        guard let key, said.count <= 80, !said.contains("?"), action.arguments[EventRepeat.argument]?.isEmpty ?? true,
              let was = ProposedDate.parse(action.arguments[key], timeZone: calendar.timeZone) else { return nil }
        var line = tidied(said).trimmingCharacters(in: ends)
        _ = take(#"^(?:no|nope|sorry|actually|oh|wait|please)\b[ ,.]*(?:(?:no|sorry|actually|wait|please)\b[ ,.]*)*"#, from: &line)
        _ = take(#"^(?:(?:can you |could you )?(?:make|change|move) (?:it|that) (?:to |for |at )?|i (?:meant|said) |it's |it is |it should be )"#, from: &line)
        if CaptureReader.match(#"^\d{1,2}(?:[:.]\d{2})?\b"#, in: numbered(line)) != nil { line = "at " + line }
        guard !line.isEmpty, let split = when(in: " " + numbered(line), now: now, calendar: calendar), split.title.isEmpty,
              split.day != nil || split.time != nil else { return nil }
        let hadTime = !ProposedDate.isDayOnly(action.arguments[key])
        var changed = action
        changed.id = UUID()
        let length = ProposedDate.parse(action.arguments["end"], timeZone: calendar.timeZone).map { $0.timeIntervalSince(was) } ?? 3600
        guard let time = split.time ?? (hadTime ? clock(of: was, calendar) : nil) else {
            // One with no time, on another day. Several days of it can't be moved by one.
            guard let day = split.day, action.arguments["end"] == nil else { return nil }
            changed.arguments[key] = dayStamp(day.date, calendar)
            return changed
        }
        let day = split.day ?? Day(date: calendar.startOfDay(for: was), isWeekday: false)
        guard let start = moment(day.date, time.hour, time.minute, isWeekday: day.isWeekday, now: now, calendar: calendar) else { return nil }
        changed.arguments[key] = stamp(start, calendar)
        guard key == "start" else { return changed }
        if let end = time.end {
            guard let finish = calendar.date(bySettingHour: end.hour, minute: end.minute, second: 0, of: start), finish > start else { return nil }
            changed.arguments["end"] = stamp(finish, calendar)
        } else {
            changed.arguments["end"] = stamp(start.addingTimeInterval(hadTime && length > 0 ? length : 3600), calendar)
        }
        return changed
    }

    private static func clock(of date: Date, _ calendar: Calendar) -> Time {
        Time(hour: calendar.component(.hour, from: date), minute: calendar.component(.minute, from: date), end: nil)
    }

    // MARK: Day and time

    struct Day {
        var date: Date
        /// Said as a day of the week, so one whose time has passed today is next week's.
        var isWeekday: Bool
    }

    struct Time {
        var hour: Int
        var minute: Int
        var end: (hour: Int, minute: Int)?
    }

    /// Splits "dentist Friday at 9" into what it is and when. Everything after the first word about when has to be
    /// about when too, or it isn't understood: "Friday at 9 Elm Road" is not nine o'clock.
    private static func when(in text: String, now: Date, calendar: Calendar) -> (title: String, day: Day?, time: Time?)? {
        var line = clockWords(text)
        // Which Friday "next Friday" is depends on who says it. How often, how long and "or" are for a brain.
        guard line.range(of: #"(?i)\b(?:next|every|each|weekly|daily|monthly|yearly|fortnightly|or|except|until \w*day)\b"#, options: .regularExpression) == nil else { return nil }
        // Only where it is about when: "Afternoon tea" is what it is called.
        var isEvening: Bool?
        let after = "(?:\\bin the |(?<=day )|(?<=tomorrow ))"
        if take(#"\b(?:tonight|this (?:evening|afternoon))\b"#, with: "today", from: &line) != nil
            || take(after + #"(?:evening|afternoon|night)\b|\bat night\b"#, from: &line) != nil {
            isEvening = true
        } else if take(#"\bthis morning\b"#, with: "today", from: &line) != nil || take(after + #"morning\b"#, from: &line) != nil {
            isEvening = false
        }
        let day = CaptureReader.findDay(in: line, now: now, calendar: calendar)
        guard day?.weekdayDiffers != true else { return nil }
        if let isEvening {
            // "At 7:00 in the evening" is as good as 7pm.
            line = line.replacingOccurrences(of: #"(\bat |\bfrom )(\d{1,2}:\d{2})(?!\d|\s*(?:am|pm))"#, with: "$1$2\(isEvening ? "pm" : "am")", options: [.regularExpression, .caseInsensitive])
        }
        let found = CaptureReader.findDay(in: line, now: now, calendar: calendar), time = CaptureReader.findTime(in: line)
        // A time that was half said, such as "in the evening" and nothing more, is asked about by the brain.
        if isEvening != nil, time == nil { return nil }
        let starts = [found?.range.lowerBound, time?.range.lowerBound].compactMap { $0 }
        guard let first = starts.min() else { return nil }
        var rest = String(line[first...])
        for range in [found?.range, time?.range].compactMap({ $0 }) { rest = rest.replacingOccurrences(of: line[range], with: " ") }
        let joining: Set<String> = ["on", "at", "from", "by", "for", "the", "of", "in"]
        guard rest.split(whereSeparator: { !$0.isLetter && !$0.isNumber }).allSatisfy({ joining.contains($0.lowercased()) }) else { return nil }
        var title = String(line[..<first])
        while take(#"(?:^|\s)(?:on|at|from|by|for|this|in|the)\s*$"#, from: &title) != nil { title = title.trimmingCharacters(in: ends) }
        let isWeekday = found.map { line[$0.range].lowercased().hasSuffix("day") && !["today"].contains(line[$0.range].lowercased()) } ?? false
        return (title.trimmingCharacters(in: ends), found.map { Day(date: $0.date, isWeekday: isWeekday) },
                time.map { Time(hour: $0.hour, minute: $0.minute, end: $0.end) })
    }

    /// The moment, if it is still to come. A day of the week whose time has gone today is a week later.
    private static func moment(_ day: Date, _ hour: Int, _ minute: Int, isWeekday: Bool, now: Date, calendar: Calendar) -> Date? {
        guard let date = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day) else { return nil }
        if date > now { return date }
        return isWeekday && calendar.isDate(day, inSameDayAs: now) ? calendar.date(byAdding: .day, value: 7, to: date) : nil
    }

    static func stamp(_ date: Date, _ calendar: Calendar) -> String { ProposedDate.format(date, "yyyy-MM-dd'T'HH:mm", calendar) }
    static func dayStamp(_ date: Date, _ calendar: Calendar) -> String { ProposedDate.format(date, "yyyy-MM-dd", calendar) }

    private static let hours = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12]

    /// "Half past nine" as "at 9:30", "at 9" as "at 9:00", "nine o'clock" as "at 9:00".
    static func clockWords(_ text: String) -> String {
        var line = text
        let hour = "(\\d{1,2}|" + hours.keys.sorted().joined(separator: "|") + ")"
        func number(_ word: String?) -> Int? { word.flatMap { Int($0) ?? hours[$0.lowercased()] } }
        func turn(_ pattern: String, _ words: (CaptureReader.Match) -> String?) {
            var tries = 0
            while tries < 3, let match = CaptureReader.match(pattern, in: line), let new = words(match) {
                line.replaceSubrange(match.range, with: new)
                tries += 1
            }
        }
        func twelve(_ hour: Int) -> Int? { (1...12).contains(hour) ? hour : nil }
        turn("\\b(?:at )?(half|quarter) past \(hour)\\b") { m in number(m.string(2)).flatMap(twelve).map { "at \($0):\(m.string(1)?.lowercased() == "half" ? "30" : "15")" } }
        turn("\\b(?:at )?quarter to \(hour)\\b") { m in number(m.string(1)).flatMap(twelve).map { "at \($0 == 1 ? 12 : $0 - 1):45" } }
        turn("\\bat \(hour)[ .](thirty|fifteen|forty[ -]five)\\b") { m in
            number(m.string(1)).map { "at \($0):" + (m.string(2)?.lowercased() == "thirty" ? "30" : m.string(2)?.lowercased() == "fifteen" ? "15" : "45") }
        }
        turn("\\bfrom \(hour)(?: o'?clock)? (?:to|until|till) \(hour)(?: o'?clock)?\\b(?![:.]\\d|\\s*(?:am|pm|a\\.m|p\\.m))") { m in
            guard let first = number(m.string(1)), let last = number(m.string(2)) else { return nil }
            return "from \(first):00 to \(last):00"
        }
        turn("\\b(?:at )?\(hour) o'?clock\\b") { m in number(m.string(1)).map { "at \($0):00" } }
        turn("\\bat \(hour)(?: |(?=[ap]m))(am|pm)\\b") { m in number(m.string(1)).map { "at \($0):00\(m.string(2)?.lowercased() ?? "")" } }
        turn("\\bat \(hour)\\b(?![:.]\\d|(?:st|nd|rd|th)\\b)") { m in number(m.string(1)).map { "at \($0):00" } }
        return line
    }

    /// "Ten" as "10", where nothing else is being said but when.
    private static func numbered(_ line: String) -> String {
        guard let first = line.split(separator: " ").first.map(String.init), let number = hours[first.lowercased()] else { return line }
        return String(number) + line.dropFirst(first.count)
    }

    // MARK: What it is called

    private static let vague: Set<String> = ["it", "that", "this", "them", "these", "those", "something", "anything", "event", "an event", "reminder", "appointment", "me", "us"]
    /// Something of the family's own that isn't the calendar, or a second thing asked for.
    private static let elsewhere = #"(?i)\b(?:list|lists|story|stories|collection|wants|questions|books?|plan|menu|photos?|home screen|stars?|stickers?)\b|\b(?:and|then) (?:add|put|remind|tell|ask|send|text|email|invite|call|ring|delete|cancel|move|book|set)\b|\binvite\b"#

    static func title(_ text: String) -> String? {
        var title = text.trimmingCharacters(in: ends)
        _ = take(#"^(?:an?|the|my|our|some) (?=\S)"#, from: &title)
        guard !vague.contains(title.lowercased()), title.contains(where: \.isLetter), title.split(separator: " ").count <= 8,
              title.range(of: elsewhere, options: .regularExpression) == nil, title.count <= ProposalSentence.maxTitleLength else { return nil }
        return title.prefix(1).uppercased() + title.dropFirst()
    }

    // MARK: Words

    static let ends = CharacterSet(charactersIn: " ,.!;:-")

    /// One line with single spaces and plain apostrophes, without "please" and "thanks" at the end.
    static func tidied(_ text: String) -> String {
        var line = text.replacingOccurrences(of: "\u{2019}", with: "'").split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while take(#"[ ,.!]+(?:please|thanks|thank you|cheers)[.!]*$"#, from: &line) != nil {}
        return line
    }

    /// Takes the first match out, putting `new` in its place. Nil when there is none.
    @discardableResult
    static func take(_ pattern: String, with new: String = "", from line: inout String) -> String? {
        guard let match = CaptureReader.match(pattern, in: line) else { return nil }
        let taken = String(line[match.range])
        line.replaceSubrange(match.range, with: new)
        return taken
    }
}
