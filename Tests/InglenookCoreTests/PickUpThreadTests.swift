import Foundation
@testable import InglenookCore
import Testing

/// Picking up an earlier conversation. Everything said is invented.
@Suite("Picking up a conversation") struct PickUpThreadTests {
    static func thread(_ turns: [(String, String)], daysAgo: Double) -> KeptThread {
        KeptThread(touchedAt: PastConversationsTests.now.addingTimeInterval(-daysAgo * 86_400),
                   exchanges: turns.map { KeptExchange(question: $0.0, reply: $0.1) })
    }

    static let shelf = PastConversationsTests.shelf([
        thread([("Which cordless hoover is best for a dog?", "The Brightvac pet model is lighter, and the Dustbee has a bigger battery.")], daysAgo: 6),
        thread([("Ideas for Ella's birthday party", "A climbing wall party, or a picnic with a treasure hunt.")], daysAgo: 3),
        thread([("What's on this week?", "Swimming on Tuesday and the dentist on Friday.")], daysAgo: 1),
        thread([("Why is the boiler pressure low?", "It may need topping up. Check the filling loop.")], daysAgo: 20)
    ])

    static func id(_ words: String) -> UUID { shelf.matching(words)[0].id }

    func pick(_ question: String) -> UUID? { Self.shelf.pickUp(question, names: ["Ella", "Sam"]) }

    @Test func goingBackToSomethingIsOffered() {
        #expect(pick("What about the battery on that hoover?") == Self.id("hoover"))
        #expect(pick("Did we decide on the climbing wall?") == Self.id("climbing"))
        #expect(pick("Is the boiler\u{2019}s pressure still low?") == Self.id("boiler"))
    }

    @Test func aFreshQuestionStartsAfresh() {
        for question in ["What's on this week?", "What are we doing on Tuesday?", "Add football tomorrow at 5", "What's the capital of Peru?", "", "Is Ella free on Friday?", "And Saturday?"] {
            #expect(pick(question) == nil, "\(question)")
        }
    }

    @Test func oneWordInCommonIsNotEnoughOnItsOwn() {
        // One of several words: a different subject that happens to say "party".
        #expect(pick("Which political party won the election in Norway?") == nil)
        #expect(pick("Hoovers") == Self.id("hoover"))
    }

    @Test func aDeletedOneIsNeverPickedUp() {
        var shelf = Self.shelf
        shelf.delete(Self.id("hoover"), now: PastConversationsTests.now)
        #expect(shelf.pickUp("What about the battery on that hoover?", names: []) == nil)
        #expect(ConversationShelf().pickUp("What about that hoover?", names: []) == nil)
    }
}
