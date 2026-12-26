import Foundation
import Testing
@testable import InglenookCore

// Gift ideas and collections answered in Ask by plain code, and a gift idea found in something
// shared (Michael, 26 Dec 2026). Everything here is invented (rule 7).

@Suite("Ask: gift ideas and collections, with no brain")
struct OwnAnswersTests {
    static let collections = CollectionBook(collections: [ItemCollection(name: "Lego Botanical", owner: "Isla", items: [
        CollectionItem(name: "Orchid", pricePence: 4499, state: .have),
        CollectionItem(name: "Bonsai", pricePence: 2000),
        CollectionItem(name: "Sunflowers", pricePence: 1299, state: .want, bought: BoughtMark(on: Date(timeIntervalSince1970: 0)))
    ])])

    static func gifts() -> GiftBook {
        var book = GiftBook.empty
        let priya = book.addPerson(named: "Priya")!
        book.ideas.append(GiftIdea(personID: priya.id, what: "blue scarf", pricePence: 2400))
        return book
    }

    static func answer(_ question: String, aloud: Bool = false) -> String? {
        OwnAnswers.answer(question, gifts: gifts(), collections: collections, aloud: aloud)
    }

    @Test func whatToGetSomeone() {
        #expect(Self.answer("What can I get Priya under £30?")?.contains("blue scarf") == true)
        #expect(Self.answer("What can I get Priya under £10?")?.contains("blue scarf") != true)
        #expect(Self.answer("What can I get Morgan?") == nil, "nobody Inglenook knows, so it goes on as usual")
    }

    @Test func hasSheGotIt() {
        #expect(Self.answer("Has Isla got the orchid?") == "Yes, Isla has Orchid.")
        #expect(Self.answer("What's missing from Isla's Lego under £25?")?.contains("Bonsai") == true)
    }

    @Test(arguments: ["What's on today?", "Has Sam got swimming?", "What does Isla have on Friday?", "Move piano to five", "What can we do tomorrow?"])
    func anOrdinaryQuestionGoesOnAsUsual(question: String) {
        #expect(Self.answer(question) == nil)
    }

    @Test func nothingThatSpoilsAPresentIsSaidAloud() throws {
        let gift = try #require(Self.answer("What can I get Priya under £30?", aloud: true))
        #expect(!gift.contains("scarf"))
        #expect(Self.answer("Has Isla got the sunflowers?")?.contains("bought") == true)
        #expect(Self.answer("Has Isla got the sunflowers?", aloud: true)?.contains("bought") == false)
    }

    @Test(arguments: [("Priya: I'd love a teapot", "Priya", "teapot"), ("Mum said she'd like a blue scarf", "Mum", "blue scarf"),
                      ("See you at 6\nSam wants a scooter for Christmas", "Sam", "scooter")])
    func aWishInAMessageIsOffered(text: String, who: String, what: String) throws {
        let draft = try #require(GiftSentence.found(in: text, book: .empty))
        #expect(draft.who == who)
        #expect(draft.what.contains(what))
        #expect(draft.source == .sharedMessage)
    }

    @Test(arguments: ["School play on Friday 9 January at 6pm", "Your order has been sent", "Mum said dinner is at 7",
                      "I'd like to change the time"])
    func anOrdinaryMessageIsNot(text: String) {
        #expect(GiftSentence.found(in: text, book: .empty) == nil)
    }
}
