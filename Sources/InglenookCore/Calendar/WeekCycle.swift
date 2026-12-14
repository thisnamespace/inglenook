import Foundation

/// Names that take turns week by week, for two-week school timetables and shared care:
/// "Week A" and "Week B", or "With Mum" and "With Dad". Plain code, no AI. Off by default.
///
/// There are no holiday rules. Schools reset the cycle after a holiday, so the user corrects
/// it by saying which name this week has (`anchored(to:name:calendar:)`).
public struct WeekCycle: Codable, Sendable, Equatable {
    public static let minNames = 2
    public static let maxNames = 4
    public static let maxNameLength = 20
    public static let defaultNames = ["Week A", "Week B"]

    /// The names in order, 2 to 4 of them, each one line of up to 20 characters.
    public private(set) var names: [String]
    /// A day in a week that has the first name, as "yyyy-MM-dd". Kept as a day rather than a moment,
    /// so the cycle doesn't slip by a week when the phone changes time zone.
    public private(set) var anchor: String
    public var on: Bool

    public init(names: [String] = WeekCycle.defaultNames, anchor: String = "2026-01-05", on: Bool = false) {
        self.names = WeekCycle.tidy(names)
        self.anchor = WeekCycle.day(fromStamp: anchor) == nil ? "2026-01-05" : anchor
        self.on = on
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(names: try c.decodeIfPresent([String].self, forKey: .names) ?? WeekCycle.defaultNames,
                  anchor: try c.decodeIfPresent(String.self, forKey: .anchor) ?? "2026-01-05",
                  on: try c.decodeIfPresent(Bool.self, forKey: .on) ?? false)
    }

    public static let off = WeekCycle()

    /// The name of the week `date` falls in, before or after the anchor. Weeks start on the
    /// calendar's first weekday, so in a US calendar a Sunday takes the following week's name.
    public func name(on date: Date, calendar: Calendar) -> String {
        names[index(on: date, calendar: calendar)]
    }

    /// The name for `date`, or nil while the cycle is off.
    public func nameIfOn(on date: Date, calendar: Calendar) -> String? {
        on ? name(on: date, calendar: calendar) : nil
    }

    /// The same cycle, moved so that the week `date` falls in has `name`. An unknown name leaves it as it is.
    public func anchored(to date: Date, name: String, calendar: Calendar) -> WeekCycle {
        guard let wanted = names.firstIndex(of: name) else { return self }
        return anchored(to: date, index: wanted, calendar: calendar)
    }

    /// The same cycle, moved so that the week `date` falls in has the name at `index`.
    public func anchored(to date: Date, index wanted: Int, calendar: Calendar) -> WeekCycle {
        guard names.indices.contains(wanted),
              let thisWeek = WeekCycle.weekStart(of: date, calendar: calendar),
              let start = calendar.date(byAdding: .day, value: -7 * wanted, to: thisWeek) else { return self }
        var copy = self
        copy.anchor = WeekCycle.stamp(start, calendar: calendar)
        return copy
    }

    /// The same cycle with new names. Keeps which name this week has where it can, so renaming
    /// "Week A" to "With Mum" doesn't move the weeks.
    public func renamed(_ newNames: [String]) -> WeekCycle {
        var copy = self
        copy.names = WeekCycle.tidy(newNames)
        return copy
    }

    /// Which name, by position, the week `date` falls in has.
    public func index(on date: Date, calendar: Calendar) -> Int {
        guard let anchorDay = WeekCycle.day(fromStamp: anchor, calendar: calendar),
              let anchorWeek = WeekCycle.weekStart(of: anchorDay, calendar: calendar),
              let week = WeekCycle.weekStart(of: date, calendar: calendar),
              let days = calendar.dateComponents([.day], from: anchorWeek, to: week).day else { return 0 }
        // Both are week starts, so `days` is a whole number of weeks. Round in case of a short day.
        let weeks = Int((Double(days) / 7).rounded())
        let count = names.count
        return ((weeks % count) + count) % count
    }

    static func weekStart(of date: Date, calendar: Calendar) -> Date? {
        calendar.dateInterval(of: .weekOfYear, for: date)?.start
    }

    /// Trims, keeps one line, cuts to 20 characters, and fills in or drops names so there are 2 to 4.
    static func tidy(_ names: [String]) -> [String] {
        var tidied = names.prefix(maxNames).enumerated().map { index, raw in
            let oneLine = raw.split(whereSeparator: \.isNewline).joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            let cut = String(oneLine.prefix(maxNameLength)).trimmingCharacters(in: .whitespaces)
            return cut.isEmpty ? fallbackName(index) : cut
        }
        while tidied.count < minNames { tidied.append(fallbackName(tidied.count)) }
        return tidied
    }

    /// "Week A", "Week B", "Week C" or "Week D".
    public static func fallbackName(_ index: Int) -> String {
        "Week " + String(UnicodeScalar(UInt8(65 + min(max(index, 0), 25))))
    }

    static func stamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }

    static func day(fromStamp stamp: String, calendar: Calendar = Calendar(identifier: .gregorian)) -> Date? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        // Midday, so the day is the same whatever the clock change.
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}
