import Foundation

/// What an event's time is on one day it covers. An event that runs over several days is on each
/// of them, and the time beside it is that day's part: "Until 10:00" on its last day, "All day" on
/// a day it covers from start to end, and its own start only on its first day. Plain code (rule 12).
public enum EventDayTime: Sendable, Equatable {
    /// An all-day event, or a timed one that covers the whole day.
    case allDay
    /// Began on an earlier day and ends during this one.
    case until(Date)
    /// Starts on this day and runs past its end.
    case from(Date)
    /// Starts and ends on this day.
    case within(start: Date, end: Date)

    public static func on(_ day: Date, for event: FamilyEvent, calendar: Calendar) -> EventDayTime {
        let dayStart = calendar.startOfDay(for: day)
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        return between(dayStart, dayEnd, for: event)
    }

    static func between(_ dayStart: Date, _ dayEnd: Date, for event: FamilyEvent) -> EventDayTime {
        if event.isAllDay || (event.start <= dayStart && event.end >= dayEnd) { return .allDay }
        if event.start < dayStart { return .until(event.end) }
        if event.end > dayEnd { return .from(event.start) }
        return .within(start: event.start, end: event.end)
    }

    /// The time to show first, in the column of times: the start, or nil for "All day" and "Until".
    public var start: Date? {
        switch self {
        case .from(let start), .within(let start, _): start
        case .allDay, .until: nil
        }
    }

    /// When it ends on this day: nil when it runs past the day or all day.
    public var end: Date? {
        switch self {
        case .until(let end), .within(_, let end): end
        case .allDay, .from: nil
        }
    }

    /// The words, with `time` writing each time as the screen does: "All day", "Until 10:00",
    /// "From 18:00", or "09:00 – 10:00" with `range`, the start alone without.
    public func words(range: Bool = true, time: (Date) -> String) -> String {
        switch self {
        case .allDay: "All day"
        case .until(let end): "Until \(time(end))"
        case .from(let start): "From \(time(start))"
        case .within(let start, let end): range ? "\(time(start)) – \(time(end))" : time(start)
        }
    }
}
