import Foundation

/// The week in Calendar's Day strip and for everyone: Monday to Sunday (Pip's decision, 1 Jan 2027: a week always
/// starts on Monday). The weeks before and after are reached a week at a time, or with Go to date. Plain code, so it works with no brain (rule 12). Nothing here is kept: the
/// events are read live for the week on show (rule 6).
public enum WeekStrip {
    /// How many days the strip shows.
    public static let length = 7

    /// Where a day stands beside today, for its name: "Today", "Tomorrow", "Yesterday", or its date.
    public enum Relative: Sendable, Equatable {
        case earlier, yesterday, today, tomorrow, later
    }

    /// The start of today and of each of the six days after it: what Inglenook holds of the calendar, and what Home and
    /// the briefing look ahead over.
    public static func days(from now: Date, calendar: Calendar) -> [Date] {
        let today = calendar.startOfDay(for: now)
        return (0..<length).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
    }

    /// Whether a day is one of those, so that its events are already held.
    public static func isHeld(_ day: Date, now: Date, calendar: Calendar) -> Bool {
        (0..<length).contains(daysFromToday(day, now: now, calendar: calendar))
    }

    /// How many days a day is from today: 1 for tomorrow, -1 for yesterday.
    public static func daysFromToday(_ day: Date, now: Date, calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
    }

    /// Which week a day is in: 0 for the Monday to Sunday that holds today, 1 for the one after, -1 for the one before.
    public static func page(of day: Date, now: Date, calendar: Calendar) -> Int {
        let this = calendar.mondayWeek(of: now).start, its = calendar.mondayWeek(of: day).start
        let days = calendar.dateComponents([.day], from: this, to: its).day ?? 0
        return Int((Double(days) / Double(length)).rounded())
    }

    /// The Monday to Sunday of a week, as `page` counts them.
    public static func week(_ page: Int, now: Date, calendar: Calendar) -> [Date] {
        WeekBoard.mondayWeek(of: moved(now, weeks: page, calendar: calendar), calendar: calendar)
    }

    /// The seven days on show with a day: the week that holds it.
    public static func week(showing day: Date, now: Date, calendar: Calendar) -> [Date] {
        week(page(of: day, now: now, calendar: calendar), now: now, calendar: calendar)
    }

    /// The day on show: the start of the one chosen, otherwise today. With nothing chosen Today
    /// follows the date over midnight; a chosen day stays, since it may now be one that has passed.
    public static func selected(_ chosen: Date?, now: Date, calendar: Calendar) -> Date {
        calendar.startOfDay(for: chosen ?? now)
    }

    /// The same weekday a number of weeks on, or back: where Next week and Previous week go.
    public static func moved(_ day: Date, weeks: Int, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: day)
        return calendar.date(byAdding: .day, value: weeks * length, to: start) ?? start
    }

    /// The start of the day after a day.
    public static func start(after day: Date, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: day)
        return calendar.date(byAdding: .day, value: 1, to: start) ?? start
    }

    /// What Calendar keeps of a day picked in Day, Week or Everyone, which share it: its start, or nil for today, so that
    /// today still follows the date over midnight.
    public static func kept(_ day: Date, now: Date, calendar: Calendar) -> Date? {
        calendar.isDate(day, inSameDayAs: now) ? nil : calendar.startOfDay(for: day)
    }

    /// Whether a day's heading says its year: only where the year is another one and the day is over half a year away. The
    /// first of January is plain enough in December.
    public static func saysYear(_ day: Date, now: Date, calendar: Calendar) -> Bool {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 0
        return abs(days) > 183 && !calendar.isDate(day, equalTo: now, toGranularity: .year)
    }

    /// When a new event starts if it is added while a day is on show: on that day, at the next
    /// full hour by the clock, as a new event on today does.
    public static func newEventStart(on day: Date, now: Date, calendar: Calendar) -> Date {
        let next = QuickEntry.nextHour(after: now, calendar: calendar)
        guard !calendar.isDate(day, inSameDayAs: now) else { return next }
        let hour = calendar.component(.hour, from: next)
        let start = calendar.startOfDay(for: day)
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: start) ?? start
    }

    public static func relative(_ day: Date, now: Date, calendar: Calendar) -> Relative {
        let today = calendar.startOfDay(for: now)
        let days = calendar.dateComponents([.day], from: today, to: calendar.startOfDay(for: day)).day ?? 0
        switch days {
        case 0: return .today
        case 1: return .tomorrow
        case -1: return .yesterday
        default: return days < 0 ? .earlier : .later
        }
    }

    /// The clashes that none of the events on show is part of. A clash is said once on a screen:
    /// on the rows of its events where they are listed, and in a summary only where they are not.
    /// Given `now`, a clash whose events have both ended is left out: the Board lists only what is
    /// still to come today, so an earlier clash would otherwise be summed up as "later this week".
    public static func clashesElsewhere(_ clashes: [Clash], shown: [FamilyEvent], now: Date? = nil) -> [Clash] {
        let ids = Set(shown.map(\.id))
        return clashes.filter { clash in
            if let now, max(clash.first.end, clash.second.end) <= now { return false }
            return !ids.contains(clash.first.id) && !ids.contains(clash.second.id)
        }
    }

    /// The events on a day, in the order shown: all-day ones first, then by start. An event that
    /// runs over several days is on each of them.
    public static func events(_ events: [FamilyEvent], on day: Date, calendar: Calendar) -> [FamilyEvent] {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return [] }
        return events
            .filter { event in
                // One that starts in the day, however short, or one that began before and is still going.
                (event.start >= start && event.start < end) || (event.start < start && event.end > start)
            }
            .sorted { first, second in
                if first.isAllDay != second.isAllDay { return first.isAllDay }
                return (first.start, first.title, first.id) < (second.start, second.title, second.id)
            }
    }

    /// Open reminders due on a day, timed ones in order and then the rest.
    public static func reminders(_ reminders: [FamilyReminder], on day: Date, calendar: Calendar) -> [FamilyReminder] {
        reminders
            .filter { reminder in
                guard !reminder.isDone, let due = reminder.due else { return false }
                return calendar.isDate(due, inSameDayAs: day)
            }
            .sorted { first, second in
                if first.dueHasTime != second.dueHasTime { return first.dueHasTime }
                return (first.due ?? .distantFuture, first.title, first.id) < (second.due ?? .distantFuture, second.title, second.id)
            }
    }

    /// "2 events", "1 event" or "nothing on", for what VoiceOver reads on a day in the strip.
    public static func countLine(_ count: Int) -> String {
        switch count {
        case 0: "nothing on"
        case 1: "1 event"
        default: "\(count) events"
        }
    }
}
