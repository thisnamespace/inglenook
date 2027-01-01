import Foundation
import Testing
@testable import InglenookCore

/// Guided set-up, with invented people and made-up answers.
@Suite("Set-up guides")
struct SetupGuideTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }
    /// A Monday, at 9 in the morning.
    private let now = Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!
    private let robin = FamilyProfile(name: "Robin", stage: .adult)
    private let percy = FamilyProfile(name: "Percy", stage: .child)

    /// Taps each choice in turn, by id, in the question given.
    private func tap(_ ids: [String], in id: GuideQuestion.ID, of questions: [GuideQuestion], into answers: inout GuideAnswers) throws {
        let question = try #require(questions.first { $0.id == id })
        for one in ids {
            let choice = try #require(question.choices.first { $0.id == one }, "\(one)")
            answers.tap(choice, in: question)
        }
    }

    private func eating(_ want: [String] = [], watch: [String] = [], own: String? = nil) throws -> GuideAnswers {
        var answers = GuideAnswers()
        try tap(want, in: .want, of: EatingGuide.questions(answers, numbersHidden: false), into: &answers)
        try tap(watch, in: .watch, of: EatingGuide.questions(answers, numbersHidden: false), into: &answers)
        if let own { try tap([own], in: .ownFigures, of: EatingGuide.questions(answers, numbersHidden: false), into: &answers) }
        return answers
    }

    private func workout(_ picks: [(GuideQuestion.ID, [String])]) throws -> GuideAnswers {
        var answers = GuideAnswers()
        let questions = WorkoutGuide.questions(asksHealth: true, calendar: Self.calendar)
        for (id, ids) in picks { try tap(ids, in: id, of: questions, into: &answers) }
        return answers
    }

    private func start(_ answers: GuideAnswers, over book: WorkoutBook = .empty, person: FamilyProfile? = nil, anyApply: Bool? = false) throws -> WorkoutBook {
        try WorkoutGuide.started(answers, over: book, person: person ?? robin, anyApply: anyApply, hasAsked: false, at: now, calendar: Self.calendar)
    }

    // MARK: Answers

    @Test func oneReplacesAndManyToggles() throws {
        let one = GuideQuestion(.active, "How much?", "", [GuideChoice("a", "A"), GuideChoice("b", "B")])
        let many = GuideQuestion(.kit, "Which?", kind: .many, [GuideChoice("a", "A"), GuideChoice("b", "B"), GuideChoice("none", "None", isAlone: true)])
        var answers = GuideAnswers()
        answers.tap(one.choices[0], in: one)
        answers.tap(one.choices[1], in: one)
        #expect(answers.all(.active) == ["b"] && answers.one(.active) == "b")
        answers.tap(many.choices[0], in: many)
        answers.tap(many.choices[1], in: many)
        #expect(answers.all(.kit) == ["a", "b"])
        answers.tap(many.choices[0], in: many)
        #expect(answers.all(.kit) == ["b"] && !answers.has("a", for: .kit))
        answers.tap(many.choices[1], in: many)
        #expect(answers.isAnswered(.kit) && !answers.hasPick(.kit))
    }

    @Test func aChoiceOnItsOwnClearsTheRestAndIsClearedByThem() {
        let many = GuideQuestion(.kit, "Which?", kind: .many, [GuideChoice("a", "A"), GuideChoice("b", "B"), GuideChoice("none", "None", isAlone: true), .unsure])
        var answers = GuideAnswers()
        answers.tap(many.choices[0], in: many)
        answers.tap(many.choices[1], in: many)
        answers.tap(many.choices[2], in: many)
        #expect(answers.all(.kit) == ["none"])
        answers.tap(.unsure, in: many)
        #expect(answers.all(.kit) == ["unsure"])
        answers.tap(many.choices[0], in: many)
        #expect(answers.all(.kit) == ["a"])
    }

    @Test func aChoiceNotOfferedIsIgnoredAndAnswersAreKept() throws {
        let question = GuideQuestion(.want, "What?", "", [GuideChoice("a", "A")])
        var answers = GuideAnswers()
        answers.tap(GuideChoice("z", "Z"), in: question)
        #expect(answers == GuideAnswers())
        answers.tap(question.choices[0], in: question)
        let back = try JSONDecoder().decode(GuideAnswers.self, from: JSONEncoder().encode(answers))
        #expect(back == answers && back.one(.want) == "a")
    }

    // MARK: Health plan

    @Test func withNoAnswersAHealthPlanStartsSmall() {
        let filled = HealthGuide.filled(GuideAnswers())
        #expect(filled.goal == .maintain)
        #expect(filled.targets == PlanTargets(workouts: 2, minutes: 60, strengthDays: 1))
    }

    @Test(arguments: ["move", "strength", "lose", "gain", "unsure"])
    func someoneWhoMovesMostDaysIsAskedForMore(want: String) throws {
        var answers = GuideAnswers()
        let questions = HealthGuide.questions(answers)
        try tap([want], in: .want, of: questions, into: &answers)
        try tap(["lots"], in: .active, of: questions, into: &answers)
        let targets = HealthGuide.filled(answers).targets
        #expect(targets.minutes == 150)
        #expect((targets.strengthDays ?? 0) >= 2)
    }

    @Test(arguments: ["move", "strength", "lose", "gain", "unsure"])
    func onlyLosingWeightAsksForMeasuresAndHealthIsAlwaysAsked(want: String) throws {
        var answers = GuideAnswers()
        #expect(HealthGuide.questions(answers).map(\.id) == [.want, .active, .healthCheck])
        try tap([want], in: .want, of: HealthGuide.questions(answers), into: &answers)
        let ids = HealthGuide.questions(answers).map(\.id)
        #expect(ids.contains(.healthCheck))
        #expect(ids.contains(.measures) == (want == "lose"))
    }

    @Test func aFilledGoalStillHasToPassTheChecks() throws {
        var answers = GuideAnswers()
        try tap(["lose"], in: .want, of: HealthGuide.questions(answers), into: &answers)
        func refusal(_ answers: GuideAnswers, anyApply: Bool?) -> HealthPlanSafety.Refusal? {
            HealthPlanSafety.refusal(of: HealthPlanRequest(goal: HealthGuide.filled(answers).goal, anyApply: anyApply),
                                     person: robin, now: now, calendar: Self.calendar)
        }
        #expect(refusal(answers, anyApply: false) == .needsHeightAndWeight)
        #expect(refusal(answers, anyApply: nil) == .notAnswered)
        #expect(refusal(GuideAnswers(), anyApply: nil) == .notAnswered)
        #expect(refusal(GuideAnswers(), anyApply: true) == .askFirst)
    }

    // MARK: Eating well

    @Test func notSureIsFibreAndVariety() throws {
        for answers in [try eating(["unsure"]), GuideAnswers()] {
            let filled = EatingGuide.filled(answers, over: .off, numbersHidden: false)
            #expect(filled.picks == [.fibre, .variety])
            #expect((filled.target(for: .fibre)?.amount ?? 0) >= 30)
        }
    }

    @Test func justSeeingGivesFiguresWithNoTargets() throws {
        let answers = try eating(["see"])
        #expect(!EatingGuide.questions(answers, numbersHidden: false).contains { $0.id == .ownFigures })
        let filled = EatingGuide.filled(answers, over: .off, numbersHidden: false)
        #expect(!filled.figures.isEmpty && filled.targets.isEmpty)
    }

    @Test func ownFiguresGivesThePicksWithoutTargets() throws {
        let filled = EatingGuide.filled(try eating(["fibre", "salt"], own: "yes"), over: .off, numbersHidden: false)
        #expect(filled.picks == [.fibre, .salt])
        #expect(filled.targets.isEmpty)
    }

    @Test func whatTheGuideDoesNotDecideIsLeftAlone() throws {
        let calories = TrackTarget(kind: .atMost, amount: 2_100)
        let before = PersonTracking(picks: [.calories, .goodSources], sources: [.iodine, .iron], targets: ["calories": calories])
        let filled = EatingGuide.filled(try eating(["fibre"], watch: ["calcium"]), over: before, numbersHidden: false)
        #expect(filled.picks.contains(.calories) && filled.target(for: .calories) == calories)
        #expect(filled.sources == [.iodine, .calcium])
        #expect(filled.picks.contains(.goodSources))
    }

    @Test func outOfSightNoFigureIsOfferedOrAdded() throws {
        let offered = EatingGuide.questions(GuideAnswers(), numbersHidden: true).flatMap { $0.choices.map(\.id) }
        #expect(Set(offered).isDisjoint(with: ["fibre", "salt", "saturates", "protein", "see"]))
        // Answers from before the figures were hidden.
        let answers = try eating(["fibre"])
        #expect(!EatingGuide.questions(answers, numbersHidden: true).contains { $0.id == .ownFigures })
        #expect(EatingGuide.filled(answers, over: .off, numbersHidden: true).figures.isEmpty)
        let salt = TrackTarget(kind: .atMost, amount: 4)
        let before = PersonTracking(picks: [.salt], targets: ["salt": salt])
        let filled = EatingGuide.filled(answers, over: before, numbersHidden: true)
        #expect(filled.figures == [.salt] && filled.targets == ["salt": salt])
    }

    @Test func noEatingChoiceMentionsCaloriesOrSugar() throws {
        for answers in [GuideAnswers(), try eating(["fibre"])] {
            for hidden in [false, true] {
                for choice in EatingGuide.questions(answers, numbersHidden: hidden).flatMap(\.choices) {
                    let words = "\(choice.id) \(choice.title) \(choice.line)".lowercased()
                    #expect(!words.contains("calorie") && !words.contains("sugar"), "\(choice.id)")
                }
            }
        }
    }

    @Test func openedAgainItKeepsTheSamePicks() {
        let before = PersonTracking(picks: [.fibre, .salt, .variety])
        let filled = EatingGuide.filled(EatingGuide.start(from: before), over: before, numbersHidden: false)
        #expect(filled.picks == before.picks)
    }

    // MARK: Home workouts

    @Test func withNoAnswersItStartsGently() {
        let filled = WorkoutGuide.filled(GuideAnswers(), over: .empty)
        #expect(filled.goal == .startGently && filled.days == 2 && filled.minutes == 20)
    }

    @Test func pickedDaysSetTheCountAndTheReminderDaysButNotTheReminder() throws {
        let book = try start(try workout([(.days, ["2", "4", "6"])]))
        #expect(book.days == 3)
        #expect(book.reminders.days == [2, 4, 6])
        #expect(!book.reminders.isOn)
    }

    @Test func aWeekOfDaysIsCutToSix() throws {
        let book = try start(try workout([(.days, WorkoutGuide.week.map(String.init))]))
        #expect(book.days == 6)
        #expect(book.reminders.days == [2, 3, 4, 5, 6, 7])
    }

    @Test func kitPassedByStaysAndNoneClearsIt() throws {
        var before = WorkoutBook()
        before.kit = [.bands, .chair]
        #expect(WorkoutGuide.filled(GuideAnswers(), over: before).kit == [.bands, .chair])
        #expect(WorkoutGuide.filled(try workout([(.kit, ["none"])]), over: before).kit.isEmpty)
    }

    @Test func aFirstPlanHasToBeAskedAbout() {
        let before = WorkoutBook()
        #expect(throws: WorkoutProblem.askFirst) { try start(GuideAnswers(), over: before, anyApply: nil) }
        #expect(before == WorkoutBook() && !before.isOn)
    }

    @Test func aChildCannotStartOne() {
        #expect(throws: WorkoutProblem.notAnAdult) { try start(GuideAnswers(), person: percy) }
    }

    @Test func whatWasRecordedAndTheWeightsStay() throws {
        var before = WorkoutBook()
        before.kit = [.dumbbells]
        before.setWeights([5, 7.5], for: .dumbbells)
        before = try start(GuideAnswers(), over: before)
        let next = try #require(before.next)
        try before.finish(WorkoutDone(workout: next.id, name: next.name, start: now, end: now.addingTimeInterval(1_200),
                                      lifts: [WorkoutDone.Lift(exercise: next.exercises[0].exercise, sets: [8, 8])], feeling: .right))
        let after = try start(try workout([(.experience, ["some"])]), over: before, anyApply: nil)
        #expect(after.done == before.done && after.done.count == 1)
        #expect(after.weights == [.dumbbells: [5, 7.5]])
    }

    @Test func healthIsOnlyAskedForTheFirstPlan() {
        #expect(WorkoutGuide.questions(asksHealth: true, calendar: Self.calendar).contains { $0.id == .healthCheck })
        #expect(!WorkoutGuide.questions(asksHealth: false, calendar: Self.calendar).contains { $0.id == .healthCheck })
    }

    @Test func withEveryMovementLeftOutItIsSafeOrSaysSo() throws {
        let answers = try workout([(.kit, ["none"]), (.leaveOut, WorkoutAvoid.allCases.map(\.rawValue))])
        do {
            let book = try start(answers)
            let allowed = Set(WorkoutExercise.possible(with: [], leavingOut: Set(WorkoutAvoid.allCases)).map(\.id))
            let planned = try #require(book.plan).workouts.flatMap(\.exercises)
            #expect(!planned.isEmpty && planned.allSatisfy { allowed.contains($0.exercise) })
        } catch let problem as WorkoutProblem {
            #expect(problem == .nothingPossible)
        }
    }

    // MARK: Words

    @Test func everyQuestionReadsWell() throws {
        var lose = GuideAnswers()
        try tap(["lose"], in: .want, of: HealthGuide.questions(lose), into: &lose)
        let questions = HealthGuide.questions(lose)
            + EatingGuide.questions(try eating(["fibre"]), numbersHidden: false)
            + EatingGuide.questions(GuideAnswers(), numbersHidden: true)
            + WorkoutGuide.questions(asksHealth: true, calendar: Self.calendar)
        for question in questions {
            #expect(!question.title.isEmpty, "\(question.id)")
            #expect(Set(question.choices.map(\.id)).count == question.choices.count, "\(question.id)")
            let words = [question.title, question.detail] + question.choices.flatMap { [$0.title, $0.line] }
            #expect(!words.contains { $0.contains("\u{2014}") }, "\(question.id)")
            #expect(question.choices.allSatisfy { !$0.title.isEmpty }, "\(question.id)")
        }
    }

    // MARK: Opened again

    @Test func aTargetTheyHaveStaysTheirs() {
        let now = PersonTracking(picks: [.salt, .fibre], targets: [TrackPick.salt.rawValue: TrackTarget(kind: .atMost, amount: 4)])
        let again = EatingGuide.filled(EatingGuide.start(from: now), over: now, numbersHidden: false)
        #expect(again == now)
        var answers = EatingGuide.start(from: now)
        answers.set(["no"], for: .ownFigures)
        let usual = EatingGuide.filled(answers, over: now, numbersHidden: false)
        #expect(usual.target(for: .salt)?.amount == 4)
        #expect(usual.target(for: .fibre)?.amount == 30)
    }

    @Test func onlyCountingMealsIsLeftAtThat() {
        let now = PersonTracking(picks: [.goodSources], sources: [.iron])
        #expect(EatingGuide.filled(EatingGuide.start(from: now), over: now, numbersHidden: false) == now)
    }

    @Test func untickingTheOnlyKitTakesItOut() throws {
        var book = WorkoutBook()
        book.kit = [.bench]
        var answers = WorkoutGuide.start(from: book)
        let question = try #require(WorkoutGuide.questions(asksHealth: false, calendar: Calendar(identifier: .gregorian)).first { $0.id == .kit })
        answers.tap(try #require(question.choices.first { $0.id == WorkoutKit.bench.rawValue }), in: question)
        #expect(WorkoutGuide.filled(answers, over: book).kit.isEmpty)
    }

    @Test func aPlansTargetsStayUntilHowMuchTheyMoveIsSaid() {
        let now = PlanTargets(workouts: 5, minutes: 200, strengthDays: 3)
        #expect(HealthGuide.filled(GuideAnswers(), over: now).targets == now)
        var answers = GuideAnswers()
        answers.set(["some"], for: .active)
        #expect(HealthGuide.filled(answers, over: now).targets.minutes == 90)
    }

    @Test func aGuideIsFoundAgainByItsName() {
        for guide in [SetupGuide.healthPlan, .eatingWell(UUID()), .workouts] { #expect(SetupGuide(name: guide.name, person: guide.person) == guide) }
        #expect(SetupGuide(name: "eatingWell", person: nil) == nil)
    }
}
