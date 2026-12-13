import Foundation

/// A stretch of time when everyone asked about is free.
public struct FreeTime: Sendable, Hashable, Identifiable {
    public var start: Date
    public var end: Date

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }

    public var id: Date { start }
    public var length: TimeInterval { end.timeIntervalSince(start) }
}

/// "Find a time" across the family's calendars (docs/plans/things-to-do.md, section 3), in plain
/// code: no brain, nothing leaves the device. Events are read live and nothing is kept.
public enum FindATime {
    /// The lengths the screen offers, in minutes.
    public static let lengths = [30, 60, 120, 180, 300]

    public static func lengthLabel(minutes: Int) -> String {
        switch minutes {
        case ..<60: "\(minutes) minutes"
        case 60: "1 hour"
        case 300: "Half a day"
        default: minutes % 60 == 0 ? "\(minutes / 60) hours" : "\(minutes / 60) hours \(minutes % 60) minutes"
        }
    }

    /// True when the event keeps someone in `people` busy. An event with no person tag is on a
    /// shared or untagged calendar, so it counts for everyone. All-day events, such as birthdays
    /// and bank holidays, don't count. An empty `people` means the whole family.
    public static func blocks(_ event: FamilyEvent, people: Set<String>) -> Bool {
        guard !event.isAllDay, event.end > event.start else { return false }
        guard let person = event.person, !people.isEmpty else { return true }
        return people.contains(person)
    }

    /// Free times of at least `minutes`, between `dayStartHour` and `dayEndHour` each day, from
    /// `from` to `to`, earliest first.
    /// - Parameters:
    ///   - people: who must be free, by person tag name. Empty means everyone.
    ///   - weekendsOnly: only Saturdays and Sundays, as the calendar counts them.
    ///   - limit: the most to return.
    public static func slots(in events: [FamilyEvent], people: Set<String> = [], from: Date, to: Date, minutes: Int,
                             dayStartHour: Int = 8, dayEndHour: Int = 20, weekendsOnly: Bool = false,
                             calendar: Calendar, limit: Int = 20) -> [FreeTime] {
        let length = TimeInterval(max(minutes, 1) * 60)
        guard to > from, dayEndHour > dayStartHour, limit > 0 else { return [] }
        let busy = events.filter { blocks($0, people: people) && $0.end > from && $0.start < to }
            .sorted { ($0.start, $0.end) < ($1.start, $1.end) }

        var result: [FreeTime] = []
        var day = calendar.startOfDay(for: from)
        while day < to && result.count < limit {
            defer { day = calendar.date(byAdding: .day, value: 1, to: day) ?? to }
            if weekendsOnly && !calendar.isDateInWeekend(day) { continue }
            guard let opens = calendar.date(bySettingHour: dayStartHour, minute: 0, second: 0, of: day),
                  let closes = dayEndHour >= 24
                    ? calendar.date(byAdding: .day, value: 1, to: day)
                    : calendar.date(bySettingHour: dayEndHour, minute: 0, second: 0, of: day) else { continue }
            let windowStart = max(opens, from), windowEnd = min(closes, to)
            guard windowEnd > windowStart else { continue }
            var cursor = windowStart
            for event in busy where event.end > windowStart && event.start < windowEnd {
                if event.start > cursor, event.start.timeIntervalSince(cursor) >= length {
                    result.append(FreeTime(start: cursor, end: event.start))
                    if result.count == limit { return result }
                }
                cursor = max(cursor, event.end)
            }
            if windowEnd.timeIntervalSince(cursor) >= length {
                result.append(FreeTime(start: cursor, end: windowEnd))
            }
        }
        return Array(result.prefix(limit))
    }

    /// "Sat 13 Dec, 10:00 to 15:00".
    public static func describe(_ slot: FreeTime, calendar: Calendar) -> String {
        func formatter(_ format: String) -> DateFormatter {
            let f = DateFormatter()
            f.calendar = calendar
            f.timeZone = calendar.timeZone
            f.locale = Locale(identifier: "en_GB")
            f.dateFormat = format
            return f
        }
        let day = formatter("EEE d MMM").string(from: slot.start)
        let time = formatter("HH:mm")
        let endTime = calendar.isDate(slot.start, inSameDayAs: slot.end.addingTimeInterval(-1))
            ? time.string(from: slot.end)
            : (calendar.startOfDay(for: slot.end) == slot.end ? "midnight" : formatter("EEE d MMM HH:mm").string(from: slot.end))
        return "\(day), \(time.string(from: slot.start)) to \(endTime)"
    }
}
