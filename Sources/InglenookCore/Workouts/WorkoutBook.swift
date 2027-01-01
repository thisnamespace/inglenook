import Foundation

/// What someone wants from it. Nothing here is about weight or looks.
public enum WorkoutGoal: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case startGently, getStronger, keepStrong

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .startGently: "Start gently"
        case .getStronger: "Get stronger"
        case .keepStrong: "Keep up what I have"
        }
    }

    var sets: Int { self == .startGently ? 2 : 3 }
}

/// An exercise as a plan asks for it next time.
public struct PlannedExercise: Codable, Sendable, Hashable, Identifiable {
    public var exercise: String
    public var sets: Int
    public var low: Int
    public var high: Int
    /// In kilograms. Nil until the person has picked one, and for an exercise with no weight.
    public var weight: Double?

    public var id: String { exercise }
    public var known: WorkoutExercise? { WorkoutExercise.named(exercise) }

    public init(exercise: String, sets: Int, low: Int, high: Int, weight: Double? = nil) {
        self.exercise = exercise
        self.sets = sets
        self.low = low
        self.high = high
        self.weight = weight
    }

    /// "3 sets of 8 to 12, at 10 kg".
    public var words: String {
        let amount = low == high ? "\(low)" : "\(low) to \(high)"
        let unit = known?.measure == .seconds ? " seconds" : ""
        return "\(PlanWords.count(sets, "set")) of \(amount)\(unit)" + (weight.map { ", at \(WorkoutBook.kilograms($0))" } ?? "")
    }
}

public struct PlannedWorkout: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    /// "Workout A". Always Inglenook's own words.
    public var name: String
    public var exercises: [PlannedExercise]

    public init(id: UUID = UUID(), name: String, exercises: [PlannedExercise]) {
        self.id = id
        self.name = name
        self.exercises = exercises
    }
}

public struct WorkoutPlan: Codable, Sendable, Hashable {
    public static let most = 4

    public var workouts: [PlannedWorkout]
    public let made: Date
    /// "Claude", or nil for Inglenook's own.
    public let draftedBy: String?

    public init(workouts: [PlannedWorkout], made: Date, draftedBy: String? = nil) {
        self.workouts = workouts
        self.made = made
        self.draftedBy = draftedBy
    }
}

public enum WorkoutFeeling: String, Codable, Sendable, CaseIterable, Identifiable {
    case easy, right, hard

    public var id: String { rawValue }
    public var label: String { switch self { case .easy: "Easy"; case .right: "About right"; case .hard: "Hard" } }
}

/// One session as it was recorded. What was typed or tapped, and never anything read from Apple Health.
public struct WorkoutDone: Codable, Sendable, Hashable, Identifiable {
    public struct Lift: Codable, Sendable, Hashable, Identifiable {
        public var exercise: String
        public var weight: Double?
        /// Repetitions or seconds, a set each.
        public var sets: [Int]
        /// It hurt, so it comes out of the plan. Kept as that and no more.
        public var cameOut: Bool

        public var id: String { exercise }

        public init(exercise: String, weight: Double? = nil, sets: [Int], cameOut: Bool = false) {
            self.exercise = exercise
            self.weight = weight
            self.sets = sets
            self.cameOut = cameOut
        }
    }

    public let id: UUID
    public let workout: PlannedWorkout.ID
    public let name: String
    public let start: Date
    public let end: Date
    public var lifts: [Lift]
    public var feeling: WorkoutFeeling
    /// It asked for a set less of each, so it says nothing about what comes next. Nil in most.
    public let wasEasier: Bool?

    public init(id: UUID = UUID(), workout: PlannedWorkout.ID, name: String, start: Date, end: Date, lifts: [Lift], feeling: WorkoutFeeling, wasEasier: Bool = false) {
        self.id = id
        self.workout = workout
        self.name = name
        self.start = start
        self.end = end
        self.lifts = lifts
        self.feeling = feeling
        self.wasEasier = wasEasier ? true : nil
    }
}

/// A session part-way through, kept as each set is, so nothing is lost when the phone sleeps between two.
public struct WorkoutUnderWay: Codable, Sendable, Hashable {
    /// Carried on by itself for this long after the last set. Then it waits on the page.
    public static let fresh: TimeInterval = 3 * 60 * 60

    public let workout: PlannedWorkout
    public let isEasier: Bool
    public let start: Date
    public var lifts: [WorkoutDone.Lift]
    /// Which exercise is on screen.
    public var place: Int
    public var touched: Date

    public init(_ workout: PlannedWorkout, isEasier: Bool, now: Date) {
        self.workout = workout
        self.isEasier = isEasier
        start = now
        lifts = workout.exercises.map { WorkoutDone.Lift(exercise: $0.exercise, weight: $0.weight, sets: []) }
        place = 0
        touched = now
    }

    public var hasSomething: Bool { lifts.contains { !$0.sets.isEmpty || $0.cameOut } }

    /// What is kept once it is finished. It ends with its last set when that was long ago.
    public func done(_ feeling: WorkoutFeeling, now: Date) -> WorkoutDone {
        WorkoutDone(workout: workout.id, name: workout.name, start: start, end: max(start, now.timeIntervalSince(touched) > 20 * 60 ? touched : now), lifts: lifts, feeling: feeling, wasEasier: isEasier)
    }
}

public enum WorkoutProblem: Error, Equatable, Sendable, LocalizedError {
    case askFirst, notAnAdult, nothingPossible, nothingDone, gone

    public var errorDescription: String? {
        switch self {
        case .askFirst: HealthPlanSafety.askFirstWords
        case .notAnAdult: "Home workouts are for adults. Say which adult you are in People first."
        case .nothingPossible: "There's nothing left to do with that kit once those movements are out. Add some kit, or put a movement back."
        case .nothingDone: "Record at least one set first."
        case .gone: "That workout isn't in your plan any more."
        }
    }
}

/// One adult's home workouts. In the vault on this device only: never in a copy for another device, never shared, and
/// never outside the lock (rule 6).
public struct WorkoutBook: Codable, Sendable, Hashable {
    public static let daysRange = 1...6
    public static let minuteChoices = [15, 20, 30, 45, 60]
    public static let mostDone = 1_000
    public static let mostWeights = 30
    public static let weightRange = 0.5...300.0
    public static let empty = WorkoutBook()

    public var kit: Set<WorkoutKit> = []
    /// The weights they have of each, in kilograms, lightest first.
    public private(set) var weights: [WorkoutKit: [Double]] = [:]
    public var goal = WorkoutGoal.startGently
    public private(set) var days = 2
    public private(set) var minutes = 20
    public var leaveOut: Set<WorkoutAvoid> = []
    /// Nil until one has been started.
    public private(set) var plan: WorkoutPlan?
    /// Oldest first.
    public private(set) var done: [WorkoutDone] = []
    /// Exercises that hurt. None comes back unless the person puts it back.
    public private(set) var out: Set<String> = []
    public var reminders = WorkoutReminders()
    /// A finished one is written to Apple Health: its kind, its start and its end.
    public var savesToHealth = false
    public var underWay: WorkoutUnderWay?

    public init() {}

    public struct Point: Sendable, Hashable, Identifiable {
        public let day: Date
        public let best: Double
        public var id: Date { day }
    }

    public mutating func setKit(_ one: WorkoutKit, _ on: Bool) { if on { kit.insert(one) } else { kit.remove(one) } }
    public mutating func setLeaveOut(_ one: WorkoutAvoid, _ on: Bool) { if on { leaveOut.insert(one) } else { leaveOut.remove(one) } }

    /// Starts the next one, or goes on with the one under way.
    public mutating func begin(now: Date) {
        guard underWay == nil, let next else { return }
        let today = WorkoutProgress.today(next, after: done.map(\.start), now: now)
        underWay = WorkoutUnderWay(today.workout, isEasier: today.isEasier, now: now)
        reminders.answered()
    }

    /// One exercise's best set each time, oldest first, for a line: kilograms where it has a weight, or how many.
    public func line(_ exercise: String) -> [Point] {
        let found = done.compactMap { session in session.lifts.first { $0.exercise == exercise && !$0.sets.isEmpty }.map { (session.start, $0) } }
        let isWeighed = found.contains { $0.1.weight != nil }
        return found.compactMap { day, lift in
            let best = isWeighed ? lift.weight : lift.sets.max().map(Double.init)
            return best.map { Point(day: day, best: $0) }
        }
    }

    /// Everything that has been done at least once, by name.
    public var exercisesDone: [WorkoutExercise] {
        let ids = Set(done.flatMap { $0.lifts.filter { !$0.sets.isEmpty }.map(\.exercise) })
        return WorkoutExercise.all.filter { ids.contains($0.id) }
    }

    /// What could take one's place in a workout: the same part, and not in it already.
    public func others(for exercise: String, in workout: PlannedWorkout) -> [WorkoutExercise] {
        guard let known = WorkoutExercise.named(exercise) else { return [] }
        let there = Set(workout.exercises.map(\.exercise))
        return possible.filter { $0.pattern == known.pattern && !there.contains($0.id) }
    }

    /// As strength sessions for a health plan's week. `PlanWorkout.counted` counts one Apple Health has as well once.
    public func planWorkouts(since start: Date) -> [PlanWorkout] {
        done.filter { $0.start >= start && $0.lifts.contains { !$0.sets.isEmpty } }.map { PlanWorkout(start: $0.start, end: $0.end, kind: .strength) }
    }

    public var isOn: Bool { plan != nil }

    /// What a plan may be made of.
    public var possible: [WorkoutExercise] { WorkoutExercise.possible(with: kit, leavingOut: leaveOut).filter { !out.contains($0.id) } }

    public mutating func setDays(_ days: Int) { self.days = min(max(days, Self.daysRange.lowerBound), Self.daysRange.upperBound) }
    public mutating func setMinutes(_ minutes: Int) { self.minutes = Self.minuteChoices.min { abs($0 - minutes) < abs($1 - minutes) } ?? 20 }

    public mutating func setWeights(_ typed: [Double], for kit: WorkoutKit) {
        let kept = Set(typed.filter { Self.weightRange.contains($0) }.map { ($0 * 4).rounded() / 4 }).sorted().prefix(Self.mostWeights)
        weights[kit] = kept.isEmpty ? nil : Array(kept)
    }

    /// "5, 7.5 and 10" or "5 7.5 10", as it was typed.
    public static func weights(in text: String) -> [Double] {
        text.split { !($0.isNumber || $0 == ".") }.compactMap { Double($0) }
    }

    public static func kilograms(_ weight: Double) -> String {
        weight == weight.rounded() ? "\(Int(weight)) kg" : "\(String(format: weight * 2 == (weight * 2).rounded() ? "%.1f" : "%.2f", weight)) kg"
    }

    /// Starts a plan the person has looked over. Only an adult, and only once what comes first has been answered.
    public mutating func start(_ plan: WorkoutPlan, person: FamilyProfile?, anyApply: Bool?, hasAsked: Bool, now: Date, calendar: Calendar) throws {
        guard let person, HealthPlanSafety.isAdult(person, now: now, calendar: calendar) else { throw WorkoutProblem.notAnAdult }
        // Answered for the first plan. The answer isn't kept.
        if !isOn { guard let anyApply, !anyApply || hasAsked else { throw WorkoutProblem.askFirst } }
        let allowed = Set(possible.map(\.id))
        let workouts = plan.workouts.filter { !$0.exercises.isEmpty && $0.exercises.allSatisfy { allowed.contains($0.exercise) } }
        guard !workouts.isEmpty, workouts.count == plan.workouts.count, workouts.count <= WorkoutPlan.most else { throw WorkoutProblem.nothingPossible }
        self.plan = plan
        underWay = nil
    }

    /// Ends the plan. What was done stays until it is deleted.
    public mutating func end() {
        plan = nil
        underWay = nil
        reminders.isOn = false
    }

    public mutating func deleteEverything() { self = .empty }
    public mutating func deleteDone(_ id: WorkoutDone.ID) { done.removeAll { $0.id == id } }
    public mutating func putBack(_ exercise: String) { out.remove(exercise) }

    /// The one that comes next: they take turns.
    public var next: PlannedWorkout? {
        guard let plan, !plan.workouts.isEmpty else { return nil }
        guard let last = done.last, let index = plan.workouts.firstIndex(where: { $0.id == last.workout }) else { return plan.workouts.first }
        return plan.workouts[(index + 1) % plan.workouts.count]
    }

    /// What it was last time.
    public func last(_ exercise: String) -> WorkoutDone.Lift? { done.last { $0.lifts.contains { $0.exercise == exercise && !$0.sets.isEmpty } }?.lifts.first { $0.exercise == exercise } }

    /// Swaps one exercise of the plan for another that works the same part.
    public mutating func swap(_ exercise: String, for other: String, in workout: PlannedWorkout.ID) throws {
        guard var plan, let index = plan.workouts.firstIndex(where: { $0.id == workout }),
              let place = plan.workouts[index].exercises.firstIndex(where: { $0.exercise == exercise }),
              let new = possible.first(where: { $0.id == other }), !plan.workouts[index].exercises.contains(where: { $0.exercise == other }) else { throw WorkoutProblem.gone }
        plan.workouts[index].exercises[place] = PlannedExercise(exercise: new.id, sets: plan.workouts[index].exercises[place].sets, low: new.range.lowerBound, high: new.range.upperBound,
                                                                weight: last(new.id)?.weight)
        self.plan = plan
    }

    /// Keeps a session and sets what its exercises ask for next time. Returns what changed, in words for the screen.
    @discardableResult
    public mutating func finish(_ session: WorkoutDone) throws -> [String] {
        var session = session
        session.lifts = session.lifts.filter { !$0.sets.isEmpty || $0.cameOut }.map { lift in
            var lift = lift
            lift.sets = lift.sets.prefix(10).map { min(max($0, 0), 600) }
            return lift
        }
        guard session.lifts.contains(where: { !$0.sets.isEmpty || $0.cameOut }) else { throw WorkoutProblem.nothingDone }
        guard var plan, let index = plan.workouts.firstIndex(where: { $0.id == session.workout }) else { throw WorkoutProblem.gone }
        let before = done
        underWay = nil
        reminders.answered()
        done = Array((done + [session]).suffix(Self.mostDone))
        var said: [String] = []
        for lift in session.lifts {
            guard let place = plan.workouts[index].exercises.firstIndex(where: { $0.exercise == lift.exercise }), let known = WorkoutExercise.named(lift.exercise) else { continue }
            if lift.cameOut {
                out.insert(lift.exercise)
                for one in plan.workouts.indices { plan.workouts[one].exercises.removeAll { $0.exercise == lift.exercise } }
                said.append("\(known.name) has come out of your plan. If it keeps hurting, see your GP or a physiotherapist.")
                continue
            }
            guard session.wasEasier != true else { continue }
            let asked = plan.workouts[index].exercises[place]
            let earlier = before.last { $0.wasEasier != true && $0.lifts.contains { $0.exercise == lift.exercise && !$0.sets.isEmpty } }
            let next = WorkoutProgress.next(asked, lift: lift, feeling: session.feeling, before: earlier, weights: known.load.flatMap { weights[$0] } ?? [],
                                            harder: known.harder.flatMap { id in possible.first { $0.id == id } }, others: Set(plan.workouts[index].exercises.map(\.exercise)))
            plan.workouts[index].exercises[place] = next.planned
            if let words = next.words { said.append(words) }
        }
        plan.workouts.removeAll(where: \.exercises.isEmpty)
        self.plan = plan.workouts.isEmpty ? nil : plan
        return said
    }

    /// For What Inglenook knows.
    public var listings: [String] {
        var lines: [String] = []
        if !kit.isEmpty {
            lines.append("At home: " + Recipients.list(WorkoutKit.allCases.filter(kit.contains).map { one in
                one.label.lowercased() + (weights[one].map { " (\($0.map(Self.kilograms).joined(separator: ", ")))" } ?? "")
            }))
        }
        if !leaveOut.isEmpty { lines.append("Left out: " + Recipients.list(WorkoutAvoid.allCases.filter(leaveOut.contains).map { $0.label.lowercased() })) }
        if !out.isEmpty { lines.append("Out of your plan: " + Recipients.list(out.compactMap { WorkoutExercise.named($0)?.name.lowercased() }.sorted())) }
        if let plan { lines.append("\(goal.label), \(PlanWords.count(days, "day")) a week, \(minutes) minutes. Drafted by \(plan.draftedBy ?? "Inglenook")") }
        if underWay != nil { lines.append("One workout part-way through") }
        if !done.isEmpty { lines.append("\(PlanWords.count(done.count, "workout")) recorded") }
        if reminders.isOn { lines.append("Reminders: \(reminders.words)") }
        return lines
    }

    enum CodingKeys: String, CodingKey { case kit, weights, goal, days, minutes, leaveOut, plan, done, out, reminders, savesToHealth, underWay }

    /// Each part on its own: one this build can't read starts again.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> T? { (try? c.decodeIfPresent(type, forKey: key)) ?? nil }
        kit = Set((read([String].self, .kit) ?? []).compactMap(WorkoutKit.init(rawValue:)))
        for (key, value) in read([String: [Double]].self, .weights) ?? [:] { if let one = WorkoutKit(rawValue: key) { setWeights(value, for: one) } }
        goal = read(WorkoutGoal.self, .goal) ?? .startGently
        setDays(read(Int.self, .days) ?? 2)
        setMinutes(read(Int.self, .minutes) ?? 20)
        leaveOut = Set((read([String].self, .leaveOut) ?? []).compactMap(WorkoutAvoid.init(rawValue:)))
        plan = read(WorkoutPlan.self, .plan)
        done = (read([Lenient<WorkoutDone>].self, .done) ?? []).compactMap(\.value)
        out = Set(read([String].self, .out) ?? [])
        reminders = read(WorkoutReminders.self, .reminders) ?? WorkoutReminders()
        savesToHealth = read(Bool.self, .savesToHealth) ?? false
        underWay = read(WorkoutUnderWay.self, .underWay)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(kit.map(\.rawValue).sorted(), forKey: .kit)
        try c.encode(Dictionary(uniqueKeysWithValues: weights.map { ($0.key.rawValue, $0.value) }), forKey: .weights)
        try c.encode(goal, forKey: .goal)
        try c.encode(days, forKey: .days)
        try c.encode(minutes, forKey: .minutes)
        try c.encode(leaveOut.map(\.rawValue).sorted(), forKey: .leaveOut)
        try c.encodeIfPresent(plan, forKey: .plan)
        try c.encode(done, forKey: .done)
        try c.encode(out.sorted(), forKey: .out)
        try c.encode(reminders, forKey: .reminders)
        try c.encode(savesToHealth, forKey: .savesToHealth)
        try c.encodeIfPresent(underWay, forKey: .underWay)
    }
}
