import Foundation
import InglenookCore

/// One thing asked of AI from the screen it is about, and answered there (Michael, 28 Dec 2026:
/// building something with AI shouldn't jump to Ask or join the conversation in it). It starts
/// afresh each time: no earlier turns go with it, and nothing of it is added to Ask's thread, kept
/// or sent on later. It goes the way every question does: the consent sheet, what each source's
/// grant lets this brain see, the shield, the Sent log, and `ActionValidator` (rules 1, 4 and 8).
/// Every change it proposes waits for a tap, whatever the grant says.
@MainActor @Observable
final class InlineAsk {
    enum Phase {
        case idle
        case working
        case answered(AppModel.AskResult)
        case failed(reason: String, others: [BrainSettings])
    }

    private(set) var phase = Phase.idle
    /// The brain it was sent to, named under the answer.
    private(set) var brain: BrainSettings?
    /// What happened to each change that was confirmed or skipped here.
    var outcomes: [AppModel.PendingAction.ID: ChangeOutcome] = [:]

    @ObservationIgnored private var prompt = ""
    @ObservationIgnored private var feature = BrainFeature.ask
    @ObservationIgnored private var withMealGoal = false
    @ObservationIgnored private var typed = false
    @ObservationIgnored private var task: Task<Void, Never>?
    /// Which run is the latest, so a stopped one that ends late changes nothing.
    @ObservationIgnored private var run = 0

    var isWorking: Bool { if case .working = phase { true } else { false } }

    /// - Parameter brain: one the user tapped after the feature's own couldn't answer, for this time only.
    /// - Parameter withMealGoal: Ask for meal ideas, which a health plan's goal may go with (`MealGoalNote`).
    /// - Parameter typed: it holds words the person typed just now, whose amounts and dates go as written (rule 13).
    func start(_ prompt: String, for feature: BrainFeature, using brain: BrainSettings? = nil, withMealGoal: Bool = false, typed: Bool = false, model: AppModel) {
        guard model.state == .unlocked else { return }
        task?.cancel()
        self.prompt = prompt
        self.feature = feature
        self.withMealGoal = withMealGoal
        self.typed = typed
        outcomes = [:]
        let settings = brain ?? model.brain(for: feature)
        self.brain = settings
        phase = .working
        run += 1
        let run = run
        task = Task { [weak self] in
            let ended: Phase
            var asked = settings
            do {
                asked = try await model.agreeCost(settings, CostEstimate.question(characters: prompt.count), onDevice: true)
                // Apple's own model was chosen in its place, and is named under the answer.
                if let self, self.run == run { self.brain = asked }
                var result = try await model.ask(prompt, feature: feature, using: asked, consentFrom: .inPlace,
                                                 mustConfirm: true, ownThreadSawOthers: false, typed: typed, withMealGoal: withMealGoal)
                result.reply = RefusedChangeWords.reply(
                    result.reply, refused: result.refused.count,
                    madeOrWaiting: result.done.count + result.doneForYou.count + result.proposed.count + result.proposedSkills)
                ended = .answered(result)
            } catch {
                let reason = error is AppModel.ConsentError ? error.localizedDescription : BrainRouting.reason(error, brain: asked)
                ended = .failed(reason: reason, others: model.alternatives(after: error, tried: asked))
            }
            // Locked or stopped while it was being answered: what it said goes, and any change it
            // proposed is with the others under Waiting for you, or went with the lock.
            guard let self, self.run == run, model.state == .unlocked else { return }
            self.phase = ended
        }
    }

    /// The same again, to the same brain or to another the user tapped.
    func again(using brain: BrainSettings? = nil, model: AppModel) {
        guard !prompt.isEmpty else { return }
        start(prompt, for: feature, using: brain ?? self.brain, withMealGoal: withMealGoal, typed: typed, model: model)
    }

    /// Stops waiting. What was sent stays in the Sent log.
    func stop() {
        run += 1
        task?.cancel()
        task = nil
        phase = .idle
    }

    /// Everything shown goes, once it has been read or Inglenook locks.
    func clear() {
        stop()
        prompt = ""
        outcomes = [:]
    }

    /// The changes it proposed that still wait for a tap.
    func waiting(in model: AppModel) -> [AppModel.PendingAction] {
        guard case .answered(let result) = phase else { return [] }
        return result.proposed.compactMap { id in model.pending.first { $0.id == id } }
    }
}
