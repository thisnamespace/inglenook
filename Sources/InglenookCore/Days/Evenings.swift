import Foundation

/// When Inglenook goes quiet in the evening, and what may still come (asked for by Michael, 30 Dec 2026). Each person
/// picks for their own phone. It can be earlier than the 22:00 every phone starts with and never later, and it always
/// ends at 07:00: from 22:00 the night is as it was, whatever is chosen here. Times and switches only, so the copy
/// beside the briefing's own time, outside the lock, holds no word of the family's (rule 10).
public struct EveningSettings: Codable, Sendable, Hashable {
    public enum MayCome: String, Codable, Sendable, CaseIterable {
        case nothing, bigTomorrow

        public var label: String {
            switch self {
            case .nothing: "Nothing"
            case .bigTomorrow: "Only something big tomorrow"
            }
        }
    }

    /// Minutes after midnight. The night starts at 22:00, so that is the latest.
    public static let quietRange = (17 * 60)...(NudgeBuilder.quietFromHour * 60)
    public static let tomorrowRange = (16 * 60)...(NudgeBuilder.quietFromHour * 60)
    public static let step = 30
    /// Where the line about tomorrow starts when it is switched on.
    public static let usualTomorrow = 20 * 60

    public private(set) var quietFrom: Int
    public var mayCome: MayCome
    /// When the one line about tomorrow comes, in minutes after midnight. Nil for never, as it starts.
    public private(set) var tomorrowAt: Int?
    /// A tap on that line reads it out once Inglenook is open, so there is nothing to read.
    public var readsTomorrow: Bool

    public init(quietFrom: Int = NudgeBuilder.quietFromHour * 60, mayCome: MayCome = .nothing, tomorrowAt: Int? = nil, readsTomorrow: Bool = false) {
        self.quietFrom = Self.clamped(quietFrom, Self.quietRange)
        self.mayCome = mayCome
        self.tomorrowAt = tomorrowAt.map { Self.clamped($0, Self.tomorrowRange) }
        self.readsTomorrow = readsTomorrow
    }

    public static let standard = EveningSettings()

    enum CodingKeys: String, CodingKey { case quietFrom, mayCome, tomorrowAt, readsTomorrow }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(quietFrom: (try? c.decodeIfPresent(Int.self, forKey: .quietFrom)) ?? Self.quietRange.upperBound,
                  mayCome: (try? c.decodeIfPresent(MayCome.self, forKey: .mayCome)) ?? .nothing,
                  tomorrowAt: try? c.decodeIfPresent(Int.self, forKey: .tomorrowAt),
                  readsTomorrow: (try? c.decodeIfPresent(Bool.self, forKey: .readsTomorrow)) ?? false)
    }

    public mutating func setQuiet(from minutes: Int) { quietFrom = Self.clamped(minutes, Self.quietRange) }
    public mutating func setTomorrow(at minutes: Int?) { tomorrowAt = minutes.map { Self.clamped($0, Self.tomorrowRange) } }

    private static func clamped(_ minutes: Int, _ range: ClosedRange<Int>) -> Int { min(max(minutes, range.lowerBound), range.upperBound) }

    /// Each time that can be picked, on the half hour.
    public static func choices(_ range: ClosedRange<Int>) -> [Int] { Array(stride(from: range.lowerBound, through: range.upperBound, by: step)) }

    public func isQuiet(_ date: Date, calendar: Calendar) -> Bool {
        let minutes = Self.minutes(date, calendar)
        return minutes >= quietFrom || minutes < NudgeBuilder.quietUntilHour * 60
    }

    /// The evening part, before the night starts: only then may something big tomorrow still come.
    public func isEvening(_ date: Date, calendar: Calendar) -> Bool {
        let minutes = Self.minutes(date, calendar)
        return minutes >= quietFrom && minutes < NudgeBuilder.quietFromHour * 60
    }

    static func minutes(_ date: Date, _ calendar: Calendar) -> Int {
        let parts = calendar.dateComponents([.hour, .minute], from: date)
        return (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
    }

    /// The check-ins the person set that ask once it is quiet. They still come, and the screen names them. One that
    /// waits for the day's last event has no time of its own, so it counts.
    public func stillAsk(_ checkIns: [CheckIn]) -> [CheckIn] {
        checkIns.filter { $0.lastAsk >= quietFrom || $0.start >= quietFrom || $0.afterLastEvent == true }.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

/// The one short line about tomorrow, at the time chosen or never. What to get ready tonight first, then how the day
/// starts, and nothing at all when nothing is on. Worded at the briefing's level (rule 10).
public enum TomorrowLine {
    /// How many evenings are handed to iOS at once, counted in its 64 (`CheckInPlanner.budget`). The background check
    /// sets them again each day.
    public static let scheduled = 2

    public static func text(evening day: Date, events: [FamilyEvent], level: BriefingLevel, calendar: Calendar) -> String? {
        guard level != .off, let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: day)),
              let end = calendar.date(byAdding: .day, value: 1, to: tomorrow) else { return nil }
        let on = events.filter { $0.takesTime && $0.start < end && ($0.end > tomorrow || $0.start == tomorrow) }
            .sorted { ($0.isAllDay ? 1 : 0, $0.start, $0.id) < ($1.isAllDay ? 1 : 0, $1.start, $1.id) }
        guard !on.isEmpty else { return nil }
        let first = on.first { !$0.isAllDay && $0.start >= tomorrow }
        let ready = DayLines.ready(on, level: level, calendar: calendar)
        if level == .summary {
            let count = (on.count == 1 ? "1 thing on" : "\(on.count) things on") + (first.map { ", the first at \(BriefingBuilder.time($0.start, calendar))" } ?? "")
            return [count, ready].compactMap { $0 }.joined(separator: ". ") + "."
        }
        var starts: String?
        if let first {
            starts = "Starts with \(BriefingBuilder.short(first.title)) at \(BriefingBuilder.time(first.start, calendar))"
            if let by = first.beThereBy(calendar: calendar) { starts? += ", be there by \(BriefingBuilder.time(by, calendar))" }
        } else if ready == nil {
            starts = BriefingBuilder.short(on[0].title)
        }
        return [ready, starts].compactMap { $0 }.joined(separator: ". ") + "."
    }
}
