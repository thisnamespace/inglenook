import Foundation

// What Apple Health answers for a health plan, in memory only. None of it is `Codable`, so there is no way
// to write it into the vault, the lock-screen file, a section for another device or an item for the family.

/// A kind of activity, as few as the plan needs. The names are Inglenook's own: the app turns Apple's kinds
/// into these.
public enum ActivityKind: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case walking, running, cycling, swimming, strength, core, intervals, yoga, pilates, climbing, rowing, dance, sport, other

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .walking: "Walking"
        case .running: "Running"
        case .cycling: "Cycling"
        case .swimming: "Swimming"
        case .strength: "Strength training"
        case .core: "Core training"
        case .intervals: "Interval training"
        case .yoga: "Yoga"
        case .pilates: "Pilates"
        case .climbing: "Climbing"
        case .rowing: "Rowing"
        case .dance: "Dance"
        case .sport: "Sport"
        case .other: "Other workouts"
        }
    }

    /// Always strength work. Any other kind is when the person says so.
    public var isStrength: Bool { self == .strength || self == .core }
}

/// One workout as an app logged it.
public struct PlanWorkout: Sendable, Hashable {
    public var start: Date
    public var end: Date
    /// The time spent moving, which leaves out a pause.
    public var minutes: Int
    /// More than one once two apps' logs of it are taken as one.
    public var kinds: Set<ActivityKind>

    public init(start: Date, end: Date, minutes: Int? = nil, kind: ActivityKind) {
        self.start = start
        self.end = max(start, end)
        self.minutes = max(0, minutes ?? Int((self.end.timeIntervalSince(start) / 60).rounded()))
        self.kinds = [kind]
    }

    /// A workout two apps logged, or a phone and a watch, counted once: two that share more than half of the
    /// shorter one's time are the same. The longer is kept, with both kinds.
    public static func counted(_ workouts: [PlanWorkout]) -> [PlanWorkout] {
        var kept: [PlanWorkout] = []
        for next in workouts.sorted(by: { ($1.length, $0.start) < ($0.length, $1.start) }) {
            let same = kept.firstIndex { other in
                let shared = min(other.end, next.end).timeIntervalSince(max(other.start, next.start))
                return next.length > 0 ? shared > min(other.length, next.length) / 2 : other.start <= next.start && next.end <= other.end
            }
            if let same { kept[same].kinds.formUnion(next.kinds) } else { kept.append(next) }
        }
        return kept.sorted { $0.start < $1.start }
    }

    private var length: TimeInterval { end.timeIntervalSince(start) }
}

/// One weigh-in, in kilograms.
public struct PlanWeight: Sendable, Hashable {
    public var date: Date
    public var kilograms: Double

    public init(date: Date, kilograms: Double) {
        self.date = date
        self.kilograms = kilograms
    }
}

/// What Health answered for the plan: five weeks of activity and four of weight. Deliberately not `Codable`.
public struct PlanFigures: Sendable, Hashable {
    /// This week, and the four before it a target starts from.
    public static let weeksRead = 5

    public var workouts: [PlanWorkout]
    /// Apple's exercise minutes, by the start of the day.
    public var exerciseMinutes: [Date: Int]
    public var weights: [PlanWeight]
    /// Steps by the start of the day, for suggesting a goal from what the person does now.
    public var steps: [Date: Int]

    public init(workouts: [PlanWorkout] = [], exerciseMinutes: [Date: Int] = [:], weights: [PlanWeight] = [], steps: [Date: Int] = [:]) {
        self.workouts = PlanWorkout.counted(workouts)
        self.exerciseMinutes = exerciseMinutes.filter { $0.value > 0 }
        self.weights = weights.filter { $0.kilograms.isFinite && HealthPlanSafety.weightRange.contains($0.kilograms) }.sorted { $0.date < $1.date }
        self.steps = steps.filter { $0.value > 0 }
    }

    /// The start of the first week to read.
    public static func start(now: Date, calendar: Calendar) -> Date {
        let week = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -7 * (weeksRead - 1), to: week) ?? week
    }

    public var hasActivity: Bool { !workouts.isEmpty || !exerciseMinutes.isEmpty }

    /// The five weeks, this one last.
    /// - Parameter strength: the kinds the person counts as strength work, beyond those that always are.
    public func weeks(strength: Set<ActivityKind> = [], now: Date, calendar: Calendar) -> [PlanWeek] {
        let first = Self.start(now: now, calendar: calendar)
        return (0..<Self.weeksRead).compactMap { number in
            guard let start = calendar.date(byAdding: .day, value: number * 7, to: first),
                  let end = calendar.date(byAdding: .day, value: 7, to: start) else { return nil }
            let done = workouts.filter { $0.start >= start && $0.start < end }
            var minutes = 0
            for offset in 0..<7 {
                guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
                let logged = done.filter { calendar.isDate($0.start, inSameDayAs: day) }.reduce(0) { $0 + $1.minutes }
                // Exercise minutes already hold the workouts' own, so the larger counts and never the two together.
                minutes += max(exerciseMinutes[calendar.startOfDay(for: day)] ?? 0, logged)
            }
            let strong = done.filter { !$0.kinds.filter { $0.isStrength || strength.contains($0) }.isEmpty }
            return PlanWeek(start: start, workouts: done.count, minutes: minutes,
                            strengthDays: Set(strong.map { calendar.startOfDay(for: $0.start) }).count)
        }
    }

    /// The average of the days with any steps, over the four weeks before this one. Nil with nothing to show.
    public func usualSteps(now: Date, calendar: Calendar) -> Int? {
        let thisWeek = calendar.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let first = Self.start(now: now, calendar: calendar)
        let days = steps.filter { $0.key >= first && $0.key < thisWeek }.values
        return days.isEmpty ? nil : days.reduce(0, +) / days.count
    }
}

/// One week's totals. Nil means none recorded, which is not the same as none done.
public struct PlanWeek: Sendable, Hashable {
    public var start: Date
    public var workouts: Int?
    public var minutes: Int?
    public var strengthDays: Int?

    public init(start: Date, workouts: Int?, minutes: Int?, strengthDays: Int?) {
        func some(_ value: Int?) -> Int? { value.flatMap { $0 > 0 ? $0 : nil } }
        self.start = start
        self.workouts = some(workouts)
        self.minutes = some(minutes)
        self.strengthDays = some(strengthDays)
    }

    public var hasAny: Bool { workouts != nil || minutes != nil || strengthDays != nil }
}

/// Which way weight has been going. Worked out over at least two weeks and several weigh-ins, so one day is
/// never judged.
public enum WeightTrend: Sendable, Hashable {
    case noneRecorded
    /// Something, but not yet two weeks of it.
    case tooSoon
    /// Kilograms a week, below nothing when falling.
    case moving(Double)

    public static let days = 28
    /// How far apart the first and the last weigh-in must be, and how many days must have one.
    static let leastDays = 14
    static let leastWeighIns = 3
    /// Within this either way is level: a body's weight moves about by more than that in a day.
    static let level = 0.15

    public enum Direction: Sendable, Hashable { case falling, level, rising }

    public var direction: Direction? {
        guard case .moving(let rate) = self else { return nil }
        return abs(rate) < Self.level ? .level : rate < 0 ? .falling : .rising
    }

    public static func of(_ weights: [PlanWeight], over days: Int = days, now: Date, calendar: Calendar) -> WeightTrend {
        let first = calendar.date(byAdding: .day, value: -days, to: calendar.startOfDay(for: now)) ?? now
        // One figure a day, so three weigh-ins on a Monday don't outweigh the week.
        let byDay = Dictionary(grouping: weights.filter { $0.date >= first && $0.date <= now }) { calendar.startOfDay(for: $0.date) }
            .mapValues { $0.reduce(0) { $0 + $1.kilograms } / Double($0.count) }
        guard let start = byDay.keys.min(), let end = byDay.keys.max() else { return .noneRecorded }
        let span = calendar.dateComponents([.day], from: start, to: end).day ?? 0
        guard span >= leastDays, byDay.count >= leastWeighIns else { return .tooSoon }
        let points = byDay.map { (x: Double(calendar.dateComponents([.day], from: start, to: $0.key).day ?? 0) / 7, y: $0.value) }
        let count = Double(points.count)
        let meanX = points.reduce(0) { $0 + $1.x } / count, meanY = points.reduce(0) { $0 + $1.y } / count
        let spread = points.reduce(0) { $0 + ($1.x - meanX) * ($1.x - meanX) }
        guard spread > 0 else { return .tooSoon }
        return .moving(points.reduce(0) { $0 + ($1.x - meanX) * ($1.y - meanY) } / spread)
    }

    /// The average of the last week's weigh-ins, when there are at least two days of them.
    static func lately(_ weights: [PlanWeight], now: Date, calendar: Calendar) -> Double? {
        let first = calendar.date(byAdding: .day, value: -7, to: calendar.startOfDay(for: now)) ?? now
        let recent = weights.filter { $0.date >= first && $0.date <= now }
        guard Set(recent.map { calendar.startOfDay(for: $0.date) }).count >= 2 else { return nil }
        return recent.reduce(0) { $0 + $1.kilograms } / Double(recent.count)
    }
}
