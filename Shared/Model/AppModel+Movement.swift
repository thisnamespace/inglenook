import Foundation
import InglenookCore
import Observation

/// What Health last answered about steps and standing. In memory only, while Inglenook is unlocked, and
/// gone at a lock: `MovementFigures` can't be written anywhere (rule 6).
@MainActor
@Observable
final class MovementReads {
    /// Nil until Health has been asked.
    var figures: MovementFigures?
    /// The same for a health plan (`AppModel+HealthPlan.swift`): nil until Health has been asked.
    var plan: PlanFigures?
    /// Why a source couldn't be switched on.
    var note: String?
    /// iOS won't let Inglenook send notifications, so no nudge can come.
    var notificationsRefused = false

    func clear() {
        figures = nil
        plan = nil
        note = nil
        notificationsRefused = false
    }
}

/// Steps and standing (Michael's yes in principle, 28 Dec 2026), for the adult whose device this is. Each
/// is a source of its own, off until switched on. All of it is plain code: a brain is only ever asked
/// by the person's own question, and only Apple's on this device.
extension AppModel {
    var stepsOn: Bool { movementOn(.healthSteps) }
    var standingOn: Bool { movementOn(.healthStanding) }

    func movementOn(_ source: ConnectorID) -> Bool {
        vault.policy.allows(.read, on: source) && HealthNutrition.person(in: vault.profiles) != nil
    }

    /// Asked when any of them is switched on: is there an adult to link, and does iOS show its sheet, once, for
    /// those kinds of figure and no others? Returns why not, or nil.
    func openMovement(_ sources: [ConnectorID]) async -> String? {
        if let problem = HealthNutrition.problem(in: vault.profiles) { return problem }
        if isUITest { return nil }
        do {
            try await HealthMovementStore.requestAccess(to: sources)
            return nil
        } catch let problem as HealthNutritionStore.Problem {
            return problem.message
        } catch {
            return "Apple Health didn't open. Check Inglenook under Health, Sharing, Apps."
        }
    }

    /// Reads the last 7 days again, for what is switched on. Nil with neither on, or if Inglenook locked meanwhile.
    @discardableResult
    func readMovement(now: Date = Date()) async -> MovementFigures? {
        guard state == .unlocked, !numbersHidden, stepsOn || standingOn else {
            movement.figures = nil
            return nil
        }
        let calendar = Calendar.current
        let start = MovementFigures.start(now: now, calendar: calendar)
        let found: MovementFigures
        if isUITest {
            // HealthKit's sheet can't be answered in a UI test: invented figures.
            let days = (0..<MovementFigures.daysShown).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
            let steps = [5_200, 8_100, 6_400, 9_050, 7_300, 4_800, 3_450], hours = [9, 11, 10, 12, 8, 9, 4]
            found = MovementFigures(now: now, steps: stepsOn ? Dictionary(uniqueKeysWithValues: zip(days, steps)) : [:],
                                    standHours: standingOn ? Dictionary(uniqueKeysWithValues: zip(days, hours)) : [:], calendar: calendar)
        } else {
            let mark = openMark
            let steps = stepsOn ? await HealthMovementStore.steps(from: start, to: now, calendar: calendar) : [:]
            let hours = standingOn ? await HealthMovementStore.standHours(from: start, to: now, calendar: calendar) : [:]
            // Locked while Health answered: its figures don't stay in memory.
            guard stillOpen(mark) else { return nil }
            found = MovementFigures(now: now, steps: steps, standHours: hours, calendar: calendar)
        }
        if movement.figures != found { movement.figures = found }
        return found
    }

    // MARK: The goal and the nudges

    func setMovement(_ change: (inout MovementSettings) -> Void) async {
        update { change(&$0.movement) }
        await syncMovement()
    }

    /// Switches a nudge on or off. iOS asks about notifications the first time one is switched on.
    func setMovementNudge(_ nudge: MovementNudge.Kind, on: Bool) async {
        let mark = openMark
        if on, !isUITest { movement.notificationsRefused = !(await BriefingScheduler.requestPermission()) }
        guard stillOpen(mark) else { return }
        await setMovement { settings in
            switch nudge {
            case .walk: settings.walkNudge = on
            case .stand: settings.standReminders = on
            // A health plan's own, kept with the plan (`setPlanNudge`).
            case .week: break
            // One question a week's own (`setNextWeek`).
            case .nextWeek: break
            // Home workouts' own (`setWorkoutReminders`).
            case .workout: break
            }
        }
    }

    /// Plans the nudges again from what Health and the calendar say now, so today's walk goes once the
    /// goal is reached. Only in the room the check-ins leave. Runs only while unlocked: Health can't be
    /// read while the phone is locked.
    func syncMovement() async {
        listenForHiding()
        guard state == .unlocked, !isUITest else { return }
        let mark = openMark
        let settings = vault.movement, steps = stepsOn, standing = standingOn, now = Date()
        let room = MovementNudges.room(besideAsks: plannedCheckInAsks(log: vault.checkInLog, now: now).count)
        let week = planOn ? PlanNudge.next(vault.healthPlan, level: vault.briefing.level, room: room, now: now, calendar: .current) : nil
        // The one question about next week, for whoever asked for a notification too.
        let question = isGrownUpsDevice ? vault.nextWeek.nudge(level: vault.briefing.level, room: room - (week == nil ? 0 : 1), now: now, calendar: .current) : nil
        let asked = [week, question].compactMap { $0 }
        // Reminders for home workouts, in what room those leave.
        lookBackAtWorkouts(now: now)
        let workouts = workoutNudges(room: room - asked.count, now: now)
        let weekly = asked + workouts
        guard !weekly.isEmpty || (steps && settings.walkNudge) || (standing && settings.standReminders) else { return await MovementScheduler.cancelAll() }
        let today = steps && settings.walkNudge ? await readMovement(now: now)?.on(now, calendar: .current)?.steps : nil
        guard stillOpen(mark) else { return }
        let me = HealthNutrition.person(in: vault.profiles).map { [$0.name] + $0.alsoCalled } ?? []
        let plan = MovementNudges.plan(settings, stepsOn: steps, standingOn: standing, today: today, level: vault.briefing.level,
                                       events: events, owner: me, room: room - weekly.count, now: now, calendar: .current)
            // None once this phone has gone quiet for the evening.
            .filter { !vault.daysThatMatter.evening.isQuiet($0.fire, calendar: .current) }
        await MovementScheduler.reschedule(weekly + plan, aloud: !workoutClips.isEmpty, now: now)
    }

    // MARK: In Ask

    /// "How many steps have I done?" and "How am I doing this week?", answered by plain code whatever the
    /// brain. Shown as an answer from this device, never kept, and told to no brain but Apple's here.
    func answerMovement(_ text: String, exchange id: Exchange.ID, spoken: Bool) async -> Bool {
        if await answerPlan(text, exchange: id, spoken: spoken) { return true }
        guard stepsOn || standingOn,
              let question = MovementQuestion.read(text, after: exchangeBefore(id)?.movement),
              let figures = await readMovement() else { return false }
        let now = Date()
        guard var words = MovementAnswer.words(question, figures: figures, goal: vault.movement.stepGoal, stepsOn: stepsOn, standingOn: standingOn,
                                               now: now, calendar: .current) else { return false }
        // "How am I doing this week?" takes in the plan too.
        if question.about == .both, question.span == .week, activityOn, let review = await planReview() {
            words += " " + review.summary(vault.healthPlan, activityOn: true, weightOn: false)
        }
        // The conversation it was asked in has ended meanwhile.
        guard isHere(id) else { return true }
        answer(id, reply: words, web: nil, plainly: true, movement: question)
        if brain(for: .ask).kind == .onDevice { remember(id, question: text, reply: words, for: .onDevice, sawHealth: true) }
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }

    /// Whether this question goes to Apple's on-device brain with the figures. Never to another brain.
    func asksAboutMovement(_ text: String, exchange id: Exchange.ID, brain: BrainKind) -> Bool {
        guard brain == .onDevice, !numbersHidden else { return false }
        if planOn, activityOn || weightOn, PlanQuestion.isAbout(text) { return true }
        guard stepsOn || standingOn || (planOn && (activityOn || weightOn)) else { return false }
        return MovementQuestion.isAbout(text, followsHealth: exchangeBefore(id)?.result?.sawHealth ?? false)
    }

    /// The figures for the on-device brain, read as it is asked.
    func movementContext() async -> [ContextItem] {
        let plan = await planContext()
        guard let figures = await readMovement() else { return plan }
        return MovementBrief.items(figures, goal: vault.movement.stepGoal, stepsOn: stepsOn, standingOn: standingOn, now: Date(), calendar: .current) + plan
    }

    private func exchangeBefore(_ id: Exchange.ID) -> Exchange? {
        guard let index = exchanges.firstIndex(where: { $0.id == id }), index > 0 else { return nil }
        return exchanges[index - 1]
    }
}
