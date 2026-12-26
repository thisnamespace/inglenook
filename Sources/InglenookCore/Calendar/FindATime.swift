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
        guard !event.isAllDay, event.takesTime, event.end > event.start else { return false }
        guard !event.people.isEmpty, !people.isEmpty else { return true }
        return !people.isDisjoint(with: event.people)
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

    /// Times an event that clashes could move to: the same length, when its person is free, in
    /// plain code from the calendars already read. Its own day first, from `now` on, then the
    /// days after, up to `days` after its own. Each time starts on a quarter hour at the start of
    /// a free stretch, so the few offered spread across the day and the days after rather than
    /// sitting 15 minutes apart. Nothing is kept: the screen reads the events live (rule 6).
    /// - Parameters:
    ///   - events: the events read for those days. The event itself is left out, so its own time
    ///     doesn't count as busy, but not the other times of its series, which share its id and
    ///     are still busy. One with no person counts for everyone, as in `blocks`.
    ///   - dayStartHour, dayEndHour: waking hours. They widen to take in the event's own time,
    ///     so a swim at 7:30 can move to another 7:30.
    ///   - perDay: the most offered on one day, so the next days are offered too.
    public static func moves(for event: FamilyEvent, in events: [FamilyEvent], now: Date, days: Int = 7,
                             dayStartHour: Int = 8, dayEndHour: Int = 20, step: Int = 15, perDay: Int = 2,
                             limit: Int = 4, calendar: Calendar) -> [FreeTime] {
        let length = event.end.timeIntervalSince(event.start)
        guard !event.isAllDay, length > 0, days >= 0, step > 0, perDay > 0, limit > 0 else { return [] }
        let day = calendar.startOfDay(for: event.start)
        guard let to = calendar.date(byAdding: .day, value: days + 1, to: day) else { return [] }
        let from = max(now, day)
        guard to > from else { return [] }

        // An event that runs past midnight keeps the usual hours.
        var opens = dayStartHour, closes = dayEndHour
        if calendar.isDate(event.start, inSameDayAs: event.end.addingTimeInterval(-1)) {
            let starts = calendar.dateComponents([.hour], from: event.start)
            let ends = calendar.dateComponents([.hour, .minute], from: event.end)
            opens = min(opens, starts.hour ?? opens)
            let endHour = (ends.hour ?? 0) + ((ends.minute ?? 0) > 0 ? 1 : 0)
            closes = min(24, max(closes, endHour == 0 ? 24 : endHour))
        }

        let people = Set(event.people)
        let others = events.filter { $0.id != event.id || $0.start != event.start }
        let minutes = Int((length / 60).rounded(.up))
        let stretches = slots(in: others, people: people, from: from, to: to, minutes: minutes,
                              dayStartHour: opens, dayEndHour: closes, calendar: calendar, limit: 500)

        var result: [FreeTime] = []
        var onDay: [Date: Int] = [:]
        for stretch in stretches {
            let start = roundedUp(stretch.start, step: step, calendar: calendar)
            let end = start.addingTimeInterval(length)
            guard end <= stretch.end, start != event.start else { continue }
            let key = calendar.startOfDay(for: start)
            guard onDay[key, default: 0] < perDay else { continue }
            onDay[key, default: 0] += 1
            result.append(FreeTime(start: start, end: end))
            if result.count == limit { break }
        }
        return result
    }

    /// The first quarter hour, or other step in minutes, at or after `date`.
    static func roundedUp(_ date: Date, step: Int, calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.minute, .second, .nanosecond], from: date)
        let past = TimeInterval(((parts.minute ?? 0) % step) * 60 + (parts.second ?? 0))
            + TimeInterval(parts.nanosecond ?? 0) / 1_000_000_000
        return past == 0 ? date : date.addingTimeInterval(TimeInterval(step * 60) - past)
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
