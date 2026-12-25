import Foundation
import InglenookCore
import Observation
#if os(iOS)
import UIKit
#endif

/// A Sit with me session in progress: the countdown, and the lines said at their times. In
/// memory only; what is kept is the finished `SitSession`, once the user has answered "Done?".
/// While it runs the phone doesn't auto-lock, as in a hands-free conversation, and that is put
/// back when it ends. Leaving Inglenook stops the speaking; the countdown is worked out from the
/// clock, so it is still right on coming back.
@MainActor
@Observable
final class SitWithMeSession {
    static let shared = SitWithMeSession()

    enum Phase: Equatable {
        case idle
        case running
        /// The time is up, or the user said they had finished: "Done?" and "Anything to note?".
        case asking
    }

    private(set) var phase = Phase.idle
    private(set) var plan: SitPlan?
    private(set) var started: Date?
    /// When the task stopped: the end of the time, or when the user said they had finished.
    private(set) var stopped: Date?
    private var speaking: Task<Void, Never>?

    /// One turn of talking to the brain during the session: what the user said or "I'm stuck",
    /// and the answer, with which brain gave it.
    struct Exchange: Identifiable {
        let id = UUID()
        let said: String
        /// What the user typed, or nil for "I'm stuck", so a retry asks the same.
        var typed: String?
        /// The brain the turn was sent to, named in the line under the answer.
        let settings: BrainSettings
        /// The brain's name when the turn was sent, for the line under the answer.
        var brain: String { settings.kind.noun }
        var result: AppModel.AskResult?
        var error: String?
        /// After an error, the other brains set up that could answer, offered one tap each.
        var alternatives: [BrainSettings] = []
    }

    /// The conversation level's turns. In memory only: never kept, and gone when the session ends
    /// or Inglenook locks. Only a note the user writes at the end is kept.
    private(set) var exchanges: [Exchange] = []
    /// What goes back to the brain with the next turn.
    private(set) var conversation = Conversation()
    /// An earlier turn was answered from another person's words, so later proposals wait for a tap.
    private(set) var sawOthers = false

    var waitingForBrain: Bool {
        exchanges.last.map { $0.result == nil && $0.error == nil } ?? false
    }

    var ends: Date? {
        guard let plan, let started else { return nil }
        return started.addingTimeInterval(TimeInterval(plan.minutes * 60))
    }

    /// - Parameter voice: the voice saved in the vault, or nil for the best one installed.
    func start(_ plan: SitPlan, voice: String?, speak: Bool = true, now: Date = Date()) async {
        cancel()
        #if os(iOS)
        // One voice at a time.
        await HandsFreeCall.shared.end()
        UIApplication.shared.isIdleTimerDisabled = true
        #endif
        self.plan = plan
        started = now
        stopped = nil
        phase = .running
        let prompts = SitWithMe.prompts(for: plan)
        speaking = Task { [weak self] in
            for prompt in prompts {
                let wait = now.addingTimeInterval(prompt.after).timeIntervalSinceNow
                if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
                guard let self, !Task.isCancelled, self.phase == .running else { return }
                // A line whose moment passed while Inglenook was away isn't said late.
                if speak, wait > -30 { AnswerSpeaker.shared.speak(prompt.text, voice: voice) }
            }
            // With no lines to say, the end still comes on time.
            let wait = now.addingTimeInterval(TimeInterval(plan.minutes * 60)).timeIntervalSinceNow
            if wait > 0 { try? await Task.sleep(for: .seconds(wait)) }
            guard let self, !Task.isCancelled else { return }
            self.timeUp()
        }
    }

    /// Checks the clock, for when Inglenook comes back to the front after the time has passed.
    func tick(now: Date = Date()) {
        if phase == .running, let ends, now >= ends { timeUp() }
    }

    /// "I've finished", before the time is up.
    func finishEarly(now: Date = Date()) {
        guard phase == .running else { return }
        stopped = now
        ask()
    }

    private func timeUp() {
        guard phase == .running else { return }
        stopped = ends
        ask()
    }

    // MARK: Talking to the brain

    /// Adds a turn waiting for its answer. Nil when the session isn't running.
    func open(_ shown: String, said typed: String?, brain: BrainSettings) -> Exchange.ID? {
        guard phase == .running else { return nil }
        let exchange = Exchange(said: shown, typed: typed, settings: brain)
        exchanges.append(exchange)
        return exchange.id
    }

    /// The answer to a turn. Dropped if the session ended or Inglenook locked while waiting.
    /// Returns false when it was dropped.
    @discardableResult
    func answer(_ id: Exchange.ID, question: String, with result: AppModel.AskResult, brain: BrainKind,
                policy: AccessPolicy) -> Bool {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return false }
        exchanges[index].result = result
        conversation.record(question: question, reply: result.reply, brain: brain, policy: policy)
        if result.sawOthers { sawOthers = true }
        return true
    }

    func fail(_ id: Exchange.ID, _ message: String, alternatives: [BrainSettings] = []) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].error = message
        exchanges[index].alternatives = alternatives
    }

    /// Takes the offered brains away once one is tapped, so a turn is retried once.
    func clearAlternatives(_ id: Exchange.ID) {
        guard let index = exchanges.firstIndex(where: { $0.id == id }) else { return }
        exchanges[index].alternatives = []
    }

    /// Clears what was said to the brain, keeping the countdown.
    func forgetConversation() {
        exchanges = []
        conversation.clear()
        sawOthers = false
    }

    private func ask() {
        speaking?.cancel()
        speaking = nil
        phase = .asking
        letSleep()
        // The countdown is over, so it leaves the Lock Screen.
        Task { await SitWithMeActivity.stop() }
    }

    /// The answer to "Done?", and the note if one was given. Returns the session to keep.
    func conclude(done: Bool, note: String) -> SitSession? {
        guard phase == .asking, let plan, let started else { return nil }
        let session = SitSession(task: plan.task, planned: plan.minutes, started: started, ended: stopped ?? Date(),
                                 done: done, note: note)
        cancel()
        return session
    }

    /// Stops without keeping anything.
    func cancel() {
        speaking?.cancel()
        speaking = nil
        if phase != .idle { AnswerSpeaker.shared.stop() }
        phase = .idle
        plan = nil
        started = nil
        stopped = nil
        forgetConversation()
        letSleep()
        // Off the Lock Screen too.
        Task { await SitWithMeActivity.stop() }
    }

    private func letSleep() {
        #if os(iOS)
        // A hands-free conversation keeps the phone awake for itself.
        if !HandsFreeCall.shared.isOn { UIApplication.shared.isIdleTimerDisabled = false }
        #endif
    }
}
