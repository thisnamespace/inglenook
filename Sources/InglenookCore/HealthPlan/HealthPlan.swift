import Foundation

// A health plan (Michael's yes in principle, 28 Dec 2026): one adult's own goal, with a few weekly targets
// they chose, set beside what Apple Health holds. Off until started, for the adult whose device this is,
// and all of it plain code, so it works with no brain (rule 12). This file is what the person chose. What
// Health answers is in `PlanFigures`, the limits are in `HealthPlanSafety` and the words in `PlanReview`.

/// What the plan is for.
public enum HealthGoal: String, Codable, Sendable, CaseIterable, Hashable, Identifiable {
    case lose, maintain, bulk

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .lose: "Lose weight"
        case .maintain: "Maintain my weight"
        case .bulk: "Bulk"
        }
    }
}

/// What a week aims for. Nil is no target for that. Steps have none here: the plan uses the daily goal in
/// `MovementSettings`, so there is only ever one.
public struct PlanTargets: Codable, Sendable, Hashable {
    public static let workoutRange = 1...14
    public static let minuteRange = 10...600
    public static let minuteStep = 10
    public static let strengthRange = 1...7

    public private(set) var workouts: Int?
    public private(set) var minutes: Int?
    public private(set) var strengthDays: Int?

    public init(workouts: Int? = nil, minutes: Int? = nil, strengthDays: Int? = nil) {
        self.workouts = workouts.map { Self.clamped($0, to: Self.workoutRange) }
        self.minutes = minutes.map { Self.clamped($0, to: Self.minuteRange) }
        self.strengthDays = strengthDays.map { Self.clamped($0, to: Self.strengthRange) }
    }

    public static let none = PlanTargets()

    private static func clamped(_ value: Int, to range: ClosedRange<Int>) -> Int { min(max(value, range.lowerBound), range.upperBound) }

    enum CodingKeys: String, CodingKey { case workouts, minutes, strengthDays }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read(_ key: CodingKeys) -> Int? { (try? c.decodeIfPresent(Int.self, forKey: key)) ?? nil }
        self.init(workouts: read(.workouts), minutes: read(.minutes), strengthDays: read(.strengthDays))
    }

    /// "3 workouts, 90 active minutes and 1 strength day a week". Nil with none set.
    public var line: String? {
        let parts = [workouts.map { PlanWords.count($0, "workout") }, minutes.map { "\($0) active minutes" },
                     strengthDays.map { PlanWords.count($0, "strength day") }].compactMap { $0 }
        return parts.isEmpty ? nil : Recipients.list(parts) + " a week"
    }
}

/// What the person chose for their plan. Kept in the vault on this device only, listed in What Inglenook
/// knows with a way to delete it, and never in a copy for another device, an own-device section or
/// anything shared (rule 6). Nothing here was read from Apple Health: a height or weight typed to check a
/// goal is used once and not kept.
public struct HealthPlanSettings: Codable, Sendable, Hashable {
    /// Outside the quiet hours every nudge keeps to (`NudgeBuilder`).
    public static let reviewRange = (NudgeBuilder.quietUntilHour * 60)...(NudgeBuilder.quietFromHour * 60 - 30)

    /// Nil until a plan is started. `start` is the only way to set one, and it checks first.
    public private(set) var goal: HealthGoal?
    /// "Pause my plan". Nothing is said about it and nothing is sent until it is taken off.
    public var paused: Bool
    public var targets: PlanTargets
    /// A weight to stop losing at, in kilograms, as the person typed it.
    public private(set) var goalWeight: Double?
    /// The lowest weight the plan will encourage, in kilograms: the bottom of the healthy range for the
    /// height typed at set-up. Only for losing weight.
    public private(set) var lowest: Double?
    /// How fast the person chose to gain, as a percentage of their weight. Only for Bulk, where there is always one.
    public private(set) var gainRate: GainRate?
    /// Activities the person counts as strength work, beyond those that always are (`ActivityKind`).
    public private(set) var strengthKinds: Set<ActivityKind>
    /// The person's figures are out of sight, and the plan says nothing to encourage them, until they
    /// choose to show them. Their own switch, and set when words about an eating disorder are typed or
    /// said (`EatingSupport`). It never says which.
    public var numbersHidden: Bool
    /// The day the week is looked back on, 1 for Sunday to 7 for Saturday, as `Calendar` counts them.
    public private(set) var reviewDay: Int
    public var reviewNudge: Bool
    /// When its nudge comes, in minutes from midnight.
    public private(set) var reviewAt: Int
    /// The first day of the week a suggestion was last answered in, so it isn't made twice.
    public var answeredWeek: String?
    /// Another adult's goal or portion, typed in by hand, for their plate at the family's meals. Change one
    /// with `setAdult`.
    public private(set) var otherAdults: [OtherAdult] = []
    /// "Use my goal in meal plans": the brain chosen for Meal ideas may be told the goal and portion of each
    /// adult who agreed (`MealGoalNote`). Off until switched on.
    public private(set) var usesGoalInMealPlans = false
    /// Which company was agreed to for that, and the exact words.
    public private(set) var goalConsent: MealGoalConsent?

    public init(targets: PlanTargets = .none, paused: Bool = false, strengthKinds: Set<ActivityKind> = [], numbersHidden: Bool = false,
                reviewDay: Int = 1, reviewNudge: Bool = false, reviewAt: Int = 18 * 60, answeredWeek: String? = nil) {
        self.targets = targets
        self.paused = paused
        self.strengthKinds = strengthKinds.filter { !$0.isStrength }
        self.numbersHidden = numbersHidden
        self.reviewDay = (1...7).contains(reviewDay) ? reviewDay : 1
        self.reviewNudge = reviewNudge
        self.reviewAt = min(max(reviewAt, Self.reviewRange.lowerBound), Self.reviewRange.upperBound)
        self.answeredWeek = answeredWeek
    }

    /// No plan.
    public static let off = HealthPlanSettings()

    public var isOn: Bool { goal != nil }
    /// On, not paused and not hidden: the only time anything is suggested, sent or fitted to it.
    public var isActive: Bool { isOn && !paused && !numbersHidden }

    /// Starts a plan, or changes its goal. Nothing changes when `HealthPlanSafety` refuses.
    public mutating func start(_ request: HealthPlanRequest, person: FamilyProfile?, now: Date, calendar: Calendar) throws {
        if let refusal = HealthPlanSafety.refusal(of: request, person: person, now: now, calendar: calendar) { throw refusal }
        goal = request.goal
        goalWeight = request.goal == .lose ? request.goalWeight : nil
        lowest = request.goal == .lose ? request.height.map(HealthPlanSafety.lowestHealthyWeight(height:)) : nil
        gainRate = request.goal == .bulk ? (request.gainRate ?? gainRate ?? GainRate.start) : nil
        paused = false
        answeredWeek = nil
    }

    /// Ends the plan. That the figures are hidden is kept: ending a plan isn't asking to see them.
    public mutating func end() {
        let hidden = numbersHidden
        self = .off
        numbersHidden = hidden
    }

    /// Nothing for any goal but Bulk.
    public mutating func setGainRate(_ rate: GainRate) { if goal == .bulk { gainRate = rate } }

    public mutating func setStrength(_ kind: ActivityKind, _ on: Bool) {
        guard !kind.isStrength else { return }
        if on { strengthKinds.insert(kind) } else { strengthKinds.remove(kind) }
    }

    public mutating func setReviewDay(_ weekday: Int) { if (1...7).contains(weekday) { reviewDay = weekday } }
    public mutating func setReviewAt(_ minutes: Int) {
        reviewAt = min(max(minutes, Self.reviewRange.lowerBound), Self.reviewRange.upperBound)
    }

    // MARK: Meals that fit it

    /// Sets another adult's goal or portion, or takes them off with nothing set.
    public mutating func setAdult(_ adult: OtherAdult) {
        let isEmpty = adult.goal == nil && adult.portion == nil
        guard let index = otherAdults.firstIndex(where: { $0.id == adult.id }) else {
            if !isEmpty { otherAdults.append(adult) }
            return
        }
        if isEmpty { otherAdults.remove(at: index) } else { otherAdults[index] = adult }
    }

    public func adult(_ id: UUID) -> OtherAdult? { otherAdults.first { $0.id == id } }

    /// Someone whose profile was deleted.
    public mutating func forget(person: UUID) { otherAdults.removeAll { $0.id == person } }

    /// Switches "Use my goal in meal plans" on. For a brain off the device, only with what was agreed to.
    public mutating func useGoalInMealPlans(agreed consent: MealGoalConsent?) {
        usesGoalInMealPlans = true
        goalConsent = consent
    }

    public mutating func stopUsingGoalInMealPlans() {
        usesGoalInMealPlans = false
        goalConsent = nil
    }

    /// The other adults' choices for What Inglenook knows: "Robin: one and a half portions".
    public func adultListings(people: [FamilyProfile]) -> [String] {
        otherAdults.compactMap { adult in
            people.first { $0.id == adult.id }.flatMap { person in adult.words.map { "\(person.name): \($0), as you typed it" } }
        } + (usesGoalInMealPlans ? ["Your goal is used in meal ideas" + (goalConsent.map { ", and goes to \(ConsentBook.recipient($0.brain)) with them" } ?? "")] : [])
    }

    enum CodingKeys: String, CodingKey {
        case goal, paused, targets, goalWeight, lowest, gainRate, strengthKinds, numbersHidden, reviewDay, reviewNudge, reviewAt, answeredWeek
        case otherAdults, usesGoalInMealPlans, goalConsent
    }

    /// Each part on its own: one this build can't read starts again, and nothing is switched on by it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        func read<T: Decodable>(_ type: T.Type, _ key: CodingKeys) -> T? { (try? c.decodeIfPresent(type, forKey: key)) ?? nil }
        let fresh = Self.off
        self.init(targets: read(PlanTargets.self, .targets) ?? .none, paused: read(Bool.self, .paused) ?? false,
                  strengthKinds: Set((read([String].self, .strengthKinds) ?? []).compactMap(ActivityKind.init(rawValue:))),
                  numbersHidden: read(Bool.self, .numbersHidden) ?? false, reviewDay: read(Int.self, .reviewDay) ?? fresh.reviewDay,
                  reviewNudge: read(Bool.self, .reviewNudge) ?? false, reviewAt: read(Int.self, .reviewAt) ?? fresh.reviewAt,
                  answeredWeek: read(String.self, .answeredWeek))
        goal = read(HealthGoal.self, .goal)
        // Without the limit it was started with, a plan to lose weight isn't one Inglenook will follow.
        lowest = read(Double.self, .lowest)
        if goal == .lose, lowest == nil { goal = nil }
        goalWeight = goal == .lose ? read(Double.self, .goalWeight) : nil
        // A plan to bulk from before there was a rate starts where a new one does.
        gainRate = goal == .bulk ? (read(GainRate.self, .gainRate) ?? GainRate.start) : nil
        otherAdults = (read([Lenient<OtherAdult>].self, .otherAdults) ?? []).compactMap(\.value)
        usesGoalInMealPlans = read(Bool.self, .usesGoalInMealPlans) ?? false
        goalConsent = read(MealGoalConsent.self, .goalConsent)
    }

    /// What Settings, Privacy, What Inglenook knows says of it, a line for each thing chosen. Empty when nothing is.
    public var listings: [String] {
        var lines: [String] = []
        if let goal { lines.append("Goal: \(goal.label.lowercased())" + (paused ? ", paused" : "")) }
        if !numbersHidden {
            if let goalWeight { lines.append("The weight you chose to stop at: \(PlanWords.kilograms(goalWeight))") }
            if let lowest { lines.append("The lowest weight the plan will encourage: \(PlanWords.kilograms(lowest))") }
            if let gainRate { lines.append("How fast you chose to gain: \(gainRate.words)") }
            if let line = targets.line { lines.append("Targets: \(line)") }
        }
        if !strengthKinds.isEmpty {
            lines.append("Counted as strength work: " + Recipients.list(ActivityKind.allCases.filter(strengthKinds.contains).map { $0.label.lowercased() }))
        }
        if reviewNudge { lines.append("A look back at the week, at \(MovementWords.time(reviewAt))") }
        if numbersHidden { lines.append("Your health numbers are hidden") }
        return lines
    }
}
