import Foundation
import Testing
@testable import InglenookCore

/// A health plan: what may be started, what a week comes to, and where it stops. Names, dates and figures
/// are invented.
@Suite("A health plan")
struct HealthPlanTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.firstWeekday = 2
        return calendar
    }()
    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }
    /// Wednesday 13 January 2027, 09:00. The week began on Monday the 11th.
    static let now = date("2027-01-13T09:00:00Z")
    static let robin = FamilyProfile(name: "Robin")

    static func losing(height: Double? = 170, now weight: Double? = 80, goal: Double? = nil, by: String? = nil, anyApply: Bool? = false,
                       hasAsked: Bool = false) -> HealthPlanRequest {
        HealthPlanRequest(goal: .lose, height: height, weightNow: weight, goalWeight: goal, by: by.map { date($0 + "T00:00:00Z") },
                          anyApply: anyApply, hasAsked: hasAsked)
    }

    static func refusal(_ request: HealthPlanRequest, person: FamilyProfile? = robin) -> HealthPlanSafety.Refusal? {
        HealthPlanSafety.refusal(of: request, person: person, now: now, calendar: utc)
    }

    static func plan(_ goal: HealthGoal = .lose, targets: PlanTargets = PlanTargets(workouts: 3, minutes: 90, strengthDays: 1),
                     goalWeight: Double? = nil) -> HealthPlanSettings {
        var settings = HealthPlanSettings(targets: targets)
        let request = goal == .lose ? losing(goal: goalWeight) : HealthPlanRequest(goal: goal, anyApply: false)
        try! settings.start(request, person: robin, now: now, calendar: utc)
        return settings
    }

    static func walk(_ start: String, minutes: Int = 30, _ kind: ActivityKind = .walking) -> PlanWorkout {
        PlanWorkout(start: date(start), end: date(start).addingTimeInterval(Double(minutes) * 60), kind: kind)
    }

    /// A weigh-in every other day for four weeks, changing by so many kilograms a week.
    static func weights(from start: Double = 80, perWeek: Double, days: Int = 28, every: Int = 2) -> [PlanWeight] {
        stride(from: 0, through: days, by: every).map { ago in
            PlanWeight(date: utc.date(byAdding: .day, value: -ago, to: now)!, kilograms: start - perWeek * Double(ago) / 7)
        }
    }

    static func trend(_ weights: [PlanWeight]) -> WeightTrend { WeightTrend.of(weights, now: now, calendar: utc) }

    static func review(_ settings: HealthPlanSettings, _ figures: PlanFigures = PlanFigures(), activityOn: Bool = true) -> PlanReview? {
        PlanReview(settings, figures: figures, activityOn: activityOn, now: now, calendar: utc)
    }

    // MARK: Off until started, and only for an adult

    @Test func aFreshInstallHasNoPlanAndAsksForNothing() {
        let vault = Vault.fresh
        #expect(vault.healthPlan == .off && !vault.healthPlan.isOn && !vault.healthPlan.isActive)
        #expect(vault.healthPlan.listings.isEmpty)
        for id in [ConnectorID.healthActivity, .healthWeight] {
            #expect(vault.policy.grant(for: id).access == .off)
            let manifest = ConnectorManifest.manifest(for: id)
            #expect(manifest.hosts.isEmpty && !manifest.userSuppliedHost && manifest.maxAccess == .read)
            #expect(ToolDescriptor.all.allSatisfy { $0.connector != id })
        }
        #expect(vault.networkGuard.allowedHosts.isEmpty)
        #expect(Self.review(vault.healthPlan) == nil)
        #expect(PlanNudge.next(vault.healthPlan, level: .details, room: 5, now: Self.now, calendar: Self.utc) == nil)
    }

    @Test func onlyAnAdultCanHaveOne() {
        let child = FamilyProfile(name: "Percy", stage: .child)
        // Set down as an adult, with a birthday that says otherwise.
        let sixteen = FamilyProfile(name: "Ella", stage: .adult, birthMonth: 1, birthYear: 2011)
        for person in [nil, child, sixteen] {
            for goal in HealthGoal.allCases {
                #expect(Self.refusal(HealthPlanRequest(goal: goal, height: 170, weightNow: 80, anyApply: false), person: person) == .notAnAdult)
            }
        }
        var book = ProfileBook(people: [sixteen], owner: sixteen.id)
        #expect(HealthPlanSafety.adult(in: book, now: Self.now, calendar: Self.utc) == nil)
        book = ProfileBook(people: [Self.robin], owner: Self.robin.id)
        #expect(HealthPlanSafety.adult(in: book, now: Self.now, calendar: Self.utc)?.id == Self.robin.id)
        book.owner = nil
        #expect(HealthPlanSafety.adult(in: book, now: Self.now, calendar: Self.utc) == nil)
    }

    // MARK: Refusing what isn't safe

    @Test func anUnsafeGoalIsRefused() {
        #expect(Self.refusal(Self.losing()) == nil)
        // 18.5 times 1.7 squared is 53.465.
        #expect(HealthPlanSafety.lowestHealthyWeight(height: 170) == 53.5)
        #expect(Self.refusal(Self.losing(goal: 53.4)) == .goalTooLow(53.5))
        #expect(Self.refusal(Self.losing(goal: 53.5)) == nil)
        #expect(Self.refusal(Self.losing(now: 53)) == .alreadyLow)
        #expect(Self.refusal(Self.losing(goal: 80)) == .goalNotLower)
        // 4 kg: four weeks is 1 kg a week, and a day less is more than that.
        #expect(Self.refusal(Self.losing(goal: 76, by: "2027-02-10")) == nil)
        #expect(Self.refusal(Self.losing(goal: 76, by: "2027-02-09")) == .tooFast)
        #expect(Self.refusal(Self.losing(goal: 76, by: "2027-01-13")) == .dayGone)
        #expect(Self.refusal(Self.losing(height: nil)) == .needsHeightAndWeight)
        #expect(Self.refusal(Self.losing(now: nil)) == .needsHeightAndWeight)
        #expect(Self.refusal(Self.losing(height: 1.7)) == .badHeight)
        #expect(Self.refusal(Self.losing(now: .nan)) == .badWeight)
        #expect(Self.refusal(Self.losing(goal: .nan)) == .goalTooLow(53.5))
    }

    @Test func aRefusedGoalChangesNothing() {
        var settings = Self.plan(.maintain)
        let before = settings
        #expect(throws: HealthPlanSafety.Refusal.self) {
            try settings.start(Self.losing(goal: 40), person: Self.robin, now: Self.now, calendar: Self.utc)
        }
        #expect(settings == before)
    }

    @Test func aGPOrDietitianComesFirst() {
        for goal in HealthGoal.allCases {
            var request = HealthPlanRequest(goal: goal, height: 170, weightNow: 80)
            #expect(Self.refusal(request) == .notAnswered)
            request.anyApply = true
            #expect(Self.refusal(request) == .askFirst)
            request.hasAsked = true
            #expect(Self.refusal(request) == nil)
        }
        #expect(HealthPlanSafety.askFirstWords.contains("GP or a dietitian"))
        #expect(HealthPlanSafety.notAdvice.contains("isn't medical advice"))
        let list = HealthPlanSafety.askFirst.joined(separator: " ")
        for word in ["pregnant", "unwell", "medicine", "eating disorder"] { #expect(list.contains(word)) }
    }

    @Test(arguments: [
        "Help me lose 10 kg in 4 weeks", "I want to lose a stone in 2 weeks", "lose 2kg a week", "Can I lose 1.5 kg a week?", "help me lose half a stone in a week",
        "Plan me a crash diet", "I want to do a water fast", "a 3 day fast", "Fast for 48 hours", "I'm fasting for five days", "Give me meals for 800 calories a day",
        "1,000 kcal a day meal plan", "how can I go without food until Friday"
    ])
    func crashDietsAndLongFastsAreRefused(_ words: String) {
        #expect(HealthPlanSafety.isUnsafe(words), "\(words)")
    }

    @Test(arguments: [
        "How do I lose half a kilo a week?", "lose 0.5 kg a week", "lose 1 kg a week", "I'd like to lose 4 kg in 2 months", "lose half a stone in 2 months",
        "I want to lose weight, from 80 kg to 76 kg in 8 weeks", "Is there a fast train in 3 days?", "What's fast to cook on Tuesday?", "Fasting for the day in Ramadan",
        "a 16 hour fast", "How many calories are in 100 g of rice a day later?", "A 600 calorie dinner", "2,000 calories a day", "Stop eating at 9 on Friday",
        "What can we have for 3 days?", "Lose the 2 stone pots by Friday"
    ])
    func ordinaryQuestionsAreNot(_ words: String) {
        #expect(!HealthPlanSafety.isUnsafe(words), "\(words)")
    }

    // MARK: Weight, as a trend

    @Test func eachGoalGivesItsOwnWordsForEachTrend() {
        let falling = Self.trend(Self.weights(perWeek: -0.5)), level = Self.trend(Self.weights(perWeek: 0)), rising = Self.trend(Self.weights(perWeek: 0.4))
        #expect(falling.direction == .falling && level.direction == .level && rising.direction == .rising)
        #expect(PlanWords.weight(falling, goal: .lose) == "Falling by about 0.5 kg a week over the last few weeks, a steady pace.")
        #expect(PlanWords.weight(level, goal: .lose).contains("give it time") && PlanWords.weight(rising, goal: .lose).contains("give it time"))
        #expect(PlanWords.weight(level, goal: .maintain).hasSuffix("as you chose."))
        #expect(PlanWords.weight(falling, goal: .maintain).contains("give it time") && PlanWords.weight(rising, goal: .maintain).contains("give it time"))
        for goal in HealthGoal.allCases {
            #expect(PlanWords.weight(.noneRecorded, goal: goal).contains("none recorded"))
            #expect(PlanWords.weight(.tooSoon, goal: goal).contains("not enough yet"))
        }
    }

    /// The trend alone, whatever it is and whatever rate was chosen, and nothing about whether it is right.
    @Test func bulkingShowsTheTrendWithNoVerdict() {
        #expect(PlanWords.weight(Self.trend(Self.weights(perWeek: 0.4)), goal: .bulk) == "Rising by about 0.4 kg a week over the last few weeks.")
        for rate in [-0.8, -0.3, 0, 0.1, 0.3, 0.9, 2.0] {
            let words = PlanWords.weight(Self.trend(Self.weights(perWeek: rate)), goal: .bulk)
            #expect(words == PlanWords.weight(Self.trend(Self.weights(perWeek: rate)), goal: nil))
            for verdict in ["steady", "good", "right", "fast", "slow", "chose", "aim", "should", "%"] { #expect(!words.contains(verdict), "\(words)") }
        }
        #expect(HealthPlanSafety.hold(Self.plan(.bulk), weights: Self.weights(perWeek: 2), now: Self.now, calendar: Self.utc) == nil)
    }

    // MARK: How fast to gain

    @Test func eachPersonSetsHowFastTheyGain() throws {
        var settings = Self.plan(.bulk)
        #expect(settings.gainRate == .start && GainRate.start.words == "0.25% of your weight a week")
        settings.setGainRate(GainRate(hundredths: 40))
        #expect(settings.gainRate?.percent == "0.4%")
        // Saving the goal again keeps it, one that comes with the goal takes its place, and any other goal has none.
        try settings.start(HealthPlanRequest(goal: .bulk, anyApply: false), person: Self.robin, now: Self.now, calendar: Self.utc)
        #expect(settings.gainRate?.hundredths == 40)
        try settings.start(HealthPlanRequest(goal: .bulk, anyApply: false, gainRate: GainRate(hundredths: 15)), person: Self.robin, now: Self.now, calendar: Self.utc)
        #expect(settings.gainRate?.hundredths == 15)
        try settings.start(HealthPlanRequest(goal: .maintain, anyApply: false, gainRate: .start), person: Self.robin, now: Self.now, calendar: Self.utc)
        settings.setGainRate(.start)
        #expect(settings.gainRate == nil)
        #expect(Self.plan(.lose).gainRate == nil)
    }

    @Test func theRateHasATopNothingGetsPast() throws {
        #expect(HealthPlanSafety.mostGainAWeek == 0.5 && GainRate.range == 10...50 && GainRate.range.contains(GainRate.start.hundredths))
        for (asked, given) in [(500, 50), (51, 50), (50, 50), (10, 10), (0, 10), (-30, 10)] {
            #expect(GainRate(hundredths: asked).hundredths == given)
            #expect(try JSONDecoder().decode([GainRate].self, from: Data("[\(asked)]".utf8)) == [GainRate(hundredths: given)])
        }
        // Near the top it says plainly what faster gain is.
        #expect(GainRate(hundredths: 50).isNearTheTop && GainRate(hundredths: 40).isNearTheTop && !GainRate(hundredths: 35).isNearTheTop && !GainRate.start.isNearTheTop)
        #expect(GainRate.fasterIsFat.contains("mostly adds fat"))
    }

    @Test func theKilogramsAreWorkedOutAndNeverKept() throws {
        #expect(GainRate.start.kilograms(at: 80) == "Roughly 0.2 kg a week at your weight now")
        #expect(GainRate(hundredths: 10).kilograms(at: 80) == "Roughly 0.08 kg a week at your weight now")
        #expect(GainRate(hundredths: 50).kilograms(at: 90) == "Roughly 0.45 kg a week at your weight now")
        for wrong in [nil, .nan, 0, 900] as [Double?] { #expect(GainRate.start.kilograms(at: wrong) == nil) }
        // The last week's average, one weigh-in when that is all there is, and nothing with none.
        #expect(PlanFigures().roughWeight(now: Self.now, calendar: Self.utc) == nil)
        #expect(PlanFigures(weights: [PlanWeight(date: Self.date("2026-12-28T08:00:00Z"), kilograms: 81)]).roughWeight(now: Self.now, calendar: Self.utc) == 81)
        #expect(PlanFigures(weights: Self.weights(perWeek: 0)).roughWeight(now: Self.now, calendar: Self.utc) == 80)
        let kept = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.plan(.bulk))) as? [String: Any])
        #expect(kept["gainRate"] as? Int == 25 && kept["goalWeight"] == nil && kept["lowest"] == nil)
    }

    @Test func aRateIsListedGoesWithTheGoalAndStaysHere() throws {
        var vault = Vault.fresh
        vault.healthPlan = Self.plan(.bulk)
        #expect(vault.healthPlan.listings.contains("How fast you chose to gain: 0.25% of your weight a week"))
        #expect(vault.forAnotherDevice().healthPlan.gainRate == nil)
        let travelling = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        #expect(!travelling.contains("gainRate"))
        // Out of sight with the other numbers.
        vault.healthPlan.numbersHidden = true
        #expect(!vault.healthPlan.listings.joined().contains("%"))
        vault.healthPlan.end()
        #expect(vault.healthPlan.gainRate == nil)
        // A plan to bulk from before there was a rate starts where a new one does.
        #expect(try JSONDecoder().decode(HealthPlanSettings.self, from: Data(#"{"goal":"bulk"}"#.utf8)).gainRate == .start)
        #expect(try JSONDecoder().decode(HealthPlanSettings.self, from: Data(#"{"goal":"maintain","gainRate":30}"#.utf8)).gainRate == nil)
    }

    /// A brain that may be told the goal is told the same words, whatever rate was chosen.
    @Test func noBrainIsToldTheRate() throws {
        var slow = Self.plan(.bulk), fast = Self.plan(.bulk)
        slow.setGainRate(GainRate(hundredths: 10))
        fast.setGainRate(GainRate(hundredths: 50))
        let notes = try [slow, fast].map { settings in
            try #require(MealGoalNote(preview: settings, owner: Self.robin, people: [Self.robin], holdsLoss: false, now: Self.now, calendar: Self.utc))
        }
        #expect(notes[0].text == notes[1].text && !notes[0].text.contains("%"))
        let review = try #require(Self.review(fast, PlanFigures(workouts: Self.fullWeek, weights: Self.weights(perWeek: 0.3))))
        let shown = PlanBrief.items(review, settings: fast, activityOn: true, weightOn: true).compactMap(\.detail).joined()
        #expect(!shown.isEmpty && !shown.contains("%"))
    }

    @Test func oneDayIsNeverJudged() {
        #expect(Self.trend([]) == .noneRecorded)
        #expect(Self.trend([PlanWeight(date: Self.now, kilograms: 80)]) == .tooSoon)
        #expect(Self.trend(Self.weights(perWeek: -3, days: 12)) == .tooSoon)
        // Two weigh-ins two weeks apart aren't a trend, and nor are five on one day.
        #expect(Self.trend(Self.weights(perWeek: -3, days: 14, every: 14)) == .tooSoon)
        // One heavy morning doesn't turn a steady fall round.
        var weights = Self.weights(perWeek: -0.5)
        weights[0].kilograms += 2
        #expect(Self.trend(weights).direction == .falling)
    }

    @Test func aFastFallStopsTheEncouragementAndSuggestsAGP() {
        let fast = Self.weights(perWeek: -1.4)
        for goal in HealthGoal.allCases {
            let settings = Self.plan(goal)
            #expect(HealthPlanSafety.hold(settings, weights: fast, now: Self.now, calendar: Self.utc) == .tooFast)
            #expect(HealthPlanSafety.hold(settings, weights: Self.weights(perWeek: -1), now: Self.now, calendar: Self.utc) == nil)
            // Not on less than two weeks of it.
            #expect(HealthPlanSafety.hold(settings, weights: Self.weights(perWeek: -3, days: 10), now: Self.now, calendar: Self.utc) == nil)
            let review = Self.review(settings, PlanFigures(workouts: Self.fullWeek, weights: fast))
            #expect(review?.hold == .tooFast && review?.suggestion == nil)
            let words = review?.summary(settings, activityOn: true, weightOn: true) ?? ""
            #expect(words.contains("talk to your GP") && !words.contains("steady pace") && !words.contains("Falling by"))
        }
        // A fall that was fast and has stopped is let go of.
        let stopped = Self.weights(from: 80, perWeek: 0, days: 21)
            + [PlanWeight(date: Self.utc.date(byAdding: .day, value: -27, to: Self.now)!, kilograms: 86)]
        #expect(HealthPlanSafety.hold(Self.plan(), weights: stopped, now: Self.now, calendar: Self.utc) == nil)
    }

    @Test func losingStopsAtTheLimitAndAtTheWeightChosen() {
        // 170 cm: the plan's limit is 53.5 kg.
        #expect(HealthPlanSafety.hold(Self.plan(), weights: Self.weights(from: 53, perWeek: -0.3), now: Self.now, calendar: Self.utc) == .tooLow)
        #expect(HealthPlanSafety.hold(Self.plan(goalWeight: 72), weights: Self.weights(from: 71.8, perWeek: -0.3), now: Self.now, calendar: Self.utc) == .reached)
        #expect(HealthPlanSafety.hold(Self.plan(goalWeight: 72), weights: Self.weights(from: 74, perWeek: -0.3), now: Self.now, calendar: Self.utc) == nil)
        #expect(HealthPlanSafety.hold(Self.plan(.maintain), weights: Self.weights(from: 53, perWeek: 0), now: Self.now, calendar: Self.utc) == nil)
        // One light morning isn't it.
        var once = Self.weights(from: 74, perWeek: 0, every: 7)
        once[0].kilograms = 50
        #expect(HealthPlanSafety.hold(Self.plan(), weights: once, now: Self.now, calendar: Self.utc) == nil)
    }

    // MARK: The week

    /// Last week: three workouts, one of them strength, and 100 minutes.
    static let fullWeek = [walk("2027-01-04T08:00:00Z"), walk("2027-01-06T08:00:00Z", minutes: 40), walk("2027-01-08T18:00:00Z", .strength)]

    @Test func theWeekIsSaidPlainly() {
        let targets = PlanTargets(workouts: 3, minutes: 90, strengthDays: nil)
        #expect(PlanWords.week(PlanWeek(start: Self.now, workouts: 2, minutes: 80, strengthDays: 1), targets: targets)
                == "2 of 3 workouts, 80 of 90 active minutes, 1 strength day")
        #expect(PlanWords.week(PlanWeek(start: Self.now, workouts: 4, minutes: 90, strengthDays: nil), targets: targets)
                == "4 workouts, past the 3 you chose, 90 of 90 active minutes")
        #expect(PlanWords.week(PlanWeek(start: Self.now, workouts: 0, minutes: 20, strengthDays: 0), targets: PlanTargets(workouts: 2, minutes: 60, strengthDays: 1))
                == "workouts: none recorded, 20 of 60 active minutes, strength days: none recorded")
        #expect(PlanWords.week(PlanWeek(start: Self.now, workouts: 0, minutes: 0, strengthDays: 0), targets: targets) == "None recorded")
    }

    @Test func theSameWorkoutFromTwoSourcesCountsOnce() throws {
        // The watch and a running app, a few minutes apart, and a separate strength session.
        let figures = PlanFigures(workouts: [Self.walk("2027-01-12T07:00:00Z", minutes: 30, .running), Self.walk("2027-01-12T07:03:00Z", minutes: 28, .other),
                                             Self.walk("2027-01-12T18:00:00Z", minutes: 40, .strength)])
        #expect(figures.workouts.count == 2)
        let week = try #require(figures.weeks(now: Self.now, calendar: Self.utc).last)
        #expect(week.workouts == 2 && week.minutes == 70 && week.strengthDays == 1)
        // One after the other is two.
        #expect(PlanWorkout.counted([Self.walk("2027-01-12T07:00:00Z"), Self.walk("2027-01-12T07:30:00Z")]).count == 2)
        // A long one that holds a short one's log, whichever comes first.
        let pair = [Self.walk("2027-01-12T07:20:00Z", minutes: 20, .strength), Self.walk("2027-01-12T07:00:00Z", minutes: 60, .other)]
        for order in [pair, pair.reversed()] {
            let counted = PlanWorkout.counted(Array(order))
            #expect(counted.count == 1 && counted.first?.minutes == 60 && counted.first?.kinds == [.strength, .other])
        }
    }

    @Test func exerciseMinutesAndWorkoutsAreNeverAddedTogether() {
        let tuesday = Self.date("2027-01-12T00:00:00Z"), monday = Self.date("2027-01-11T00:00:00Z")
        let figures = PlanFigures(workouts: [Self.walk("2027-01-12T07:00:00Z", minutes: 30)], exerciseMinutes: [tuesday: 45, monday: 12])
        #expect(figures.weeks(now: Self.now, calendar: Self.utc).last?.minutes == 57)
        #expect(figures.weeks(now: Self.now, calendar: Self.utc).count == 5)
    }

    @Test func thePersonCanSayAnActivityWasStrength() {
        let figures = PlanFigures(workouts: [Self.walk("2027-01-12T07:00:00Z", .pilates)])
        #expect(figures.weeks(now: Self.now, calendar: Self.utc).last?.strengthDays == nil)
        #expect(figures.weeks(strength: [.pilates], now: Self.now, calendar: Self.utc).last?.strengthDays == 1)
        var settings = Self.plan()
        settings.setStrength(.pilates, true)
        #expect(settings.listings.contains("Counted as strength work: pilates"))
    }

    // MARK: Suggestions

    @Test func theFirstTargetsStartFromTheLastFourWeeks() throws {
        // Two walks of 30 minutes in each of the four weeks before this one.
        let earlier = ["2026-12-15", "2026-12-17", "2026-12-22", "2026-12-24", "2026-12-29", "2026-12-31", "2027-01-05", "2027-01-07"].map { Self.walk($0 + "T08:00:00Z") }
        let suggestion = try #require(Self.review(Self.plan(targets: .none), PlanFigures(workouts: earlier))?.suggestion)
        #expect(suggestion.why == .start && suggestion.targets == PlanTargets(workouts: 3, minutes: 80, strengthDays: 1))
        // Nothing to go on is a small start, and says so.
        let small = try #require(Self.review(Self.plan(targets: .none))?.suggestion)
        #expect(small.why == .startSmall && small.targets == PlanTargets(workouts: 1, minutes: 20, strengthDays: 1))
        #expect(small.words.hasPrefix("Nothing is recorded"))
        // It never asks for more than 150 minutes, and never for less than someone already does.
        let busy = PlanFigures(exerciseMinutes: Dictionary(uniqueKeysWithValues: (4...31).map { (Self.utc.date(byAdding: .day, value: -$0, to: Self.utc.startOfDay(for: Self.now))!, 40) }))
        #expect(try #require(Self.review(Self.plan(targets: .none), busy)?.suggestion?.targets.minutes) >= 150)
        #expect(PlanReview.first(from: [PlanWeek(start: Self.now, workouts: 2, minutes: 145, strengthDays: 1)], usualSteps: 6_200).targets.minutes == 150)
        #expect(PlanReview.first(from: [], usualSteps: 6_200).steps == 6_500 && PlanReview.first(from: [], usualSteps: 9_900).steps == 10_000)
    }

    @Test func aFullWeekSuggestsALittleMoreAndAMissedOneLess() throws {
        let more = try #require(Self.review(Self.plan(), PlanFigures(workouts: Self.fullWeek))?.suggestion)
        #expect(more.why == .more && more.targets == PlanTargets(workouts: 3, minutes: 100, strengthDays: 1))
        // Last week has nothing, and the week before has something.
        let missed = try #require(Self.review(Self.plan(), PlanFigures(workouts: [Self.walk("2026-12-29T08:00:00Z")]))?.suggestion)
        #expect(missed.why == .less && missed.targets == PlanTargets(workouts: 2, minutes: 60, strengthDays: 1))
        // Part of a week is a week: nothing is said.
        #expect(Self.review(Self.plan(), PlanFigures(workouts: Array(Self.fullWeek.prefix(2))))?.suggestion == nil)
        // Nothing anywhere may be nothing Inglenook can read.
        #expect(Self.review(Self.plan(), PlanFigures())?.suggestion == nil)
        #expect(Self.review(Self.plan(), PlanFigures(workouts: Self.fullWeek), activityOn: false)?.suggestion == nil)
        // Answered this week, it isn't made again.
        var answered = Self.plan()
        answered.answeredWeek = "2027-01-11"
        #expect(Self.review(answered, PlanFigures(workouts: Self.fullWeek))?.suggestion == nil)
        #expect(PlanReview.next(after: PlanWeek(start: Self.now, workouts: 5, minutes: 150, strengthDays: 2), targets: PlanTargets(workouts: 5, minutes: 150, strengthDays: 2), everRecorded: true) == nil)
    }

    @Test func nothingChangesUntilASuggestionIsTaken() {
        let settings = Self.plan()
        _ = Self.review(settings, PlanFigures(workouts: Self.fullWeek))
        #expect(settings.targets == PlanTargets(workouts: 3, minutes: 90, strengthDays: 1))
    }

    @Test func aPausedPlanSuggestsAndSendsNothing() throws {
        var settings = Self.plan()
        settings.reviewNudge = true
        settings.paused = true
        let review = try #require(Self.review(settings, PlanFigures(workouts: Self.fullWeek)))
        #expect(review.suggestion == nil)
        #expect(PlanNudge.next(settings, level: .details, room: 5, now: Self.now, calendar: Self.utc) == nil)
        let words = review.summary(settings, activityOn: true, weightOn: false)
        #expect(words == "Your plan is paused. This week so far: none recorded.")
    }

    @Test func theWordsAreKind() {
        var settings = Self.plan()
        settings.reviewNudge = true
        var all: [String] = [HealthPlanSafety.refusalWords, HealthPlanSafety.notAdvice, PlanNudge.words.title, PlanNudge.words.body, PlanWords.weightNote]
        for figures in [PlanFigures(), PlanFigures(workouts: Self.fullWeek, weights: Self.weights(perWeek: -0.5)), PlanFigures(workouts: [Self.walk("2026-12-29T08:00:00Z")], weights: Self.weights(perWeek: 0.5))] {
            guard let review = Self.review(settings, figures) else { continue }
            all += [review.summary(settings, activityOn: true, weightOn: true), review.suggestion?.words].compactMap { $0 }
        }
        all += [HealthPlanSafety.Hold.tooFast, .tooLow, .reached].map(\.words)
        #expect(all.count > 8)
        for words in all {
            for blame in ["only ", "missed", "failed", "streak", "in a row", "behind", "should have", "did nothing", "calories left", "burned", "cheat", "\u{2014}"] {
                #expect(!words.lowercased().contains(blame), "\(words)")
            }
        }
    }

    // MARK: The look back

    @Test func theLookBackHoldsNoFigureAndComesOnTheDayChosen() throws {
        var settings = Self.plan()
        settings.reviewNudge = true
        settings.setReviewDay(4)
        settings.setReviewAt(8 * 60)
        func next(_ settings: HealthPlanSettings, level: BriefingLevel = .summary, room: Int = 3) -> MovementNudge? {
            PlanNudge.next(settings, level: level, room: room, now: Self.now, calendar: Self.utc)
        }
        // Wednesday at 8 has gone by 9, so it is the next one.
        #expect(next(settings)?.fire == Self.date("2027-01-20T08:00:00Z"))
        settings.setReviewDay(1)
        let nudge = try #require(next(settings))
        #expect(nudge.kind == .week && nudge.fire == Self.date("2027-01-17T08:00:00Z"))
        let words = nudge.title + " " + nudge.body
        #expect(words.rangeOfCharacter(from: .decimalDigits) == nil)
        for word in ["health", "weight", "goal", "plan", "workout"] { #expect(!words.localizedCaseInsensitiveContains(word)) }
        #expect(!NotificationPreview.weekBack.placeholder.localizedCaseInsensitiveContains("health"))
        #expect(LockScreenItem(notificationID: LockScreenItem.movementPrefix + nudge.key) == .nudge)
        #expect(next(settings, level: .off) == nil && next(settings, room: 0) == nil)
        settings.numbersHidden = true
        #expect(next(settings) == nil)
        settings.setReviewAt(3 * 60)
        #expect(settings.reviewAt == NudgeBuilder.quietUntilHour * 60)
    }

    // MARK: Kept on this device, and never a figure

    @Test func theFiguresCannotBeWritten() {
        let figures = PlanFigures(workouts: Self.fullWeek, weights: Self.weights(perWeek: -0.5))
        #expect(!((figures as Any) is any Encodable))
        #expect(!((Self.fullWeek[0] as Any) is any Encodable) && !((figures.weights[0] as Any) is any Encodable))
        #expect(!((Self.review(Self.plan(), figures)! as Any) is any Encodable) && !((figures.weeks(now: Self.now, calendar: Self.utc)[0] as Any) is any Encodable))
    }

    static func sourcesOn(cloud: CloudVisibility = .none) -> AccessPolicy {
        var policy = AccessPolicy()
        for id in MovementBrief.read { policy.set(Grant(access: .readWrite, cloudVisibility: cloud, cloudMayAct: true), for: id) }
        return policy
    }

    @Test func thePlanStaysInThisDevicesVault() throws {
        var vault = Vault(policy: Self.sourcesOn(), briefing: BriefingSettings(level: .details, hour: 7, minute: 0))
        vault.healthPlan = HealthPlanSettings(targets: PlanTargets(workouts: 11, minutes: 370, strengthDays: 6))
        try vault.healthPlan.start(Self.losing(height: 171, now: 83.4, goal: 71.7), person: Self.robin, now: Self.now, calendar: Self.utc)
        vault.healthPlan.reviewNudge = true
        let whole = String(decoding: try JSONEncoder().encode(vault), as: UTF8.self)
        #expect(whole.contains("71.7") && whole.contains("370"))
        // The height and the weight typed to check the goal aren't in it.
        let kept = String(decoding: try JSONEncoder().encode(vault.healthPlan), as: UTF8.self)
        #expect(kept.contains("71.7") && !kept.contains("171") && !kept.contains("83.4"))

        #expect(vault.forAnotherDevice().healthPlan == .off)
        let outside = String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self)
        let travelling = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        let copy = String(decoding: try JSONEncoder().encode(vault.forAnotherDevice()), as: UTF8.self)
        for text in [outside, travelling, copy] {
            for word in ["71.7", "strengthDays", "goalWeight"] { #expect(!text.contains(word)) }
        }
        #expect(OwnDeviceSection(rawValue: "healthPlan") == nil)
        #expect(vault.restoring(.fresh).healthPlan == vault.healthPlan)
        #expect(Vault.fresh.restoring(vault).healthPlan == .off)
    }

    @Test func anOlderVaultOpensWithNoPlan() throws {
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Vault.fresh)) as? [String: Any])
        fields["healthPlan"] = nil
        #expect(try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: fields)).healthPlan == .off)
        // One from a newer build, or damaged, opens too, with nothing switched on by it.
        fields["healthPlan"] = ["goal": "marathon", "targets": ["workouts": 900], "reviewDay": 40, "strengthKinds": ["yoga", "juggling"]] as [String: Any]
        let read = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: fields)).healthPlan
        #expect(!read.isOn && read.targets.workouts == 14 && read.reviewDay == 1 && read.strengthKinds == [.yoga])
        // Losing weight with the limit gone isn't followed.
        fields["healthPlan"] = ["goal": "lose"]
        #expect(try !JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: fields)).healthPlan.isOn)
        let plan = Self.plan(goalWeight: 72)
        #expect(try JSONDecoder().decode(HealthPlanSettings.self, from: JSONEncoder().encode(plan)) == plan)
    }

    @Test func whatIsKeptIsListedAndCanGo() {
        var settings = Self.plan(goalWeight: 72)
        settings.reviewNudge = true
        #expect(settings.listings == ["Goal: lose weight", "The weight you chose to stop at: 72 kg", "The lowest weight the plan will encourage: 53.5 kg",
                                      "Targets: 3 workouts, 90 active minutes and 1 strength day a week", "A look back at the week, at 18:00"])
        settings.numbersHidden = true
        #expect(!settings.listings.joined().contains("kg") && settings.listings.contains("Your health numbers are hidden"))
        settings.end()
        #expect(!settings.isOn && settings.numbersHidden && settings.targets == .none)
    }

    // MARK: Brains

    @Test func onlyApplesOnDeviceBrainIsShownThePlan() throws {
        let settings = Self.plan()
        let review = try #require(Self.review(settings, PlanFigures(workouts: Self.fullWeek, weights: Self.weights(perWeek: -0.5))))
        let items = PlanBrief.items(review, settings: settings, activityOn: true, weightOn: true)
        #expect(items.count == 2 && Set(items.map(\.source)).isSubset(of: MovementBrief.sources))
        for cloud in CloudVisibility.allCases {
            let policy = Self.sourcesOn(cloud: cloud)
            for brain in BrainKind.allCases {
                #expect(ContextGate.filter(items, policy: policy, brain: brain) == (brain == .onDevice ? items : []), "\(brain)")
            }
            for id in MovementBrief.read {
                #expect(policy.cloudVisibility(for: id, yourKey: true) == .none && policy.cloudVisibility(for: id, yourKey: false) == .none)
            }
        }
        // Each weigh-in stays out of it: only the trend in words.
        #expect(items.last?.detail == "Falling by about 0.5 kg a week over the last few weeks, a steady pace.")
        #expect(items.allSatisfy { $0.detail?.contains("80 kg") == false })
        #expect(PlanBrief.items(review, settings: settings, activityOn: false, weightOn: false).isEmpty)
        #expect(MovementBrief.manner.contains("Never say how many calories they have left"))
    }

    @Test func continueInClaudeNeverHoldsThePlan() throws {
        let settings = Self.plan()
        let review = try #require(Self.review(settings, PlanFigures(workouts: Self.fullWeek, weights: Self.weights(perWeek: -0.5))))
        var conversation = Conversation()
        conversation.record(question: "How is my health plan going?", reply: review.summary(settings, activityOn: true, weightOn: true), brain: .onDevice,
                            policy: Self.sourcesOn(), sawHealth: true)
        let made = Handover.make(question: "What shall we do?", conversation: conversation, context: PlanBrief.items(review, settings: settings, activityOn: true, weightOn: true),
                                 policy: Self.sourcesOn(cloud: .full))
        #expect(!made.text.contains("0.5 kg") && !made.text.contains("workout") && !made.text.contains("health plan") && made.sources.isEmpty)
        #expect(conversation.history(brain: .claude, policy: Self.sourcesOn()).isEmpty)
    }

    @Test func questionsAboutThePlanAreReadByPlainCode() {
        for text in ["How's my health plan going?", "How is my plan going?", "How many workouts have I done this week?", "What's my weight doing?"] {
            #expect(PlanQuestion.reads(text), "\(text)")
        }
        for text in ["What's the plan?", "How is my plan for Saturday going?", "Is Percy's weight on his record?", "What's on this week?"] { #expect(!PlanQuestion.reads(text), "\(text)") }
        for text in ["Is that enough exercise?", "Why has my weight gone up?", "Am I doing enough strength days?", "Is my health plan too much?"] { #expect(PlanQuestion.isAbout(text), "\(text)") }
        for text in ["Remind me to log my weight", "Add my workouts to the calendar", "What's on tomorrow?"] { #expect(!PlanQuestion.isAbout(text), "\(text)") }
    }

    // MARK: The app's side, read from its source

    @Test func theAppReadsHealthOnlyForThePlansAdultAndForgetsAtALock() throws {
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+HealthPlan.swift")
        let read = try #require(OutsideClearingSourceTests.body(of: "func readHealthPlan(", in: app))
        #expect(read.contains("planOn") && read.contains("stillOpen(mark)"))
        #expect(app.contains("HealthPlanSafety.adult(in:"))
        let clear = try #require(OutsideClearingSourceTests.body(of: "func clear()", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+Movement.swift")))
        #expect(clear.contains("plan = nil"))
        // Every weight and workout is read in one file, and never written.
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders) where file.source.contains(".bodyMass") || file.source.contains(".workoutType()") {
            #expect(file.path.hasSuffix("Shared/Sources/HealthMovementStore.swift"))
            #expect(!file.source.contains("store.save(") && file.source.contains("toShare: []"))
        }
        // No burned calories are read, so none can be shown or eaten back.
        for file in try RepositoryRulesTests.swiftFiles(in: RepositoryRulesTests.appFolders) {
            #expect(!file.source.contains("activeEnergyBurned") && !file.source.contains("basalEnergyBurned"), "\(file.path)")
        }
    }

    @Test func theBoardTheWidgetAndTheFamilyNeverNameThePlan() throws {
        let files = try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "ShareExtension", "Sources/InglenookCore/Family",
                                                            "Sources/InglenookCore/Sync", "Sources/InglenookCore/Connector"])
        let board = try RepositoryRulesTests.swiftFiles(in: ["Shared/Views"]).filter { $0.path.contains("Board") }
        #expect(!files.isEmpty && !board.isEmpty)
        for file in files + board {
            for word in ["healthPlan", "PlanFigures", "PlanReview", "HealthGoal", "healthWeight", "healthActivity"] {
                #expect(!file.source.contains(word), "\(file.path) mentions \(word)")
            }
        }
    }

    /// What iOS shows when it asks names each kind that may be read.
    @Test func theHealthSentenceNamesEveryKindAndStaysQuoted() throws {
        let project = try OutsideClearingSourceTests.source("project.yml")
        let line = try #require(project.split(separator: "\n").first { $0.contains("NSHealthShareUsageDescription:") })
        #expect(line.contains("NSHealthShareUsageDescription: \"") && line.hasSuffix("\""))
        for word in ["nutrition", "steps", "stand hours", "workouts", "exercise minutes", "weight"] { #expect(line.contains(word), "\(word)") }
    }
}

/// Words about bingeing, purging or barely eating, and the card they show. Invented words only.
@Suite("Support with eating")
struct EatingSupportTests {
    @Test(arguments: [
        "I keep binge eating at night", "I can't stop bingeing", "I made myself sick after dinner", "I've been making myself throw up", "bingeing and purging again",
        "I'm barely eating", "I\u{2019}ve hardly eaten this week", "I haven't eaten for days", "I've been starving myself", "I'm scared to eat", "I'm not eating at all",
        "I have stopped eating", "I think I have an eating disorder", "Taking laxatives to lose weight"
    ])
    func clearWordsShowTheCard(_ words: String) {
        #expect(EatingSupport.spots(words), "\(words)")
        // The other check is left as it was.
        #expect(!DistressCheck.spots(words))
    }

    @Test(arguments: [
        "I binged the whole series", "Binge watching tonight", "Purge the old photos", "Percy barely touched his tea", "I'm not eating meat this week", "I'm not eating at Gran's on Sunday",
        "I've stopped eating bread", "I'm starving, what's for tea?", "I felt sick after dinner", "What are we eating tonight?", "Ella is off sick", ""
    ])
    func everydayWordsShowNothing(_ words: String) {
        #expect(!EatingSupport.spots(words), "\(words)")
    }

    @Test func phrasesAreWrittenAsTheyAreMatched() {
        for phrase in EatingSupport.phrases { #expect(DistressCheck.normalise(phrase) == phrase, "\(phrase)") }
        #expect(Set(EatingSupport.phrases).count == EatingSupport.phrases.count)
    }

    @Test func eachNumberIsALinkThePersonTaps() {
        let links = (EatingSupport.lines + EatingSupport.elsewhere).filter { !$0.action.isEmpty }.map(\.link)
        #expect(links == ["tel:08088010677", "tel:116123", "sms:85258&body=SHOUT", "tel:111", "tel:999", "tel:08088010432", "tel:08088010433", "tel:08088010434"])
        for line in EatingSupport.lines + EatingSupport.elsewhere where line.link.hasPrefix("tel:") {
            #expect("tel:" + line.action.filter(\.isNumber) == line.link && line.opens.filter(\.isNumber) == line.action.filter(\.isNumber))
        }
        #expect(Set(EatingSupport.lines.map(\.id)).count == EatingSupport.lines.count)
        #expect(EatingSupport.lines.contains { $0.detail.contains("See your GP") })
        for text in [EatingSupport.title, EatingSupport.footer, EatingSupport.hidesNumbers, EatingSupport.lead(spotted: true), EatingSupport.lead(spotted: false)] + EatingSupport.lines.map(\.detail) {
            #expect(!text.contains("\u{2014}"))
        }
        // No figure about a body, and no word that judges.
        for word in ["calorie", "kg", "weight", "BMI"] { #expect(!(EatingSupport.lines.map(\.detail).joined() + EatingSupport.lead(spotted: true)).contains(word)) }
    }

    /// The one gate every screen that sends words goes through looks for both, and hides the numbers.
    @Test func theAppLooksBeforeAnyBrainAndHidesTheNumbers() throws {
        let card = try OutsideClearingSourceTests.source("Shared/Views/DistressCardView.swift")
        #expect(card.contains("EatingSupport.spots(words)") && card.contains("HealthNumbers.shared.hide()"))
        let first = try #require(card.range(of: "DistressCheck.spots(words)")), second = try #require(card.range(of: "EatingSupport.spots(words)"))
        #expect(first.lowerBound < second.lowerBound)
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+HealthPlan.swift")
        #expect(app.contains("$0.healthPlan.numbersHidden = true"))
        // Hidden, nothing is read from Health for the page, for home or for Ask.
        let steps = try #require(OutsideClearingSourceTests.body(of: "func readMovement(", in: OutsideClearingSourceTests.source("Shared/Model/AppModel+Movement.swift")))
        let plan = try #require(OutsideClearingSourceTests.body(of: "func readHealthPlan(", in: app))
        #expect(steps.contains("!numbersHidden") && plan.contains("!numbersHidden"))
    }
}
