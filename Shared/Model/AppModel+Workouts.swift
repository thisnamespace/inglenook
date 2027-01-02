import Foundation
import InglenookCore
import Observation
#if os(iOS)
import UserNotifications
#endif

// Home workouts (agreed 1 Jan 2027). The list, the plan, what comes next and what an AI may be told are in
// `InglenookCore` (`WorkoutBook`, `WorkoutProgress`, `WorkoutAsk`): this keeps them, sends what was agreed, one request
// at a time with its exact words on the screen first, and plans the reminders.

/// A plan being drafted with an AI. In memory only, and it goes as Inglenook locks.
@MainActor @Observable
final class WorkoutDesk {
    static let shared = WorkoutDesk()

    /// The exact words about to go, for the sheet that shows them.
    struct Going: Identifiable {
        let id = UUID()
        let words: String
        let recipient: String
        /// Apple's model couldn't finish, so Inglenook checked them itself.
        var isOurCheck = false
        fileprivate var answer: CheckedContinuation<Bool, Never>?

        #if DEBUG
        /// Invented, for a picture of the sheet.
        static let shot = Going(words: "Goal: get stronger\nDays a week: 3\nMinutes each time: 30\nAt home: dumbbells of 5 kg, 7.5 kg, 10 kg; bench\nLeave out: jumping", recipient: "Claude")
        #endif
    }

    /// Start was tapped on a reminder, or one was under way when Inglenook locked. Shown over whatever is in front.
    var opens = false
    /// Not today, tapped on a reminder, until Inglenook is unlocked.
    var notToday: Date?
    /// What the last finished one changed.
    var said: [String] = []
    var note: String?

    fileprivate(set) var isWorking = false
    fileprivate(set) var question: WorkoutAsk.Question?
    fileprivate(set) var answers: [WorkoutAsk.Answer] = []
    fileprivate(set) var draft: WorkoutPlan?
    fileprivate(set) var problem: String?
    fileprivate(set) var going: Going?
    /// Part of the last answer was about the person's health or body, and stayed here.
    fileprivate(set) var keptSomethingHere = false
    /// The AI whose first request was read and sent for this plan. Its next ones go without the sheet (agreed 2 Jan 2027).
    @ObservationIgnored fileprivate var agreed: BrainKind?
    @ObservationIgnored fileprivate var withDone = false
    @ObservationIgnored fileprivate var work: Task<Void, Never>?
    @ObservationIgnored fileprivate var turn = 0

    /// The answer on the sheet. Closing it any other way is No.
    func answer(_ send: Bool) {
        guard let going else { return }
        self.going = nil
        going.answer?.resume(returning: send)
    }

    /// Stops what is under way and forgets it.
    func clear() {
        turn += 1
        work?.cancel()
        work = nil
        answer(false)
        isWorking = false
        question = nil
        answers = []
        draft = nil
        problem = nil
        withDone = false
        keptSomethingHere = false
        agreed = nil
        said = []
        note = nil
    }

    fileprivate func show(_ words: String, recipient: String, isOurCheck: Bool) async -> Bool {
        answer(false)
        return await withCheckedContinuation { going = Going(words: words, recipient: recipient, isOurCheck: isOurCheck, answer: $0) }
    }
}

extension AppModel {
    var workoutDesk: WorkoutDesk { .shared }
    var workoutsOn: Bool { vault.workouts.isOn && planPerson != nil }

    /// Which AI plans: the one chosen for questions where it may be told, or else Apple's on this device. Nil with neither.
    var workoutBrain: BrainSettings? {
        guard !isUITest else { return .onDevice }
        let chosen = brain(for: .ask)
        if vault.workoutProblem(with: chosen.kind) == nil, chosen.kind != .onDevice || canRun(.onDevice) { return chosen }
        return canRun(.onDevice) ? .onDevice : nil
    }

    // MARK: What is kept

    func setWorkouts(_ change: (inout WorkoutBook) -> Void) { update { change(&$0.workouts) } }

    /// Inglenook's own draft, with no AI.
    func makeWorkoutPlan() -> Result<WorkoutPlan, WorkoutProblem> {
        Result { try WorkoutMaker.plan(for: vault.workouts, now: Date()) }.mapError { $0 as? WorkoutProblem ?? .nothingPossible }
    }

    /// Inglenook's own plan, where the AI's would have been.
    func planWorkoutsWithoutAI() {
        switch makeWorkoutPlan() {
        case .success(let plan): workoutDesk.draft = plan
        case .failure(let why): workoutDesk.problem = why.localizedDescription
        }
    }

    /// Starts a plan the person looked over. Returns why not, or nil.
    func startWorkouts(_ plan: WorkoutPlan, anyApply: Bool?, hasAsked: Bool) -> String? {
        var book = vault.workouts
        do { try book.start(plan, person: planPerson, anyApply: anyApply, hasAsked: hasAsked, now: Date(), calendar: .current) } catch { return error.localizedDescription }
        setWorkouts { $0 = book }
        workoutDesk.clear()
        Task { await syncMovement() }
        return nil
    }

    /// Keeps the one under way, and sets what comes next. Returns why not, or nil.
    func finishWorkout(_ feeling: WorkoutFeeling) async -> String? {
        var book = vault.workouts
        guard let underWay = book.underWay else { return WorkoutProblem.gone.errorDescription }
        let session = underWay.done(feeling, now: Date())
        let said: [String]
        do { said = try book.finish(session) } catch { return error.localizedDescription }
        setWorkouts { $0 = book }
        workoutDesk.said = said
        workoutDesk.note = nil
        // Nothing more about it today.
        if !isUITest { await MovementScheduler.cancelWorkouts(on: Date()) }
        #if os(iOS)
        if book.savesToHealth, !isUITest, session.lifts.contains(where: { !$0.sets.isEmpty }), session.end > session.start {
            do { try await HealthMovementStore.save(workoutFrom: session.start, to: session.end) } catch {
                workoutDesk.note = "It's kept here, but Apple Health didn't take it. Check Inglenook under Health, Sharing, Apps."
            }
        }
        #endif
        await syncMovement()
        return nil
    }

    /// iOS asks the first time. Only for writing: nothing is read.
    func setSavesWorkouts(_ on: Bool) async {
        #if os(iOS)
        let mark = openMark
        workoutDesk.note = nil
        if on, !isUITest {
            do { try await HealthMovementStore.askToSaveWorkouts() } catch {
                workoutDesk.note = "Apple Health didn't open. Check Inglenook under Health, Sharing, Apps."
                return
            }
        }
        guard stillOpen(mark) else { return }
        setWorkouts { $0.savesToHealth = on }
        #endif
    }

    // MARK: Reminders

    func setWorkoutReminders(_ change: (inout WorkoutReminders) -> Void) async {
        let mark = openMark, was = vault.workouts.reminders.isOn
        setWorkouts { change(&$0.reminders) }
        if !was, vault.workouts.reminders.isOn, !isUITest {
            movement.notificationsRefused = !(await BriefingScheduler.requestPermission())
            guard stillOpen(mark) else { return }
        }
        await syncCheckIns()
    }

    /// The reminders still to come. None while a health plan is paused.
    func workoutNudges(room: Int, now: Date) -> [MovementNudge] {
        guard workoutsOn, !(vault.healthPlan.isOn && vault.healthPlan.paused) else { return [] }
        return vault.workouts.reminders.planned(firmer: extraSupport.has(.keepAsking), done: vault.workouts.done, level: vault.briefing.level, room: room, now: now, calendar: .current)
    }

    /// The last ask's words to say aloud, where Extra support's Stronger asks is on.
    var workoutClips: [CheckInClip] {
        guard workoutsOn, vault.workouts.reminders.isOn, vault.workouts.reminders.mayBeFirmer, vault.briefing.level != .off,
              extraSupport.has(.keepAsking), extraSupport.has(.ladder) else { return [] }
        return [WorkoutReminders.aloud]
    }

    /// The clip has been made, so the last ask can be said aloud and not fall silent.
    var hasWorkoutClip: Bool {
        #if os(iOS)
        return workoutClips.contains { FileManager.default.fileExists(atPath: CheckInClipStore.folder.appendingPathComponent($0.file).path) }
        #else
        return false
        #endif
    }

    /// As Inglenook opens: takes in Not today, counts reminders left alone, and carries on with one that was under way.
    func lookBackAtWorkouts(now: Date = Date()) {
        guard state == .unlocked, workoutsOn else { return }
        var book = vault.workouts
        if let day = workoutDesk.notToday {
            workoutDesk.notToday = nil
            if Calendar.current.isDate(day, inSameDayAs: now) { book.reminders.notToday(now: now, calendar: .current) }
        }
        book.reminders.lookBack(done: book.done, now: now, calendar: .current)
        if book != vault.workouts { setWorkouts { $0 = book } }
    }

    /// One under way a short time ago opens again by itself: the phone sleeps between two sets.
    func carryOnWithWorkout(now: Date = Date()) {
        guard state == .unlocked, workoutsOn, let underWay = vault.workouts.underWay, now.timeIntervalSince(underWay.touched) < WorkoutUnderWay.fresh else { return }
        workoutDesk.opens = true
    }

    // MARK: In Ask

    /// What was recorded, for a question about it. Apple's AI on this device and no other.
    func workoutContext(_ text: String, brain: BrainKind) -> [ContextItem] {
        brain == .onDevice && asksAboutWorkouts(text) ? WorkoutBrief.items(vault.workouts, calendar: .current) : []
    }

    func asksAboutWorkouts(_ text: String) -> Bool { planPerson != nil && !vault.workouts.done.isEmpty && WorkoutBrief.isAbout(text) }

    // MARK: Planning with an AI

    /// Starts again with the first request.
    func planWorkouts(withDone: Bool) {
        guard !workoutDesk.isWorking else { return }
        workoutDesk.clear()
        workoutDesk.withDone = withDone
        askForWorkouts()
    }

    /// An answer to the question on screen, or none for one that is skipped. Returns why it stays here, or nil.
    func answerWorkoutQuestion(_ answer: String) -> String? {
        let desk = workoutDesk, words = answer.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let question = desk.question, !desk.isWorking else { return nil }
        if let stop = WorkoutAsk.stops(words) { return stop.errorDescription }
        desk.keptSomethingHere = WorkoutAsk.withoutTheBody(words).leftOut
        desk.answers.append(WorkoutAsk.Answer(question: question.text, answer: words, isPicked: question.choices.contains(words)))
        desk.question = nil
        askForWorkouts()
        return nil
    }

    /// The same again, after it was stopped or went wrong.
    func askForWorkouts() {
        let desk = workoutDesk
        guard !desk.isWorking, let settings = workoutBrain else { return }
        desk.turn += 1
        let turn = desk.turn
        desk.isWorking = true
        desk.problem = nil
        desk.work = Task {
            var step: WorkoutAsk.Step?, problem: String?, makesOwn = false
            do { step = try await self.nextWorkoutStep(settings) } catch is CancellationError {
                problem = "Nothing was sent. You can try again, or let Inglenook make a plan."
            } catch {
                problem = self.workoutProblem(error, settings)
                makesOwn = error as? WorkoutAsk.Stop == .unreadable || error is OnDeviceStop
            }
            guard desk.turn == turn else { return }
            switch step {
            case .question(let question): desk.question = question
            case .plan(let plan): desk.draft = plan
            case nil:
                desk.problem = problem
                // A plan is what they came for, so Inglenook makes one where the AI was asked and had none to give.
                if makesOwn, self.state == .unlocked { self.planWorkoutsWithoutAI() }
            }
            desk.isWorking = false
            desk.work = nil
        }
    }

    private struct WorkoutNotSent: LocalizedError {
        let why: String
        var errorDescription: String? { why }
    }

    private func workoutProblem(_ error: Error, _ settings: BrainSettings) -> String {
        switch error {
        case is WorkoutAsk.Stop, is WorkoutProblem, is WorkoutNotSent, is CloudShieldStop, is ConsentError, is CostNotAgreed, is LockedMeanwhile, is FamilyKeyStopped: error.localizedDescription
        default: BrainRouting.reason(error, brain: settings)
        }
    }

    private func nextWorkoutStep(_ chosen: BrainSettings) async throws -> WorkoutAsk.Step {
        guard state == .unlocked, planPerson != nil else { throw LockedMeanwhile() }
        let mark = openMark
        let ask = try WorkoutAsk(vault.workouts, answers: workoutDesk.answers, withDone: workoutDesk.withDone)
        let book = vault.workouts
        func read(_ text: String, _ kind: BrainKind) throws -> WorkoutAsk.Step {
            try ask.read(text, from: kind.noun, weights: { book.last($0)?.weight }, now: Date())
        }
        #if DEBUG
        // No network in UI tests: an invented answer, read and checked as any other.
        if isUITest { return try read(WorkoutSeed.answer(to: ask), .onDevice) }
        #endif
        try checkReady(chosen)
        if chosen.kind == .onDevice {
            let text = try await OnDeviceBrain.respond(system: ask.system, user: ask.words)
            guard stillOpen(mark) else { throw LockedMeanwhile() }
            do { return try read(text, .onDevice) } catch WorkoutAsk.Stop.unreadable {
                // It writes something else each time, and nothing leaves the device.
                let again = try await OnDeviceBrain.respond(system: ask.system, user: ask.words)
                guard stillOpen(mark) else { throw LockedMeanwhile() }
                return try read(again, .onDevice)
            }
        }
        if let why = vault.workoutProblem(with: chosen.kind) { throw WorkoutNotSent(why: why) }
        let asked = vault.needsCloudConsent(for: chosen)
        try await requireConsent(from: .inPlace, settings: chosen)
        // One sheet has to be gone before another can open.
        if asked { try await Task.sleep(for: .milliseconds(450)) }
        // The family's names go as labels. What was shown is what goes, word for word.
        let clean = try await vault.storyShield.withStandIn.clean(CloudWords(question: ask.words, theirs: ask.typed), model: shieldStep)
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // The first request is read before it goes. The ones after it hold the same and the answers just given.
        if workoutDesk.agreed != chosen.kind {
            guard await workoutDesk.show(clean.words.question, recipient: chosen.kind.noun, isOurCheck: clean.usedStandIn) else { throw CancellationError() }
            workoutDesk.agreed = chosen.kind
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // One that can't be used is asked for once more, with what was wrong (`AskAgain`).
        do { return try await sendWorkoutStep(ask, clean, to: chosen, again: nil, mark, read) } catch WorkoutAsk.Stop.unreadable {
            return try await sendWorkoutStep(ask, clean, to: chosen, again: WorkoutAsk.slip, mark, read)
        }
    }

    private func sendWorkoutStep(_ ask: WorkoutAsk, _ clean: CloudShielded, to chosen: BrainSettings, again: String?, _ mark: LockWatch.Mark,
                                 _ read: (String, BrainKind) throws -> WorkoutAsk.Step) async throws -> WorkoutAsk.Step {
        let settings = try await agreeCost(chosen, CostEstimate.short(characters: ask.system.count + ask.words.count))
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        // It may have been switched off while the sheets were up.
        if let why = vault.workoutProblem(with: settings.kind) { throw WorkoutNotSent(why: why) }
        try checkConsentStillCovers(settings)
        try Task.checkCancellation()
        var request = try BrainRequest.make(settings: settings, apiKey: vault.brainKey(for: settings.kind),
                                            system: [ask.system, clean.note].compactMap { $0 }.joined(separator: "\n\n"), user: AskAgain.words(clean.words.question, again))
        request.timeoutInterval = 90
        let sending = request, networkGuard = vault.networkGuard(sendingTo: settings)
        let sent = try await logged(EgressRecord(host: request.url?.host ?? "", purpose: WorkoutAsk.purpose, sources: [.workoutPlans],
                                                 bytesSent: request.httpBody?.count ?? 0, removed: clean.removed)) {
            try await counted(sending, networkGuard: networkGuard, for: .workouts)
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        guard !BrainRequest.wasCutOff(sent.data, kind: settings.kind) else { throw WorkoutAsk.Stop.unreadable }
        return try read(CloudShield.restoringInJSON(clean.labels).unmasking(try BrainRequest.text(from: sent.data, kind: settings.kind)), settings.kind)
    }
}

#if os(iOS)
/// The buttons on a reminder. Later and Not today work without opening Inglenook and write nothing: a reminder's words
/// are the same for everyone.
enum WorkoutReminderButtons {
    enum Action: String {
        case start = "inglenook.workout.start"
        case later = "inglenook.workout.later"
        case notToday = "inglenook.workout.nottoday"
    }

    static var category: UNNotificationCategory {
        UNNotificationCategory(
            identifier: NotificationPreview.workout.category,
            actions: [UNNotificationAction(identifier: Action.start.rawValue, title: "Start", options: [.foreground, .authenticationRequired]),
                      UNNotificationAction(identifier: Action.later.rawValue, title: "Later", options: []),
                      UNNotificationAction(identifier: Action.notToday.rawValue, title: "Not today", options: [])],
            intentIdentifiers: [], hiddenPreviewsBodyPlaceholder: NotificationPreview.workout.placeholder, options: [])
    }

    /// - Returns: false for any other notification.
    static func take(_ response: UNNotificationResponse) async -> Bool {
        guard response.notification.request.content.categoryIdentifier == NotificationPreview.workout.category else { return false }
        switch Action(rawValue: response.actionIdentifier) {
        case .later:
            await MovementScheduler.cancelWorkouts(on: Date())
            await MovementScheduler.askLater()
        case .notToday:
            await MovementScheduler.cancelWorkouts(on: Date())
            await MainActor.run { WorkoutDesk.shared.notToday = Date() }
        case .start:
            await MovementScheduler.cancelWorkouts(on: Date())
            await MainActor.run { WorkoutDesk.shared.opens = true }
        case nil:
            if response.actionIdentifier == UNNotificationDefaultActionIdentifier { await MainActor.run { WorkoutDesk.shared.opens = true } }
        }
        return true
    }
}
#endif

#if DEBUG
/// Invented, for UI tests and pictures: "-InglenookSeedWorkouts" is an adult's plan a few weeks in.
enum WorkoutSeed {
    static var isOn: Bool { ProcessInfo.processInfo.arguments.contains("-InglenookSeedWorkouts") }

    static func answer(to ask: WorkoutAsk) -> String {
        ask.words.contains("Asked:")
            ? #"{"workouts": [{"exercises": [{"id": "bridge", "sets": 2, "low": 10, "high": 15}, {"id": "dead-bug", "sets": 2, "low": 6, "high": 10}]}]}"#
            : #"{"question": "Have you done strength workouts before?", "choices": ["Never", "A little", "A lot"]}"#
    }

    static func vault(_ fresh: Vault) -> Vault {
        var vault = fresh, book = WorkoutBook()
        let now = Date()
        book.kit = [.dumbbells, .bench]
        book.setWeights([5, 7.5, 10, 12.5], for: .dumbbells)
        book.goal = .getStronger
        book.setDays(3)
        book.setMinutes(30)
        guard let plan = try? WorkoutMaker.plan(for: book, now: now) else { return vault }
        try? book.start(plan, person: vault.profiles.ownerProfile, anyApply: false, hasAsked: false, now: now, calendar: .current)
        for ago in [14, 11, 9, 7, 4, 2] {
            guard let next = book.next else { continue }
            let start = now.addingTimeInterval(Double(-ago) * 86_400)
            let lifts = next.exercises.map { one in
                WorkoutDone.Lift(exercise: one.exercise, weight: one.known?.load == nil ? nil : one.weight ?? 5, sets: Array(repeating: one.high, count: one.sets))
            }
            _ = try? book.finish(WorkoutDone(workout: next.id, name: next.name, start: start, end: start.addingTimeInterval(28 * 60), lifts: lifts, feeling: .right))
        }
        vault.workouts = book
        return vault
    }
}
#endif
