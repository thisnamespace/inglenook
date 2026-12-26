import Foundation

/// Dates as a brain writes them in a proposed change, and as the card under "Waiting for you" shows
/// them. A date alone, such as 2027-01-05, means a whole day: an all-day event, or a reminder due
/// on a day with no time.
public enum ProposedDate {
    /// Reads "2026-12-09T17:00:00Z", "2026-12-09T17:00:00+00:00", "2026-12-09T17:00" in local time,
    /// or "2026-12-09" alone, which is the start of that day.
    public static func parse(_ text: String?, timeZone: TimeZone = .current) -> Date? {
        guard let text = text?.trimmingCharacters(in: .whitespaces), !text.isEmpty else { return nil }
        let full = ISO8601DateFormatter()
        if let date = full.date(from: text) { return date }
        let local = DateFormatter()
        local.locale = Locale(identifier: "en_US_POSIX")
        local.timeZone = timeZone
        for format in ["yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd'T'HH:mm", "yyyy-MM-dd HH:mm", "yyyy-MM-dd"] {
            local.dateFormat = format
            if let date = local.date(from: text) { return date }
        }
        return nil
    }

    /// True for a date with no time, such as "2027-01-05": a whole day.
    public static func isDayOnly(_ text: String?) -> Bool {
        guard let text = text?.trimmingCharacters(in: .whitespaces) else { return false }
        return text.range(of: #"^\d{4}-\d{1,2}-\d{1,2}$"#, options: .regularExpression) != nil
    }

    /// Whether a reminder's new due date has a time. A date alone has none. A reminder due on a day
    /// with no time stays that way when a brain writes the day at midnight, as some do.
    public static func dueHasTime(_ text: String?, wasDayOnly: Bool, calendar: Calendar = .current) -> Bool {
        guard !isDayOnly(text) else { return false }
        guard wasDayOnly, let date = parse(text, timeZone: calendar.timeZone) else { return true }
        return calendar.startOfDay(for: date) != date
    }

    /// "Sat 27 Dec, 18:00", or "Sat 27 Dec" for a date alone. One that can't be read is shown as
    /// written, on one line and cut short.
    public static func when(_ text: String?, calendar: Calendar = .current) -> String {
        guard let date = parse(text, timeZone: calendar.timeZone) else { return ProposalSentence.clean(text ?? "?") }
        let day = format(date, "EEE d MMM", calendar)
        return isDayOnly(text) ? day : "\(day), \(format(date, "HH:mm", calendar))"
    }

    /// An event's day, start and end: "Sat 27 Dec, 18:00 to 19:00", "Mon 5 Jan, all day", or
    /// "Mon 5 Jan to Wed 7 Jan, all day". With no end, a timed event runs an hour, as Inglenook adds it.
    public static func span(start: String?, end: String?, calendar: Calendar = .current) -> String {
        guard let first = parse(start, timeZone: calendar.timeZone) else { return when(start, calendar: calendar) }
        let day = format(first, "EEE d MMM", calendar)
        if isDayOnly(start) {
            if let last = parse(end, timeZone: calendar.timeZone), last > first, !calendar.isDate(last, inSameDayAs: first) {
                return "\(day) to \(format(last, "EEE d MMM", calendar)), all day"
            }
            return "\(day), all day"
        }
        let finish = parse(end, timeZone: calendar.timeZone).flatMap { $0 > first ? $0 : nil } ?? first.addingTimeInterval(3600)
        let to = calendar.isDate(finish, inSameDayAs: first)
            ? format(finish, "HH:mm", calendar)
            : format(finish, "EEE d MMM, HH:mm", calendar)
        return "\(day), \(format(first, "HH:mm", calendar)) to \(to)"
    }

    /// When a proposed change happens, for putting cards in date order: an event's start, a
    /// reminder's due date, a planned meal's day. Nil for one with no date.
    public static func sortKey(_ action: ProposedAction, timeZone: TimeZone = .current) -> Date? {
        let a = action.arguments
        return parse(a["start"] ?? a["due"] ?? a["day"], timeZone: timeZone)
    }

    /// Changes in date order, oldest first. Those with no date keep their order, after the rest.
    public static func sorted(_ actions: [ProposedAction], timeZone: TimeZone = .current) -> [ProposedAction] {
        actions.enumerated().sorted { a, b in
            switch (sortKey(a.element, timeZone: timeZone), sortKey(b.element, timeZone: timeZone)) {
            case let (x?, y?) where x != y: return x < y
            case (_?, nil): return true
            case (nil, _?): return false
            default: return a.offset < b.offset
            }
        }.map(\.element)
    }

    static func format(_ date: Date, _ pattern: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = pattern
        return formatter.string(from: date)
    }
}

/// The card under "Waiting for you" for a new event or reminder: its title, day, start and end,
/// and the calendar or list it would go in, so the Confirm tap is on everything that will be added.
public enum WaitingCard {
    /// - Parameter collection: the calendar or list it would go in, if Inglenook knows.
    /// - Returns: nil for any other kind of change.
    public static func sentence(for action: ProposedAction, in collection: String?, calendar: Calendar = .current) -> String? {
        let a = action.arguments
        let title = ProposalSentence.clean(a["title"] ?? "")
        let place = collection.map { ", in \(ProposalSentence.clean($0))" } ?? ""
        switch action.tool {
        case "calendar.create":
            let who = a["person"].map { " for \(ProposalSentence.clean($0))" } ?? ""
            var repeats = ""
            if case .success(let wanted?) = EventRepeat.proposed(a, start: nil, updating: false), wanted.repeats {
                repeats = ", repeating " + wanted.sentence(calendar: calendar)
            }
            return "Add event: \(title), \(ProposedDate.span(start: a["start"], end: a["end"], calendar: calendar))\(who)\(place)\(repeats)"
        case "reminders.create":
            let due = a["due"].flatMap { $0.trimmingCharacters(in: .whitespaces).isEmpty ? nil : $0 }
            let when = due.map { ", due \(ProposedDate.when($0, calendar: calendar))" } ?? ""
            return "Add reminder: \(title)\(when)\(place)"
        default:
            return nil
        }
    }
}

/// A reminder's due date as a brain is shown it. One due on a day with no time says so, rather
/// than reading as due at midnight.
public enum ReminderDue {
    /// "due Fri 26 Dec 17:00", "due Fri 26 Dec, any time", or nil with no due date.
    public static func words(_ due: DateComponents?, calendar: Calendar = .current) -> String? {
        guard let due, due.year != nil, due.month != nil, due.day != nil,
              let date = calendar.date(from: DateComponents(year: due.year, month: due.month, day: due.day,
                                                            hour: due.hour, minute: due.minute)) else { return nil }
        guard due.hour != nil else { return "due " + ProposedDate.format(date, "EEE d MMM", calendar) + ", any time" }
        return "due " + ProposedDate.format(date, "EEE d MMM HH:mm", calendar)
    }
}
