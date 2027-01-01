import Foundation

/// When to be reminded. Off to start with. It never says one was missed, and nothing is counted.
public struct WorkoutReminders: Codable, Sendable, Hashable {
    /// After this many left alone it asks once whether to change them, and then is quiet.
    public static let mostLeft = 3
    static let gently = (title: "Time for your workout, if you'd like to", body: "Not today is fine too.")
    static let firmly = (title: "Workout time", body: "Just start with the first one.")

    static let last = "Last ask today. Even five minutes counts."
    /// The last ask, said aloud with Extra support's Stronger asks. The same words for everyone.
    public static let aloud = CheckInClip(checkInID: "workout", step: .voice, file: CheckInPlanner.clipPrefix + NudgeBuilder.key("workout", "voice", firmly.title + last) + ".caf",
                                          text: "\(firmly.title). \(last)")
    /// Later, from the reminder itself: once more, this long on.
    public static let laterAfter: TimeInterval = 60 * 60
    public static var later: MovementNudge { MovementNudge(kind: .workout, fire: Date().addingTimeInterval(laterAfter), title: gently.title, body: gently.body) }

    public var isOn = false
    /// 1 for Sunday to 7 for Saturday, as `Calendar` counts them.
    public private(set) var days: Set<Int> = []
    /// Minutes from midnight.
    public private(set) var at = 18 * 60
    /// Asks again with Extra support's Keep asking on. Their own switch, for workouts alone.
    public var mayBeFirmer = true
    /// Days that had a reminder and no answer, one after another.
    public private(set) var leftAlone = 0
    /// The last day a reminder was planned for, so each counts once.
    public private(set) var lastDay: String?
    /// "Not today", for that day only.
    public private(set) var notOn: String?

    public init() {}

    public mutating func setDay(_ day: Int, _ on: Bool) {
        guard (1...7).contains(day) else { return }
        if on { days.insert(day) } else { days.remove(day) }
        answered()
    }

    public mutating func setAt(_ minutes: Int) {
        at = min(max(minutes, NudgeBuilder.quietUntilHour * 60), NudgeBuilder.quietFromHour * 60 - 1)
        answered()
    }

    /// Started, done, put off or changed: any answer at all.
    public mutating func answered() {
        leftAlone = 0
        lastDay = nil
    }

    public mutating func notToday(now: Date, calendar: Calendar) {
        answered()
        notOn = MealDay.stamp(now, calendar: calendar)
    }

    /// Counts a day whose reminder came and had no answer. Called as Inglenook opens.
    public mutating func lookBack(done: [WorkoutDone], now: Date, calendar: Calendar) {
        guard isOn else { return }
        let today = MealDay.stamp(now, calendar: calendar)
        guard let lastDay else { self.lastDay = today; return }
        guard lastDay < today else { return }
        let trained = Set(done.map { MealDay.stamp($0.start, calendar: calendar) })
        var day = lastDay, steps = 0
        while day < today, steps < 60, let date = MealDay.date(day, calendar: calendar) {
            if days.contains(calendar.component(.weekday, from: date)) {
                if trained.contains(day) || notOn == day { leftAlone = 0 } else { leftAlone += 1 }
            }
            guard let next = calendar.date(byAdding: .day, value: 1, to: date) else { break }
            day = MealDay.stamp(next, calendar: calendar)
            steps += 1
        }
        self.lastDay = today
    }

    /// Ask once whether to change them, on the workouts page. Nothing is sent meanwhile.
    public var asksToChange: Bool { isOn && leftAlone >= Self.mostLeft }

    public var words: String {
        let names = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
        let order = [2, 3, 4, 5, 6, 7, 1].filter(days.contains).map { names[$0 - 1] }
        return order.isEmpty ? "no days chosen" : "\(Recipients.list(order)) at \(MovementWords.time(at))"
    }

    /// Those to hand to iOS for the next week. Fixed words, the same at every level, and nothing at Off.
    public func planned(firmer: Bool, done: [WorkoutDone], level: BriefingLevel, room: Int, now: Date, calendar: Calendar) -> [MovementNudge] {
        guard isOn, !asksToChange, level != .off, room > 0 else { return [] }
        let trained = Set(done.suffix(20).map { MealDay.stamp($0.start, calendar: calendar) })
        let isFirm = firmer && mayBeFirmer, today = calendar.startOfDay(for: now)
        var found: [MovementNudge] = [], left = Self.mostLeft - leftAlone
        for offset in 0..<7 where left > 0 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today), days.contains(calendar.component(.weekday, from: day)) else { continue }
            let stamp = MealDay.stamp(day, calendar: calendar)
            guard !trained.contains(stamp), notOn != stamp else { continue }
            left -= 1
            // Once, or again after 15 minutes and 30 more, and never in the quiet hours.
            let asks: [Int] = isFirm ? [0, 15, 45] : [0]
            for index in asks.indices {
                let after = asks[index]
                // A later ask is never past 8 in the evening, unless they chose a later time themselves.
                let latest = index == 0 || at >= 20 * 60 ? NudgeBuilder.quietFromHour : 20
                guard at + after < latest * 60 else { continue }
                guard let fire = calendar.date(bySettingHour: (at + after) / 60, minute: (at + after) % 60, second: 0, of: day), fire > now else { continue }
                let words = isFirm ? Self.firmly : Self.gently
                found.append(MovementNudge(kind: .workout, fire: fire, title: words.title, body: index == 2 ? Self.last : words.body))
            }
        }
        return Array(found.prefix(room))
    }

    enum CodingKeys: String, CodingKey { case isOn, days, at, mayBeFirmer, leftAlone, lastDay, notOn }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isOn = try c.decodeIfPresent(Bool.self, forKey: .isOn) ?? false
        days = Set((try c.decodeIfPresent([Int].self, forKey: .days) ?? []).filter { (1...7).contains($0) })
        mayBeFirmer = try c.decodeIfPresent(Bool.self, forKey: .mayBeFirmer) ?? true
        setAt(try c.decodeIfPresent(Int.self, forKey: .at) ?? 18 * 60)
        leftAlone = try c.decodeIfPresent(Int.self, forKey: .leftAlone) ?? 0
        lastDay = try c.decodeIfPresent(String.self, forKey: .lastDay)
        notOn = try c.decodeIfPresent(String.self, forKey: .notOn)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isOn, forKey: .isOn)
        try c.encode(days.sorted(), forKey: .days)
        try c.encode(at, forKey: .at)
        try c.encode(mayBeFirmer, forKey: .mayBeFirmer)
        try c.encode(leftAlone, forKey: .leftAlone)
        try c.encodeIfPresent(lastDay, forKey: .lastDay)
        try c.encodeIfPresent(notOn, forKey: .notOn)
    }
}
