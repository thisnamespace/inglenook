import Foundation

/// How much room an evening has for cooking (Michael, 26 Dec 2026). Worked out by plain code from
/// the calendar, or said by the family. This one word is all a brain is ever told about the
/// evening: never an event, a time or a name.
public enum EveningRoom: String, Codable, Sendable, CaseIterable, Identifiable {
    case busy, some, free

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .busy: "Busy"
        case .some: "Some time"
        case .free: "Free"
        }
    }
}

public enum EveningRules {
    /// The part of the day dinner is made and eaten in: 16:30 to 20:00.
    public static let from = (hour: 16, minute: 30)
    public static let until = (hour: 20, minute: 0)
    /// Busy when events take up this much of it between them, whoever they are for.
    public static let busyMinutes = 90
    /// A word the family set is kept this long after its day.
    static let keepDays = 14

    /// Each day's word. All-day events don't count: they don't say the evening is taken. Two or
    /// more things at different times is busy whatever their length, since someone is being taken
    /// or fetched.
    public static func rooms(days: [String], events: [FamilyEvent], calendar: Calendar) -> [String: EveningRoom] {
        var rooms: [String: EveningRoom] = [:]
        for day in days {
            guard let start = MealDay.date(day, calendar: calendar),
                  let opens = calendar.date(bySettingHour: from.hour, minute: from.minute, second: 0, of: start),
                  let closes = calendar.date(bySettingHour: until.hour, minute: until.minute, second: 0, of: start) else { continue }
            let spans = events
                .filter { !$0.isAllDay && !$0.cancelled && !$0.declined && $0.start < closes && $0.end > opens }
                .map { (start: max($0.start, opens), end: min($0.end, closes)) }
                .sorted { $0.start < $1.start }
            rooms[day] = spans.isEmpty ? .free
                : minutes(spans) >= busyMinutes || Set(spans.map { $0.start }).count > 1 ? .busy : .some
        }
        return rooms
    }

    /// The minutes at least one of them covers.
    private static func minutes(_ spans: [(start: Date, end: Date)]) -> Int {
        var total: TimeInterval = 0
        var reached = Date.distantPast
        for span in spans where span.end > reached {
            total += span.end.timeIntervalSince(max(span.start, reached))
            reached = span.end
        }
        return Int(total / 60)
    }

    /// The words the family set that are still worth keeping: those for days up to two weeks gone.
    public static func kept(_ set: [String: EveningRoom], now: Date, calendar: Calendar) -> [String: EveningRoom] {
        guard let oldest = calendar.date(byAdding: .day, value: -keepDays, to: now) else { return set }
        let stamp = MealDay.stamp(oldest, calendar: calendar)
        return set.filter { $0.key >= stamp }
    }
}
