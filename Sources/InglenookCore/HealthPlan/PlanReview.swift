import Foundation

/// The words for a health plan. Kind, and only about what is there: no telling off, no runs of days, no
/// comparing with anyone, and never how much is left to do or to eat. Nothing to show is "none recorded".
public enum PlanWords {
    public static let noneRecorded = "None recorded"
    public static let hidden = "Your health numbers are hidden. You can show them again in your health plan."

    public static func count(_ number: Int, _ thing: String) -> String { "\(number) \(thing)\(number == 1 ? "" : "s")" }

    /// "72.5 kg".
    public static func kilograms(_ weight: Double) -> String {
        let tenths = Int((weight * 10).rounded())
        return tenths % 10 == 0 ? "\(tenths / 10) kg" : "\(tenths / 10).\(tenths % 10) kg"
    }

    /// "2 of 3 workouts, 80 of 90 active minutes, 1 strength day". A target reached is said as reached, and
    /// what isn't recorded as that.
    public static func week(_ week: PlanWeek, targets: PlanTargets) -> String {
        guard week.hasAny else { return noneRecorded }
        func part(_ done: Int?, _ target: Int?, _ thing: String, _ things: String) -> String? {
            guard let done else { return target == nil ? nil : "\(things): none recorded" }
            guard let target else { return "\(done) \(done == 1 ? thing : things)" }
            if done > target { return "\(done) \(things), past the \(target) you chose" }
            return "\(done) of \(target) \(target == 1 ? thing : things)"
        }
        return [part(week.workouts, targets.workouts, "workout", "workouts"),
                part(week.minutes, targets.minutes, "active minute", "active minutes"),
                part(week.strengthDays, targets.strengthDays, "strength day", "strength days")].compactMap { $0 }.joined(separator: ", ")
    }

    /// The trend in a line, with what the goal makes of it. For bulking it is the trend alone:
    /// the rate is the person's own and is shown beside it, with nothing said of whether they are keeping to it.
    public static func weight(_ trend: WeightTrend, goal: HealthGoal?) -> String {
        guard case .moving(let rate) = trend, let direction = trend.direction else {
            return trend == .noneRecorded ? "Weight: none recorded in the last 4 weeks" : "Weight: not enough yet for a trend. It takes a few weigh-ins over two weeks."
        }
        let pace = kilograms(abs(rate))
        let trendWords = switch direction {
        case .level: "Roughly level over the last few weeks"
        case .falling: "Falling by about \(pace) a week over the last few weeks"
        case .rising: "Rising by about \(pace) a week over the last few weeks"
        }
        switch (goal, direction) {
        case (.lose, .falling) where -rate <= HealthPlanSafety.mostAWeek: return trendWords + ", a steady pace."
        case (.maintain, .level): return trendWords + ", as you chose."
        case (.lose, .level), (.lose, .rising), (.maintain, .falling), (.maintain, .rising):
            return trendWords + ". Weight moves about for many reasons, so give it time."
        default: return trendWords + "."
        }
    }

    public static let weightNote = "A trend over at least two weeks, never one day."
}

/// One thing to try, for the person to take or leave. Nothing changes until they do.
public struct PlanSuggestion: Sendable, Hashable {
    public enum Why: Sendable, Hashable {
        /// The first targets, from the last four weeks.
        case start
        /// The first targets, with nothing recorded to start from.
        case startSmall
        /// A small step up, after a week that reached them.
        case more
        /// A smaller target, after a week that was hard to fit in.
        case less
    }

    public var why: Why
    public var targets: PlanTargets
    /// Steps a day, only with the first targets and only where there are some to start from.
    public var steps: Int?

    public var words: String {
        let line = targets.line ?? ""
        let steps = steps.map { ", with \(MovementWords.number($0)) steps a day" } ?? ""
        return switch why {
        case .startSmall: "Nothing is recorded for the last four weeks, so a small start could be \(line)\(steps)."
        case .start: "From your last four weeks, a place to start could be \(line)\(steps)."
        case .more: "Last week went the way you planned. If you'd like a little more, try \(line)."
        case .less: "Some weeks are fuller than others. An easier target may suit you better: \(line)."
        }
    }
}

/// The plan as it stands: this week, last week, the weight trend and at most one suggestion.
public struct PlanReview: Sendable, Hashable {
    public var thisWeek: PlanWeek
    public var lastWeek: PlanWeek
    public var trend: WeightTrend
    public var hold: HealthPlanSafety.Hold?
    public var suggestion: PlanSuggestion?

    /// What NHS advice for adults builds towards, and where a suggestion stops.
    public static let enoughMinutes = 150
    public static let enoughStrength = 2
    static let mostWorkouts = 5
    static let mostSteps = 10_000

    /// Nil when there is no plan, or it is hidden. A paused plan still watches a falling weight, and suggests nothing.
    public init?(_ settings: HealthPlanSettings, figures: PlanFigures, activityOn: Bool, stepsOn: Bool = false, hasStepGoal: Bool = true,
                 now: Date, calendar: Calendar) {
        let weeks = figures.weeks(strength: settings.strengthKinds, now: now, calendar: calendar)
        guard settings.isOn, !settings.numbersHidden, let this = weeks.last, weeks.count >= 2 else { return nil }
        thisWeek = this
        lastWeek = weeks[weeks.count - 2]
        trend = WeightTrend.of(figures.weights, now: now, calendar: calendar)
        hold = HealthPlanSafety.hold(settings, weights: figures.weights, now: now, calendar: calendar)
        suggestion = nil
        guard settings.isActive, activityOn, settings.answeredWeek != MealDay.stamp(this.start, calendar: calendar) else { return }
        let earlier = Array(weeks.dropLast())
        if settings.targets == .none {
            let usual = stepsOn && !hasStepGoal ? figures.usualSteps(now: now, calendar: calendar) : nil
            suggestion = Self.first(from: earlier, usualSteps: usual)
        } else if hold != .tooFast {
            suggestion = Self.next(after: lastWeek, targets: settings.targets, everRecorded: earlier.contains(where: \.hasAny))
        }
    }

    /// Where to start: about what the last four weeks held, and a small step up.
    static func first(from weeks: [PlanWeek], usualSteps: Int?) -> PlanSuggestion {
        let count = max(weeks.count, 1)
        func usual(_ value: (PlanWeek) -> Int?) -> Int { weeks.compactMap(value).reduce(0, +) / count }
        let minutes = usual(\.minutes), workouts = usual(\.workouts), strength = usual(\.strengthDays)
        let step = PlanTargets.minuteStep
        return PlanSuggestion(
            why: weeks.contains(where: \.hasAny) ? .start : .startSmall,
            targets: PlanTargets(workouts: workouts >= mostWorkouts ? workouts : workouts + 1,
                                 minutes: minutes >= enoughMinutes ? minutes / step * step : min(enoughMinutes, (minutes / step + 2) * step),
                                 strengthDays: strength >= enoughStrength ? strength : strength + 1),
            // To the next 500 above what they do now, and no further than 10,000.
            steps: usualSteps.map { max(MovementSettings.goalRange.lowerBound, $0 >= mostSteps ? $0 / 500 * 500 : min(mostSteps, ($0 / 500 + 1) * 500)) })
    }

    /// What to try after last week, or nil to carry on. One thing changes at a time.
    static func next(after week: PlanWeek, targets: PlanTargets, everRecorded: Bool) -> PlanSuggestion? {
        // With nothing in any of the weeks there may be nothing Inglenook is allowed to read, so nothing is said of them.
        guard everRecorded else { return nil }
        let pairs = [(week.workouts, targets.workouts), (week.minutes, targets.minutes), (week.strengthDays, targets.strengthDays)]
            .compactMap { done, target in target.map { (done: done ?? 0, target: $0) } }
        guard !pairs.isEmpty else { return nil }
        if pairs.allSatisfy({ $0.done * 2 < $0.target || $0.done == 0 }) {
            let less = PlanTargets(workouts: targets.workouts.map { $0 - 1 }, minutes: targets.minutes.map { $0 * 3 / 4 / PlanTargets.minuteStep * PlanTargets.minuteStep },
                                   strengthDays: targets.strengthDays.map { $0 - 1 })
            return less == targets ? nil : PlanSuggestion(why: .less, targets: less)
        }
        guard pairs.allSatisfy({ $0.done >= $0.target }) else { return nil }
        if let minutes = targets.minutes, minutes < enoughMinutes {
            let more = min(enoughMinutes, minutes + max(PlanTargets.minuteStep, minutes / 10 / PlanTargets.minuteStep * PlanTargets.minuteStep))
            return PlanSuggestion(why: .more, targets: PlanTargets(workouts: targets.workouts, minutes: more, strengthDays: targets.strengthDays))
        }
        if let days = targets.strengthDays, days < enoughStrength {
            return PlanSuggestion(why: .more, targets: PlanTargets(workouts: targets.workouts, minutes: targets.minutes, strengthDays: days + 1))
        }
        return nil
    }

    /// The week in words, for the page and for Ask.
    /// - Parameter all: the weight too, where the person has it on.
    public func summary(_ settings: HealthPlanSettings, activityOn: Bool, weightOn: Bool) -> String {
        var lines: [String] = []
        if settings.paused { lines.append("Your plan is paused.") }
        if activityOn {
            lines.append("This week so far: \(PlanWords.week(thisWeek, targets: settings.paused ? .none : settings.targets).loweredFirst).")
        }
        if let hold { lines.append(hold.words) } else if weightOn {
            let words = PlanWords.weight(trend, goal: settings.paused ? nil : settings.goal)
            lines.append(words.hasSuffix(".") ? words : words + ".")
        }
        return lines.isEmpty ? "Your plan is on, with nothing from Apple Health switched on for it yet." : lines.joined(separator: " ")
    }
}

extension String {
    /// "None recorded" in the middle of a sentence. Left alone when it starts with a figure.
    var loweredFirst: String { prefix(1).lowercased() + dropFirst() }
}

/// The one nudge a plan has: a look back at the week, on the day and at the time chosen. It says the same
/// at every briefing level, since it holds no figure, no goal and nothing about health.
public enum PlanNudge {
    static let words = (title: "A look back at your week?", body: "Open Inglenook when you have a minute.")

    /// The next one, within the days nudges are planned for. None for a plan that is off, paused or hidden.
    public static func next(_ settings: HealthPlanSettings, level: BriefingLevel, room: Int, now: Date, calendar: Calendar) -> MovementNudge? {
        guard settings.isActive, settings.reviewNudge, level != .off, room > 0 else { return nil }
        let today = calendar.startOfDay(for: now)
        for offset in 0...7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  calendar.component(.weekday, from: day) == settings.reviewDay,
                  let fire = calendar.date(bySettingHour: settings.reviewAt / 60, minute: settings.reviewAt % 60, second: 0, of: day),
                  fire > now else { continue }
            return MovementNudge(kind: .week, fire: fire, title: words.title, body: words.body)
        }
        return nil
    }
}

/// "How is my health plan going?", read by plain code and answered from Apple Health on the device, as
/// `MovementQuestion` does for steps.
public enum PlanQuestion {
    private static let asked: Set<String> = [
        "how is my plan going", "how is my health plan", "how is my health plan going", "how is my plan going this week", "how is my health plan going this week",
        "how many workouts have i done", "how many workouts have i done this week", "how many active minutes have i done",
        "how many active minutes have i done this week", "how many strength days have i done this week", "have i hit my targets", "have i reached my targets",
        "have i reached my targets this week", "what is my weight doing", "how is my weight", "is my weight going down", "is my weight going up"
    ]
    private static let subjects = ["my workouts", "many workouts", "enough workouts", "my healthplan", "active minutes", "exercise minutes", "strength day", "strength days",
                                   "my weight", "enough exercise"]

    public static func reads(_ text: String) -> Bool {
        guard text.count <= 80 else { return false }
        let line = DistressCheck.normalise(text)
        return asked.contains(line.replacingOccurrences(of: "hows ", with: "how is ").replacingOccurrences(of: "whats ", with: "what is "))
    }

    /// Whether Apple's on-device brain should be shown the plan's figures for this question.
    public static func isAbout(_ text: String) -> Bool {
        // One word, or "plan" reads as asking for something to be planned.
        let line = " " + DistressCheck.normalise(text).replacingOccurrences(of: "health plan", with: "healthplan") + " "
        return MovementQuestion.asksNoChange(line) && subjects.contains { line.contains(" " + $0 + " ") }
    }
}

/// What Apple's on-device brain is shown of a plan, and only for a question about it. `ContextGate` gives
/// every other brain none of it.
public enum PlanBrief {
    public static func items(_ review: PlanReview, settings: HealthPlanSettings, activityOn: Bool, weightOn: Bool) -> [ContextItem] {
        var items: [ContextItem] = []
        if activityOn {
            let targets = settings.paused ? .none : settings.targets
            items.append(ContextItem(id: "plan-activity", source: .healthActivity, title: "Activity of the person asking, this week and last",
                                     detail: "This week so far: \(PlanWords.week(review.thisWeek, targets: targets)). Last week: \(PlanWords.week(review.lastWeek, targets: targets)). None recorded is not the same as none done."))
        }
        if weightOn {
            items.append(ContextItem(id: "plan-weight", source: .healthWeight, title: "Weight trend of the person asking",
                                     detail: review.hold?.words ?? PlanWords.weight(review.trend, goal: settings.paused ? nil : settings.goal)))
        }
        return items
    }
}
