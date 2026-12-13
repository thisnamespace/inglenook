import Foundation
import InglenookCore

/// Sit with me: starting a session and keeping what it ends with. The session itself runs in
/// `SitWithMeSession`, in memory. Plain code, except talking to the brain at the conversation
/// level, which takes Ask's path (rules 4 and 12).
extension AppModel {
    func startSitting(_ plan: SitPlan) async {
        // UI tests don't speak: the simulator's voice would hold the test up.
        await SitWithMeSession.shared.start(plan, voice: vault.voice.identifier, speak: !isUITest)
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
    func talkWhileSitting(_ said: String? = nil) async {
        let session = SitWithMeSession.shared
        guard brainAvailable, session.phase == .running, let plan = session.plan, plan.level.talksToBrain,
              let started = session.started, !session.waitingForBrain else { return }
        let left = SitWithMe.minutesLeft(started: started, minutes: plan.minutes, at: Date())
        let question: String
        if let said {
            guard let typed = SitWithMe.question(said, task: plan.task, minutesLeft: left) else { return }
            question = typed
        } else {
            question = SitWithMe.stuckQuestion(task: plan.task, minutesLeft: left)
        }
        let shown = said?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "I'm stuck"
        let brain = vault.brain.kind, policy = vault.policy
        guard let id = session.open(shown, brain: brain.name) else { return }
        do {
            let result = try await ask(question, history: session.conversation.history(brain: brain, policy: policy),
                                       consentFrom: .sitWithMe, ownThreadSawOthers: session.sawOthers)
            // Locked, or the session ended, while waiting: the answer is dropped.
            guard state == .unlocked,
                  session.answer(id, question: question, with: result, brain: brain, policy: policy) else { return }
            if session.phase == .running, plan.level.speaks, !isUITest {
                AnswerSpeaker.shared.speak(result.reply.isEmpty ? "No answer." : result.reply, voice: vault.voice.identifier)
            }
        } catch {
            session.fail(id, error.localizedDescription)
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
        return vault
    }
}
#endif
