import Foundation

/// "Arrive 15 minutes before", "please be there by 9.45 for a 10am start": when to be there, as well as when it
/// starts. A family once turned up believing the wrong one of the two, so they are read apart, and the start is
/// never taken from the words about arriving. Plain code (rule 12).
public enum ArriveBy {
    /// Nobody is asked to be there longer before than this: anything else is a different time.
    public static let longest: TimeInterval = 4 * 3600

    private static let arriving = "\\b(?:arrive|arriving|arrival|be\\s+(?:there|here|ready)|get\\s+(?:there|here)|turn\\s+up|check[- ]?in|come)\\b"
    private static let clock = "((?:\\d{1,2}(?:[:.]\\d{2})?\\s*(?:am|pm|a\\.m\\.|p\\.m\\.)?)|noon|midday)"
    private static let numbers = ["five": 5, "ten": 10, "fifteen": 15, "twenty": 20, "thirty": 30]

    /// "Arrive by 9.45", "Arrival: 09:45", "check in from 1pm". Group 1 is the time.
    private static let atClock: String = arriving + "(?:\\s+(?:time|is|by|at|from|no\\s+later\\s+than|before))*\\s*:?\\s*" + clock + "(?!\\s*(?:min|hour|day|week|\\d))"
    /// "Arrive 15 minutes before", "be there half an hour early". Group 1 is how long.
    private static let before: String = arriving + "[^.;!?]{0,30}?\\b(\\d{1,3}|five|ten|fifteen|twenty|thirty|half\\s+an\\s+hour|quarter\\s+of\\s+an\\s+hour|an\\s+hour)"
        + "(?:\\s*(?:minutes?|mins?))?\\s+(?:before|early|earlier|prior|ahead|in\\s+advance|beforehand)\\b"

    /// When to be there, or nil when the line doesn't say, or says something that can't be right.
    public static func time(in line: String, start: Date, calendar: Calendar) -> Date? {
        if let m = CaptureReader.match(before, in: line), let minutes = Self.minutes(m.string(1)), minutes > 0 {
            return checked(start.addingTimeInterval(-Double(minutes) * 60), start: start)
        }
        guard let m = CaptureReader.match(atClock, in: line), let said = m.string(1),
              let time = CaptureReader.findTime(in: withMinutes(said)) else { return nil }
        guard let first = calendar.date(bySettingHour: time.hour, minute: time.minute, second: 0, of: start) else { return nil }
        // "Arrive by 6.45 for 7pm", "arrive by 9.45": whichever half of the day comes just before it starts.
        let candidates = [first, first.addingTimeInterval(-12 * 3600), first.addingTimeInterval(12 * 3600)]
        return candidates.compactMap { checked($0, start: start) }.max()
    }

    /// The line without its words about arriving, when a time is still left in it: "Please arrive by 9.45 for a 10am
    /// start" starts at 10. A line with only the one time keeps it.
    public static func without(_ line: String) -> String {
        guard let m = CaptureReader.match(atClock, in: line) else { return line }
        var rest = line
        rest.replaceSubrange(m.range, with: " ")
        return CaptureReader.findTime(in: rest) == nil ? line : rest
    }

    /// True when the only time on the line is when to arrive: "Please arrive by 13:45."
    public static func isOnlyArriving(_ line: String) -> Bool {
        CaptureReader.match(atClock, in: line) != nil && without(line) == line
    }

    private static func checked(_ date: Date, start: Date) -> Date? {
        date < start && start.timeIntervalSince(date) <= longest ? date : nil
    }

    private static func minutes(_ text: String?) -> Int? {
        guard let text = text?.lowercased() else { return nil }
        if let number = Int(text) { return number }
        if let number = numbers[text] { return number }
        if text.hasPrefix("half") { return 30 }
        if text.hasPrefix("quarter") { return 15 }
        return text.hasPrefix("an") ? 60 : nil
    }

    /// "9" on its own is an hour here, after "arrive by": `findTime` wants minutes or an am.
    private static func withMinutes(_ text: String) -> String {
        let text = text.trimmingCharacters(in: .whitespaces)
        return Int(text) == nil ? text : text + ":00"
    }
}

extension FamilyEvent {
    /// When to be there, from the line in its notes (`EventLines`), if that is before it starts.
    public func beThereBy(calendar: Calendar = .current) -> Date? {
        isAllDay ? nil : EventLines.read(notes, start: start, isAllDay: false, calendar: calendar).beThereBy
    }

    /// The time to be there for: that one, or the start.
    public func arrival(calendar: Calendar = .current) -> Date { beThereBy(calendar: calendar) ?? start }
}
