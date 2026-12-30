import Foundation
import Testing
@testable import InglenookCore

struct MealQuestionTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()
    /// Wednesday 6 January 2027, 09:00.
    private static let now = day(6).addingTimeInterval(9 * 3600)
    private static func day(_ day: Int) -> Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: day))! }

    private func read(_ text: String) -> MealQuestion? { MealQuestion.read(text, now: Self.now, calendar: Self.calendar) }
    private func words(_ question: MealQuestion, _ book: MealBook, names: [UUID: String] = [:]) -> String {
        MealAnswer.words(question, meals: book, names: names, now: Self.now, calendar: Self.calendar)
    }

    @Test func theMealAndTheDayAreRead() {
        #expect(read("What's for tea?") == .meal(.dinner, on: Self.day(6)))
        #expect(read("What’s for dinner tomorrow night?") == .meal(.dinner, on: Self.day(7)))
        #expect(read("What are we having on Friday?") == .meal(.dinner, on: Self.day(8)))
        #expect(read("what are we having for lunch on Saturday") == .meal(.lunch, on: Self.day(9)))
        #expect(read("What's on the shopping list?") == .shoppingList)
        #expect(read("What do we need from the shops?") == .shoppingList)
    }

    @Test func anythingMoreGoesToTheBrain() {
        for text in ["What's for tea with Gran?", "What's for Friday?", "What could we have for tea?", "What's for sale?", "What are we having?",
                     "What's on the list of jobs?", "What was for tea yesterday?", "Add milk to the shopping list"] {
            #expect(read(text) == nil, "\(text)")
        }
    }

    @Test func thePlanIsReadBack() {
        let sam = UUID(), percy = UUID()
        var book = MealBook.empty
        book.plan.set([Dish(title: "Cottage pie", eaters: [sam, percy])], on: "2027-01-06", at: .dinner)
        book.plan.set([Dish(title: "Curry", eaters: [sam]), Dish(title: "Pasta", eaters: [percy])], on: "2027-01-08", at: .dinner)
        #expect(words(.meal(.dinner, on: Self.day(6)), book) == "Cottage pie, for dinner tonight.")
        #expect(words(.meal(.dinner, on: Self.day(8)), book, names: [sam: "Sam", percy: "Percy"])
            == "For dinner on Friday: Curry for Sam and Pasta for Percy.")
        #expect(words(.meal(.lunch, on: Self.day(7)), book) == "Nothing is planned for lunch tomorrow.")
    }

    @Test func theListIsReadBackWithoutWhatIsTicked() {
        var book = MealBook.empty
        #expect(words(.shoppingList, book) == "The shopping list is empty.")
        book.list.items = [GroceryItem(name: "Milk"), GroceryItem(name: "Loo roll"), GroceryItem(name: "Bread", ticked: true)]
        #expect(words(.shoppingList, book) == "2 things on the shopping list: Milk; Loo roll.")
    }
}
