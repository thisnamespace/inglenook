import Foundation
import InglenookCore
import Observation

// What the person's own keys spend (Michael, 30 Dec 2026). Every send to Claude, ChatGPT or Gemini goes through
// `counted` here, which reads what the answer says it used and adds it up in the vault, and never a word of what
// was asked (`CostBook`). Before one goes, `agreeCost` looks at the limits (`CostGate`) and asks. Nothing under
// way is ever cut off, and nothing outside Inglenook shows an amount.

/// What waits for an answer about cost, and what came while Inglenook was locked. In memory only.
@MainActor
@Observable
final class CostDesk {
    /// The sheet to show, over whatever is in front (`HomeTalk`). A conversation asks in its own thread instead.
    fileprivate(set) var asking: CostAsking?
    /// Uses that ended after a lock, with no words of them, to be counted at the next unlock.
    @ObservationIgnored fileprivate var held: [CostHeld] = []
    /// What this conversation has been agreed to cost, after Carry on.
    @ObservationIgnored var conversationAgreed = 0
    /// Ask this one was tapped: the next question goes without being asked about again.
    @ObservationIgnored fileprivate var agreedOnce = false

    /// What has said today that it waits, so putting that away doesn't bring it back a moment later.
    @ObservationIgnored private var said: Set<String> = []

    /// True the first time today that something says it waits.
    func saysOnce(_ thing: String, now: Date = Date()) -> Bool { said.insert(thing + CostDay(now, calendar: .current).key).inserted }

    /// Everything goes, when Inglenook is erased.
    func forget() {
        held = []
        said = []
    }
}

/// Something about to be sent, and what stops it.
struct CostAsking: Identifiable {
    let id = UUID()
    let job: CostJob
    let choices: [CostChoice]
    /// What is said if whatever stopped it has gone meanwhile, such as after the month's amount was raised.
    let stop: CostStop
    fileprivate let answer: CheckedContinuation<CostChoice, Never>
}

/// One use that is still to be counted.
private struct CostHeld {
    let usage: AnswerUsage
    let from: CostMark
    let at: Date
}

/// What a send is counted by, taken before it goes, while the vault is open.
struct CostMark: Sendable {
    let kind: BrainKind
    let model: String
    let what: CostFeature
    let key: String?
    /// The family's key it goes with, or nil for the person's own (`FamilyKeyHere`).
    var familyKey: UUID? = nil
    /// The whole request, only to work out what it used where the answer doesn't say. Never held once that is done.
    var request: Data?

    /// For a use that waits for the next unlock: what it is counted by, with no words of what was asked.
    var wordless: CostMark {
        var mark = self
        mark.request = nil
        return mark
    }
}

/// What came back from a send, and what it cost.
struct CountedAnswer {
    let data: Data
    let host: String
    let bytesSent: Int
    let cost: CostSum
}

/// Nothing was sent, because of what it would cost.
struct CostNotAgreed: LocalizedError {
    var errorDescription: String? { CostWords.notSent }
}

/// A question in the conversation that waits at a limit, with nothing sent. In memory only.
struct CostTurn {
    enum Waiting {
        /// - pastedHere: pasted into the conversation's own box and in the everyday lane, which it stays in when sent.
        case question(String, feature: BrainFeature, brain: BrainSettings?, handedOver: Bool, pastedHere: Bool)
        case search(String, cleaned: CleanSearch?, brain: BrainKind?, ownWords: Bool)
    }

    let job: CostJob
    let stop: CostStop
    let choices: [CostChoice]
    let waiting: Waiting
    var spoken: Bool
}

extension AppModel {
    // MARK: Sending, and counting what it used

    /// What a request is counted by, or nil when it isn't on the person's own key.
    func costMark(_ request: URLRequest, for what: CostFeature) -> CostMark? {
        guard let kind = request.url?.host.flatMap({ WebSearch.kind(forHost: $0) }) else { return nil }
        return CostMark(kind: kind, model: AnswerUsage.model(askedFor: request) ?? kind.defaultModel, what: what,
                        key: CostBook.mark(of: jobVault.ownBrainKey(for: kind)), familyKey: vault.familyAIKeyID(in: request, kind: kind), request: request.httpBody)
    }

    /// `GuardedHTTP.send`, for a brain: the same guard, and what the answer used is counted however it ends.
    func counted(_ request: URLRequest, networkGuard: NetworkGuard, for what: CostFeature) async throws -> CountedAnswer {
        let mark = costMark(request, for: what)
        do {
            let sent = try await GuardedHTTP.send(request, networkGuard: networkGuard)
            var cost = CostSum()
            if let mark {
                let usage = AnswerUsage.read(sent.data, kind: mark.kind)
                    ?? UsageMeter(kind: mark.kind).used(written: (try? BrainRequest.text(from: sent.data, kind: mark.kind)) ?? "", request: mark.request)
                cost = count(usage, from: mark)
            }
            return CountedAnswer(data: sent.data, host: sent.host, bytesSent: sent.bytesSent, cost: cost)
        } catch {
            if let mark, let usage = UsageMeter(kind: mark.kind).used(after: error, written: "", request: mark.request) { count(usage, from: mark) }
            throw familyKeyError(error, from: mark)
        }
    }

    /// Counts a streamed answer once it has ended. With an error, only what may have been charged.
    @discardableResult
    func count(_ stream: BrainStream, from mark: CostMark?, after error: Error? = nil) -> CostSum {
        guard let mark else { return CostSum() }
        guard let error else { return count(stream.usage.used(written: stream.text, request: mark.request), from: mark) }
        guard let usage = stream.usage.used(after: error, written: stream.text, request: mark.request) else { return CostSum() }
        return count(usage, from: mark)
    }

    /// Adds one use to the vault. Locked by now, it waits in memory for the next unlock, as the Sent log's lines do.
    @discardableResult
    func count(_ usage: AnswerUsage, from mark: CostMark, at now: Date = Date()) -> CostSum {
        guard state == .unlocked else {
            costs.held.append(CostHeld(usage: usage, from: mark.wordless, at: now))
            return CostSum()
        }
        let use = vault.costs.use(usage, for: mark.what, askedFor: mark.model, kind: mark.kind, at: now, calendar: .current)
        let name = vault.ownDevices?.deviceName ?? ""
        update { $0.countUse(use, familyKeyID: mark.familyKey, keyMark: mark.key, deviceName: name) }
        return CostSum(uses: 1, cost: use.cost ?? 0, estimates: use.isEstimate ? 1 : 0, unpriced: use.cost == nil ? 1 : 0)
    }

    /// At each unlock: what ended while Inglenook was locked, and what has had its time.
    func countHeldCosts() {
        guard state == .unlocked else { return }
        let held = costs.held
        costs.held = []
        for one in held { count(one.usage, from: one.from, at: one.at) }
        guard vault.costs != .empty else { return }
        update { $0.costs.dropOld(now: Date(), calendar: .current) }
    }

    func clearCosts() { update { $0.costs.clear(now: Date()) } }

    // MARK: At a limit

    /// What stops something from going now, or nil.
    func costStop(_ job: CostJob, now: Date = Date()) -> CostStop? {
        vault.costStop(job, now: now, calendar: .current)
    }

    /// Asks before something that would go past a limit, over whatever is in front. Gives the brain to send it
    /// to: the same one, or Apple's own on this device when that was chosen.
    /// - Parameter onDevice: Apple's model could do this in its place.
    @discardableResult
    func agreeCost(_ settings: BrainSettings, _ guess: CostEstimate.Guess, onDevice: Bool = false) async throws -> BrainSettings {
        let job = CostJob(settings, guess: guess)
        guard let stop = costStop(job) else { return settings }
        // One at a time: what was waiting for an answer has had none.
        answerCost(.notNow)
        let choices = CostGate.choices(stop, asker: vault.costAsker, onDevice: onDevice && canRun(.onDevice))
        let mark = openMark
        // The consent sheet may have just closed, and may come next: one sheet has to be gone before another can open.
        try await Task.sleep(for: .milliseconds(450))
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        let chosen = await withCheckedContinuation { answer in
            costs.asking = CostAsking(job: job, choices: choices, stop: stop, answer: answer)
        }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        if chosen != .notNow { try await Task.sleep(for: .milliseconds(450)) }
        guard stillOpen(mark) else { throw LockedMeanwhile() }
        switch chosen {
        case .once, .thisConversation: return settings
        case .forToday:
            update { $0.costs.carryOn(settings.kind, now: Date(), calendar: .current) }
            return settings
        case .onDevice: return .onDevice
        case .ownKey:
            // Their own key has limits of its own, looked at in the same way.
            useOwnKeyForNow(for: settings.kind)
            return try await agreeCost(settings, guess, onDevice: onDevice)
        case .raise, .givePrice, .newConversation, .askOwner, .notNow: throw CostNotAgreed()
        }
    }

    /// The answer on the sheet. Closing it any other way is Not now.
    func answerCost(_ choice: CostChoice) {
        guard let asking = costs.asking else { return }
        costs.asking = nil
        asking.answer.resume(returning: choice)
    }

    // MARK: In the conversation

    /// What this conversation has cost.
    var conversationCost: CostSum { exchanges.reduce(into: CostSum()) { $0.add($1.result?.spent ?? CostSum()) } }

    /// Holds a question at a limit before anything goes: true when it now waits, with the ways on under it.
    func holdsForCost(_ settings: BrainSettings, guess: CostEstimate.Guess, turn id: Exchange.ID, waiting: CostTurn.Waiting, spoken: Bool) -> Bool {
        if costs.agreedOnce {
            costs.agreedOnce = false
            return false
        }
        let job = CostJob(settings, guess: guess, conversation: conversationCost.cost, conversationAgreed: costs.conversationAgreed)
        guard let stop = costStop(job) else { return false }
        // Apple's model has no way to search the web, and is sent no picture or file.
        let isQuestion = if case .question = waiting { true } else { false }
        let choices = CostGate.choices(stop, asker: vault.costAsker, onDevice: isQuestion && canRun(.onDevice) && exchanges.first { $0.id == id }?.attached == nil)
        hold(id, CostTurn(job: job, stop: stop, choices: choices, waiting: waiting, spoken: spoken))
        if spoken { AnswerSpeaker.shared.speak(CostWords.spoken(stop, asker: vault.costAsker), voice: vault.voice, plainly: true) }
        return true
    }

    /// "Yes, carry on", said or typed to the question that waits. True when it was an answer to it.
    func answersCost(_ said: String, spoken: Bool) async -> Bool {
        guard let last = exchanges.last, var turn = last.cost,
              let choice = CostGate.choice(said: said, to: turn.stop, choices: turn.choices) else { return false }
        turn.spoken = spoken
        await carryOn(last.id, turn, choice)
        return true
    }

    /// A tap on one of the ways on.
    func answerCost(_ id: Exchange.ID, _ choice: CostChoice) async {
        guard let turn = exchanges.first(where: { $0.id == id })?.cost else { return }
        await carryOn(id, turn, choice)
    }

    private func carryOn(_ id: Exchange.ID, _ turn: CostTurn, _ choice: CostChoice) async {
        // What went with it has been taken away since: the words don't go without it.
        if choice != .notNow, exchanges.first(where: { $0.id == id })?.attached != nil,
           askFiles.held.flatMap({ askFiles.attachments($0.files) }) == nil {
            askFiles.note = AskAttachments.goneSince
            return leaveAtCost(id, turn)
        }
        switch choice {
        case .notNow, .askOwner, .raise, .givePrice:
            leaveAtCost(id, turn)
        case .once:
            await send(id, turn)
        case .forToday:
            update { $0.costs.carryOn(turn.job.kind, now: Date(), calendar: .current) }
            await send(id, turn)
        case .ownKey:
            // Not agreed past their own key's limits: those are looked at next.
            useOwnKeyForNow(for: turn.job.kind)
            await send(id, turn, agreed: false)
        case .thisConversation:
            costs.conversationAgreed = CostGate.agreed(after: turn.job.conversation)
            await send(id, turn)
        case .newConversation:
            // The question goes with the person into the new one, and isn't left in the old.
            let files = askFiles.files, held = askFiles.held
            let about = exchanges.first { $0.id == id }?.subject
            drop(id)
            newConversation()
            // So do the picture or file it is about, which a new conversation otherwise clears.
            if held != nil { (askFiles.files, askFiles.held) = (files, held) }
            await send(nil, turn, about: about)
        case .onDevice:
            guard case .question(let words, let feature, _, let handedOver, let pastedHere) = turn.waiting else { return }
            let about = exchanges.first { $0.id == id }?.subject
            drop(id)
            await say(words, feature: feature, using: .onDevice, spoken: turn.spoken, handedOver: handedOver, picksUp: false, pastedHere: pastedHere, about: about)
        }
    }

    /// Sends what waited, once.
    private func send(_ id: Exchange.ID?, _ turn: CostTurn, agreed: Bool = true, about: AskSubject? = nil) async {
        let about = about ?? exchanges.first { $0.id == id }?.subject
        if let id { drop(id) }
        costs.agreedOnce = agreed
        defer { costs.agreedOnce = false }
        switch turn.waiting {
        case .question(let words, let feature, let brain, let handedOver, let pastedHere):
            await say(words, feature: feature, using: brain, spoken: turn.spoken, handedOver: handedOver, picksUp: false, pastedHere: pastedHere, about: about)
        case .search(let words, let cleaned, let kind, let ownWords):
            let exchange = Exchange(question: words, brain: brain(for: .ask))
            appendExchange(exchange)
            await search(words, in: exchange.id, spoken: turn.spoken, cleaned: cleaned, with: kind, ownWords: ownWords)
        }
    }

    /// The quiet line, once a day, under the answer that used most of today's share. Never for a child.
    func quietCostLine(_ kind: BrainKind) -> String? {
        // The family's key has only its month, and says nothing until that is used.
        guard state == .unlocked, kind.usesYourKey, vault.costAsker == .owner, vault.keyPayer(for: kind) == .own else { return nil }
        var isDue = false
        let now = Date()
        // Looked at in a copy first, so an ordinary answer doesn't write the vault.
        var copy = vault.costs
        guard copy.warnOnce(kind, now: now, calendar: .current) else { return nil }
        update { isDue = $0.costs.warnOnce(kind, now: now, calendar: .current) }
        return isDue ? CostWords.mostUsed(vault.costs.standing(kind, now: now, calendar: .current)) : nil
    }
}
