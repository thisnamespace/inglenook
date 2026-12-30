import Foundation
import Testing
@testable import InglenookCore

/// "What shall we eat?": favourites, what is offered and why, the words, and the shopping. Names, dates and dishes are
/// invented.
@Suite("What shall we eat?")
struct WhatToEatTests {
    static let calendar = PantryTests.calendar
    /// Monday 11 January 2027, 09:00.
    static let today = PantryTests.monday, now = PantryTests.at(today)
    static let sam = FamilyProfile(name: "Sam"), ella = FamilyProfile(name: "Ella", allergies: [ProfileTag(text: "nuts")])

    static func recipe(_ title: String, _ minutes: Int? = nil, _ lines: String...) -> Recipe {
        Recipe(title: title, serves: 4, ingredients: lines.compactMap(IngredientParser.ingredient(from:)), minutes: minutes)
    }
    static let pie = recipe("Leek pie", 50, "3 leeks", "1 sheet pastry"), pasta = recipe("Tomato pasta", 20, "400 g pasta", "2 tins tomatoes")
    static let chilli = recipe("Bean chilli", 40, "2 tins beans", "1 onion"), satay = recipe("Satay noodles", 15, "300 g noodles", "3 tbsp peanut butter")

    static func had(_ recipe: Recipe, _ day: String, _ book: inout MealBook) {
        book.plan.add(Dish(recipeID: recipe.id, title: recipe.title, eaters: [sam.id]), on: day, at: .dinner)
    }

    static func choices(_ book: MealBook, _ people: [FamilyProfile] = [sam], room: EveningRoom? = nil, end: EveningEnd? = nil,
                        guests: VisitorBook = .empty, passed: Set<String> = []) -> [DinnerIdea] {
        DinnerPlanner.choices(for: today, in: book, people: people, room: room, end: end, guests: guests, passed: passed, now: now, calendar: calendar)
    }

    // MARK: Favourites

    @Test func aFavouriteMayBeOnlyANameAndTakesItsRecipeLater() throws {
        var book = MealBook()
        let first = book.addFavourite("  leek   pie ", at: Self.now), again = book.addFavourite("LEEK PIE", at: Self.now)
        #expect(first?.title == "leek pie" && first?.recipeID == nil && again == nil)
        let saved = try book.save(Self.pie)
        #expect(book.favourites.count == 1 && book.favourites.first?.recipeID == saved.id)
        #expect(book.isFavourite(saved.id))
        // Deleting the recipe leaves the name.
        book.deleteRecipe(saved.id)
        #expect(book.favourites.count == 1 && book.favourites.first?.recipeID == nil)
        book.setFavourite(saved.id, true)
        #expect(book.favourites.count == 1)
    }

    @Test func markingARecipeAsAFavouriteAndBack() {
        var book = MealBook(recipes: [Self.pie, Self.pasta])
        book.setFavourite(Self.pie.id, true, at: Self.now)
        book.setFavourite(Self.pie.id, true, at: Self.now)
        #expect(book.favourites.map(\.title) == ["Leek pie"])
        book.setFavourite(Self.pie.id, false)
        #expect(book.favourites.isEmpty && book.recipes.count == 2)
    }

    @Test func theOneNotHadForLongestComesFirst() {
        var book = MealBook(recipes: [Self.pie, Self.pasta, Self.chilli])
        for recipe in [Self.pie, Self.pasta, Self.chilli] { book.setFavourite(recipe.id, true, at: Self.now) }
        book.addFavourite("Stew", at: Self.now)
        Self.had(Self.pasta, "2027-01-08", &book)
        Self.had(Self.pie, "2026-12-04", &book)
        // By its name alone, as a note on the plan.
        book.plan.add(Dish(title: "stew", eaters: []), on: "2026-12-20", at: .dinner)
        let rows = book.favouriteRows(now: Self.now, calendar: Self.calendar)
        #expect(rows.map(\.favourite.title) == ["Leek pie", "Stew", "Tomato pasta", "Bean chilli"])
        #expect(rows.map(\.line) == ["Not had since 4 December", "Not had since 20 December", "Had on 8 January", "Not on the plan yet"])
        // What is still to come isn't "had".
        Self.had(Self.chilli, "2027-01-13", &book)
        #expect(book.favouriteRows(now: Self.now, calendar: Self.calendar).last?.lastHad == nil)
    }

    @Test func anOlderVaultHasNoFavouritesAndANewOneKeepsThem() throws {
        #expect(try JSONDecoder().decode(MealBook.self, from: Data("{}".utf8)).favourites.isEmpty)
        var book = MealBook()
        book.addFavourite("Fish fingers", note: "with peas", at: Date(timeIntervalSince1970: 1_800_000_000))
        #expect(try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book)) == book)
        // One that can't be read doesn't lose the rest.
        let odd = try JSONDecoder().decode(MealBook.self, from: Data(#"{"favourites":[{"title":"Stew"},{"nonsense":1}]}"#.utf8))
        #expect(odd.favourites.map(\.title) == ["Stew"])
        // A source from a newer build reads as the family's own.
        let recipe = try JSONDecoder().decode(Recipe.self, from: Data(#"{"title":"Stew","source":"somewhere"}"#.utf8))
        #expect(recipe.source == .you)
    }

    // MARK: What is offered

    @Test func threeAtMostWithAReasonEachAndNoneOfTheLastWeek() {
        var book = MealBook(recipes: [Self.pie, Self.pasta, Self.chilli, Self.satay])
        book.setFavourite(Self.pie.id, true, at: Self.now)
        Self.had(Self.pie, "2026-12-04", &book)
        Self.had(Self.chilli, "2027-01-08", &book)
        book.addFavourite("Stew", at: Self.now)
        let found = Self.choices(book)
        #expect(found.count == 3 && !book.pantry.isOn)
        #expect(found.first?.dish.title == "Leek pie" && found.first?.reason == "Not had since 4 December")
        #expect(!found.contains { $0.dish.title == "Bean chilli" })
        #expect(found.allSatisfy { !($0.reason ?? "").isEmpty })
        // Something else.
        let more = Self.choices(book, passed: Set(found.map(\.pick)))
        #expect(more.count == 1 && !found.map(\.pick).contains(more[0].pick))
    }

    @Test func aBusyEveningSaysWhyItIsQuick() {
        let book = MealBook(recipes: [Self.pie, Self.pasta])
        let end = EveningEnd(title: "Swimming", end: PantryTests.at(Self.today, 18))
        #expect(Self.choices(book, room: .busy, end: end).first?.reason == "Quick: Swimming ends at 18:00")
        #expect(Self.choices(book, room: .busy).first?.reason == "Quick, for a busy evening")
        #expect(Self.choices(book, room: .busy).first?.dish.title == "Tomato pasta")
    }

    @Test func whatNeedsUsingIsSaidEvenOfANameAlone() {
        var book = MealBook()
        book.useWhatWeHave(now: Self.now, calendar: Self.calendar)
        book.addFavourite("Leek soup", at: Self.now)
        book.addFavourite("Omelettes", at: Self.now)
        PantryTests.say("2 leeks that need using up", on: Self.today, &book)
        #expect(Self.choices(book).first?.dish.title == "Leek soup")
        #expect(Self.choices(book).first?.reason == "Uses the leeks")
    }

    @Test func allergiesComeFirst() {
        var book = MealBook(recipes: [Self.satay, Self.pasta])
        for name in ["Peanut stew", "Shepherd's pie"] { book.addFavourite(name, at: Self.now) }
        book.setFavourite(Self.satay.id, true, at: Self.now)
        let both = Self.choices(book, [Self.sam, Self.ella])
        // Never what has the allergen in it or in its name. What can't be checked comes last and says so.
        #expect(both.map(\.dish.title) == ["Tomato pasta", "Shepherd's pie"])
        #expect(both.map(\.isUnchecked) == [false, true])
        #expect(Self.choices(book).count == 3 && Self.choices(book).allSatisfy { !$0.isUnchecked })
        // The week is picked for them, so nothing unchecked is in it.
        let week = DinnerPlanner.ideas(for: [Self.today, PantryTests.tuesday, PantryTests.wednesday], in: book, people: [Self.sam, Self.ella], now: Self.now,
                                       calendar: Self.calendar)
        #expect(week.map(\.dish.title) == ["Tomato pasta"])
    }

    @Test func aNameIsCheckedAgainstADietAndAnAllergyOutsideThe14() {
        var book = MealBook()
        for name in ["Sausages and mash", "Kiwi salad", "Bean chilli"] { book.addFavourite(name, at: Self.now) }
        let robin = FamilyProfile(name: "Robin", allergies: [ProfileTag(text: "Kiwi allergy")], food: [ProfileTag(text: "Vegetarian")])
        #expect(Self.choices(book, [robin]).map(\.dish.title) == ["Bean chilli"])
        #expect(Self.choices(book, [robin]).first?.isUnchecked == true)
    }

    @Test func aGuestsAllergyCountsToo() throws {
        var guests = VisitorBook()
        let ottilie = try guests.add(named: "Ottilie", now: Self.now)
        try guests.addTag("nuts", to: .allergies, for: ottilie.id)
        _ = try guests.coming(ottilie.id, on: Self.today, now: Self.now, calendar: Self.calendar)
        let book = MealBook(recipes: [Self.satay, Self.pasta])
        #expect(Self.choices(book).count == 2)
        #expect(Self.choices(book, guests: guests).map(\.dish.title) == ["Tomato pasta"])
    }

    @Test func leftoversAreOnlyPlannedWithUseWhatWeHaveOn() {
        var book = MealBook(recipes: [PantryTests.roast, PantryTests.curry])
        Self.had(PantryTests.roast, PantryTests.sunday, &book)
        #expect(Self.choices(book).allSatisfy { $0.dish.madeFrom == nil && $0.dish.leftoverOf == nil })
    }

    @Test func theLastThingOnIsNamedOnlyWhereItsEndSaysSomething() {
        func event(_ title: String, _ from: Int, _ until: Int, allDay: Bool = false) -> FamilyEvent {
            FamilyEvent(id: title, title: title, start: PantryTests.at(Self.today, from), end: PantryTests.at(Self.today, until), isAllDay: allDay,
                        calendarID: "c", calendarTitle: "Home")
        }
        func end(_ events: [FamilyEvent]) -> String? { EveningRules.ends(days: [Self.today], events: events, calendar: Self.calendar)[Self.today]?.title }
        #expect(end([event("Swimming", 16, 18), event("Chess club", 16, 17)]) == "Swimming")
        #expect(end([event("Concert", 19, 22), event("Holiday", 0, 23, allDay: true), event("Lunch", 12, 13)]) == nil)
        #expect(end([event("A very long name for a thing that is on", 16, 18)]) == nil)
    }

    // MARK: Asked

    static func read(_ text: String, after: Bool = false) -> EatQuestion? { EatQuestion.read(text, afterOffer: after, now: now, calendar: calendar) }

    @Test func theQuestionIsReadWhenAllOfItIsUnderstood() {
        for text in ["What shall we eat?", "what should we eat tonight", "What shall we have for tea?", "What can I cook for dinner tonight?",
                     "I don\u{2019}t know what to cook", "Any ideas for tea?"] {
            guard case .choose(_)? = Self.read(text) else {
                Issue.record("\(text)")
                continue
            }
        }
        #expect(Self.read("What shall we eat on Friday?") == .choose(on: MealDay.date(PantryTests.friday, calendar: Self.calendar)))
        #expect(Self.read("Pick something for tea") == .pickOne(on: nil))
        #expect(Self.read("Pick the week") == .pickWeek && Self.read("Plan this week's dinners") == .pickWeek)
        #expect(Self.read("Just pick one", after: true) == .pickOne(on: nil) && Self.read("something else", after: true) == .somethingElse)
    }

    @Test func anythingMoreIsLeftToTheBrain() {
        for text in ["What shall we eat with Gran's leeks?", "What shall we have?", "What shall we have for lunch?", "Any ideas?", "Pick a film", "Just pick one",
                     "Something else", "You choose", "What shall we have for Sam's birthday?", "What are we having for tea?", "Pick Ella up on Friday"] {
            #expect(Self.read(text) == nil, "\(text)")
        }
    }

    @Test func oneIsSaidWithItsReasonAndTheOthersByName() {
        var book = MealBook(recipes: [Self.pie, Self.pasta, Self.chilli])
        book.setFavourite(Self.pie.id, true, at: Self.now)
        Self.had(Self.pie, "2026-12-04", &book)
        let words = EatWords.offer(Self.choices(book), now: Self.now, calendar: Self.calendar)
        #expect(words.hasPrefix("Tonight, how about Leek pie? Not had since 4 December. Or ") && words.contains(", or "))
        let first = Self.choices(book)[0]
        #expect(EatWords.chosen([first], now: Self.now, calendar: Self.calendar) == "Leek pie is on the plan for tonight.")
        var friday = first
        friday.day = PantryTests.friday
        #expect(EatWords.chosen([friday], now: Self.now, calendar: Self.calendar) == "Leek pie is on the plan for Friday.")
        #expect(EatWords.week([first]) == "Monday, Leek pie. Shall I put it on the plan?")
        #expect(EatWords.askToShop(0) == nil && EatWords.askToShop(1) == "Shall I add 1 thing to the shopping list?")
        #expect(EatWords.asksToUndo("Undo that, please") && !EatWords.asksToUndo("undo the lights"))
    }

    @Test func yesIsTheFirstAndAnotherIsHadByName() {
        let offer = SpokenOffer(.planDinner, choices: [.init(id: "a", name: "Leek pie"), .init(id: "b", name: "Tomato pasta"), .init(id: "c", name: "Bean chilli")])
        func answer(_ text: String) -> OfferAnswer? { OfferAnswer.read(text, to: offer, isOwnWords: true) }
        #expect(answer("Yes") == .yes(["a"]) && answer("yes please") == .yes(["a"]) && answer("put it on the plan") == .yes(["a"]))
        #expect(answer("the pasta") == .yes(["b"]) && answer("Let's have the chilli") == .yes(["c"]) && answer("the third one") == .yes(["c"]))
        #expect(answer("no") == .no && answer("something else") == nil && answer("just pick one") == nil && answer("what's on tomorrow?") == nil)
        #expect(OfferAnswer.read("add them", to: SpokenOffer(.shopForDinner), isOwnWords: true) == .yes([]))
    }

    // MARK: On the plan and the list

    @Test func choosingAndShoppingAreTakenBackTogether() {
        var book = MealBook(recipes: [Self.pie, Self.pasta, Self.chilli])
        book.list.add("Milk", reason: .added(by: nil), at: Self.now)
        // Wednesday's onion is on the list already, and tonight needs one too.
        Self.had(Self.chilli, PantryTests.wednesday, &book)
        book.list.apply(book.proposal(for: [PantryTests.wednesday], people: [], now: Self.now, calendar: Self.calendar).diff, at: Self.now)
        let soup = Self.recipe("Onion soup", 40, "4 onions", "1 l stock")
        _ = try? book.save(soup)
        let before = book
        let idea = DinnerIdea(day: Self.today, dish: Dish(recipeID: soup.id, title: soup.title, eaters: []), pick: "x")
        var chosen = book.choose([idea])
        #expect(chosen.dinners.map(\.title) == ["Onion soup"] && chosen.days == [Self.today])
        let days = book.shoppingDays(with: chosen.days, today: Self.today)
        #expect(days == [Self.today, PantryTests.wednesday])
        let diff = book.toAdd(for: days, people: [], now: Self.now, calendar: Self.calendar).diff
        #expect(diff.add.map(\.key) == ["stock"] && diff.change.map(\.key) == ["onion"] && diff.remove.isEmpty)
        book.shop(diff, for: &chosen, at: Self.now)
        // Both meals' onions, never only tonight's.
        #expect(book.list.items.first { $0.key == "onion" }?.amount.counts[""] == 4.25)
        #expect(chosen.hasShopped)
        book.takeBack(chosen)
        #expect(book.plan == before.plan && book.list == before.list)
    }

    @Test func undoLeavesWhatWasBoughtSince() {
        var book = MealBook(recipes: [Self.pasta])
        var chosen = book.choose([DinnerIdea(day: Self.today, dish: Dish(recipeID: Self.pasta.id, title: "Tomato pasta", eaters: []), pick: "x")])
        let diff = book.toAdd(for: chosen.days, people: [], now: Self.now, calendar: Self.calendar).diff
        book.shop(diff, for: &chosen, at: Self.now)
        if let bought = book.list.items.first(where: { $0.key == "pasta" }) { book.list.tick(bought.id) }
        book.takeBack(chosen)
        #expect(book.list.items.map(\.key) == ["pasta"] && book.plan.meals.isEmpty)
    }

    @Test func aNameIsAskedForItsShoppingOnce() throws {
        var book = MealBook()
        book.addFavourite("Stew", at: Self.now)
        let robin = FamilyProfile(name: "Robin", stage: .child), people = [Self.sam, Self.ella, robin]
        let idea = try #require(DinnerPlanner.choices(for: Self.today, in: book, people: [Self.sam, robin], now: Self.now, calendar: Self.calendar).first)
        var chosen = book.choose([idea])
        let bare = try #require(book.needsShoppingTyped(chosen))
        #expect(book.namesOnly(on: [Self.today]).map(\.title) == ["Stew"])
        #expect(throws: RecipeError.noIngredients) {
            var trying = book, other = chosen
            try trying.setShopping(" , ", for: bare, chosen: &other, people: people)
        }
        try book.setShopping("500 g beef, 3 carrots\npotatoes", for: bare, chosen: &chosen, people: people, now: Self.now)
        #expect(book.needsShoppingTyped(chosen) == nil && book.favourites.first?.recipeID != nil && book.recipes.map(\.title) == ["Stew"])
        // One and a half portions, from a recipe for one: nobody goes short.
        let diff = book.toAdd(for: chosen.days, people: people, now: Self.now, calendar: Self.calendar).diff
        #expect(diff.add.first { $0.key == "beef" }?.amount.grams == 750)
        book.takeBack(chosen)
        #expect(book.recipes.isEmpty && book.plan.meals.isEmpty && book.favourites.map(\.recipeID) == [nil])
    }

    @Test func aTakeawayIsNotAskedAbout() {
        var book = MealBook()
        book.plan.add(Dish(title: "Takeaway", eaters: []), on: Self.today, at: .dinner)
        #expect(book.namesOnly(on: [Self.today]).isEmpty)
    }

    @Test func theNextEveningToChooseFor() {
        var book = MealBook(recipes: [Self.pasta])
        #expect(book.nextDinnerToPlan(now: Self.now, calendar: Self.calendar) == Self.today)
        #expect(book.nextDinnerToPlan(now: PantryTests.at(Self.today, 22), calendar: Self.calendar) == PantryTests.tuesday)
        Self.had(Self.pasta, Self.today, &book)
        #expect(book.nextDinnerToPlan(now: Self.now, calendar: Self.calendar) == PantryTests.tuesday)
        #expect(!MealBook().hasDinners && book.hasDinners)
    }

    /// One step from the week to a list for one shop, with what is in taken off and the family's own rules kept.
    @Test func theWeeksShoppingIsPutTogetherForOneShop() {
        var book = MealBook(recipes: [Self.pie, Self.chilli])
        book.useWhatWeHave(now: Self.now, calendar: Self.calendar)
        PantryTests.say("3 leeks", on: Self.today, &book)
        book.plan.add(Dish(recipeID: Self.pie.id, title: "Leek pie", eaters: []), on: Self.today, at: .dinner)
        book.plan.add(Dish(recipeID: Self.chilli.id, title: "Bean chilli", eaters: []), on: PantryTests.tuesday, at: .dinner)
        book.shops = ShopRules(shops: [.tesco, .asda], rules: [.item("Onion", at: .asda), .everythingElse(at: .tesco)])
        book.list.add("Loo roll", reason: .added(by: nil), at: Self.now)
        #expect(book.usualShop == .tesco)
        let found = book.toAdd(for: [Self.today, PantryTests.tuesday], people: [], now: Self.now, calendar: Self.calendar)
        #expect(!found.diff.add.contains { $0.key == "leek" } && found.needs.haveIn.contains { $0.name.lowercased().hasPrefix("leek") })
        book.putTogether(found.diff, for: .waitrose, now: Self.now)
        let lists = book.shops.shopLists(for: book.list, at: Self.now)
        let waitrose = lists.first { $0.shop == .waitrose }?.items.map(\.key) ?? []
        #expect(waitrose.contains("bean") && waitrose.contains("loo roll") && !waitrose.contains("onion"))
        #expect(lists.first { $0.shop == .asda }?.items.map(\.key) == ["onion"])
    }
}
