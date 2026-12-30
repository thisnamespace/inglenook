import Foundation
import Testing
@testable import InglenookCore

// Invented people, meals and shops (AGENTS.md rule 7).

@Suite("What the family usually buys")
struct UsualBuysTests {
    @Test func eachIsKeptOnceAndOfferedUntilItIsOnTheList() {
        var book = MealBook()
        let added = ["Milk", " milk ", "", "Bananas"].map { book.addUsual($0) }
        #expect(added == [true, false, false, true])
        #expect(book.usuals == ["Bananas", "Milk"])
        #expect(book.usualsToOffer == ["Bananas", "Milk"])
        book.list.add("banana", reason: .added(by: nil))
        #expect(book.usualsToOffer == ["Milk"])
        // Just bought, so not offered again until what was bought is cleared.
        book.list.tick(book.list.items[0].id)
        #expect(book.usualsToOffer == ["Milk"])
        book.list.finishShop()
        #expect(book.usualsToOffer == ["Bananas", "Milk"])
        book.removeUsual("MILK")
        #expect(book.usuals == ["Bananas"])
    }

    @Test func thereIsRoomForAHundred() {
        var book = MealBook()
        for number in 0..<(MealBook.maxUsuals + 5) { book.addUsual("Thing \(number)") }
        #expect(book.usuals.count == MealBook.maxUsuals)
    }

    @Test func anOlderBookOpensWithNoneAndANewOneComesBack() throws {
        #expect(try JSONDecoder().decode(MealBook.self, from: Data("{}".utf8)).usuals.isEmpty)
        var book = MealBook()
        book.addUsual("Milk")
        #expect(try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book)) == book)
    }
}

@Suite("When a shop didn't have it")
struct NotInShopTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }()
    /// Monday 4 January 2027, at midday.
    private static let monday = calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 12)) ?? Date()

    private static func book() -> MealBook {
        var book = MealBook(shops: ShopRules(shops: [.tesco, .asda], rules: [.everythingElse(at: .tesco)]))
        book.list.add(["Fennel", "Bread"], reason: .added(by: nil), at: monday)
        return book
    }

    @Test func keptForTheNextShopItIsOutOfTheWayToday() {
        var book = Self.book()
        let fennel = book.list.items[0].id
        book.list.keepForNextShop(fennel, missedAt: .tesco, at: Self.monday)
        #expect(book.list.toFindByAisle(at: Self.monday, calendar: Self.calendar).flatMap(\.items).map(\.name) == ["Bread"])
        #expect(book.list.forNextShop(at: Self.monday, calendar: Self.calendar).map(\.name) == ["Fennel"])
        #expect(book.list.items[0].missedNote(at: Self.monday, calendar: Self.calendar) == "Tesco didn't have it, so it's for the next shop.")
        // The day after, it is back with the rest, and says when it was missed.
        let tuesday = Self.monday.addingTimeInterval(24 * 60 * 60)
        #expect(book.list.forNextShop(at: tuesday, calendar: Self.calendar).isEmpty)
        #expect(book.list.items[0].missedNote(at: tuesday, calendar: Self.calendar) == "Tesco didn't have it on 4 Jan.")
    }

    @Test func clearingWhatWasBoughtBringsItBack() {
        var book = Self.book()
        let fennel = book.list.items[0].id
        book.list.keepForNextShop(fennel, missedAt: .tesco, at: Self.monday)
        book.list.tick(book.list.items[1].id)
        book.list.finishShop()
        #expect(book.list.items.map(\.name) == ["Fennel"])
        #expect(book.list.items[0].missed == nil)
    }

    @Test func movedToAnotherShopItIsThereThisTimeOnly() {
        var book = Self.book()
        let fennel = book.list.items[0].id
        let rules = book.shops
        book.list.buy(fennel, at: .asda, missedAt: .tesco, at: Self.monday)
        #expect(book.shops == rules, "No rule is changed")
        #expect(book.shops.placement(for: book.list.items[0]).shop == .asda)
        #expect(book.shops.placement(for: book.list.items[1]).shop == .tesco)
        #expect(book.list.items[0].missedNote(at: Self.monday, calendar: Self.calendar) == "Tesco didn't have it, so it's at Asda this time.")
        #expect(book.list.forNextShop(at: Self.monday, calendar: Self.calendar).isEmpty)
        // A shop the family stopped using gives the item back to the rules.
        book.shops.shops = [.tesco]
        #expect(book.shops.placement(for: book.list.items[0]).shop == .tesco)
        book.list.forgetMissed(fennel)
        #expect(book.list.items[0].buyAt == nil && book.list.items[0].missed == nil)
    }

    @Test func aTickedItemWasFoundAfterAll() {
        var book = Self.book()
        let fennel = book.list.items[0].id
        book.list.keepForNextShop(fennel, missedAt: nil, at: Self.monday)
        #expect(book.list.items[0].missedNote(at: Self.monday, calendar: Self.calendar) == "It wasn't in the shop, so it's for the next shop.")
        book.list.tick(fennel)
        #expect(book.list.items[0].missed == nil)
        book.list.keepForNextShop(fennel, missedAt: .tesco, at: Self.monday)
        #expect(book.list.items[0].missed == nil, "What was bought can't be missing")
    }

    @Test func anOlderListOpensAndANewOneComesBack() throws {
        var book = Self.book()
        let fennel = book.list.items[0].id
        let older = try JSONEncoder().encode(book)
        #expect(!String(decoding: older, as: UTF8.self).contains("missed"))
        #expect(try JSONDecoder().decode(MealBook.self, from: older) == book)
        book.list.buy(fennel, at: .asda, missedAt: .tesco, at: Self.monday)
        #expect(try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book)) == book)
    }
}

@Suite("One dish's portions")
struct DishPortionTests {
    private let sam = FamilyProfile(name: "Sam"), percy = FamilyProfile(name: "Percy", stage: .child)
    private let pie = Recipe(title: "Fish pie", serves: 4, ingredients: ["400 g salmon", "800 g potatoes", "parsley"]
        .compactMap(IngredientParser.ingredient(from:)))

    @Test func aBiggerPlateOfOneDishBuysMore() throws {
        var book = MealBook()
        try book.save(pie)
        var dish = Dish(recipeID: pie.id, title: pie.title, eaters: [sam.id, percy.id])
        book.plan.set([dish], on: "2027-01-04", at: .dinner)
        func salmon() -> String? { book.proposal(for: ["2027-01-04"], people: [sam, percy]).needs.toBuy.first { $0.key == "salmon" }?.amount.text }
        #expect(salmon() == "150 g")
        dish.portions[sam.id] = PortionChoice.two.rawValue
        book.plan.set([dish], on: "2027-01-04", at: .dinner)
        #expect(salmon() == "250 g")
        #expect(PortionChoice.usual(0.5) == "Usual, half a portion")
    }
}
