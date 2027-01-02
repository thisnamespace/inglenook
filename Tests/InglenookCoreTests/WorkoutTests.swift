import Foundation
import Testing
@testable import InglenookCore

/// Home workouts, with an invented adult and made-up sessions.
@Suite("Home workouts")
struct WorkoutTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    /// A Monday, at 9 in the morning.
    private let now = Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!
    private let robin = FamilyProfile(name: "Robin", stage: .adult)

    private func book(_ goal: WorkoutGoal = .getStronger, kit: Set<WorkoutKit> = [.dumbbells]) throws -> WorkoutBook {
        var book = WorkoutBook()
        book.kit = kit
        if kit.contains(.dumbbells) { book.setWeights([10, 5, 7.5], for: .dumbbells) }
        book.goal = goal
        book.setDays(2)
        book.setMinutes(30)
        try book.start(WorkoutMaker.plan(for: book, now: now), person: robin, anyApply: false, hasAsked: false, now: now, calendar: Self.calendar)
        return book
    }

    private func planned(_ exercise: String, _ sets: Int = 3, _ low: Int = 8, _ high: Int = 12, at weight: Double? = nil) -> WorkoutPlan {
        WorkoutPlan(workouts: [PlannedWorkout(name: "Workout A", exercises: [PlannedExercise(exercise: exercise, sets: sets, low: low, high: high, weight: weight)])], made: now)
    }

    private func book(with plan: WorkoutPlan, kit: Set<WorkoutKit> = [.dumbbells]) throws -> WorkoutBook {
        var book = try book(kit: kit)
        try book.start(plan, person: robin, anyApply: nil, hasAsked: false, now: now, calendar: Self.calendar)
        return book
    }

    @discardableResult
    private func record(_ book: inout WorkoutBook, _ sets: [Int], at weight: Double? = nil, _ feeling: WorkoutFeeling = .right, day: Int = 0, hurt: Bool = false) throws -> [String] {
        let next = try #require(book.next), start = now.addingTimeInterval(Double(day) * 86_400)
        return try book.finish(WorkoutDone(workout: next.id, name: next.name, start: start, end: start.addingTimeInterval(1_500),
                                           lifts: [WorkoutDone.Lift(exercise: next.exercises[0].exercise, weight: weight, sets: sets, cameOut: hurt)], feeling: feeling))
    }

    // MARK: The list and the plan

    @Test func everyExerciseIsSound() {
        #expect(Set(WorkoutExercise.all.map(\.id)).count == WorkoutExercise.all.count)
        for one in WorkoutExercise.all {
            #expect(one.range.lowerBound >= one.least && one.range.upperBound <= one.most, "\(one.id)")
            if let load = one.load { #expect(load.hasWeights && one.needs.contains(load), "\(one.id)") }
            if let harder = one.harder { #expect(WorkoutExercise.named(harder)?.pattern == one.pattern, "\(one.id)") }
        }
        // With nothing at home there is still one of each, and with every movement left out something gentle stays.
        #expect(Set(WorkoutExercise.possible(with: [], leavingOut: []).map(\.pattern)).count == 5)
        #expect(!WorkoutExercise.possible(with: [], leavingOut: Set(WorkoutAvoid.allCases)).isEmpty)
    }

    @Test(arguments: WorkoutGoal.allCases, WorkoutBook.minuteChoices)
    func itsOwnPlanFitsTheKitAndTheTime(goal: WorkoutGoal, minutes: Int) throws {
        for kit in [Set<WorkoutKit>(), [.dumbbells], [.bands, .chair], Set(WorkoutKit.allCases)] {
            var book = WorkoutBook()
            book.kit = kit
            book.goal = goal
            book.leaveOut = [.overhead]
            book.setMinutes(minutes)
            let plan = try WorkoutMaker.plan(for: book, now: now)
            #expect(plan.workouts.count == 2)
            for workout in plan.workouts {
                #expect(!workout.exercises.isEmpty && WorkoutProgress.minutes(workout.exercises) <= Double(minutes))
                for one in workout.exercises { #expect(one.known!.needs.isSubset(of: kit) && !one.known!.involves.contains(.overhead)) }
            }
        }
    }

    @Test func onlyAnAdultStartsOneAndOnlyOnceAsked() throws {
        var book = WorkoutBook()
        let plan = try WorkoutMaker.plan(for: book, now: now)
        func start(_ person: FamilyProfile?, _ any: Bool?, _ asked: Bool = false) throws { try book.start(plan, person: person, anyApply: any, hasAsked: asked, now: now, calendar: Self.calendar) }
        #expect(throws: WorkoutProblem.notAnAdult) { try start(nil, false) }
        #expect(throws: WorkoutProblem.notAnAdult) { try start(FamilyProfile(name: "Percy", stage: .child), false) }
        #expect(throws: WorkoutProblem.askFirst) { try start(robin, nil) }
        #expect(throws: WorkoutProblem.askFirst) { try start(robin, true) }
        #expect(!book.isOn)
        try start(robin, true, true)
        #expect(book.isOn)
        // The answer is nowhere in what is kept.
        let kept = String(decoding: try JSONEncoder().encode(book), as: UTF8.self)
        #expect(!kept.contains("anyApply") && !kept.contains("hasAsked"))
        // One with something in it they can't do isn't started.
        #expect(throws: WorkoutProblem.nothingPossible) { try book.start(planned("pull-up"), person: robin, anyApply: nil, hasAsked: false, now: now, calendar: Self.calendar) }
    }

    @Test func theyTakeTurns() throws {
        var book = try book()
        let names = [try #require(book.next).name]
        #expect(names == ["Workout A"])
        try record(&book, [8, 8, 8], at: 5)
        #expect(book.next?.name == "Workout B")
    }

    // MARK: Getting stronger

    @Test func theNextWeightComesAfterTwoGoodOnes() throws {
        var book = try book(with: planned("floor-press", at: 5))
        #expect(try record(&book, [12, 12, 12], at: 5).isEmpty)
        #expect(try record(&book, [12, 13, 12], at: 5, day: 2).first?.contains("ready for 7.5 kg") == true)
        #expect(book.next?.exercises.first == PlannedExercise(exercise: "floor-press", sets: 3, low: 8, high: 12, weight: 7.5))
        // Twice at the old weight says nothing about the new one.
        #expect(try record(&book, [12, 12, 12], at: 7.5, day: 4).isEmpty)
    }

    @Test func withNothingHeavierItIsMoreOrTheNextOneUp() throws {
        var book = try book(with: planned("floor-press", at: 10))
        try record(&book, [12, 12, 12], at: 10)
        #expect(try record(&book, [12, 12, 12], at: 10, day: 2).first?.contains("a little more") == true)
        #expect(book.next?.exercises.first?.high == 14 && book.next?.exercises.first?.weight == 10)
        var body = try self.book(with: planned("knee-press-up", 2, 6, 12), kit: [])
        try record(&body, [12, 12])
        try record(&body, [12, 12], day: 2)
        #expect(body.next?.exercises.first?.exercise == "press-up")
    }

    @Test func fallingShortIsTheSameAgainAndThenALittleLess() throws {
        var book = try book(with: planned("floor-press", at: 7.5))
        #expect(try record(&book, [8, 6, 5], at: 7.5).isEmpty)
        #expect(book.next?.exercises.first?.weight == 7.5)
        #expect(try record(&book, [8, 7, 6], at: 7.5, day: 2).first?.contains("lighter") == true)
        #expect(book.next?.exercises.first?.weight == 5)
        // One hard day after a good one changes nothing.
        try record(&book, [12, 12, 12], at: 5, day: 4)
        try record(&book, [12, 12, 12], at: 5, .hard, day: 6)
        #expect(book.next?.exercises.first?.weight == 5)
    }

    @Test func whatHurtComesOutAndStaysOut() throws {
        var book = try book()
        let first = try #require(book.next?.exercises.first).exercise
        #expect(try record(&book, [], hurt: true).first?.contains("GP") == true)
        #expect(book.out == [first] && !book.possible.contains { $0.id == first })
        #expect(book.plan?.workouts.allSatisfy { !$0.exercises.contains { $0.exercise == first } } == true)
        book.putBack(first)
        #expect(book.possible.contains { $0.id == first })
    }

    @Test func theFirstWeekBackIsEasier() throws {
        let workout = try #require(try book().next)
        #expect(!WorkoutProgress.today(workout, after: [now.addingTimeInterval(-13 * 86_400)], now: now).isEasier)
        let back = WorkoutProgress.today(workout, after: [now.addingTimeInterval(-14 * 86_400)], now: now)
        // Still easier a few days on, and not a week later.
        func again(_ days: Double) -> Bool { WorkoutProgress.today(workout, after: [now.addingTimeInterval(-40 * 86_400), now.addingTimeInterval(-days * 86_400)], now: now).isEasier }
        #expect(again(3) && !again(8) && !WorkoutProgress.today(workout, after: [], now: now).isEasier)
        #expect(back.isEasier && back.workout.exercises.map(\.sets) == workout.exercises.map { $0.sets - 1 })
    }

    @Test func anEasierWeekChangesNothing() throws {
        var book = try book(with: planned("floor-press", at: 7.5))
        for day in [0, 2] {
            let next = try #require(book.next), start = now.addingTimeInterval(Double(day) * 86_400)
            let said = try book.finish(WorkoutDone(workout: next.id, name: next.name, start: start, end: start.addingTimeInterval(900),
                                                   lifts: [WorkoutDone.Lift(exercise: "floor-press", weight: 7.5, sets: [8, 8])], feeling: .right, wasEasier: true))
            #expect(said.isEmpty && book.next?.exercises.first?.weight == 7.5 && book.next?.exercises.first?.low == 8)
        }
    }

    // MARK: Keeping it

    @Test func itStaysOnThisDeviceAndIsListed() throws {
        var vault = Vault.fresh
        vault.workouts = try book()
        try record(&vault.workouts, [8, 8, 8], at: 5)
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).workouts == vault.workouts)
        #expect(vault.forAnotherDevice().workouts == .empty)
        #expect(vault.workouts.listings.contains { $0.contains("dumbbells (5 kg, 7.5 kg, 10 kg)") })
        #expect(vault.workouts.listings.contains("1 workout recorded"))
        var fields = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(vault)) as? [String: Any])
        fields["workouts"] = ["kit": ["trampoline", "bands"], "days": 90, "goal": "marathon", "weights": ["dumbbells": [-4, 9000, 6]]]
        let read = try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: fields)).workouts
        #expect(read.kit == [.bands] && read.days == 6 && read.goal == .startGently && read.weights == [.dumbbells: [6]])
        #expect(WorkoutBook.weights(in: "5, 7.5 and 10kg") == [5, 7.5, 10])
    }

    // MARK: Reminders

    private func reminders(_ days: Set<Int> = [2, 4], at minutes: Int = 18 * 60) -> WorkoutReminders {
        var reminders = WorkoutReminders()
        reminders.isOn = true
        for day in days { reminders.setDay(day, true) }
        reminders.setAt(minutes)
        return reminders
    }

    private func plan(_ reminders: WorkoutReminders, firmer: Bool = false, done: [WorkoutDone] = [], level: BriefingLevel = .details, at date: Date? = nil) -> [MovementNudge] {
        reminders.planned(firmer: firmer, done: done, level: level, room: 20, now: date ?? now, calendar: Self.calendar)
    }

    @Test func oneADayAndFirmerOnlyWithExtraSupport() {
        #expect(plan(WorkoutReminders()).isEmpty)
        let gentle = plan(reminders())
        #expect(gentle.count == 2 && gentle.allSatisfy { $0.title.contains("if you'd like") })
        let firm = plan(reminders(), firmer: true)
        #expect(firm.prefix(3).map { Int($0.fire.timeIntervalSince(firm[0].fire) / 60) } == [0, 15, 45] && firm.count == 6)
        #expect(!(gentle + firm).contains { ($0.title + $0.body).range(of: "miss|kg|streak|row", options: .regularExpression) != nil })
        // No later ask past 8, unless they chose a later time. None in the quiet hours.
        #expect(plan(reminders(at: 19 * 60 + 30), firmer: true).count == 4)
        #expect(plan(reminders(at: 20 * 60 + 30), firmer: true).count == 6)
        #expect(plan(reminders(at: 21 * 60 + 50), firmer: true).count == 2)
        var mild = reminders()
        mild.mayBeFirmer = false
        #expect(plan(mild, firmer: true).count == 2)
        #expect(plan(reminders(), level: .off).isEmpty)
    }

    @Test func itGoesQuietAfterThreeLeftAlone() {
        var reminders = reminders([1, 2, 3, 4, 5, 6, 7])
        #expect(plan(reminders).count == 3)
        reminders.lookBack(done: [], now: now, calendar: Self.calendar)
        #expect(reminders.leftAlone == 0)
        reminders.lookBack(done: [], now: now.addingTimeInterval(2 * 86_400), calendar: Self.calendar)
        #expect(reminders.leftAlone == 2 && !reminders.asksToChange)
        reminders.lookBack(done: [], now: now.addingTimeInterval(3 * 86_400), calendar: Self.calendar)
        #expect(reminders.asksToChange && plan(reminders, at: now.addingTimeInterval(3 * 86_400)).isEmpty)
        reminders.answered()
        #expect(!reminders.asksToChange)
        reminders.notToday(now: now, calendar: Self.calendar)
        #expect(plan(reminders).allSatisfy { !Self.calendar.isDate($0.fire, inSameDayAs: now) })
    }

    // MARK: The AI

    @Test func onlyWhatWasAgreedGoes() throws {
        var vault = Vault.fresh
        vault.healthPlan = HealthPlanSettings(targets: PlanTargets(workouts: 3))
        var book = try book()
        book.leaveOut = [.jumping]
        try record(&book, [8, 9, 10], at: 7.5)
        let plain = try WorkoutAsk(book), full = try WorkoutAsk(book, withDone: true)
        #expect(plain.words.contains("get stronger") && plain.words.contains("7.5 kg") && plain.words.contains("jumping"))
        #expect(!plain.words.contains("8, 9, 10") && full.words.contains("8, 9, 10 at 7.5 kg"))
        for word in ["2027", "Robin"] { #expect(!full.words.contains(word) && !full.system.contains(word)) }
        // What hurt isn't told, only that it isn't on the list.
        try record(&book, [], hurt: true)
        let out = try #require(book.out.first), after = try WorkoutAsk(book, withDone: true)
        #expect(!after.system.contains("- \(out):") && !after.words.lowercased().contains("hurt"))
    }

    @Test(arguments: ["I have a bad back", "my knee hurts", "I weigh 82 kg", "I'm 47", "I had surgery in May", "asthma", "I'm pregnant", "high blood pressure", "trying to lose weight", "5 ft", "my GP said no"])
    func whatIsAboutTheBodyStaysHere(answer: String) throws {
        // It is taken out and the rest goes (rule 8).
        #expect(WorkoutAsk.withoutTheBody(answer).leftOut)
        let ask = try WorkoutAsk(book(), answers: [WorkoutAsk.Answer(question: "What have you done before?", answer: answer + ", so no lunges")])
        #expect(!ask.words.contains(answer) && !ask.typed.joined().contains(answer) && ask.words.contains("Answer: no lunges"))
        let alone = try WorkoutAsk(book(), answers: [WorkoutAsk.Answer(question: "What have you done before?", answer: answer)])
        #expect(!alone.words.contains(answer) && alone.words.contains("Answer: skipped"))
    }

    @Test(arguments: ["I did weights at a gym for a year", "Mornings before work", "I don't like planks", "A few press-ups", ""])
    func ordinaryAnswersGo(answer: String) throws {
        #expect(WorkoutAsk.stops(answer) == nil && WorkoutAsk.withoutTheBody(answer) == (answer, false))
        #expect(try WorkoutAsk(book(), answers: [WorkoutAsk.Answer(question: "q", answer: answer)]).words.contains(answer.isEmpty ? "skipped" : answer))
    }

    @Test func itAsksAtMostFiveAndNothingAboutTheBody() throws {
        let book = try book(), ask = try WorkoutAsk(book)
        let asked = try ask.read(#"{"question": "Have you lifted weights before?", "choices": ["Never", "A little", "My back hurts"]}"#, from: "Claude", now: now)
        #expect(asked == .question(WorkoutAsk.Question(text: "Have you lifted weights before?", choices: ["Never", "A little"])))
        for bad in [#"{"question": "How old are you, and do you have any injuries?"}"#, #"{"question": "What is your weight? I mean my weight"}"#, #"{"question": "See www.example.com"}"#, "Sure!", "{}"] {
            #expect(throws: WorkoutAsk.Stop.unreadable) { try ask.read(bad, from: "Claude", now: now) }
        }
        let last = try WorkoutAsk(book, answers: Array(repeating: WorkoutAsk.Answer(question: "q", answer: "a"), count: 5))
        #expect(!last.mayAsk && last.system.contains("Ask nothing more"))
        #expect(throws: WorkoutAsk.Stop.unreadable) { try last.read(#"{"question": "One more?"}"#, from: "Claude", now: now) }
    }

    @Test func aPlanIsOnlyEverItsOwnExercisesWithinLimits() throws {
        let ask = try WorkoutAsk(book())
        func plan(_ id: String, _ sets: Int = 3, _ low: Int = 8, _ high: Int = 12, times: Int = 1) -> String {
            let one = "{\"exercises\": [{\"id\": \"\(id)\", \"sets\": \(sets), \"low\": \(low), \"high\": \(high)}]}"
            return "{\"workouts\": [\(Array(repeating: one, count: times).joined(separator: ","))]}"
        }
        guard case .plan(let good) = try ask.read(plan("floor-press"), from: "Claude", now: now) else { Issue.record("no plan"); return }
        #expect(good.draftedBy == "Claude" && good.workouts.map(\.name) == ["Workout A"])
        for bad in [plan("handstand"), plan("pull-up"), plan("")] {
            #expect(throws: WorkoutAsk.Stop.unreadable) { try ask.read(bad, from: "Claude", now: now) }
        }
        let known = try #require(WorkoutExercise.named("floor-press"))
        for slip in [plan("floor-press", 9), plan("floor-press", 3, 12, 8), plan("floor-press", 3, 1, 300), plan("floor-press", times: 3), plan("floor-press", 0)] {
            guard case .plan(let fixed) = try ask.read(slip, from: "Claude", now: now) else { Issue.record("no plan"); return }
            #expect(fixed.workouts.count <= 3)
            for one in fixed.workouts.flatMap(\.exercises) {
                #expect(one.exercise == known.id && (1...5).contains(one.sets) && one.low <= one.high && one.low >= known.least && one.high <= known.most)
            }
        }
    }

    @Test func oneSlipDoesntLoseThePlan() throws {
        let book = try book(), ask = try WorkoutAsk(book)
        // Words round it, a comma too many, numbers as text, a name for an id, one not on the list and one there twice.
        let untidy = """
        Here is your plan!
        ```json
        {"workouts": [{"exercises": [{"id": "Floor-Press", "sets": "3", "low": "8", "high": "12"}, {"id": "handstand", "sets": 3, "low": 5, "high": 8}, {"id": "floor-press", "sets": 2, "low": 8, "high": 12}, {"name": "\(WorkoutExercise.named("bridge")?.name ?? "")", "sets": 2},]}]}
        ```
        Enjoy.
        """
        guard case .plan(let plan) = try ask.read(untidy, from: "Apple's AI", now: now) else { Issue.record("no plan"); return }
        #expect(plan.workouts.count == 1 && plan.workouts[0].exercises.map(\.exercise) == ["floor-press", "bridge"])
        // Far too much for the time comes down to what fits.
        let many = ask.allowed.map { "{\"id\": \"\($0.id)\", \"sets\": 5, \"low\": \($0.range.lowerBound), \"high\": \($0.range.upperBound)}" }.joined(separator: ",")
        guard case .plan(let trimmed) = try ask.read("{\"workouts\": [{\"exercises\": [\(many)]}]}", from: "Claude", now: now) else { Issue.record("no plan"); return }
        #expect(WorkoutProgress.minutes(trimmed.workouts[0].exercises) <= Double(book.minutes) * 1.25 + 2)
    }

    @Test func itIsOffUntilSwitchedOnAndOnlyOnYourOwnKey() throws {
        var vault = Vault.fresh
        #expect(vault.workoutProblem(with: .claude) != nil && vault.workoutProblem(with: .onDevice) == nil)
        vault.policy.set(Grant(access: .read, cloudVisibility: .full), for: .workoutPlans)
        #expect(vault.workoutProblem(with: .claude) == nil && vault.workoutProblem(with: .ollama) != nil)
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .workoutPlans })
    }

    @Test func aQuestionAboutThemIsForThisDevicesAI() throws {
        #expect(WorkoutBrief.isAbout("What did I lift last week?") && WorkoutBrief.isAbout("How many press-ups did I do?"))
        #expect(!WorkoutBrief.isAbout("What's on today?"))
        var book = try book()
        #expect(WorkoutBrief.items(book, calendar: Self.calendar).isEmpty)
        try record(&book, [8, 9, 10], at: 7.5)
        #expect(WorkoutBrief.items(book, calendar: Self.calendar).first?.detail?.contains("8, 9, 10 at 7.5 kg") == true)
    }
}

extension WorkoutTests {
    @Test func oneUnderWayOutlastsALockAndEndsWithItsLastSet() throws {
        var vault = Vault.fresh
        let calendar = Calendar(identifier: .gregorian), now = Date(timeIntervalSince1970: 1_800_000_000)
        vault.workouts.setMinutes(20)
        try vault.workouts.start(WorkoutMaker.plan(for: vault.workouts, now: now), person: FamilyProfile(name: "Robin", stage: .adult), anyApply: false, hasAsked: false, now: now, calendar: calendar)
        vault.workouts.begin(now: now)
        vault.workouts.underWay?.lifts[0].sets = [8]
        vault.workouts.underWay?.touched = now.addingTimeInterval(600)
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).workouts
        #expect(read.underWay == vault.workouts.underWay && read.underWay?.hasSomething == true)
        let session = try #require(read.underWay).done(.right, now: now.addingTimeInterval(7_200))
        #expect(session.end == now.addingTimeInterval(600))
        try vault.workouts.finish(session)
        #expect(vault.workouts.underWay == nil && vault.workouts.line(session.lifts[0].exercise).map(\.best) == [8])
        #expect(vault.workouts.planWorkouts(since: now).count == 1 && vault.workouts.planWorkouts(since: now.addingTimeInterval(1)).isEmpty)
        #expect(vault.workouts.exercisesDone.map(\.id) == [session.lifts[0].exercise])
    }
}
