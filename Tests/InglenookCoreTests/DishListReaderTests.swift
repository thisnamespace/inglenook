import Foundation
import Testing
@testable import InglenookCore

/// A list of dinners pasted from a notes app. Every dish and name is invented.
@Suite("A pasted list of dinners")
struct DishListReaderTests {
    static func titles(_ text: String, in book: MealBook = MealBook()) -> [String] {
        DishListReader.read(text, in: book).filter(\.isTicked).map(\.title)
    }

    @Test func bulletsTicksNumbersAndBoxesComeOff() {
        #expect(Self.titles("- fish pie\n\u{2022} Chilli\n* Leek pasta\n\u{2713} Omelettes\n\u{2610} Dal\n- [x] Stew\n[ ] Ramen\n3. Tacos\n4) Pilaf\nCurry \u{2705}")
            == ["Fish pie", "Chilli", "Leek pasta", "Omelettes", "Dal", "Stew", "Ramen", "Tacos", "Pilaf", "Curry"])
        // A number that is part of the name stays.
        #expect(Self.titles("3 bean chilli") == ["3 bean chilli"])
    }

    @Test func daysComeOffOnlyWhereTheyAreDays() {
        #expect(Self.titles("Mon: pasta bake\nTuesday - tacos\nWeds \u{2013} stew\nSunday roast\nSun-dried tomato pasta") ==
            ["Pasta bake", "Tacos", "Stew", "Sunday roast", "Sun-dried tomato pasta"])
        #expect(DishListReader.read("Friday", in: MealBook()).map(\.kind) == [.heading])
    }

    @Test func headingsAreShownAndNotTicked() {
        let lines = DishListReader.read("FAMILY FAVOURITES\nQuick ones:\nOmelettes\n\nWeekend\nRoast", in: MealBook())
        #expect(lines.map(\.kind) == [.heading, .heading, .dish(hasRecipe: false), .heading, .dish(hasRecipe: false)])
        #expect(lines.filter(\.isTicked).map(\.title) == ["Omelettes", "Roast"] && lines[1].title == "Quick ones")
    }

    @Test func bracketsAreKeptBesideTheName() throws {
        let line = try #require(DishListReader.read("Curry (Sam makes this) with rice", in: MealBook()).first)
        #expect(line.title == "Curry with rice" && line.note == "Sam makes this")
        #expect(Self.titles("Pie (") == ["Pie ("])
    }

    @Test func whatIsThereAlreadyIsMarkedAndNotAddedTwice() {
        var book = MealBook(recipes: [WhatToEatTests.pie])
        book.addFavourite("Chilli")
        let lines = DishListReader.read("Chilli\nLeek pie\nStew\nstew", in: book)
        #expect(lines.map(\.kind) == [.known, .dish(hasRecipe: true), .dish(hasRecipe: false)])
        #expect(lines.map(\.status) == ["A favourite already", "Has a recipe", nil] && !lines[0].canBeTicked)
        let added = book.addFavourites(lines)
        #expect(added.count == 2 && book.favourites.map(\.title) == ["Chilli", "Leek pie", "Stew"])
        #expect(book.favourites[1].recipeID == WhatToEatTests.pie.id)
        book.removeFavourites(added)
        #expect(book.favourites.map(\.title) == ["Chilli"])
    }

    @Test func aSentenceALinkAndACodeAreNotDishes() {
        let lines = DishListReader.read("We should really try the new recipe that Gran sent us last week\nhttps://example.com/pie\nStew", in: MealBook())
        #expect(lines.map(\.kind) == [.unclear, .unclear, .dish(hasRecipe: false)] && lines.filter(\.isTicked).count == 1)
        #expect(!Self.titles("Stew\nYour verification code is 482913").contains { $0.contains("482913") })
        #expect(DishListReader.read("", in: MealBook()).isEmpty && DishListReader.read("---\n***", in: MealBook()).isEmpty)
    }

    @Test func oneLineWithCommasIsAList() {
        #expect(Self.titles("fish pie, chilli, pasta bake") == ["Fish pie", "Chilli", "Pasta bake"])
    }

    @Test func onlyAListOfDishesIsOffered() {
        #expect(DishListReader.looksLikeAList("Fish pie\nChilli\nPasta bake\nStew"))
        #expect(!DishListReader.looksLikeAList("Fish pie\nChilli"))
        #expect(!DishListReader.looksLikeAList("Dear all,\nThe trip is on Friday 15 January.\nCoaches leave at 8:45 from the front gate, so please be early.\nBring a packed lunch and a coat for the afternoon."))
    }
}
