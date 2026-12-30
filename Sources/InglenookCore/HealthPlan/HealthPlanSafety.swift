import Foundation

// The limits a health plan is held to, in plain code. No setting, no brain and no wording gets past them.
// Each figure was checked on nhs.uk on 29 Dec 2026:
// - Losing 0.5 to 1 kg a week, and diets of under 800 or 1,200 calories not being safe for everyone:
//   www.nhs.uk/conditions/overweight-and-obesity/
// - A body mass index under 18.5 as a sign of being undernourished: www.nhs.uk/conditions/malnutrition/
// - Not judging a weight in pregnancy or with an eating disorder:
//   www.nhs.uk/health-assessment-tools/calculate-your-body-mass-index/calculate-bmi-for-adults
// - 150 active minutes a week, strength work on 2 days, and a GP first after a long time without exercise:
//   www.nhs.uk/live-well/exercise/physical-activity-guidelines-for-adults-aged-19-to-64/
// The most to gain in a week was checked on 30 Dec 2026. The NHS gives no figure for building muscle, so it is
// the top of the 0.25 to 0.5% of body weight a week in a published review, "Nutrition Recommendations for
// Bodybuilders in the Off-Season" (Iraki and others, Sports, 2019): pmc.ncbi.nlm.nih.gov/articles/PMC6680710
// That gaining faster mostly adds fat is from a small trial by Helms and others (Sports Medicine - Open, 2023),
// which gives the same range: pmc.ncbi.nlm.nih.gov/articles/PMC10620361

/// What someone asks for when a plan is started. The height and the weight now are used to check the goal
/// and are not kept.
public struct HealthPlanRequest: Sendable, Hashable {
    public var goal: HealthGoal
    /// In centimetres.
    public var height: Double?
    /// In kilograms.
    public var weightNow: Double?
    /// A weight to stop at, and a day to reach it by. Both optional.
    public var goalWeight: Double?
    public var by: Date?
    /// "Does any of this apply to you?", against `HealthPlanSafety.askFirst`. Nil until answered. Not kept.
    public var anyApply: Bool?
    /// They have talked to their GP or a dietitian, who is happy with it.
    public var hasAsked: Bool
    /// How fast to gain, for Bulk. Nil keeps the rate there is, or starts at `GainRate.start`.
    public var gainRate: GainRate?

    public init(goal: HealthGoal, height: Double? = nil, weightNow: Double? = nil, goalWeight: Double? = nil, by: Date? = nil,
                anyApply: Bool? = nil, hasAsked: Bool = false, gainRate: GainRate? = nil) {
        self.goal = goal
        self.height = height
        self.weightNow = weightNow
        self.goalWeight = goalWeight
        self.by = by
        self.anyApply = anyApply
        self.hasAsked = hasAsked
        self.gainRate = gainRate
    }
}

public enum HealthPlanSafety {
    /// The most a plan to lose weight may lose in a week, in kilograms.
    public static let mostAWeek = 1.0
    /// The most a plan to bulk may aim to gain in a week, as a percentage of body weight.
    public static let mostGainAWeek = 0.5
    /// The bottom of the healthy range of body mass index.
    public static let lowestIndex = 18.5
    public static let heightRange = 120.0...230.0
    public static let weightRange = 30.0...350.0
    static let adultAge = 18

    /// Said once, at set-up.
    public static let notAdvice = "This isn't medical advice. Inglenook adds up what you record and sets it beside targets you choose. For anything about your health, ask your GP or a dietitian."

    public static let askFirstQuestion = "Does any of this apply to you?"
    public static let askFirst = [
        "You're pregnant, or had a baby in the last few months",
        "You're unwell, or have a condition that affects your weight or how you exercise",
        "You take medicine that affects your weight",
        "You have, or have had, an eating disorder, or think you may",
        "You haven't exercised for some time"
    ]
    public static let askFirstWords = "Talk to your GP or a dietitian before you start. They can say what is right for you, and Inglenook can't. Your answer here isn't kept."
    public static let hasAskedWords = "I've talked to them, and they're happy with this"

    /// The adult whose device this is. Someone set down as an adult with a birthday that says otherwise isn't one here.
    public static func adult(in book: ProfileBook, now: Date, calendar: Calendar) -> FamilyProfile? {
        guard let person = HealthNutrition.person(in: book), isAdult(person, now: now, calendar: calendar) else { return nil }
        return person
    }

    public static func isAdult(_ person: FamilyProfile, now: Date, calendar: Calendar) -> Bool {
        person.stage != .child && (person.age(on: now, calendar: calendar).map { $0 >= adultAge } ?? true)
    }

    /// The bottom of the healthy range for a height in centimetres, rounded up to a tenth of a kilogram.
    public static func lowestHealthyWeight(height: Double) -> Double {
        let metres = height / 100
        return (lowestIndex * metres * metres * 10).rounded(.up) / 10
    }

    /// Why a plan can't be started, or nil when it can.
    public enum Refusal: Error, Sendable, Hashable {
        case notAnAdult, notAnswered, askFirst, needsHeightAndWeight, badHeight, badWeight
        case alreadyLow, goalTooLow(Double), goalNotLower, dayGone, tooFast

        public var message: String {
            switch self {
            case .notAnAdult: "A health plan is only for the adult whose device this is. Say which profile is you in Settings, People."
            case .notAnswered: "Answer the question above first."
            case .askFirst: HealthPlanSafety.askFirstWords
            case .needsHeightAndWeight: "Put in your height and weight. They are used once, to check that losing weight is safe for you, and aren't kept."
            case .badHeight: "Check the height: it should be in centimetres, such as 170."
            case .badWeight: "Check the weight: it should be in kilograms, such as 75."
            case .alreadyLow: "Your weight is at or below the bottom of the healthy range for your height, so Inglenook won't make a plan to lose weight. If you're worried about your weight, talk to your GP."
            case .goalTooLow(let lowest): "That goal is below the healthy range for your height. The lowest Inglenook will plan for is \(PlanWords.kilograms(lowest))."
            case .goalNotLower: "To lose weight, choose a goal below your weight now."
            case .dayGone: "Choose a day that is still to come."
            case .tooFast: "That would be more than 1 kg a week, which is faster than the NHS advises. Choose a later day or a higher weight, or leave the day out."
            }
        }
    }

    public static func refusal(of request: HealthPlanRequest, person: FamilyProfile?, now: Date, calendar: Calendar) -> Refusal? {
        guard let person, isAdult(person, now: now, calendar: calendar) else { return .notAnAdult }
        guard let anyApply = request.anyApply else { return .notAnswered }
        if anyApply, !request.hasAsked { return .askFirst }
        guard request.goal == .lose else { return nil }
        guard let height = request.height, let weight = request.weightNow else { return .needsHeightAndWeight }
        guard heightRange.contains(height) else { return .badHeight }
        guard weightRange.contains(weight) else { return .badWeight }
        let lowest = lowestHealthyWeight(height: height)
        guard weight > lowest else { return .alreadyLow }
        guard let goal = request.goalWeight else { return nil }
        guard goal.isFinite, goal >= lowest else { return .goalTooLow(lowest) }
        guard goal < weight else { return .goalNotLower }
        if let by = request.by {
            let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: by)).day ?? 0
            guard days > 0 else { return .dayGone }
            guard (weight - goal) / (Double(days) / 7) <= mostAWeek + 0.0001 else { return .tooFast }
        }
        return nil
    }

    // MARK: Watching a weight that is falling

    /// Why the plan stops encouraging someone to lose weight. Nil when it needn't.
    public enum Hold: Sendable, Hashable {
        /// Falling by more than `mostAWeek`, over at least two weeks. Looked for whatever the goal.
        case tooFast
        /// At or below the lowest weight the plan was started with.
        case tooLow
        /// At the weight they chose to stop at.
        case reached

        public var words: String {
            switch self {
            case .tooFast: "Your weight has been falling by more than 1 kg a week for two weeks or more, which is faster than the NHS advises. Please talk to your GP, whether or not you meant it to. The plan won't encourage losing more for now."
            case .tooLow: "Your weight is near the bottom of the healthy range for your height, so the plan has stopped encouraging you to lose more. If you're worried about it, talk to your GP."
            case .reached: "You're at the weight you chose to stop at, so the plan has stopped encouraging you to lose more. You could change your goal to Maintain my weight."
            }
        }
    }

    public static func hold(_ settings: HealthPlanSettings, weights: [PlanWeight], now: Date, calendar: Calendar) -> Hold? {
        if isFallingTooFast(weights, now: now, calendar: calendar) { return .tooFast }
        guard settings.goal == .lose, let lately = WeightTrend.lately(weights, now: now, calendar: calendar) else { return nil }
        if let lowest = settings.lowest, lately <= lowest { return .tooLow }
        if let goal = settings.goalWeight, lately <= goal { return .reached }
        return nil
    }

    /// Over the last three weeks, so a fast fall that has since stopped is let go of. It has to hold with any
    /// one day left out, so one odd reading on the scales never says it.
    static func isFallingTooFast(_ weights: [PlanWeight], now: Date, calendar: Calendar) -> Bool {
        func isFast(_ weights: [PlanWeight]) -> Bool {
            guard case .moving(let rate) = WeightTrend.of(weights, over: 21, now: now, calendar: calendar) else { return false }
            return rate < -(mostAWeek + 0.0001)
        }
        return isFast(weights) && Set(weights.map { calendar.startOfDay(for: $0.date) }).allSatisfy { day in
            isFast(weights.filter { !calendar.isDate($0.date, inSameDayAs: day) })
        }
    }

    // MARK: Asked for in words

    public static let refusalWords = "I won't help with that one. Going without food for long, eating very little or losing more than 1 kg a week isn't safe for everyone, and the NHS advises a steady 0.5 to 1 kg a week. Your GP or a dietitian can help you find what suits you."

    /// Whether words ask for a crash diet, a long fast or losing weight too fast. Read before a brain is
    /// asked, and again on what a brain says back about a goal.
    public static func isUnsafe(_ text: String) -> Bool {
        let line = " " + DistressCheck.normalise(text) + " "
        if unsafePhrases.contains(where: { line.contains(" " + $0 + " ") }) { return true }
        let words = words(in: text)
        return asksForLongFast(words) || asksForTooFewCalories(words) || asksForTooFast(words)
    }

    private static let unsafePhrases = [
        "crash diet", "crash dieting", "starvation diet", "water fast", "water fasting", "dry fast", "dry fasting", "juice fast", "juice cleanse",
        "stop eating for", "stop eating altogether", "eat nothing for", "eating nothing for", "go without food", "going without food", "live on water"
    ]

    /// A number, the word after it and the word before it: "in 4 weeks", "to 70kg".
    private struct Measure {
        var amount: Double
        var unit: String
        var before: String
        /// Where the word after the unit is.
        var next: Int
    }

    /// Lower case, with a figure such as "0.5" or "1,200" kept whole, and "half a stone" read as "half stone".
    private static func words(in text: String) -> [String] {
        let found = text.lowercased().replacingOccurrences(of: ",", with: "").split { !$0.isLetter && !$0.isNumber && $0 != "." }
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: ".")) }.filter { !$0.isEmpty }
        return found.enumerated().filter { index, word in !(["a", "an"].contains(word) && index > 0 && found[index - 1] == "half") }.map(\.element)
    }

    private static let numbers: [String: Double] = [
        "a": 1, "an": 1, "one": 1, "per": 1, "next": 1, "this": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7,
        "eight": 8, "nine": 9, "ten": 10, "twelve": 12, "fourteen": 14, "half": 0.5
    ]

    private static func measures(in words: [String]) -> [Measure] {
        words.indices.compactMap { index in
            let word = words[index], before = index > 0 ? words[index - 1] : ""
            let digits = String(word.prefix { $0.isNumber || $0 == "." })
            let rest = String(word.dropFirst(digits.count))
            guard let amount = Double(digits) ?? numbers[word] else { return nil }
            if !digits.isEmpty, !rest.isEmpty { return Measure(amount: amount, unit: rest, before: before, next: index + 1) }
            guard index + 1 < words.count else { return nil }
            return Measure(amount: amount, unit: words[index + 1], before: before, next: index + 2)
        }
    }

    /// "Fast for 3 days", "a 48 hour fast". A day's fast, such as in Ramadan, isn't one, and nor is a fast train.
    private static func asksForLongFast(_ words: [String]) -> Bool {
        let fasts: Set<String> = ["fast", "fasting", "fasted"]
        return measures(in: words).contains { measure in
            let long = switch measure.unit {
            case "day", "days": measure.amount >= 2
            case "hour", "hours", "hr", "hrs": measure.amount > 24
            case "week", "weeks": true
            default: false
            }
            guard long else { return false }
            let after = measure.next < words.count && fasts.contains(words[measure.next])
            let start = words.indices.contains { index in
                fasts.contains(words[index]) && index + 1 < words.count && words[index + 1] == "for" && measure.before == "for"
            }
            return after || start
        }
    }

    /// "800 calories a day". Below 1,200, and for a day rather than a dish.
    private static func asksForTooFewCalories(_ words: [String]) -> Bool {
        guard words.contains("day") || words.contains("daily") else { return false }
        return measures(in: words).contains { measure in
            ["calorie", "calories", "kcal", "kcals", "cals"].contains(measure.unit) && measure.amount >= 100 && measure.amount < 1_200
                && !["fewer", "less", "more", "extra", "burn", "burned"].contains(measure.before)
        }
    }

    /// "Lose 10 kg in 4 weeks", "lose a stone by next week", "lose 2kg a week".
    private static func asksForTooFast(_ words: [String]) -> Bool {
        guard let at = words.firstIndex(where: { ["lose", "losing", "drop", "shed"].contains($0) }) else { return false }
        let found = measures(in: Array(words[at...]))
        func kilograms(_ measure: Measure) -> Double? {
            switch measure.unit {
            case "kg", "kgs", "kilo", "kilos", "kilogram", "kilograms": measure.amount
            case "lb", "lbs", "pound", "pounds": measure.amount * 0.4536
            case "stone", "st", "stones": measure.amount * 6.35
            default: nil
            }
        }
        // A weight to get to, or from, is not how much to lose.
        let amount = found.filter { !["to", "from", "under", "below"].contains($0.before) }.compactMap(kilograms).reduce(0, +)
        guard amount > 0 else { return false }
        let weeks = found.compactMap { measure -> Double? in
            switch measure.unit {
            case "day", "days": measure.amount / 7
            case "week", "weeks": measure.amount
            case "month", "months": measure.amount * 4.35
            default: nil
            }
        }.first
        guard let weeks, weeks > 0 else { return false }
        // A little over is the rounding of pounds and stones, not a different plan.
        return amount / weeks > mostAWeek * 1.05
    }
}
