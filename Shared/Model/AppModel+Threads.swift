import Foundation
import InglenookCore

// Which conversation a question goes in, and splitting an old one that holds many (Michael, 30 Dec 2026:
// "We are still adding all messages to the same conversation"). The rules are `ThreadStart` and
// `ThreadSplit`, in the core. What is waiting for a tap stays in `pending` whichever conversation it came
// from, and is listed under Waiting for you.
extension AppModel {
    /// The conversation that was on screen when a reply started a new one.
    struct LeftBehind: Equatable {
        /// Which past conversation it is now. Nil when its time was up, so it can't be gone back to.
        let id: PastConversation.ID?
        /// The reply, to be asked again there.
        let question: String
        let feature: BrainFeature
        let handedOver: Bool
    }

    /// One long conversation of questions from different days. `id` is nil for the one open in Ask.
    struct SplitOffer: Equatable {
        let id: PastConversation.ID?
        let parts: Int
    }

    /// The split just made, until it has been seen.
    struct SplitDone: Equatable {
        let whole: PastConversation.ID
        let parts: Int
        /// It was open in Ask, so undoing opens it again.
        let wasOpen: Bool
    }

    /// The conversation on screen, for the top of Past conversations: what it opened with, and how many questions are in it.
    /// Nil when there is none, and while a private one is open, which is never listed.
    var openNow: (title: String, count: Int)? {
        guard privateChat == nil, let first = exchanges.first else { return nil }
        return (first.question, exchanges.count)
    }

    /// When the last message in the open conversation was, asked or answered.
    var lastMessageAt: Date? {
        guard let last = exchanges.last else { return nil }
        return [threadTouchedAt, last.at].compactMap { $0 }.max() ?? Date.distantPast
    }

    /// Before a question is put in: carries on, or starts a new conversation and puts the old one on the list.
    func startThread(from way: ThreadWay, question: String, feature: BrainFeature, handedOver: Bool, now: Date = Date()) {
        // Seen by now. The list can still put the parts back together.
        splitDone = nil
        if privateChat == nil { privateEnded = nil }
        switch ThreadStart.decide(way, last: lastMessageAt, now: now, calendar: .current, isPrivate: privateChat != nil) {
        case .carryOn:
            break
        case .startNew:
            newConversation(now: now)
        case .startNewAndSaySo:
            let id = newConversation(now: now)
            leftBehind = LeftBehind(id: id, question: question, feature: feature, handedOver: handedOver)
        }
    }

    /// "Carry on with that one instead", tapped or said: the reply is asked again in the conversation it was meant for.
    func carryOnWithThatOne(spoken: Bool = false) async {
        guard let left = leftBehind, let id = left.id else { return }
        let about = exchanges.first?.subject
        makeWay()
        openConversation(id)
        await say(left.question, feature: left.feature, spoken: spoken, handedOver: left.handedOver, picksUp: false, about: about)
    }

    // MARK: One long conversation, split

    /// Looks for the long conversation to offer to split, once: the open one, or one on the list. Plain code
    /// over when each question was asked.
    func lookForLongThread() {
        splitOffer = nil
        guard state == .unlocked, privateChat == nil, !vault.conversations.splitAsked, vault.app.keepConversations != .untilLock else { return }
        let sends = vault.ledger
        if !exchanges.isEmpty, let open = packKeptThread() {
            let parts = ThreadSplit.count(open, sends: sends)
            if parts > 1 {
                splitOffer = SplitOffer(id: nil, parts: parts)
                offerToSplit()
                return
            }
        }
        if let past = vault.conversations.worthSplitting(sends: sends) {
            splitOffer = SplitOffer(id: past.id, parts: past.parts)
            // Only shown where there is nothing else to read.
            if exchanges.isEmpty { offerToSplit() }
        }
    }

    /// With a conversation above it, a plain yes is more likely the answer to that: "split it" is clear.
    private func offerToSplit() {
        let isAlone = exchanges.isEmpty
        offer(SpokenOffer(.splitConversation, takesPlainYes: isAlone), after: exchanges.last?.id, wasAsked: isAlone) { model in
            model.leaveLongThread()
            return "OK, left as it is."
        } accept: { model, _, _ in
            model.splitLongThread()
            return model.splitDone.map { OfferOutcome.aloud("Done. It's \($0.parts) conversations now, in Past conversations.") } ?? .done
        }
    }

    /// "Split into separate conversations". The open one goes on the list first, where its parts take its place.
    func splitLongThread(now: Date = Date()) {
        guard let offer = splitOffer else { return }
        let isOpen = offer.id == nil || offer.id == vault.conversations.openID
        let id = isOpen ? newConversation(now: now) : offer.id
        let sends = vault.ledger
        var made: Int?
        update {
            $0.conversations.splitAsked = true
            if let id { made = $0.conversations.split(id, sends: sends, now: now) }
        }
        splitOffer = nil
        if let id, let made { splitDone = SplitDone(whole: id, parts: made, wasOpen: isOpen) }
    }

    /// "Leave it as it is". It isn't offered again.
    func leaveLongThread() {
        splitOffer = nil
        update { $0.conversations.splitAsked = true }
    }

    /// Undoes a split, now or later from the list: one conversation again, with anything said in its parts since.
    func joinConversations(_ whole: PastConversation.ID, now: Date = Date()) {
        let reopens = splitDone.map { $0.whole == whole && $0.wasOpen } ?? false
        splitDone = nil
        if let open = vault.conversations.openID, vault.conversations.conversation(open)?.split?.whole == whole { newConversation(now: now) }
        let mask = vault.nameMask
        var joined = false
        update { joined = $0.conversations.joinAgain(whole, mask: mask, now: now) }
        if joined, reopens, exchanges.isEmpty { openConversation(whole, now: now) }
    }
}
