import Foundation
@testable import InglenookCore
import Testing

/// Meals someone has somewhere else each week. The family is invented.
@Suite("Eats elsewhere") struct EatsElsewhereTests {
    let sam = UUID(), ella = UUID(), pip = UUID()
    var people: [FamilyProfile] {
        [FamilyProfile(id: sam, name: "Sam"), FamilyProfile(id: ella, name: "Ella"), FamilyProfile(id: pip, name: "Pip", stage: .child)]
    }
    var everyone: [UUID] { [sam, ella, pip] }
    var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }
    /// 4 January 2027 is a Monday.
    let monday = "2027-01-04", tuesday = "2027-01-05", wednesday = "2027-01-06"
    /// Lunch at nursery on Mondays and Tuesdays.
    var nursery: EatsElsewhere { EatsElsewhere(person: pip, place: " nursery\n", weekdays: [2, 3, 9], slots: [.lunch]) }

    @Test func aNewDishStartsWithoutThem() {
        var book = MealBook()
        book.setElsewhere(nursery, today: monday, calendar: calendar)
        #expect(book.usualEaters(on: monday, at: .lunch, people: everyone, calendar: calendar) == [sam, ella])
        #expect(book.usualEaters(on: monday, at: .dinner, people: everyone, calendar: calendar) == everyone)
        #expect(book.usualEaters(on: wednesday, at: .lunch, people: everyone, calendar: calendar) == everyone)
        #expect(book.eatsElsewhere.first?.place == "nursery")
        #expect(book.eatsElsewhere.first?.weekdays == [2, 3])
    }

    @Test func theWeekSaysWhereTheyAre() {
        var book = MealBook()
        book.setElsewhere(nursery, today: monday, calendar: calendar)
        book.setElsewhere(EatsElsewhere(person: sam, place: "", weekdays: [2], slots: [.lunch]), today: monday, calendar: calendar)
        #expect(book.elsewhereLines(on: monday, people: people, calendar: calendar).map(\.text)
                == ["Lunch: Pip is at nursery and Sam is eating elsewhere"])
        #expect(book.elsewhereLines(on: tuesday, people: people, calendar: calendar).map(\.text) == ["Lunch: Pip is at nursery"])
        #expect(book.elsewhereLines(on: wednesday, people: people, calendar: calendar).isEmpty)
        // At home after all: put on a dish by hand.
        book.plan.add(Dish(title: "Soup", eaters: [pip, ella]), on: tuesday, at: .lunch)
        #expect(book.elsewhereLines(on: tuesday, people: people, calendar: calendar).isEmpty)
    }

    @Test func mealsAlreadyPlannedAreChangedFromTodayAndTheirOwnDishStays() {
        var book = MealBook()
        let soup = Dish(title: "Soup", eaters: everyone, portions: [pip: 0.4], swaps: [DishSwap(eaters: [pip], title: "Toast")])
        book.plan.set([soup], on: monday, at: .lunch)
        book.plan.set([Dish(title: "Pie", eaters: everyone), Dish(title: "Packed lunch", eaters: [pip])], on: tuesday, at: .lunch)
        book.plan.set([Dish(title: "Stew", eaters: everyone)], on: tuesday, at: .dinner)
        book.setElsewhere(nursery, today: tuesday, calendar: calendar)
        // Monday has gone, so what was eaten stands.
        #expect(book.plan.meal(on: monday, at: .lunch)?.dishes == [soup])
        #expect(book.plan.meal(on: tuesday, at: .lunch)?.dishes.map(\.eaters) == [[sam, ella], [pip]])
        #expect(book.plan.meal(on: tuesday, at: .dinner)?.dishes.first?.eaters == everyone)

        book.setElsewhere(nursery, today: monday, calendar: calendar)
        let changed = book.plan.meal(on: monday, at: .lunch)?.dishes.first
        #expect(changed?.eaters == [sam, ella])
        #expect(changed?.portions.isEmpty == true)
        #expect(changed?.swaps.isEmpty == true)
    }

    @Test func theShoppingLeavesThemOut() throws {
        var book = MealBook()
        let soup = try book.save(Recipe(title: "Soup", serves: 2, ingredients: [Ingredient(name: "carrot", amount: 4)]))
        book.portions = PortionSizes(profiles: people)
        book.plan.set([Dish(recipeID: soup.id, title: "Soup", eaters: everyone)], on: monday, at: .lunch)
        func carrots() -> Double {
            GroceryBuilder.needs(for: book.plan, days: [monday], recipes: book.recipes, portions: book.portions)
                .toBuy.first?.amount.counts.values.reduce(0, +) ?? 0
        }
        #expect(carrots() == 5)
        book.setElsewhere(nursery, today: monday, calendar: calendar)
        #expect(carrots() == 4)
    }

    @Test func aRepeatedWeekLeavesThemOutToo() {
        var book = MealBook()
        book.plan.set([Dish(title: "Pie", eaters: everyone)], on: "2026-12-28", at: .lunch)
        book.setElsewhere(nursery, today: monday, calendar: calendar)
        book.repeatWeek(from: ["2026-12-28"], onto: [monday], calendar: calendar)
        #expect(book.plan.meal(on: monday, at: .lunch)?.dishes.first?.eaters == [sam, ella])
        #expect(book.plan.meal(on: "2026-12-28", at: .lunch)?.dishes.first?.eaters == everyone)
    }

    @Test func itIsKeptAndAnOlderBookOpensAndADeletedProfileTakesIts() throws {
        var book = MealBook()
        book.setElsewhere(nursery, today: monday, calendar: calendar)
        #expect(try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book)) == book)
        #expect(try JSONDecoder().decode(MealBook.self, from: Data("{}".utf8)).eatsElsewhere.isEmpty)
        #expect(book.mentions(person: pip))
        book.forget(person: pip)
        #expect(book.eatsElsewhere.isEmpty)
    }

    @Test func changingOneReplacesItAndTheListHasALimit() throws {
        var book = MealBook()
        var entry = nursery
        book.setElsewhere(entry, today: monday, calendar: calendar)
        entry.slots = [.lunch, .snack]
        book.setElsewhere(entry, today: monday, calendar: calendar)
        #expect(book.eatsElsewhere == [entry])
        for _ in 0..<60 { book.setElsewhere(nursery, today: monday, calendar: calendar) }
        #expect(book.eatsElsewhere.count == EatsElsewhere.most)
        #expect(!EatsElsewhere(person: pip, place: "nursery", weekdays: [], slots: [.lunch]).isComplete)
        book.removeElsewhere(entry.id)
        #expect(!book.eatsElsewhere.contains { $0.id == entry.id })
    }
}
