import Foundation

// "Use my goal in meal plans" (Michael's yes in principle, 28 Dec 2026): what a brain may be told of a goal
// when it is asked for meal ideas, and the check on what it says back. Off until switched on. A cloud brain
// is told nothing until the person has agreed to this company being sent exactly these words, and it is
// asked again if either changes. Never a name, a weight, a figure from Apple Health or anything about activity.

/// What the person agreed to: who, and the exact words.
public struct MealGoalConsent: Codable, Sendable, Hashable {
    public var brain: BrainKind
    public var destination: String
    public var lines: [String]
    public var agreedAt: Date
}

public struct MealGoalNote: Sendable, Hashable {
    /// One for each adult who agreed, as Adult 1 and Adult 2. Fixed words: nothing typed is ever in them.
    public var lines: [String]

    static let rules = "Everyone has the same main dish. Only those adults' own plates differ: never the dish, and never a child's portion. "
        + "An allergy always comes before this. Don't give calories, and don't suggest skipping a meal, a fast or a diet."

    /// Exactly what goes beside the question. The consent sheet shows this.
    public var text: String { (lines + [Self.rules]).joined(separator: "\n") }

    /// Nil with the switch off, with no plan or one that is paused or hidden, and with nothing to say.
    /// - Parameter holdsLoss: as for `HealthPlanSettings.plates`: with it, a goal to lose weight isn't sent.
    public init?(_ settings: HealthPlanSettings, owner: FamilyProfile?, people: [FamilyProfile], holdsLoss: Bool, now: Date, calendar: Calendar) {
        guard settings.usesGoalInMealPlans else { return nil }
        self.init(preview: settings, owner: owner, people: people, holdsLoss: holdsLoss, now: now, calendar: calendar)
    }

    /// The same, for the consent sheet before the switch is on.
    public init?(preview settings: HealthPlanSettings, owner: FamilyProfile?, people: [FamilyProfile], holdsLoss: Bool, now: Date, calendar: Calendar) {
        let fits = settings.plates(owner: owner, people: people, holdsLoss: holdsLoss, now: now, calendar: calendar)
        let agreed = Set(settings.otherAdults.filter(\.agreesToBrain).map(\.id))
        // The owner first, then the others in the order they were added.
        let adults = [owner?.id].compactMap { $0 } + settings.otherAdults.map(\.id).filter { $0 != owner?.id && agreed.contains($0) }
        lines = adults.compactMap { fits[$0] }.enumerated().map { number, fit in "Adult \(number + 1) " + Self.words(fit) }
        guard !lines.isEmpty else { return nil }
    }

    private static func words(_ fit: PlateFit) -> String {
        switch fit {
        case .lighter: "wants to lose weight: a little less of the starchy or rich part, extra vegetables and enough protein."
        case .larger: "is bulking: a larger portion, with more protein and starch."
        case .portion: "has \(fit.amount)."
        }
    }

    /// Whether these words may go to this brain now. Apple's on-device brain needs no consent: nothing leaves.
    public func mayGo(to brain: BrainSettings, consent: MealGoalConsent?) -> Bool {
        guard brain.kind.leavesDevice else { return true }
        guard let consent else { return false }
        return consent.brain == brain.kind && consent.destination == ConsentBook.destination(brain) && consent.lines == lines
    }

    public func consent(to brain: BrainSettings, at date: Date) -> MealGoalConsent {
        MealGoalConsent(brain: brain.kind, destination: ConsentBook.destination(brain), lines: lines, agreedAt: date)
    }

    /// The company or machine it goes to, as people would say it.
    public static func recipient(_ brain: BrainSettings) -> String { ConsentBook.recipient(brain.kind) }
    /// What it says it keeps.
    public static func keeps(_ brain: BrainSettings) -> [String] { ConsentBook.keeps(brain.kind) }
}

/// What a brain told of a goal says back, checked by plain code before the family sees it. What passes still
/// waits for a tap.
public enum MealGoalCheck {
    private static let cutsAPlate = ["small portion", "smaller portion", "half portion", "half a portion", "reduced portion", "low calorie", "low fat", "low carb",
                                     "reduced calorie", "diet", "slimming", "skinny", "light", "lighter", "calorie", "calories", "kcal"]
    private static let skips = ["skip", "skipped", "nothing", "no dinner", "no lunch", "no breakfast", "no tea", "fasting", "meal replacement", "shake only", "juice only", "water only"]

    private static func has(_ phrases: [String], in text: String) -> Bool {
        let line = " " + DistressCheck.normalise(text) + " "
        return phrases.contains { line.contains(" " + $0 + " ") }
    }

    /// Why a dish or a recipe it proposed is refused, or nil when it may go on to be confirmed.
    public static func refusal(of action: ProposedAction, book: MealBook, profiles: ProfileBook, now: Date, calendar: Calendar) -> String? {
        let words = ["title", "text", "body"].compactMap { action.arguments[$0] }.joined(separator: " ")
        let named = ProposalSentence.clean(action.arguments["title"] ?? "A dish")
        guard [MealProposal.planTool, MealProposal.recipeTool].contains(action.tool) else { return nil }
        if HealthPlanSafety.isUnsafe(words) || has(skips, in: action.arguments["title"] ?? "") {
            return "Left out \(named): it isn't a meal Inglenook would plan."
        }
        // One that can't be read is refused with its own reason further on.
        guard action.tool == MealProposal.planTool,
              let plan = try? MealProposal.plan(from: action.arguments, book: book, profiles: profiles, now: now, calendar: calendar) else { return nil }
        let eaters = profiles.people.filter { plan.dish.eaters.contains($0.id) }
        if let allergy = MealCheck.warnings(for: plan.dish, in: book, people: profiles.people).first(where: { $0.kind == .allergy }) {
            return "Left out \(named), because of an allergy. \(allergy.text)"
        }
        if eaters.contains(where: { $0.stage == .child }), has(cutsAPlate, in: words) || plan.dish.portions.contains(where: { entry in eaters.contains { $0.id == entry.key && $0.stage == .child } }) {
            return "Left out \(named): a goal never changes what a child is given."
        }
        return nil
    }

    static let plainReply = "Here is what it came up with. Each one waits for you."

    /// The words beside them, or a plain line in their place when they give calories, cut a child's plate or
    /// suggest something that isn't safe.
    public static func reply(_ text: String) -> String {
        if HealthPlanSafety.isUnsafe(text) || has(["calorie", "calories", "kcal"], in: text) { return plainReply }
        let aboutAChild = has(["child", "children", "kid", "kids"], in: text) || text.contains("Child ")
        return aboutAChild && has(cutsAPlate, in: text) ? plainReply : text
    }
}
