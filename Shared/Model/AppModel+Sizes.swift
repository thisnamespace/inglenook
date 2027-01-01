import Foundation
import InglenookCore

// "Choose the model for me" in the conversation (Michael, 30 Dec 2026). What size a question needs is worked out in the
// core (`SizeChooser`), and this puts it to work: the model's name is the only thing in a request that changes. The
// consent, what the brain may see, the shield, the host and the Sent log are looked at for each send as they always are,
// inside `ask`, and a spending limit is looked at first (`holdsForCost`).

extension AppModel {
    /// True while a model is chosen for the conversation with this company.
    func choosesModel(_ kind: BrainKind) -> Bool { vault.sizing.isOn(kind) }

    func setChoosing(_ isOn: Bool, for kind: BrainKind) { update { $0.sizing.set(isOn, for: kind) } }

    /// The companies there is a key for, which are the ones it can be switched on for.
    var sizableKinds: [BrainKind] { BrainKind.allCases.filter { $0.usesYourKey && vault.brainKey(for: $0) != nil } }

    // MARK: Choosing

    /// The brain for one question with the model chosen for it, or nil when nothing is chosen for this feature.
    /// - Parameter tapped: a brain the person tapped, which is asked as it is.
    func sizedBrain(for words: String, feature: BrainFeature, tapped: BrainSettings?, history: [ConversationTurn], guess: CostEstimate.Guess,
                    handedOver: Bool) async -> SizedBrain? {
        guard vault.isSized(feature) else { return nil }
        let guessed = SizeChooser.guess(SizeAsk(words, feature: feature, earlierLetters: history.reduce(0) { $0 + $1.text.count },
                                                earlierTurns: history.count, isOwnWords: !handedOver))
        if let tapped { return vault.sized(tapped: tapped, guessed.job, for: feature) }
        var label: ModelSize?
        if SizeByDevice.isOn, !guessed.isSure, OnDeviceBrain.isAvailable { label = await OnDeviceSizer.label(for: words) }
        guard state == .unlocked else { return nil }
        let own = brain(for: feature), kept = vault
        let wanted = SizeChooser.size(guessed, label: label, bigger: kept.sizing.biggerJobs)
        let size = SizeLimit.allowed(guessed, wanted, kind: own.kind, guess: guess, book: kept.costs, now: Date(), calendar: .current) {
            kept.sizedModel($0, own.kind)
        }
        return kept.sized(size, guessed.job, of: own)
    }

    /// Sends a question to the model chosen for it. A small one may hand it up once, before it writes anything, and the
    /// next size up gets the same question. A model the key isn't offered gives way to the person's own.
    /// - Parameter put: asks one brain, which may hand it up when the second value is true.
    /// - Parameter holds: true when a spending limit stops that brain, and the question now waits.
    /// - Returns: nil when it waits.
    func askSized(_ sized: SizedBrain?, _ settings: BrainSettings, turn id: Exchange.ID, guess: CostEstimate.Guess,
                  put: @MainActor (BrainSettings, Bool) async throws -> AskResult,
                  holds: @MainActor (BrainSettings) -> Bool) async throws -> AskResult? {
        guard let sized else { return try await put(settings, false) }
        // Only invited to hand it up where the next one could go now: a limit is looked at before anything does.
        let next = sized.size == .small && !sized.isPicked ? vault.stronger(than: sized) : nil
        let mayHandUp = next.map { one in
            costStop(CostJob(one.settings, guess: guess, conversation: conversationCost.cost, conversationAgreed: costs.conversationAgreed)) == nil
        } ?? false
        guard let first = try await putOrOwn(sized, turn: id, handsUp: mayHandUp, put: put, holds: holds) else { return nil }
        guard first.needsBigger, let next else { return first }
        guard state == .unlocked else { throw LockedMeanwhile() }
        nameBrain(next, for: id)
        // It may be the small one's own cost that has now reached the limit.
        if holds(next.settings) {
            noteCost(next, instead: nil, spent: first.spent)
            return nil
        }
        guard var second = try await putOrOwn(next, turn: id, handsUp: false, put: put, holds: holds) else { return nil }
        second.spent.add(first.spent)
        return second
    }

    private func putOrOwn(_ sized: SizedBrain, turn id: Exchange.ID, handsUp: Bool, put: @MainActor (BrainSettings, Bool) async throws -> AskResult,
                          holds: @MainActor (BrainSettings) -> Bool) async throws -> AskResult? {
        do {
            return try await put(sized.settings, handsUp)
        } catch BrainError.provider(let status, _) where status == 404 && sized.settings != sized.own {
            // The company turned the name down, so nothing was read or charged. It isn't asked for again until Check key.
            guard state == .unlocked else { throw LockedMeanwhile() }
            update { $0.sizing.noteMissing(sized.settings.model, sized.own.kind) }
            var own = sized
            own.settings = sized.own
            nameBrain(own, for: id)
            if holds(sized.own) { return nil }
            return try await put(sized.own, false)
        }
    }

    // MARK: Counting

    /// After an answer: one more for its kind of job, and what choosing came to. Never a word of it.
    func noteSize(of exchange: Exchange) {
        guard let sized = exchange.sized, let result = exchange.result, state == .unlocked else { return }
        if !sized.isPicked, countsSizes { update { $0.sizing.noteAsked(sized.job, sized.size) } }
        guard let usage = result.usage else { return }
        guard !sized.isPicked else { return noteCost(sized, instead: nil, spent: result.spent) }
        // The same words, at the price of the model they chose.
        guard let price = vault.costs.price(sized.own.model, kind: sized.own.kind, on: CostDay(Date(), calendar: .current)) else { return }
        noteCost(sized, instead: price.cost(of: usage), spent: result.spent)
    }

    private func noteCost(_ sized: SizedBrain, instead: Int?, spent: CostSum) {
        guard spent.uses > 0, spent.unpriced == 0 else { return }
        update { $0.sizing.noteCost(sized.own.kind, instead: instead, spent: spent.cost, on: CostDay(Date(), calendar: .current)) }
    }

    /// The learning switch in What Inglenook knows. Nothing is learned from a private chat.
    private var countsSizes: Bool { privateChat == nil && vault.policy.learning.mode(for: .modelSizes) != .off }

    /// A kind of job that has often needed a second go, to offer always starting it bigger under this answer.
    func offersBigger(_ exchange: Exchange) -> JobKind? {
        guard let job = exchange.sized?.job, exchange.id == exchanges.last?.id, exchange.result != nil,
              vault.sizing.offers(job, learning: vault.policy.learning.mode(for: .modelSizes)) else { return nil }
        return job
    }

    // MARK: Try a stronger model

    /// The next model up for the last answer, or nil when there is none. A child is offered one only while it costs next to nothing.
    func stronger(than exchange: Exchange) -> SizedBrain? {
        guard exchange.id == exchanges.last?.id, exchange.result != nil, exchange.cost == nil, vault.isSized(exchange.feature),
              let next = exchange.sized.flatMap({ vault.stronger(than: $0) }) else { return nil }
        if vault.costAsker == .child, strongerCost(exchange, next) != nil { return nil }
        return next
    }

    /// What it will probably cost, when that is more than a penny or two.
    func strongerCost(_ exchange: Exchange, _ next: SizedBrain) -> Int? {
        guard let usage = exchange.result?.usage,
              let price = vault.costs.price(next.settings.model, kind: next.settings.kind, on: CostDay(Date(), calendar: .current)) else { return nil }
        return SizeWords.probably(usage, with: price)
    }

    /// Asks the same question of the next model up. That it was asked for is what counts as the answer before not being good enough.
    func tryStronger(_ exchange: Exchange, spoken: Bool = false) async {
        guard let from = exchange.sized, let next = vault.stronger(than: from),
              let files = filesToAskAgain(exchange, of: next.settings) else { return }
        if countsSizes { update { $0.sizing.noteBetter(from.job, from.size) } }
        await say(exchange.instruction ?? exchange.question, feature: exchange.feature, using: next.settings, spoken: spoken,
                  handedOver: exchange.handedOver, picksUp: false, files: files, about: exchange.subject)
    }

    /// "Think harder about that", after an answer from a model that was chosen. False for anything else, which is a new question.
    func thinksHarder(_ asked: String, shown: String, from way: ThreadWay, spoken: Bool) async -> Bool {
        guard StrongerWords.asks(asked), ThreadStart.decide(way, last: lastMessageAt, now: Date(), calendar: .current, isPrivate: privateChat != nil) == .carryOn,
              let last = exchanges.last, last.sized != nil, last.result != nil, last.cost == nil, vault.isSized(last.feature) else { return false }
        guard let next = stronger(than: last) else {
            tell(SizeWords.alreadyStrongest, asked: shown, spoken: spoken)
            return true
        }
        guard let cost = strongerCost(last, next) else {
            await tryStronger(last, spoken: spoken)
            return true
        }
        // More than a penny or two is said first, and a yes in words is enough, as it is at a spending limit.
        let turn = tell(SizeWords.shallI(cost), asked: shown, spoken: spoken)
        offer(SpokenOffer(.overLimit), after: turn, wasAsked: true) { _ in SizeWords.left } accept: { model, _, spoken in
            await model.tryStronger(last, spoken: spoken)
            return .done
        }
        return true
    }
}
