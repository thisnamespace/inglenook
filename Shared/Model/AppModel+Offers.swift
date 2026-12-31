import Foundation
import InglenookCore

// Saying yes to what Inglenook has just offered (Michael, 30 Dec 2026: "we should also accept verbal approval
// not just tap"). What counts as a yes, and which offers it is enough for, is `SpokenOffer` in the core.
//
// A new offer joins with `offer(_:after:)`, as it is made. The newest is the one a yes answers, and only while
// nothing has been said since. Its button stays where it is after that.

/// The offer a word may answer now. In memory only.
struct LiveOffer {
    var offer: SpokenOffer
    /// The turn it was made under. Nil for one made in an empty conversation.
    let after: AppModel.Exchange.ID?
    /// It ended what was said, on screen or out loud, so a plain yes can be for nothing else.
    var wasAsked: Bool
    /// Does what declining does, and says so.
    let decline: @MainActor (AppModel) -> String
    /// Does it, for the choices meant.
    let accept: @MainActor (AppModel, _ chosen: [String], _ spoken: Bool) async -> OfferOutcome
    /// For a change said back to the person (`SpokenYes`): what is waiting, and the question as it was put.
    var asks: AskedChanges?
    /// Said over, stopped part way or left behind, so a yes may not have been for it.
    var isCutShort = false
}

/// Changes that wait on cards, said back in full, that a yes makes.
struct AskedChanges {
    let ids: [AppModel.PendingAction.ID]
    let question: String
    /// The screen it was asked on.
    let place: TalkPlaces.Place
    let askedAt = Date()
}

/// What is left to say once an offer has been taken up.
enum OfferOutcome {
    /// These words, as the answer to the yes.
    case say(String)
    /// These words out loud only: the screen says it already, or the conversation was changed.
    case aloud(String)
    /// These words as the answer, and then this, told the turn they are in: a second offer, or rows under it.
    case sayThen(String, @MainActor (AppModel, AppModel.Exchange.ID) -> Void)
    /// Nothing: what it did gives an answer of its own.
    case done
}

extension AppModel {
    /// Makes an offer a word can answer, while it is the last thing said. It takes the place of any before it.
    /// - Parameter wasAsked: true when the words just shown or said end with it. Otherwise a plain yes counts
    ///   only where the answer above asks nothing itself.
    func offer(_ offer: SpokenOffer, after turn: Exchange.ID?, wasAsked: Bool = false, decline: @escaping @MainActor (AppModel) -> String,
               accept: @escaping @MainActor (AppModel, _ chosen: [String], _ spoken: Bool) async -> OfferOutcome) {
        liveOffer = LiveOffer(offer: offer, after: turn, wasAsked: wasAsked, decline: decline, accept: accept)
    }

    /// Takes "yes", "no", "the first one" and the like as the answer to what was just offered. False for
    /// anything else, which is a new question. Only the person's own words count: not Siri's, a Shortcut's, a
    /// pasted text's or a brain's (`handedOver`).
    func answerOffer(_ asked: String, shown: String, from way: ThreadWay, spoken: Bool, handedOver: Bool) async -> Bool {
        // Long enough ago that it starts a new conversation, so it is no answer to this one.
        guard !handedOver, ThreadStart.decide(way, last: lastMessageAt, now: Date(), calendar: .current, isPrivate: privateChat != nil) == .carryOn else { return false }
        // "Undo" and "No, take it off", to what was just added.
        if await undoesLast(asked, shown: shown, spoken: spoken) { return true }
        if let live = liveOffer, live.after == exchanges.last?.id, stillWaits(live) {
            var offer = live.offer
            if !live.wasAsked, lastTurnAsks { offer.takesPlainYes = false }
            switch OfferAnswer.read(asked, to: offer, isOwnWords: !handedOver) {
            case .yes(let chosen):
                liveOffer = nil
                // Looked at again now: only the tap will do if anything has changed since it was asked.
                if let asks = live.asks, let why = whyNotByWord(asks, isCutShort: live.isCutShort) {
                    needsTap(asks.ids, why: why, from: live.after, shown: shown, spoken: spoken)
                    return true
                }
                switch await live.accept(self, chosen, spoken) {
                case .say(let words): tell(words, asked: shown, spoken: spoken)
                case .sayThen(let words, let then): then(self, tell(words, asked: shown, spoken: spoken))
                case .aloud(let words): sayIfAloud(words, spoken: spoken)
                case .done: break
                }
                return true
            case .no:
                liveOffer = nil
                tell(live.decline(self), asked: shown, spoken: spoken)
                return true
            case .which(let ids):
                offer.choices = offer.choices.filter { ids.contains($0.id) }
                let turn = tell(offer.kind == .planDinner ? EatWords.which : GoBackWords.which, asked: shown, spoken: spoken)
                liveOffer = LiveOffer(offer: offer, after: turn, wasAsked: true, decline: live.decline, accept: live.accept)
                return true
            case .needsTap:
                tell(offer.kind.tapWords, asked: shown, spoken: spoken)
                return true
            case nil: break
            }
        }
        if let (kind, cards) = waitingForATap, OfferAnswer.read(asked, to: SpokenOffer(kind), isOwnWords: !handedOver) == .needsTap {
            // The cards come down under the words that say so.
            needsTap(cards, why: kind == .change ? whyItNeedsATap(cards) ?? kind.tapWords : kind.tapWords, from: exchanges.last?.id, shown: shown, spoken: spoken)
            return true
        }
        // A yes to what was asked before the last thing said. The tap is still there.
        if let live = liveOffer, let asks = live.asks, live.after != exchanges.last?.id, !lastTurnAsks, stillWaits(live),
           case .yes? = OfferAnswer.read(asked, to: live.offer, isOwnWords: !handedOver) {
            liveOffer = nil
            needsTap(asks.ids, why: SpokenYes.movedOn, from: live.after, shown: shown, spoken: spoken)
            return true
        }
        guard NewConversationWords.asks(asked) else { return false }
        if vault.app.keepConversations == .untilLock, !exchanges.isEmpty {
            // Nothing would be left of this one, so it isn't done on a word that may have been misheard.
            tell("This one isn't kept, so starting a new one needs your tap. It's the button at the top.", asked: shown, spoken: spoken)
        } else {
            newConversation()
            sayIfAloud(NewConversationWords.answer, spoken: spoken)
        }
        return true
    }

    /// The last answer asked something itself, or has a card under it: a plain yes could be for that.
    var lastTurnAsks: Bool {
        guard let last = exchanges.last, let result = last.result else { return false }
        if last.web?.waits == true || last.web?.asksWhat == true { return true }
        if let weather = last.weather, weather.offersHome || weather.askedForHome { return true }
        return waitingForATap != nil || result.reply.trimmingCharacters(in: .whitespacesAndNewlines).hasSuffix("?")
    }

    /// What the last turn left waiting that a word isn't enough for (rule 4), and its cards.
    private var waitingForATap: (kind: OfferKind, cards: [PendingAction.ID])? {
        guard let last = exchanges.last else { return nil }
        let cards = (last.result?.proposed ?? []).compactMap { id in pending.first { $0.id == id } }
        if let first = cards.first { return (OfferKind.of(first.action, from: first.proposer), cards.map(\.id)) }
        // A skill waits in Settings, Skills, which the turn says.
        if let result = last.result, result.proposedSkills > 0 { return (.changesLater, []) }
        // Another company's AI: the question would leave this device.
        if last.error != nil, !last.alternatives.isEmpty { return (.leavesDevice, []) }
        return nil
    }

    /// A turn answered with Inglenook's own words.
    @discardableResult
    func tell(_ words: String, asked: String, spoken: Bool, cards: [PendingAction.ID] = []) -> Exchange.ID {
        let turn = Exchange(question: asked, brain: brain(for: .ask))
        appendExchange(turn)
        answer(turn.id, reply: words, web: nil, plainly: true, proposed: cards)
        sayIfAloud(words, spoken: spoken)
        return turn.id
    }

    private func sayIfAloud(_ words: String, spoken: Bool) {
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }

    // MARK: Going back to an earlier conversation

    /// Offers the way back under a new conversation's first turn, and in a spoken one asks once it is answered.
    func offerToGoBack(after turn: Exchange.ID, spoken: Bool) {
        let choices: [SpokenOffer.Choice]
        if let left = leftBehind, let id = left.id {
            choices = [SpokenOffer.Choice(id: id.uuidString, name: "old one before")]
        } else {
            choices = pickedUp.map { SpokenOffer.Choice(id: $0.id.uuidString, name: $0.title + " " + ($0.about ?? "")) }
        }
        guard !choices.isEmpty else { return }
        offer(SpokenOffer(.goBack, choices: choices), after: turn) { model in
            model.stayHere()
            return GoBackWords.staying
        } accept: { model, chosen, spoken in
            if model.leftBehind != nil {
                await model.carryOnWithThatOne(spoken: spoken)
            } else if let picked = model.pickedUp.first(where: { chosen.contains($0.id.uuidString) }) {
                await model.carryOn(from: picked, spoken: spoken)
            }
            return .done
        }
        guard spoken else { return }
        AnswerSpeaker.shared.afterwards = { [weak self] in self?.askToGoBack(after: turn) }
    }

    /// The question said after the answer. Nil when that asked something of its own, or things have moved on.
    private func askToGoBack(after turn: Exchange.ID) -> (words: String, voice: VoiceSettings)? {
        guard state == .unlocked, liveOffer?.offer.kind == .goBack, liveOffer?.after == turn, exchanges.last?.id == turn, !lastTurnAsks else { return nil }
        let found = pickedUp.map { GoBackWords.Conversation(about: $0.about, title: $0.title, lastUsed: $0.lastUsed) }
        let words = leftBehind != nil ? GoBackWords.instead : GoBackWords.question(found, now: Date(), calendar: .current)
        guard let words else { return nil }
        liveOffer?.wasAsked = true
        return (words, vault.voice)
    }

    /// "Stay here": the offer goes, and nothing else changes.
    func stayHere() {
        pickedUp = []
        leftBehind = nil
        if liveOffer?.offer.kind == .goBack { liveOffer = nil }
    }

    // MARK: The phone's own AI instead

    /// After another brain couldn't answer. Returns the question to say after the reason, or nil when the
    /// phone's own isn't one of those that could.
    func offerPhonesAI(for exchange: Exchange, others: [BrainSettings]) -> String? {
        guard let phone = others.first(where: { $0.kind == .onDevice }) else { return nil }
        offer(SpokenOffer(.phonesAI), after: exchange.id, wasAsked: true) { _ in "OK, left as it is." } accept: { model, _, spoken in
            await model.retry(exchange, with: phone, spoken: spoken)
            return .done
        }
        return "Shall I use the \(Self.familyDeviceKind)'s own AI instead?"
    }
}
