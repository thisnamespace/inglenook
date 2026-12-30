import Foundation
import Testing
@testable import InglenookCore

/// Recipes read from photos of a cookery book's pages, as lines of words with where each one is. Every recipe here was
/// made up for these tests: none is from a book.
@Suite("Recipes from a cookery book's pages")
struct RecipePageTests {
    static func line(_ text: String, x: Double, y: Double, width: Double? = nil, height: Double = 20, isSure: Bool = true) -> PrintedLine {
        PrintedLine(text, box: PageBox(x: x, y: y, width: width ?? Double(text.count) * 9, height: height), isSure: isSure)
    }
    /// Lines down a column, 28 apart. An empty one leaves a gap.
    static func column(_ lines: [String], x: Double, y: Double) -> [PrintedLine] {
        lines.enumerated().filter { !$0.element.isEmpty }.map { line($0.element, x: x, y: y + Double($0.offset) * 28) }
    }

    static func page(_ parts: [PrintedLine]...) -> [PrintedLine] { parts.flatMap { $0 } }

    /// A title across the top, the ingredients on the left and the method on the right.
    static let pie = page(
        [line("LEEK AND BUTTER BEAN PIE", x: 60, y: 60, width: 600, height: 50), line("A pie for a wet Tuesday, and good cold.", x: 60, y: 130),
         line("Serves 4 | Prep 15 mins | Cook 40 mins", x: 60, y: 165)],
        column(["Ingredients", "2 tbsp olive oil", "3 leeks, sliced", "400 g tin butter beans,", "drained and rinsed", "150 ml double cream",
                  "salt and pepper", "For the topping", "1 sheet puff pastry"], x: 60, y: 230),
        column(["Method", "1 Heat the oven to 200C. Warm the oil", "in a wide pan and cook the leeks", "for 10 minutes until they are soft.",
                  "2 Stir in the beans and cream, then sea-", "son and pour into a dish.", "3 Lay the pastry on top and bake for", "30 minutes."], x: 420, y: 230),
        [line("84", x: 400, y: 900, height: 18)])

    static let stew = page([line("Slow tomato stew", x: 60, y: 60, width: 500, height: 48), line("Serves 6", x: 60, y: 130)],
                           column(["1 kg tomatoes", "2 onions", "3 cloves garlic", "1 tbsp paprika"], x: 60, y: 200), [line("12", x: 30, y: 900, height: 18)])
    static let stewOver = page(
        [line("SUNDAY POTS", x: 60, y: 40, height: 16)],
        column(["Chop the onions and cook them gently in oil", "for ten minutes, then add the garlic.", "", "Tip in the tomatoes and paprika. Simmer",
                  "for two hours.", "", "Serve with bread."], x: 60, y: 120),
        [line("13", x: 800, y: 900, height: 18)])
    static let rice = page([line("Lemon rice", x: 60, y: 60, width: 400, height: 44), line("Serves 2", x: 60, y: 130)],
                           column(["Ingredients", "3OO g rice", "2 lemons"], x: 60, y: 200),
                           column(["Method", "1 Boil the rice until tender.", "2 Stir in the lemon."], x: 420, y: 200))

    // MARK: One page

    @Test func twoColumnsAreReadInTheirOrder() {
        let found = RecipePageReader.read([Self.pie])
        #expect(found.title == "Leek and butter bean pie" && found.isTitleClear)
        #expect(found.serves == 4 && found.minutes == 55 && found.page == 84)
        #expect(found.ingredients.map(\.text) == ["2 tbsp olive oil", "3 leeks, sliced", "400 g tin butter beans, drained and rinsed", "150 ml double cream",
                                                 "salt and pepper", "1 sheet puff pastry"])
        #expect(found.steps.map(\.text) == [
            "Heat the oven to 200C. Warm the oil in a wide pan and cook the leeks for 10 minutes until they are soft.",
            "Stir in the beans and cream, then season and pour into a dish.", "Lay the pastry on top and bake for 30 minutes."
        ])
        #expect(!(found.ingredients + found.steps).contains { $0.isUnsure } && !found.hasTwoLists)
    }

    @Test func amountsInAColumnOfTheirOwnGoWithTheirFood() {
        let page = Self.page(
            [Self.line("Peanut noodles", x: 60, y: 60, width: 400, height: 44), Self.line("SERVES", x: 60, y: 130, height: 18), Self.line("2", x: 140, y: 130, height: 18)],
            Self.column(["200 g", "2 tbsp", "1"], x: 60, y: 200), Self.column(["rice noodles", "peanut butter", "lime, juiced"], x: 150, y: 200),
            Self.column(["Soak the noodles in hot water until soft.", "Whisk the peanut butter with the lime and a", "splash of water. Toss everything together."], x: 60, y: 320))
        let found = RecipePageReader.read([page])
        #expect(found.serves == 2 && found.page == nil)
        #expect(found.ingredients.map(\.text) == ["200 g rice noodles", "2 tbsp peanut butter", "1 lime, juiced"])
        #expect(found.steps.count == 1 && found.steps.first?.text.hasSuffix("Toss everything together.") == true)
    }

    @Test func theTimeIsTheTotalOrTheTwoAddedUp() {
        #expect(RecipePageReader.minutes(["Prep time: 10 minutes", "Cooking time: 1 hour 20 minutes"]) == 90)
        #expect(RecipePageReader.minutes(["Ready in 30 mins"]) == 30 && RecipePageReader.minutes(["Prep 10 mins, cook 20 mins, total 30 mins"]) == 30)
        #expect(RecipePageReader.minutes(["Takes 1\u{00BD} hours"]) == 90 && RecipePageReader.minutes(["Takes half an hour"]) == 30)
        #expect(RecipePageReader.minutes(["Prep 10 mins", "Chilling 4 hours"]) == 10 && RecipePageReader.minutes(["Serves 4"]) == nil)
        #expect(RecipePageReader.serves("Serves 4 to 6") == 4 && RecipePageReader.serves("Feeds four") == 4 && RecipePageReader.serves("6 servings") == 6)
        #expect(RecipePageReader.serves("A pie for four winds") == nil)
    }

    @Test func aLineHardToReadIsMarkedAndNeverPutRightQuietly() {
        let found = RecipePageReader.read([Self.rice])
        #expect(found.ingredients.map(\.text) == ["3OO g rice", "2 lemons"] && found.ingredients.map(\.isUnsure) == [true, false])
        var blurred = Self.pie
        blurred[4] = Self.line("2 tbsp olive oil", x: 60, y: 258, isSure: false)
        #expect(RecipePageReader.read([blurred]).ingredients.first?.isUnsure == true)
        #expect(RecipePageReader.read([blurred]).ingredients.filter(\.isUnsure).count == 1)
    }

    // MARK: Several

    static func pages(_ all: [[PrintedLine]]) -> RecipePages {
        var pages = RecipePages()
        for page in all { pages.add(page) }
        return pages
    }

    @Test func aRecipeOverTwoPagesIsJoinedAndCanBeSplit() throws {
        var pages = Self.pages([Self.pie, Self.stew, Self.stewOver])
        let read = pages.recipes(beside: MealBook())
        #expect(read.map(\.title) == ["Leek and butter bean pie", "Slow tomato stew"] && read.map(\.photos) == [[1], [2, 3]])
        let stew = try #require(read.last)
        #expect(stew.steps.map(\.text) == ["Chop the onions and cook them gently in oil for ten minutes, then add the garlic.",
                                           "Tip in the tomatoes and paprika. Simmer for two hours.", "Serve with bread."])
        #expect(read.allSatisfy { $0.looksRight } && stew.page == 12 && stew.serves == 6)
        pages.split(stew.id)
        let apart = pages.recipes(beside: MealBook())
        #expect(apart.map(\.photos) == [[1], [2], [3]] && apart[1].doubts == ["No steps were found."] && !apart[2].looksRight)
        #expect(pages.canJoin(apart[2].id) && !pages.canJoin(apart[0].id))
        pages.join(apart[2].id)
        #expect(pages.recipes(beside: MealBook()) == read)
    }

    @Test func doubtsAreSaidPlainly() {
        var saved = MealBook()
        _ = try? saved.save(Recipe(title: "Leek and butter bean pie", ingredients: [Ingredient(name: "leek")]))
        let read = Self.pages([Self.pie, Self.rice]).recipes(beside: saved)
        #expect(read.map(\.doubts) == [["You have a recipe with this name already."], ["1 line was hard to read."]])
        #expect(read.last?.unsureLines == ["3OO g rice"])
    }

    @Test func aPageThatCannotBeReadSaysSo() {
        let garden = Self.column(["Notes on the garden, and a list of", "what was planted in the spring,", "with dates and the weather that week"], x: 60, y: 120)
        let pages = Self.pages([Self.pie, [], garden])
        #expect(pages.recipes(beside: MealBook()).count == 1)
        #expect(pages.problems == ["Page 2 of 3 couldn't be read. Try it again flat, closer and in better light.", "Page 3 of 3 doesn't look like a recipe."])
        #expect(Self.pages([[]]).problems.first?.hasPrefix("That page couldn't be read.") == true)
    }

    @Test func tenAtMostAndEachIsSavedOnce() throws {
        var pages = Self.pages(Array(repeating: Self.pie, count: 12))
        #expect(pages.count == 10 && pages.room == 0)
        pages = Self.pages([Self.pie, Self.stew, Self.stewOver])
        var book = MealBook()
        let read = pages.recipes(beside: book)
        let done = book.save(read, from: "Sunday Pots", now: WhatToEatTests.now)
        #expect(done.count == 2 && book.recipes.map(\.source) == [.book, .book])
        #expect(book.recipes.map(\.sourceNote) == ["Sunday Pots, page 84", "Sunday Pots, page 12"] && book.recipes.first?.cameFrom == "From Sunday Pots, page 84")
        #expect(book.recipes.first?.serves == 4 && book.recipes.first?.minutes == 55 && book.recipes.first?.ingredients.count == 6)
        #expect(book.cookeryBooks == ["Sunday Pots"])
        for one in done { pages.finish(one.read) }
        #expect(pages.recipes(beside: book).isEmpty && pages.problems.isEmpty)
        pages.reopen(done.map(\.read))
        #expect(pages.recipes(beside: MealBook()).count == 2)
        #expect(ReadRecipe.source(book: " ", page: 84) == "Page 84" && ReadRecipe.source(book: "", page: nil) == nil)
    }

    // MARK: Where it stays

    /// A saved recipe's method is never in what a brain is told, whatever Meals is set to.
    @Test func noBrainIsToldTheMethodOrTheBook() {
        var book = MealBook()
        _ = book.save(Self.pages([Self.pie]).recipes(beside: book), from: "Sunday Pots", now: WhatToEatTests.now)
        book.addFavourite("Stew")
        for level in [CloudVisibility.summary, .full] {
            let told = MealBrief.items(book, profiles: ProfileBook(), level: level, now: WhatToEatTests.now, calendar: WhatToEatTests.calendar)
                .map { $0.title + ($0.detail ?? "") }.joined(separator: "\n")
            #expect(told.contains("Leek and butter bean pie") && !told.contains("Warm the oil") && !told.contains("Sunday Pots") && !told.contains("Stew"))
        }
    }

    /// Its words are the writer's, so what a brain proposes after them waits for a tap. The family's own don't make it wait.
    @Test func aBrainIsToldThatACookeryBooksWordsAreSomebodyElses() throws {
        var book = MealBook()
        _ = book.save(Self.pages([Self.pie]).recipes(beside: book), from: "Sunday Pots", now: WhatToEatTests.now)
        let pie = try #require(book.recipes.first)
        book.recipes.append(Recipe(title: "Beans on toast"))
        book.plan.add(Dish(recipeID: pie.id, title: pie.title, eaters: []), on: MealDay.stamp(WhatToEatTests.now, calendar: WhatToEatTests.calendar), at: .dinner)
        let items = MealBrief.items(book, profiles: ProfileBook(), level: .full, now: WhatToEatTests.now, calendar: WhatToEatTests.calendar)
        #expect(items.count == 3)
        for item in items { #expect(item.fromOthers == item.title.contains(pie.title), "\(item.title)") }
    }

    /// The pictures are read and let go: nothing here writes, keeps or sends one, and a lock clears the words.
    @Test func thePicturesAreNeverKeptOrSent() throws {
        for path in ["Shared/Capture/RecipePageText.swift", "Shared/Model/RecipePageSession.swift", "Shared/Views/RecipePageViews.swift"] {
            let source = try OutsideClearingSourceTests.source(path)
            for word in [".write(to", "FileManager", "temporaryDirectory", "UserDefaults", "Pasteboard", "Clipboard.", "PHPhotoLibrary", "PHAsset",
                         "UIImageWriteToSavedPhotosAlbum", "performChanges", "CollectionPictureStore", "print(", "Logger(", "keptPlace",
                         "GuardedHTTP", "BrainRequest", "PrivateCloud", "base64", "OnDeviceModel"] {
                #expect(!source.contains(word), "\(path) mentions \(word)")
            }
        }
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        for place in ["    func lock() {", "    func eraseEverything() {"] {
            let body = try #require(OutsideClearingSourceTests.body(of: place, in: model))
            #expect(body.contains("recipePages.clear()"), "\(place)")
        }
        let session = try OutsideClearingSourceTests.source("Shared/Model/RecipePageSession.swift")
        let clear = try #require(OutsideClearingSourceTests.body(of: "func clear()", in: session))
        for held in ["pages = RecipePages()", "recipes = []", "work?.cancel()", "turn += 1"] { #expect(clear.contains(held), "\(held)") }
        #expect(!session.contains("var photos") && !session.contains("CGImage"))
    }
}
