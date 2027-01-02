import Foundation
import InglenookCore

/// Sit with me: starting a session and keeping what it ends with. The session itself runs in
/// `SitWithMeSession`, in memory. Plain code, except talking to the brain at the conversation
/// level, which takes Ask's path (rules 4 and 12).
extension AppModel {
    func startSitting(_ plan: SitPlan) async {
        // Read before the wait: a lock meanwhile would leave an empty vault, and the level off.
        let level = vault.lockScreenSettings.level
        // UI tests don't speak: the simulator's voice would hold the test up.
        await SitWithMeSession.shared.start(plan, voice: vault.voice, speak: !isUITest)
        // The countdown on the Lock Screen, worded at the briefing level (rule 10).
        let session = SitWithMeSession.shared
        if let started = session.started, let ends = session.ends {
            await SitWithMeActivity.start(task: plan.task, started: started, ends: ends, level: level)
        }
    }

    /// The answer to "Done?": keeps the task, the time planned and taken, and the note if any.
    func concludeSitting(done: Bool, note: String) async {
        guard let session = SitWithMeSession.shared.conclude(done: done, note: note) else { return }
        update { $0.sitSessions = SitWithMe.adding(session, to: $0.sitSessions) }
    }

    func deleteSittings(_ ids: [String]) {
        update { vault in vault.sitSessions.removeAll { ids.contains($0.id) } }
    }

    /// The conversation level: "I'm stuck" when `said` is nil, or something the user typed. It goes
    /// the way a question in Ask does: the consent sheet before a first send off the device, only
    /// what each source's grant lets this brain see, the Sent log, and every change the brain
    /// proposes through `ActionValidator` (rule 4). The turns stay in memory, apart from Ask's
    /// conversation, and go when the session ends. With no brain nothing is sent (rule 12).
    /// - Parameter brain: a brain the user tapped after Sit with me's own couldn't answer, for this turn only.
    func talkWhileSitting(_ said: String? = nil, using brain: BrainSettings? = nil) async {
        let session = SitWithMeSession.shared
        guard brain != nil || brainAvailable(for: .sitWithMe), session.phase == .running, let plan = session.plan,
              plan.level.talksToBrain, let started = session.started, !session.waitingForBrain else { return }
        let left = SitWithMe.minutesLeft(started: started, minutes: plan.minutes, at: Date())
        let question: String
        if let said {
            guard let typed = SitWithMe.question(said, task: plan.task, minutesLeft: left) else { return }
            question = typed
        } else {
            question = SitWithMe.stuckQuestion(task: plan.task, minutesLeft: left)
        }
        let shown = said?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "I'm stuck"
        var settings = brain ?? self.brain(for: .sitWithMe)
        let policy = vault.policy
        guard let id = session.open(shown, said: said, brain: settings) else { return }
        do {
            settings = try await agreeCost(settings, CostEstimate.question(characters: question.count), onDevice: true)
            // Earlier turns go only to the brain they were said to.
            let result = try await ask(question, feature: .sitWithMe, using: settings,
                                       history: session.conversation.history(brain: settings.kind, policy: policy),
                                       consentFrom: .sitWithMe, ownThreadSawOthers: session.sawOthers, typed: said != nil)
            // Locked, or the session ended, while waiting: the answer is dropped.
            guard state == .unlocked,
                  session.answer(id, question: question, with: result, brain: settings.kind, policy: policy) else { return }
            if session.phase == .running, plan.level.speaks, !isUITest {
                AnswerSpeaker.shared.speak(SpokenAnswer.words(result.reply, waiting: result.proposed.count), voice: vault.voice)
            }
        } catch {
            let reason = error is ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: settings)
            // Never switched without asking: the other brains set up are offered, one tap each.
            session.fail(id, reason, alternatives: alternatives(after: error, tried: settings))
        }
    }
}

#if DEBUG
extension AppModel {
    /// For the UI test of Learning what works, which needs five entries before anything shows:
    /// an invented check-in done late on each of the last five days, and five invented sessions.
    /// Only in the throwaway vault a UI test runs with (rule 7).
    static func seededForLearning(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let created = calendar.date(byAdding: .day, value: -10, to: today) else { return vault }
        let checkIn = CheckIn(id: "seed-fish", subject: .own(question: "Have you fed the fish?"), start: 8 * 60,
                              lastAsk: 23 * 60 + 59, created: created)
        vault.checkIns = [checkIn]
        for back in 1...5 {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today),
                  let at = calendar.date(bySettingHour: 8, minute: 38 + back, second: 0, of: day) else { continue }
            try? vault.checkInLog.answer(.done(at: at), for: checkIn, now: at, calendar: calendar)
            vault.sitSessions.append(SitSession(task: "Washing up", planned: 20, started: at,
                                                ended: at.addingTimeInterval(TimeInterval((11 + back) * 60)), done: true))
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: today) {
            vault.checkInLog.annotate(checkIn.id, day: CheckInPlanner.stamp(yesterday, calendar), note: "Ran late after school",
                                      planned: 5)
        }

        // A second check-in whose 7 day trial of a later first ask has just ended: done 3 of the 7
        // days before it and 6 of the 7 days of it. The other due days close as Not marked.
        guard let longAgo = calendar.date(byAdding: .day, value: -20, to: today),
              let trialStart = calendar.date(byAdding: .day, value: -8, to: today).flatMap({
                  calendar.date(bySettingHour: 12, minute: 0, second: 0, of: $0) }) else { return vault }
        let plants = CheckIn(id: "seed-plants", subject: .own(question: "Have you watered the plants?"), start: 19 * 60,
                             lastAsk: 23 * 60 + 59, created: longAgo)
        vault.checkIns.append(plants)
        for back in [2, 3, 4, 5, 6, 8, 10, 12, 14] {
            guard let day = calendar.date(byAdding: .day, value: -back, to: today),
                  let at = calendar.date(bySettingHour: 19, minute: 30, second: 0, of: day) else { continue }
            try? vault.checkInLog.answer(.done(at: at), for: plants, now: at, calendar: calendar)
        }
        vault.checkInTrials = [CheckInTrial(checkInID: plants.id, change: .firstAsk(19 * 60), before: .firstAsk(18 * 60),
                                            started: trialStart)]
        vault.checkInLog.close(checkIns: vault.checkIns, now: now, calendar: calendar)
        return vault
    }
}
#endif
