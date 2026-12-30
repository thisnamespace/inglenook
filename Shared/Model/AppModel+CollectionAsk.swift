import Foundation
import InglenookCore

// "Can you get the pictures for Ella's Thimble Row?" and "Build out the rest of the catalogue", asked in the
// conversation (Michael, 30 Dec 2026). Plain code reads which collection and which job (`CollectionAsk`),
// so neither goes to a web search, and no brain is told anything of a collection until Fix is tapped.

/// A turn about one of the family's collections. In memory only.
struct CollectionTurn {
    var ask: CollectionAsk
}

extension AppModel {
    /// Takes a turn that asks for something for a collection. False when it isn't one, for the rest of Ask.
    func answerCollection(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        let before = exchanges.firstIndex { $0.id == id }.flatMap { $0 > 0 ? exchanges[$0 - 1].collection : nil }
        guard let ask = CollectionAsk.read(text, in: vault.collections, after: before?.ask) else { return false }
        return startCollection(ask, exchange: id, spoken: spoken)
    }

    /// A tap on one of the collections a turn asked about, the same as saying which.
    func choose(_ collection: ItemCollection, for exchange: Exchange) {
        guard let turn = exchange.collection else { return }
        let next = Exchange(question: CollectionAsk.title(collection), brain: brain(for: .ask))
        appendExchange(next)
        _ = startCollection(CollectionAsk(job: turn.ask.job, collections: [collection.id]), exchange: next.id, spoken: false)
    }

    private func startCollection(_ ask: CollectionAsk, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        let meant = vault.collections.collections.filter { ask.collections.contains($0.id) }
        guard let collection = meant.first else { return false }
        guard meant.count == 1 else {
            tellCollection(CollectionAsk.which(meant), ask, to: id, spoken: spoken)
            return true
        }
        switch ask.job {
        case .pictures:
            // JOIN: find pictures. Start the search for `collection` here, and answer this turn from it.
            tellCollection(CollectionAsk.picturesByHand(collection), ask, to: id, spoken: spoken)
        case .fix:
            // JOIN: fix a collection. Start the one job for `collection` here, and answer this turn from it.
            tellCollection(CollectionAsk.fixFromHere(collection), ask, to: id, spoken: spoken)
        }
        return true
    }

    private func tellCollection(_ words: String, _ ask: CollectionAsk, to id: Exchange.ID, spoken: Bool) {
        answer(id, reply: words, web: nil, plainly: true, collection: CollectionTurn(ask: ask))
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
    }
}
