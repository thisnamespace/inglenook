import Foundation

/// The week strip at the top of Today: today and the six days after it, the same seven days
/// Inglenook reads from the calendar while it is open. Plain code, so it works with no brain
/// (rule 12). Nothing here is kept: the events are the ones read live (rule 6).
public enum WeekStrip {
    /// How many days the strip shows, today included.
    public static let length = 7

    /// Where a day stands beside today, for its name: "Today", "Tomorrow", or its weekday.
    public enum Relative: Sendable, Equatable {
        case today, tomorrow, later
    }

    /// The start of today and of each of the six days after it.
    public static func days(from now: Date, calendar: Calendar) -> [Date] {
        let start = calendar.startOfDay(for: now)
        return (0..<length).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
    }

    /// The day on show: the one chosen while it is still in the strip, otherwise today. So a day
    /// chosen yesterday gives way to today once midnight has passed it.
    public static func selected(_ chosen: Date?, now: Date, calendar: Calendar) -> Date {
        let all = days(from: now, calendar: calendar)
        let today = all.first ?? calendar.startOfDay(for: now)
        guard let chosen else { return today }
        return all.first { calendar.isDate($0, inSameDayAs: chosen) } ?? today
    }

    public static func relative(_ day: Date, now: Date, calendar: Calendar) -> Relative {
        if calendar.isDate(day, inSameDayAs: now) { return .today }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)),
           calendar.isDate(day, inSameDayAs: tomorrow) { return .tomorrow }
        return .later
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
