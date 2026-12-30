import Foundation

// Steps and standing (Michael's yes in principle, 28 Dec 2026): what Apple Health holds for the adult
// whose device this is, shown for today and the last 7 days. This file is the plain half: the figures
// as they are held in memory, what the person chooses, and the words. The app's `HealthMovementStore`
// talks to HealthKit, on iPhone and iPad only. It all works with no brain (rule 12).

/// One day's figures. Nil means nothing to show, which is not the same as none done: Health never tells
/// an app whether it was refused, so a day nobody recorded and a day Inglenook may not read look alike.
public struct MovementDay: Sendable, Hashable, Identifiable {
    /// The start of the day.
    public var day: Date
    public var steps: Int?
    /// The hours of the day with some standing in them, as an Apple Watch counts them.
    public var standHours: Int?

    public var id: Date { day }

    /// A count of none is nothing to show.
    public init(day: Date, steps: Int? = nil, standHours: Int? = nil) {
        self.day = day
        self.steps = steps.flatMap { $0 > 0 ? $0 : nil }
        self.standHours = standHours.flatMap { $0 > 0 ? $0 : nil }
    }
}

/// The last 7 days, today last. Read live and held in memory only while Inglenook is unlocked (rule 6).
/// It is deliberately not `Codable`: there is no way to write it into the vault, the lock-screen file,
/// a section for another device or an item for the family. `MovementTests` holds it to that.
public struct MovementFigures: Sendable, Hashable {
    public static let daysShown = 7

    public var days: [MovementDay]

    public init(days: [MovementDay]) {
        self.days = days.sorted { $0.day < $1.day }
    }

    /// The first day to read for the 7 days that end today.
    public static func start(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: 1 - daysShown, to: today) ?? today
    }

    /// The 7 days that end today, from what Health answered for each, keyed by the start of the day.
    public init(now: Date, steps: [Date: Int], standHours: [Date: Int], calendar: Calendar) {
        let first = Self.start(now: now, calendar: calendar)
        self.init(days: (0..<Self.daysShown).compactMap { offset in
            calendar.date(byAdding: .day, value: offset, to: first).map {
                MovementDay(day: $0, steps: steps[$0], standHours: standHours[$0])
            }
        })
    }

    public func on(_ date: Date, calendar: Calendar) -> MovementDay? {
        days.first { calendar.isDate($0.day, inSameDayAs: date) }
    }

    public var hasSteps: Bool { days.contains { $0.steps != nil } }
    /// Only an Apple Watch writes stand hours, so with any there is a watch that already reminds.
    public var hasStandHours: Bool { days.contains { $0.standHours != nil } }
}

/// What the person chose: a goal for steps, the one afternoon nudge and the reminders to stand. Kept in
/// the vault on this device only, listed in What Inglenook knows with a way to delete it, and never in
/// a copy for another device, an own-device section or anything shared (rule 6). No figure is in it.
public struct MovementSettings: Codable, Sendable, Hashable {
    public static let goalRange = 1_000...50_000
    public static let goalStep = 500
    /// Where a goal starts when the person adds one, to change. Never chosen for them.
    public static let firstGoal = 5_000
    /// The afternoon, in minutes from midnight.
    public static let walkRange = (12 * 60)...(20 * 60)
    /// Outside the quiet hours every nudge keeps to (`NudgeBuilder`).
    public static let standRange = (NudgeBuilder.quietUntilHour * 60)...(NudgeBuilder.quietFromHour * 60 - 30)
    public static let standGaps = [30, 60, 90, 120]

    /// Steps in a day. Nil until the person sets one.
    public private(set) var stepGoal: Int?
    public var walkNudge: Bool
    /// When the afternoon nudge comes, in minutes from midnight.
    public private(set) var walkAt: Int
    public var standReminders: Bool
    public private(set) var standFrom: Int
    public private(set) var standUntil: Int
    /// Minutes between two reminders.
    public private(set) var standEvery: Int
    /// 1 for Sunday to 7 for Saturday, as `Calendar` counts them.
    public private(set) var standDays: Set<Int>

    public init(stepGoal: Int? = nil, walkNudge: Bool = false, walkAt: Int = 15 * 60, standReminders: Bool = false,
                standFrom: Int = 10 * 60, standUntil: Int = 17 * 60, standEvery: Int = 60, standDays: Set<Int> = Set(2...6)) {
        self.walkNudge = walkNudge
        self.standReminders = standReminders
        self.walkAt = Self.clamped(walkAt, to: Self.walkRange)
        let from = Self.clamped(standFrom, to: Self.standRange)
        self.standFrom = from
        self.standUntil = max(from, Self.clamped(standUntil, to: Self.standRange))
        self.standEvery = Self.standGaps.contains(standEvery) ? standEvery : 60
        self.standDays = standDays.filter { (1...7).contains($0) }
        self.stepGoal = stepGoal.map { Self.clamped($0, to: Self.goalRange) }
    }

    /// Nothing set and nothing sent.
    public static let off = MovementSettings()

    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }

    public mutating func setStepGoal(_ goal: Int?) { stepGoal = goal.map { Self.clamped($0, to: Self.goalRange) } }
    public mutating func setWalkAt(_ minutes: Int) { walkAt = Self.clamped(minutes, to: Self.walkRange) }

    /// The last time follows if the first is moved past it.
    public mutating func setStandHours(from: Int? = nil, until: Int? = nil) {
        if let from { standFrom = Self.clamped(from, to: Self.standRange) }
        if let until { standUntil = Self.clamped(until, to: Self.standRange) }
        if standUntil < standFrom { standUntil = standFrom }
    }

    public mutating func setStandEvery(_ minutes: Int) { if Self.standGaps.contains(minutes) { standEvery = minutes } }

    public mutating func setStandDay(_ weekday: Int, _ on: Bool) {
        guard (1...7).contains(weekday) else { return }
        if on { standDays.insert(weekday) } else { standDays.remove(weekday) }
    }

    enum CodingKeys: String, CodingKey { case stepGoal, walkNudge, walkAt, standReminders, standFrom, standUntil, standEvery, standDays }

    /// Each part on its own: one this build can't read starts again, and nothing is switched on by it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        let fresh = Self.off
        func read<T: Decodable>(_ key: CodingKeys, or start: T) -> T { ((try? c.decodeIfPresent(T.self, forKey: key)) ?? nil) ?? start }
        self.init(stepGoal: (try? c.decodeIfPresent(Int.self, forKey: .stepGoal)) ?? nil,
                  walkNudge: read(.walkNudge, or: false), walkAt: read(.walkAt, or: fresh.walkAt),
                  standReminders: read(.standReminders, or: false), standFrom: read(.standFrom, or: fresh.standFrom),
                  standUntil: read(.standUntil, or: fresh.standUntil), standEvery: read(.standEvery, or: fresh.standEvery),
                  standDays: read(.standDays, or: fresh.standDays))
    }

    /// What Settings, Privacy, What Inglenook knows says of it, a line for each thing chosen. Empty when nothing is.
    public var listings: [String] {
        var lines: [String] = []
        if let stepGoal { lines.append("Step goal: \(MovementWords.number(stepGoal)) a day") }
        if walkNudge { lines.append("An afternoon nudge at \(MovementWords.time(walkAt))") }
        if standReminders {
            lines.append("Reminders to stand, \(MovementWords.time(standFrom)) to \(MovementWords.time(standUntil)), \(MovementWords.days(standDays))")
        }
        return lines
    }
}

/// The words for steps and standing. Kind, and only about what is there: no telling off, no streaks and
/// no comparing. Nothing to show is said as that, never as none done.
public enum MovementWords {
    public static let noSteps = "No steps to show"
    public static let noStandHours = "No stand hours to show"
    /// Apple never tells an app whether it was refused, so this covers both.
    public static let howToCheck = "If you expected some, check Inglenook in the Health app, under Sharing, Apps. Apple doesn't tell Inglenook whether it may read them, so it can't say which it is."

    /// "6,420", the same on every device.
    public static func number(_ value: Int) -> String {
        var digits = Array(String(abs(value)))
        var index = digits.count - 3
        while index > 0 {
            digits.insert(",", at: index)
            index -= 3
        }
        return (value < 0 ? "-" : "") + String(digits)
    }

    /// "09:05", from minutes after midnight.
    public static func time(_ minutes: Int) -> String {
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        return two(minutes / 60) + ":" + two(minutes % 60)
    }

    static func days(_ weekdays: Set<Int>) -> String {
        switch weekdays {
        case Set(1...7): return "every day"
        case Set(2...6): return "Monday to Friday"
        case []: return "on no day yet"
        default:
            let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
            return [2, 3, 4, 5, 6, 7, 1].filter(weekdays.contains).map { names[$0 - 1] }.joined(separator: ", ")
        }
    }

    public static func steps(_ steps: Int?) -> String {
        steps.map { "\(number($0)) \($0 == 1 ? "step" : "steps")" } ?? noSteps
    }

    public static func standHours(_ hours: Int?) -> String {
        hours.map { "\($0) stand \($0 == 1 ? "hour" : "hours")" } ?? noStandHours
    }

    public static func reached(_ steps: Int?, goal: Int?) -> Bool {
        guard let steps, let goal else { return false }
        return steps >= goal
    }

    /// Under today's steps: the goal, and that it is reached once it is. Never how far short it is.
    public static func goalLine(_ steps: Int?, goal: Int?) -> String? {
        guard let goal else { return nil }
        return reached(steps, goal: goal) ? "Goal of \(number(goal)) reached" : "Goal: \(number(goal))"
    }
}
