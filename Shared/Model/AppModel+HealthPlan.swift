import Foundation
import InglenookCore
import Observation

/// Puts health numbers out of sight when words about an eating disorder are typed or said, wherever that
/// is. It carries no words, and only that they are to be hidden is kept, as if the person had chosen it.
@MainActor
final class HealthNumbers {
    static let shared = HealthNumbers()
    /// Asked for before Inglenook was listening, so it isn't lost.
    private var waiting = false
    var onHide: (() -> Void)? {
        didSet {
            guard waiting, let onHide else { return }
            waiting = false
            onHide()
        }
    }

    func hide() {
        if let onHide { onHide() } else { waiting = true }
    }
}

/// A health plan (Michael's yes in principle, 28 Dec 2026), for the adult whose device this is. Off until
/// they start one. All of it is plain code: a brain is only ever asked by the person's own question, and
/// only Apple's on this device.
extension AppModel {
    /// The adult a plan is for: whoever is you on this device, when they are 18 or over.
    var planPerson: FamilyProfile? { HealthPlanSafety.adult(in: vault.profiles, now: Date(), calendar: .current) }
    var planOn: Bool { vault.healthPlan.isOn && planPerson != nil }
    var activityOn: Bool { movementOn(.healthActivity) }
    var weightOn: Bool { movementOn(.healthWeight) }
    var numbersHidden: Bool { vault.healthPlan.numbersHidden }
    /// About what the person weighs, for what a rate of gain comes to in kilograms. From what was last read
    /// of Health, and never kept.
    var weightForGain: Double? { weightOn && !numbersHidden ? movement.plan?.roughWeight(now: Date(), calendar: .current) : nil }

    // MARK: What the person chooses

    /// Starts a plan or changes its goal. Returns why not, or nil. The height and weight aren't kept.
    func startHealthPlan(_ request: HealthPlanRequest) async -> String? {
        var plan = vault.healthPlan
        do {
            try plan.start(request, person: planPerson, now: Date(), calendar: .current)
        } catch let refusal as HealthPlanSafety.Refusal {
            return refusal.message
        } catch {
            return "That plan couldn't be started."
        }
        update { $0.healthPlan = plan }
        await syncMovement()
        await readHealthPlan()
        return nil
    }

    func setHealthPlan(_ change: (inout HealthPlanSettings) -> Void) async {
        update { change(&$0.healthPlan) }
        await syncMovement()
    }

    /// iOS asks about notifications the first time the look back is switched on.
    func setPlanNudge(on: Bool) async {
        let mark = openMark
        if on, !isUITest { movement.notificationsRefused = !(await BriefingScheduler.requestPermission()) }
        guard stillOpen(mark) else { return }
        await setHealthPlan { $0.reviewNudge = on }
    }

    /// The person's own answer to a suggestion. Nothing changes without it, and it isn't made again this week.
    func answerSuggestion(_ suggestion: PlanSuggestion, taking: Bool) async {
        let calendar = Calendar.current
        let week = calendar.mondayWeek(of: Date()).start
        await setHealthPlan {
            if taking { $0.targets = suggestion.targets }
            $0.answeredWeek = MealDay.stamp(week, calendar: calendar)
        }
        if taking, let steps = suggestion.steps { await setMovement { $0.setStepGoal(steps) } }
    }

    // MARK: Out of sight

    /// Shows or hides every health number here: steps, standing, the plan and what was eaten.
    func setNumbersHidden(_ hidden: Bool) async {
        await setHealthPlan { $0.numbersHidden = hidden }
        await readMovement()
        await readHealthPlan()
    }

    /// Called as Inglenook opens and after each change, so the check in front of a brain can reach the vault.
    func listenForHiding() {
        HealthNumbers.shared.onHide = { [weak self] in
            guard let self, self.state == .unlocked, !self.numbersHidden else { return }
            // With no numbers here there is nothing to hide, so nothing is kept.
            let tracksFigures = self.mealPeople.contains { !self.meals.tracking.tracking(for: $0).figures.isEmpty }
            guard self.vault.healthPlan.isOn || self.stepsOn || self.standingOn || self.healthAccess > .off || tracksFigures else { return }
            self.update { $0.healthPlan.numbersHidden = true }
            self.movement.figures = nil
            self.movement.plan = nil
            Task { await self.syncMovement() }
        }
    }

    // MARK: Reading

    /// Reads Health again for what the plan uses and is switched on. Nil with no plan, with the numbers
    /// hidden, or if Inglenook locked meanwhile.
    @discardableResult
    func readHealthPlan(now: Date = Date()) async -> PlanFigures? {
        guard state == .unlocked, planOn, !numbersHidden else {
            movement.plan = nil
            return nil
        }
        let calendar = Calendar.current
        let start = PlanFigures.start(now: now, calendar: calendar)
        let found: PlanFigures
        if isUITest {
            found = Self.inventedPlanFigures(activityOn: activityOn, weightOn: weightOn, now: now, calendar: calendar)
        } else {
            let mark = openMark
            let workouts = activityOn ? await HealthMovementStore.workouts(from: start, to: now) : []
            let minutes = activityOn ? await HealthMovementStore.exerciseMinutes(from: start, to: now, calendar: calendar) : [:]
            let steps = stepsOn ? await HealthMovementStore.steps(from: start, to: now, calendar: calendar) : [:]
            let first = calendar.date(byAdding: .day, value: -WeightTrend.days, to: calendar.startOfDay(for: now)) ?? start
            let weights = weightOn ? await HealthMovementStore.weights(from: first, to: now) : []
            // Locked while Health answered: its figures don't stay in memory.
            guard stillOpen(mark) else { return nil }
            // Home workouts count as strength, whether or not Apple Health has them too.
            found = PlanFigures(workouts: workouts + (activityOn ? vault.workouts.planWorkouts(since: start) : []), exerciseMinutes: minutes, weights: weights, steps: steps)
        }
        if movement.plan != found { movement.plan = found }
        return found
    }

    /// The plan as it stands, from what was last read. Nil until something has been.
    func currentPlanReview(now: Date = Date()) -> PlanReview? {
        guard planOn, let figures = movement.plan else { return nil }
        return PlanReview(vault.healthPlan, figures: figures, activityOn: activityOn, stepsOn: stepsOn, hasStepGoal: vault.movement.stepGoal != nil,
                          now: now, calendar: .current)
    }

    /// The same, read now.
    func planReview() async -> PlanReview? {
        await readHealthPlan()
        return currentPlanReview()
    }

    /// Invented figures for a UI test, where HealthKit's sheet can't be answered (rule 7).
    private static func inventedPlanFigures(activityOn: Bool, weightOn: Bool, now: Date, calendar: Calendar) -> PlanFigures {
        let today = calendar.startOfDay(for: now)
        func day(_ ago: Int, hour: Int = 7) -> Date { calendar.date(byAdding: .hour, value: hour, to: calendar.date(byAdding: .day, value: -ago, to: today) ?? today) ?? today }
        let workouts = activityOn ? [0, 2, 4, 7, 9, 12, 15, 18, 22, 25].map { ago in
            PlanWorkout(start: day(ago), end: day(ago).addingTimeInterval(35 * 60), kind: ago % 4 == 0 ? .strength : .walking)
        } : []
        let weights = weightOn ? stride(from: 0, through: 26, by: 2).map { PlanWeight(date: day($0), kilograms: 78 + Double($0) * 0.06) } : []
        return PlanFigures(workouts: workouts, weights: weights)
    }

    // MARK: Meals that fit it

    /// Whether nothing should encourage losing more: the weight has fallen fast or far enough, or it is on
    /// and hasn't been read yet.
    private var holdsLoss: Bool {
        guard weightOn else { return false }
        guard let review = currentPlanReview() else { return true }
        return review.hold != nil
    }

    /// Whose plate differs, and how. Empty with no plan, or with one that is paused or hidden.
    var plateFits: [UUID: PlateFit] {
        vault.healthPlan.plates(owner: planPerson, people: mealPeople, holdsLoss: holdsLoss, now: Date(), calendar: .current)
    }

    /// The meals as this device adds them up, for the shopping list and for your own plate. Never saved: the
    /// plan the family shares stays as it is. The same as `meals` with no plan.
    func fittedMeals(on days: [String]) -> MealBook { HealthPlates.fitted(meals, to: plateFits, people: mealPeople, on: days) }

    /// What a brain asked for meal ideas would be told, for the sheet that asks. The switch may still be off.
    var mealGoalPreview: MealGoalNote? {
        MealGoalNote(preview: vault.healthPlan, owner: planPerson, people: mealPeople, holdsLoss: holdsLoss, now: Date(), calendar: .current)
    }

    /// True when the switch is on and the brain for Meal ideas hasn't been agreed to in these words, so the
    /// sheet shows again before anything of a goal goes.
    var mealGoalNeedsAsking: Bool {
        guard vault.healthPlan.usesGoalInMealPlans, let note = mealGoalPreview else { return false }
        return !note.mayGo(to: brain(for: .mealIdeas), consent: vault.healthPlan.goalConsent)
    }

    /// True when a goal would go with Ask for meal ideas as things stand.
    var mealGoalGoes: Bool {
        guard vault.healthPlan.usesGoalInMealPlans, let note = mealGoalPreview else { return false }
        return note.mayGo(to: brain(for: .mealIdeas), consent: vault.healthPlan.goalConsent)
    }

    /// The person agreed on the sheet, to this company and these words.
    func agreeToMealGoal(_ note: MealGoalNote, for brain: BrainSettings) async {
        // Something changed while the sheet was open: what they agreed to isn't what would go.
        guard note == mealGoalPreview, brain == self.brain(for: .mealIdeas) else { return }
        await setHealthPlan { $0.useGoalInMealPlans(agreed: brain.kind.leavesDevice ? note.consent(to: brain, at: Date()) : nil) }
    }

    /// The words for a brain about to be asked for meal ideas, or nil when none may go to it.
    func mealGoalNote(for brain: BrainSettings) async -> MealGoalNote? {
        guard vault.healthPlan.usesGoalInMealPlans, planOn else { return nil }
        if weightOn { await readHealthPlan() }
        guard let note = MealGoalNote(vault.healthPlan, owner: planPerson, people: mealPeople, holdsLoss: holdsLoss, now: Date(), calendar: .current),
              note.mayGo(to: brain, consent: vault.healthPlan.goalConsent) else { return nil }
        return note
    }

    // MARK: In Ask

    /// "How is my health plan going?", answered by plain code whatever the brain, and what Inglenook won't
    /// help with while a plan is on. Kept as an answer with a Health figure in it is: not at all.
    func answerPlan(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        let words: String
        if numbersHidden {
            guard planOn && PlanQuestion.reads(text) || (stepsOn || standingOn) && MovementQuestion.read(text) != nil else { return false }
            words = PlanWords.hidden
        } else if planOn, HealthPlanSafety.isUnsafe(text) {
            words = HealthPlanSafety.refusalWords
        } else {
            guard planOn, PlanQuestion.reads(text), let review = await planReview() else { return false }
            words = review.summary(vault.healthPlan, activityOn: activityOn, weightOn: weightOn)
        }
        // The conversation it was asked in has ended meanwhile.
        guard isHere(id) else { return true }
        // The question that follows may be "And yesterday?", which is about steps: this one is about the week.
        answer(id, reply: words, web: nil, plainly: true, movement: MovementQuestion(about: .both, span: .week))
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
        return true
    }

    /// The plan for the on-device brain, read as it is asked.
    func planContext() async -> [ContextItem] {
        guard planOn, let review = await planReview() else { return [] }
        return PlanBrief.items(review, settings: vault.healthPlan, activityOn: activityOn, weightOn: weightOn)
    }
}

#if DEBUG
extension AppModel {
    /// "-InglenookSeedHealthPlan": an invented adult's plan to lose weight, with activity, weight and steps
    /// at Read only, and dinner today. With "bulk" after it the plan is to bulk, near the top of how fast.
    /// Test mode only, in its throwaway vault (rule 7).
    static func seededWithHealthPlan(_ fresh: Vault) -> Vault {
        var vault = fresh
        for id in [ConnectorID.healthActivity, .healthWeight, .healthSteps] { vault.policy.set(Grant(access: .read), for: id) }
        vault.healthPlan = HealthPlanSettings(targets: PlanTargets(workouts: 3, minutes: 90, strengthDays: 1))
        try? vault.healthPlan.start(HealthPlanRequest(goal: .lose, height: 172, weightNow: 78, anyApply: false),
                                    person: vault.profiles.ownerProfile, now: Date(), calendar: .current)
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "-InglenookSeedHealthPlan"), flag + 1 < arguments.count, arguments[flag + 1] == "bulk" {
            try? vault.healthPlan.start(HealthPlanRequest(goal: .bulk, anyApply: false, gainRate: GainRate(hundredths: 45)),
                                        person: vault.profiles.ownerProfile, now: Date(), calendar: .current)
        }
        // Dinner today from a recipe, so there is a plate to look at.
        if let owner = vault.profiles.owner, let recipe = try? vault.meals.save(Recipe(title: "Chicken curry", serves: 4, ingredients: IngredientParser.ingredients(from: "600 g chicken breast\n300 g rice\n2 onions\n200 g peas"))) {
            vault.meals.plan.add(Dish(recipeID: recipe.id, title: recipe.title, eaters: [owner]), on: MealDay.stamp(Date(), calendar: .current), at: .dinner)
        }
        return vault
    }
}
#endif
