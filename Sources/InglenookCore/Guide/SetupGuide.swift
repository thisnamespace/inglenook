import Foundation

// Guided set-up (Pip's yes, 1 Jan 2027): a few plain questions answered by tapping, which fill in a whole form to look
// over, change and use. What is asked and what each answer fills in is here, in plain code: no AI is asked or told
// anything, so it works with none (rule 12), and nothing is switched on or kept until Use this is tapped. The full form
// stays where it was.

/// Something to tap in answer.
public struct GuideChoice: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let line: String
    /// "Not sure" and "None of these": ticking one unticks the rest.
    public let isAlone: Bool

    init(_ id: String, _ title: String, _ line: String = "", isAlone: Bool = false) {
        self.id = id
        self.title = title
        self.line = line
        self.isAlone = isAlone
    }

    static let unsure = GuideChoice("unsure", "Not sure", "Inglenook picks the usual answer.", isAlone: true)
}

/// One screen of a guide.
public struct GuideQuestion: Sendable, Hashable, Identifiable {
    public enum ID: String, Sendable, Codable, CaseIterable {
        case want, active, healthCheck, measures, watch, ownFigures, kit, experience, days, minutes, leaveOut
        case who, liked, matters, home, rents, have, binDay, bins, bills, billDays, takeHome, aim, stars
        case travelBy, howFar, spend, homeBy, shows, up, tomorrow, nudges, quiet
    }

    public enum Kind: Sendable, Hashable {
        case one, many
        /// "Does any of this apply to you?" (`HealthPlanSafety.askFirst`). Its answer is never kept, nor put with the others.
        case healthCheck
        /// Height and weight, used once to check that losing weight is safe. Never kept either.
        case measures
    }

    public let id: ID
    public let title: String
    public let detail: String
    public let kind: Kind
    public let choices: [GuideChoice]

    init(_ id: ID, _ title: String, _ detail: String = "", kind: Kind = .one, _ choices: [GuideChoice] = []) {
        self.id = id
        self.title = title
        self.detail = detail
        self.kind = kind
        self.choices = choices
    }
}

/// What was tapped. Kept only across a lock, as a form's boxes are. Nothing about a health condition, a height or a
/// weight is ever in it.
public struct GuideAnswers: Codable, Sendable, Hashable {
    private var picked: [String: [String]]

    public init() { picked = [:] }

    enum CodingKeys: String, CodingKey { case picked }

    /// Take-home pay is money, which only the money lock's own file may keep, so it is asked again after a lock.
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(picked.filter { $0.key != GuideQuestion.ID.takeHome.rawValue }, forKey: .picked)
    }

    public func has(_ choice: String, for question: GuideQuestion.ID) -> Bool { picked[question.rawValue]?.contains(choice) == true }
    /// Answered, even if every tick was taken off again. Passed by, it isn't.
    public func isAnswered(_ question: GuideQuestion.ID) -> Bool { picked[question.rawValue] != nil }
    public func hasPick(_ question: GuideQuestion.ID) -> Bool { picked[question.rawValue]?.isEmpty == false }
    /// The one picked, for a question with one answer.
    public func one(_ question: GuideQuestion.ID) -> String? { picked[question.rawValue]?.first }
    public func all(_ question: GuideQuestion.ID) -> Set<String> { Set(picked[question.rawValue] ?? []) }

    /// Picks the one, or ticks and unticks where any number may be.
    public mutating func tap(_ choice: GuideChoice, in question: GuideQuestion) {
        guard question.choices.contains(choice) else { return }
        let key = question.id.rawValue
        guard question.kind == .many else {
            picked[key] = [choice.id]
            return
        }
        var now = picked[key] ?? []
        if now.contains(choice.id) {
            now.removeAll { $0 == choice.id }
        } else {
            let alone = Set(question.choices.filter(\.isAlone).map(\.id))
            now = choice.isAlone ? [choice.id] : now.filter { !alone.contains($0) } + [choice.id]
        }
        picked[key] = now
    }

    mutating func set(_ choices: [String], for question: GuideQuestion.ID) { picked[question.rawValue] = choices }
}

/// One figure a guide fills in: what it is, what it comes to, and why, in words that say where it is from.
public struct GuideFigure: Sendable, Hashable, Identifiable {
    public let title: String
    public let value: String
    public let why: String
    public var id: String { title }
}

/// Which guide is open.
public enum SetupGuide: Sendable, Hashable, Identifiable {
    case healthPlan
    /// For one adult.
    case eatingWell(UUID)
    case workouts
    case everyday(EverydayGuide)

    public var id: Self { self }

    /// What it is kept under across a lock.
    public var name: String {
        switch self {
        case .healthPlan: "healthPlan"
        case .eatingWell: "eatingWell"
        case .workouts: "workouts"
        case .everyday(let guide): guide.rawValue
        }
    }

    public var person: UUID? { if case .eatingWell(let id) = self { id } else { nil } }

    public init?(name: String?, person: UUID?) {
        switch name {
        case "healthPlan": self = .healthPlan
        case "workouts": self = .workouts
        case "eatingWell":
            guard let person else { return nil }
            self = .eatingWell(person)
        default:
            guard let guide = name.flatMap(EverydayGuide.init(rawValue:)) else { return nil }
            self = .everyday(guide)
        }
    }

    public var title: String {
        switch self {
        case .healthPlan: "Your health plan"
        case .eatingWell: "Eating well"
        case .workouts: "Home workouts"
        case .everyday(let guide): guide.title
        }
    }
}

// MARK: Health plan

/// A goal and a week's targets, from what they'd like and how much they do now.
public enum HealthGuide {
    public struct Filled: Sendable, Hashable {
        public let goal: HealthGoal
        public var targets: PlanTargets

        public init(goal: HealthGoal, targets: PlanTargets) {
            self.goal = goal
            self.targets = targets
        }
    }

    public static func questions(_ answers: GuideAnswers) -> [GuideQuestion] {
        var all = [
            GuideQuestion(.want, "What would you like to do?", "Pick the closest. You can change it at any time.", [
                GuideChoice("move", "Move more", "Feel better, and keep my weight about the same."),
                GuideChoice("strength", "Get stronger", "More strength work, and keep my weight about the same."),
                GuideChoice("lose", "Lose weight", "Slowly and safely, once Inglenook has checked it's right for you."),
                GuideChoice("gain", "Put on muscle", "A slow gain, with strength work."),
                .unsure
            ]),
            GuideQuestion(.active, "How much do you move now?", "In a usual week, counting brisk walks.", [
                GuideChoice("little", "Hardly at all"),
                GuideChoice("some", "A bit", "A few walks or a class."),
                GuideChoice("lots", "Most days", "About 150 minutes a week or more."),
                .unsure
            ]),
            GuideQuestion(.healthCheck, HealthPlanSafety.askFirstQuestion, "Your answer isn't kept, and no AI is told it.", kind: .healthCheck)
        ]
        if goal(answers) == .lose {
            all.append(GuideQuestion(.measures, "Is losing weight safe for you?",
                                     "Your height and weight are used once, to check, and aren't kept.", kind: .measures))
        }
        return all
    }

    /// The goal there is now, when the guide is opened again.
    public static func start(from settings: HealthPlanSettings) -> GuideAnswers {
        var answers = GuideAnswers()
        switch settings.goal {
        case .lose: answers.set(["lose"], for: .want)
        case .bulk: answers.set(["gain"], for: .want)
        case .maintain, nil: break
        }
        return answers
    }

    static func goal(_ answers: GuideAnswers) -> HealthGoal {
        switch answers.one(.want) {
        case "lose": .lose
        case "gain": .bulk
        default: .maintain
        }
    }

    /// - Parameter now: the targets there are. They stay when how much they move was passed by.
    public static func filled(_ answers: GuideAnswers, over now: PlanTargets = .none) -> Filled {
        if !answers.isAnswered(.active), now != .none { return Filled(goal: goal(answers), targets: now) }
        let wantsStrength = answers.has("strength", for: .want) || answers.has("gain", for: .want)
        let targets = switch answers.one(.active) {
        case "lots": PlanTargets(workouts: 4, minutes: 150, strengthDays: wantsStrength ? 3 : 2)
        case "some": PlanTargets(workouts: 3, minutes: 90, strengthDays: wantsStrength ? 2 : 1)
        default: PlanTargets(workouts: 2, minutes: 60, strengthDays: 1)
        }
        return Filled(goal: goal(answers), targets: targets)
    }

    public static let workoutsWhy = "Any activity you record counts, such as a brisk walk, a swim or a class."
    public static let minutesWhy = "Brisk enough that you can talk but not sing. The NHS advises most adults to aim for 150 a week, and to build up to it."
    public static let strengthWhy = "Weights, bands, press-ups or heavy gardening. The NHS advises 2 days a week."
}

// MARK: Eating well

/// What to track, and a target for each that has one in UK guidance for adults.
public enum EatingGuide {
    /// The guide decides these. Anything else someone tracks, such as calories, is left as it was.
    static let decides: Set<TrackPick> = [.variety, .goodSources, .fibre, .protein, .saturates, .salt]
    /// The nutrients it offers by name. Another that is ticked already stays ticked.
    static let offered: [GoodSource] = [.iron, .calcium, .vitaminD, .omega3]

    /// A day's target where there is one to suggest. Sugars has none: the advice is about added sugar, and the tables hold
    /// all of it. Calories are never suggested.
    public static func target(for pick: TrackPick) -> TrackTarget? {
        switch pick {
        case .fibre: TrackTarget(kind: .atLeast, amount: 30)
        case .protein: TrackTarget(kind: .atLeast, amount: 50)
        case .saturates: TrackTarget(kind: .atMost, amount: 20)
        case .salt: TrackTarget(kind: .atMost, amount: 6)
        case .variety, .goodSources, .calories, .carbohydrate, .sugars, .fat: nil
        }
    }

    /// How much one tap changes a target by, and how far it goes.
    public static func step(for pick: TrackPick) -> Double { pick == .salt ? 0.5 : pick == .saturates ? 1 : 5 }
    public static func range(for pick: TrackPick) -> ClosedRange<Double> {
        switch pick {
        case .salt: 1...10
        case .saturates: 5...40
        case .protein: 20...200
        default: 5...60
        }
    }

    public static func why(_ pick: TrackPick) -> String {
        switch pick {
        case .variety: "How many different foods are in your week. A count of meals, with no figure about you."
        case .goodSources: "How many of your meals are a good source of each. A count of meals, with no figure about you."
        case .fibre: "From wholegrains, beans, fruit and veg. The NHS advises adults to have 30 g a day."
        case .protein: "From fish, eggs, beans, meat and dairy. 50 g is the adult figure on UK food labels."
        case .saturates: "From butter, cheese, fatty meat and pastry. 20 g is the adult figure on UK food labels."
        case .salt: "Much of it is in bread, sauces and ready meals. 6 g is the most on UK food labels for an adult."
        case .calories, .carbohydrate, .sugars, .fat: "You had this on already, so it stays as it was."
        }
    }

    /// With health numbers out of sight, only counts of meals are offered.
    public static func questions(_ answers: GuideAnswers, numbersHidden: Bool) -> [GuideQuestion] {
        let figures = numbersHidden ? [] : [
            GuideChoice("fibre", "Eat more fibre", "Good for your gut and heart, and it keeps you full."),
            GuideChoice("salt", "Cut down on salt", "Too much can raise your blood pressure."),
            GuideChoice("saturates", "Cut down on saturated fat", "Too much can raise your cholesterol."),
            GuideChoice("protein", "Get enough protein", "For muscles, and for keeping them.")
        ]
        let see = numbersHidden ? [] : [GuideChoice("see", "Just see what I eat", "A few figures, with no targets.", isAlone: true)]
        var all = [
            GuideQuestion(.want, "What would you like to do?", "Tick any that fit.", kind: .many,
                          figures + [GuideChoice("variety", "Eat more variety", "More different foods, and more veg.")] + see + [.unsure]),
            GuideQuestion(.watch, "Anything to keep an eye on?", "Inglenook counts the meals that are a good source of it.", kind: .many,
                          offered.map { GuideChoice($0.rawValue, $0.label.prefix(1).uppercased() + $0.label.dropFirst()) }
                              + [GuideChoice("none", "None of these", isAlone: true)])
        ]
        if !numbersHidden, !targeted(answers).isEmpty {
            all.append(GuideQuestion(.ownFigures, "Has a doctor or dietitian given you figures of your own?",
                                     "Theirs come first. The usual ones don't suit everyone.", [
                GuideChoice("no", "No, use the usual ones"),
                GuideChoice("yes", "Yes, or I have a condition that affects what I eat", "Inglenook shows the figures with no target. You can put yours in later.")
            ]))
        }
        return all
    }

    /// Those asked for by name that have a target. Not sure is fibre, which most people have too little of.
    private static func targeted(_ answers: GuideAnswers) -> Set<TrackPick> {
        let wants = answers.all(.want)
        if wants.contains("see") { return [] }
        let named = Set([TrackPick.fibre, .salt, .saturates, .protein].filter { wants.contains($0.rawValue) })
        return isUsual(answers) ? [.fibre] : named
    }

    private static func isUsual(_ answers: GuideAnswers) -> Bool { !answers.isAnswered(.want) || answers.has("unsure", for: .want) }

    /// What is tracked now, when the guide is opened again. Nothing for someone with it off.
    public static func start(from tracking: PersonTracking) -> GuideAnswers {
        var answers = GuideAnswers()
        guard !tracking.isOff else { return answers }
        let named = [TrackPick.fibre, .salt, .saturates, .protein, .variety].filter(tracking.picks.contains)
        answers.set(named.map(\.rawValue), for: .want)
        if tracking.picks.contains(.goodSources) { answers.set(offered.filter(tracking.sources.contains).map(\.rawValue), for: .watch) }
        return answers
    }

    public static func filled(_ answers: GuideAnswers, over now: PersonTracking, numbersHidden: Bool) -> PersonTracking {
        let wants = answers.all(.want)
        var picks = targeted(answers)
        if wants.contains("see") { picks = [.fibre, .protein, .saturates, .salt, .variety] }
        if isUsual(answers) || wants.contains("variety") { picks.insert(.variety) }
        // Out of sight, so none of them is switched on and any there is stays as it was.
        let decided = numbersHidden ? decides.filter(\.isCountsOnly) : decides
        picks = picks.filter { decided.contains($0) }

        var next = now
        next.picks.subtract(decided)
        next.picks.formUnion(picks)
        for pick in decided {
            // A target they have is theirs, and may be a doctor's. One that had none gets one only when they say the usual ones will do.
            let theirs = now.target(for: pick), isNew = !now.picks.contains(pick)
            let suggests = !answers.has("yes", for: .ownFigures) && (isNew || answers.has("no", for: .ownFigures))
            next.targets[pick.rawValue] = !picks.contains(pick) || wants.contains("see") ? nil : theirs ?? (suggests ? target(for: pick) : nil)
        }
        let watched = offered.filter { answers.has($0.rawValue, for: .watch) }
        if answers.isAnswered(.watch) { next.sources = now.sources.subtracting(offered).union(watched) }
        let counted = !watched.isEmpty || now.picks.contains(.goodSources) && !next.sources.isEmpty
        if counted { next.picks.insert(.goodSources) }
        return next
    }

    public static let countsPlans = "Figures come from the meals you plan in Inglenook. A low one may only mean that a meal isn't in there."
}

// MARK: Home workouts

/// What a plan is made from: the kit, how used to it they are, the days and the time.
public enum WorkoutGuide {
    /// Monday first, as `Calendar` numbers them.
    public static let week = [2, 3, 4, 5, 6, 7, 1]

    /// - Parameter asksHealth: the first plan only. One that is on has had it answered.
    public static func questions(asksHealth: Bool, calendar: Calendar) -> [GuideQuestion] {
        let none = GuideChoice("none", "None of these", "Every exercise then uses only the floor and a wall.", isAlone: true)
        var all = [
            GuideQuestion(.experience, "How used to strength exercise are you?", "It sets how much the plan asks for.", [
                GuideChoice("new", "New to it, or it's been a while", "Starts gently."),
                GuideChoice("some", "I've done some", "And I'd like to get stronger."),
                GuideChoice("regular", "I do it already", "And I'd like to get stronger."),
                GuideChoice("keep", "I want to keep up what I have"),
                .unsure
            ]),
            GuideQuestion(.kit, "What do you have at home?", "Tick any. You need none of it.", kind: .many,
                          WorkoutKit.allCases.map { GuideChoice($0.rawValue, $0.label) } + [none]),
            GuideQuestion(.days, "Which days suit you?", "Leave a rest day between them if you can.", kind: .many,
                          week.map { GuideChoice(String($0), calendar.standaloneWeekdaySymbols[$0 - 1]) } + [.unsure]),
            GuideQuestion(.minutes, "How long do you have each time?", "Rests are counted in.",
                          WorkoutBook.minuteChoices.map { GuideChoice(String($0), "\($0) minutes") } + [.unsure]),
            GuideQuestion(.leaveOut, "Anything to leave out?", "There's no need to say why.", kind: .many,
                          WorkoutAvoid.allCases.map { GuideChoice($0.rawValue, $0.label) } + [GuideChoice("none", "Nothing to leave out", isAlone: true)])
        ]
        if asksHealth {
            all.append(GuideQuestion(.healthCheck, HealthPlanSafety.askFirstQuestion, "Your answer isn't kept, and no AI is told it.", kind: .healthCheck))
        }
        return all
    }

    /// The kit, and what is left out, that are there already.
    public static func start(from book: WorkoutBook) -> GuideAnswers {
        var answers = GuideAnswers()
        if !book.kit.isEmpty { answers.set(WorkoutKit.allCases.filter(book.kit.contains).map(\.rawValue), for: .kit) }
        if !book.leaveOut.isEmpty { answers.set(WorkoutAvoid.allCases.filter(book.leaveOut.contains).map(\.rawValue), for: .leaveOut) }
        if !book.reminders.days.isEmpty { answers.set(week.filter(book.reminders.days.contains).map(String.init), for: .days) }
        guard book.isOn else { return answers }
        answers.set([String(book.minutes)], for: .minutes)
        answers.set([book.goal == .startGently ? "new" : book.goal == .getStronger ? "some" : "keep"], for: .experience)
        return answers
    }

    /// The days picked, Monday first, and no more than a week's plan may have. Empty when none was.
    public static func days(_ answers: GuideAnswers) -> [Int] {
        Array(week.filter { answers.has(String($0), for: .days) }.prefix(WorkoutBook.daysRange.upperBound))
    }

    /// The book with the answers in it. What was recorded, the weights and the plan there is are as they were.
    public static func filled(_ answers: GuideAnswers, over now: WorkoutBook) -> WorkoutBook {
        var book = now
        let usual: (goal: WorkoutGoal, days: Int, minutes: Int) = switch answers.one(.experience) {
        case "some": (.getStronger, 3, 30)
        case "regular": (.getStronger, 3, 45)
        case "keep": (.keepStrong, 2, 30)
        default: (.startGently, 2, 20)
        }
        book.goal = usual.goal
        let days = days(answers)
        book.setDays(!days.isEmpty ? days.count : now.isOn && !answers.isAnswered(.days) ? now.days : usual.days)
        book.setMinutes(answers.one(.minutes).flatMap(Int.init) ?? usual.minutes)
        // Passed by, a question leaves what there was.
        if answers.isAnswered(.kit) { book.kit = Set(answers.all(.kit).compactMap(WorkoutKit.init(rawValue:))) }
        if answers.isAnswered(.leaveOut) { book.leaveOut = Set(answers.all(.leaveOut).compactMap(WorkoutAvoid.init(rawValue:))) }
        return book
    }

    /// Makes the plan and starts it, all or nothing. The days become its reminder days, whether or not they are on.
    public static func started(_ answers: GuideAnswers, over now: WorkoutBook, person: FamilyProfile?, anyApply: Bool?, hasAsked: Bool,
                               at date: Date, calendar: Calendar) throws -> WorkoutBook {
        var book = filled(answers, over: now)
        try book.start(WorkoutMaker.plan(for: book, now: date), person: person, anyApply: anyApply, hasAsked: hasAsked, now: date, calendar: calendar)
        let days = days(answers)
        if !days.isEmpty { for day in week { book.reminders.setDay(day, days.contains(day)) } }
        return book
    }

    public static func figures(_ book: WorkoutBook, days: [Int], calendar: Calendar) -> [GuideFigure] {
        let names = days.map { calendar.standaloneWeekdaySymbols[$0 - 1] }
        return [
            GuideFigure(title: "Days", value: names.isEmpty ? "\(PlanWords.count(book.days, "day")) a week" : Recipients.list(names),
                        why: "The NHS advises strength work on at least 2 days a week. Rest days are part of it."),
            GuideFigure(title: "Each time", value: "About \(book.minutes) minutes", why: "With a minute or so of rest between sets."),
            GuideFigure(title: "Aim", value: book.goal.label,
                        why: book.goal == .startGently ? "Fewer sets to begin with. It asks for more as you get stronger."
                            : "Three sets of most things. It asks for a little more when you're ready.")
        ]
    }
}
