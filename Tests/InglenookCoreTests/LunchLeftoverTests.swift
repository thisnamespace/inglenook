import Foundation
import Testing
@testable import InglenookCore

/// Leftovers as lunches, and whole fresh vegetables for children. Names, dates and recipes are invented.
@Suite("Leftovers for lunch")
struct LunchLeftoverTests {
    typealias P = PantryTests
    /// A child at home, so nobody has to be asked.
    static func home(_ people: [FamilyProfile], _ book: inout MealBook) {
        for person in people { book.pantry.setLunchPlace(.home, for: person.id) }
    }

    /// Monday's dinner, eaten, with some or enough left.
    static func book(_ recipe: Recipe = P.pie, left: AnyLeft = .enough, home people: [FamilyProfile] = [P.sam]) -> (book: MealBook, dinner: Dish) {
        var book = P.book([recipe])
        let dinner = P.dish(recipe)
        book.plan.add(dinner, on: P.monday, at: .dinner)
        book.answer(left, for: EatenDish(dish: dinner, day: P.monday, slot: .dinner), today: P.monday)
        home(people, &book)
        return (book, dinner)
    }

    static func lunches(_ book: MealBook, _ days: [String], people: [FamilyProfile] = [P.sam], now: Date? = nil) -> (ideas: [LunchIdea], ask: FamilyProfile?) {
        LunchPlanner.plan(for: days, in: book, people: people, now: now ?? P.at(P.monday, 20), calendar: P.calendar)
    }

    // MARK: The same rules as for dinner

    @Test func twoDaysInTheFridgeAndNoMore() {
        let (book, dinner) = Self.book()
        #expect(Self.lunches(book, [P.tuesday]).ideas.map(\.dish.leftoverOf) == [dinner.id])
        #expect(Self.lunches(book, [P.wednesday]).ideas.count == 1)
        #expect(Self.lunches(book, [P.thursday]).ideas.isEmpty && Self.lunches(book, [P.monday]).ideas.isEmpty)
        // One leftover does for one lunch.
        #expect(Self.lunches(book, [P.tuesday, P.wednesday]).ideas.map(\.day) == [P.tuesday])
        // Lunch has gone by at two in the afternoon.
        #expect(Self.lunches(book, [P.tuesday], now: P.at(P.tuesday, 14)).ideas.isEmpty)
    }

    @Test func riceIsForTheNextDayOnlyAndAlwaysHot() {
        var (book, _) = Self.book(P.curry)
        #expect(Self.lunches(book, [P.tuesday]).ideas.count == 1 && Self.lunches(book, [P.wednesday]).ideas.isEmpty)
        book.pantry.setLunchPlace(.keptCold, for: P.sam.id)
        #expect(Self.lunches(book, [P.tuesday]).ideas.isEmpty)
        book.pantry.setLunchPlace(.heated, for: P.sam.id)
        #expect(Self.lunches(book, [P.tuesday]).ideas.count == 1)
    }

    @Test func whatWasReheatedNeverMakesALunch() {
        var book = P.book([P.roast, P.curry])
        let roast = P.dish(P.roast)
        var curry = P.dish(P.curry)
        curry.madeFrom = roast.id
        book.plan.add(roast, on: P.sunday, at: .dinner)
        book.plan.add(curry, on: P.monday, at: .dinner)
        Self.home([P.sam], &book)
        #expect(Self.lunches(book, [P.monday, P.tuesday], now: P.at(P.sunday, 9)).ideas.isEmpty)
    }

    @Test func allergensGoWithItToLunch() {
        let korma = P.recipe("Korma", "600 g chicken breast", "100 g ground almonds")
        var (book, _) = Self.book(korma, home: [P.sam, P.ella])
        book.deleteRecipe(korma.id)
        #expect(Self.lunches(book, [P.tuesday], people: [P.sam, P.ella]).ideas.map(\.dish.eaters) == [[P.sam.id]])
        #expect(Self.lunches(book, [P.tuesday], people: [P.ella]).ideas.isEmpty)
    }

    @Test func aChildHasAWholePortionOrNone() throws {
        let people = [P.percy, P.sam]
        // Some isn't a meal for everyone, and can't be told to be a child's portion: it is one adult's.
        let (some, _) = Self.book(left: .some, home: people)
        let one = try #require(Self.lunches(some, [P.tuesday], people: people).ideas.first)
        #expect(one.dish.eaters == [P.sam.id] && one.notes.contains { $0.text.contains("enough for one") })
        #expect(Self.lunches(some, [P.tuesday], people: [P.percy]).ideas.isEmpty)
        let (enough, _) = Self.book(home: people)
        let all = try #require(Self.lunches(enough, [P.tuesday], people: people).ideas.first)
        #expect(all.dish.eaters == [P.percy.id, P.sam.id] && all.dish.portions.isEmpty)
    }

    @Test func lunchesDoNotCountTowardsTheDinnersAWeek() {
        var book = P.book([])
        for number in 1...4 {
            let dish = Dish(title: "Stew \(number)", eaters: [])
            book.answer(.enough, for: EatenDish(dish: dish, day: P.sunday, slot: .dinner), today: P.sunday)
            book.pantry.freeze(dish.id, today: P.sunday)
            // Two are lunches by hand, which used to use the week up.
            if number <= 2 { book.plan.add(Dish(title: dish.title, eaters: [], leftoverOf: dish.id), on: [P.monday, P.tuesday][number - 1], at: .lunch) }
        }
        #expect(P.ideas(book, [P.monday, P.tuesday, P.wednesday], people: []).count == 2)
    }

    // MARK: Where it is eaten

    @Test func eachPersonIsAskedOnceAndTheAnswerIsKept() throws {
        let people = [P.sam, P.ella]
        var (book, _) = Self.book(home: [])
        let first = Self.lunches(book, [P.tuesday], people: people)
        #expect(first.ideas.isEmpty && first.ask?.id == P.sam.id)
        book.pantry.setLunchPlace(.keptCold, for: P.sam.id)
        let second = Self.lunches(book, [P.tuesday], people: people)
        #expect(second.ideas.first?.dish.eaters == [P.sam.id] && second.ask?.id == P.ella.id)
        // Passed by, it isn't asked again and nothing is planned for them.
        book.pantry.skipLunchQuestion(for: P.ella.id)
        let third = Self.lunches(book, [P.tuesday], people: people)
        #expect(third.ask == nil && third.ideas.first?.dish.eaters == [P.sam.id])
        // Nobody is asked before there is anything to have.
        var nothing = P.book([])
        nothing.pantry.say(PantryItem(name: "Mince", seenOn: P.sunday))
        #expect(Self.lunches(nothing, [P.tuesday], people: people).ask == nil)
        // Kept, and it goes with the person, with Delete all of it, or by hand.
        let again = try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book))
        #expect(again == book && again.pantry.lunches.place(of: P.sam.id) == .keptCold)
        var gone = book
        gone.forget(person: P.sam.id)
        #expect(book.mentions(person: P.sam.id) && gone.pantry.lunches.place(of: P.sam.id) == nil)
        book.pantry.clear()
        #expect(!book.pantry.lunches.knowsSomething && book.pantry.lunches.isOn)
    }

    @Test func onlyWhatIsSafeThereIsOffered() {
        func offered(_ place: LunchPlace) -> LunchIdea? {
            var (book, _) = Self.book(home: [])
            book.pantry.setLunchPlace(place, for: P.sam.id)
            return Self.lunches(book, [P.tuesday]).ideas.first
        }
        #expect(offered(.neither) == nil && offered(.given) == nil)
        #expect(offered(.home)?.notes.contains { $0.text.contains("steaming hot") } == true)
        #expect(offered(.heated)?.notes.contains { $0.text.contains("cool bag") && $0.text.contains("steaming hot") } == true)
        #expect(offered(.keptCold)?.notes.contains { $0.text.contains("cool bag") && $0.text.contains("eat it cold") } == true)
        #expect(offered(.keptCold)?.notes.contains { $0.text.contains("within 2 hours") } == true)
        for place in [LunchPlace.home, .heated, .keptCold] { #expect(offered(place)?.notes.contains { $0.isWarning } == false, "\(place)") }
    }

    @Test func aLunchPlannedByHandSaysWhenItIsNotSafe() {
        var (book, dinner) = Self.book(P.curry, home: [])
        let lunch = Dish(title: "Chicken curry", eaters: [P.sam.id], leftoverOf: dinner.id)
        func warned(_ place: LunchPlace) -> Bool {
            book.pantry.setLunchPlace(place, for: P.sam.id)
            return book.lunchNotes(for: lunch, on: P.tuesday, at: .lunch, people: [P.sam], calendar: P.calendar).contains { $0.isWarning }
        }
        let warnings = [LunchPlace.neither, .keptCold, .heated, .home].map { warned($0) }
        #expect(warnings == [true, true, false, false])
        #expect(book.lunchNotes(for: lunch, on: P.tuesday, at: .dinner, people: [P.sam], calendar: P.calendar).isEmpty)
        // From the freezer it is only for heating, whatever is in it.
        var (frozen, pie) = Self.book(home: [])
        frozen.pantry.freeze(pie.id, today: P.tuesday)
        frozen.pantry.setLunchPlace(.keptCold, for: P.sam.id)
        let thawed = Dish(title: "Cottage pie", eaters: [P.sam.id], leftoverOf: pie.id)
        #expect(frozen.lunchNotes(for: thawed, on: P.friday, at: .lunch, people: [P.sam], calendar: P.calendar).contains { $0.isWarning })
    }

    @Test func someoneOutOnSetDaysIsAtHomeOnTheOthers() {
        var (book, _) = Self.book(home: [P.sam])
        // Tuesdays are weekday 3.
        book.setElsewhere(EatsElsewhere(person: P.sam.id, place: "work", weekdays: [3], slots: [.lunch]), today: P.monday, calendar: P.calendar)
        #expect(book.lunchPlace(of: P.sam.id, on: P.tuesday, calendar: P.calendar) == nil)
        #expect(book.lunchPlace(of: P.sam.id, on: P.wednesday, calendar: P.calendar) == .home)
        let found = Self.lunches(book, [P.tuesday, P.wednesday])
        #expect(found.ideas.map(\.day) == [P.wednesday] && found.ask?.id == P.sam.id)
        // Taken to work, it is planned for them on that day too.
        book.pantry.setLunchPlace(.heated, for: P.sam.id)
        #expect(Self.lunches(book, [P.tuesday]).ideas.first?.dish.eaters == [P.sam.id])
    }

    // MARK: After dinner

    @Test func someIsLunchFirstAndEnoughIsLunchOrDinner() throws {
        let now = P.at(P.monday, 20)
        let (some, one) = Self.book(left: .some)
        #expect(some.nextUses(of: one.id, people: [P.sam], now: now, calendar: P.calendar).uses.map(\.when) == ["Tuesday's lunch"])
        var (enough, dinner) = Self.book()
        let uses = enough.nextUses(of: dinner.id, people: [P.sam], now: now, calendar: P.calendar).uses
        #expect(uses.map(\.when) == ["Tuesday's lunch", "Tuesday's dinner"])
        var noDinners = enough
        noDinners.pantry.setLeftoversAWeek(0)
        #expect(noDinners.nextUses(of: dinner.id, people: [P.sam], now: now, calendar: P.calendar).uses.map(\.slot) == [.lunch])
        var noLunches = enough
        noLunches.pantry.setPlansLunches(false)
        #expect(noLunches.nextUses(of: dinner.id, people: [P.sam], now: now, calendar: P.calendar).uses.map(\.slot) == [.dinner])
        #expect(Self.lunches(noLunches, [P.tuesday]).ideas.isEmpty)
        // Chosen once, there is no more of it to plan, and it goes when the lunch is eaten.
        let first = try #require(uses.first)
        enough.use(first)
        #expect(enough.plannedUse(of: dinner.id)?.when == "Tuesday's lunch")
        #expect(enough.nextUses(of: dinner.id, people: [P.sam], now: now, calendar: P.calendar).uses.isEmpty)
        #expect(P.ideas(enough, [P.tuesday], now: now).allSatisfy { !$0.dish.isFromLeftovers })
        let before = enough
        enough.use(uses[1])
        #expect(enough.plan == before.plan)
        enough.takeOffCooked(fitted: enough, people: [P.sam], now: P.at(P.tuesday, 16), calendar: P.calendar)
        #expect(enough.pantry.leftovers.isEmpty)
    }

    @Test func someStillDoesForOneAdultsLunch() {
        for (eaters, stays) in [([P.sam], true), ([P.percy], false), ([P.sam, P.percy], false)] {
            var book = P.book([P.pie])
            let dinner = P.dish(P.pie), lunch = Dish(title: "Cottage pie", eaters: eaters.map(\.id), leftoverOf: dinner.id)
            book.plan.add(dinner, on: P.monday, at: .dinner)
            book.plan.add(lunch, on: P.tuesday, at: .lunch)
            let changed = book.answer(.some, for: EatenDish(dish: dinner, day: P.monday, slot: .dinner), today: P.monday, people: [P.sam, P.percy])
            #expect(changed.isEmpty == stays && (book.plan.dish(lunch.id)?.leftoverOf == dinner.id) == stays)
        }
    }

    // MARK: Planning ahead

    @Test func aDinnerStillToCookCanBeCookedBiggerForLunch() throws {
        var book = P.book([P.pie])
        let dinner = P.dish(P.pie)
        book.plan.add(dinner, on: P.monday, at: .dinner)
        Self.home([P.sam], &book)
        let morning = P.at(P.monday)
        let idea = try #require(Self.lunches(book, [P.tuesday], now: morning).ideas.first)
        #expect(idea.cooksMore && idea.uses == "Uses Monday's cottage pie")
        // Too late once it is being cooked: then it is what is left that counts.
        #expect(Self.lunches(book, [P.tuesday], now: P.at(P.monday, 17)).ideas.isEmpty)
        let alone = P.shopping(book, [P.monday, P.tuesday]).needs.toBuy.first { $0.key == "mince" }?.amount.grams
        book.putLunchesOnThePlan([idea])
        let both = P.shopping(book, [P.monday, P.tuesday]).needs.toBuy.first { $0.key == "mince" }?.amount.grams
        #expect(alone == 125 && both == 250)
        #expect(book.cookMore(for: dinner, people: [P.sam]).first?.contains("Tuesday's lunch") == true)
        // A dinner offered beside it and not on the plan yet counts too, and the lunch goes on after it.
        var empty = P.book([P.pie])
        Self.home([P.sam], &empty)
        let dinners = P.ideas(empty, [P.monday])
        let found = LunchPlanner.plan(for: [P.tuesday], in: empty, people: [P.sam], beside: dinners, now: P.at(P.sunday), calendar: P.calendar)
        var alonePlan = empty
        alonePlan.putLunchesOnThePlan(found.ideas)
        #expect(found.ideas.count == 1 && alonePlan.plan.meals.isEmpty)
        empty.putOnThePlan(dinners)
        empty.putLunchesOnThePlan(found.ideas)
        #expect(empty.plan.meal(on: P.tuesday, at: .lunch)?.dishes.first?.leftoverOf == dinners.first?.dish.id)
    }

    @Test func nothingIsOfferedWithItOffOrSomeoneAlreadyFed() {
        var (book, _) = Self.book()
        book.plan.add(Dish(title: "Sandwiches", eaters: [P.sam.id]), on: P.tuesday, at: .lunch)
        #expect(Self.lunches(book, [P.tuesday]).ideas.isEmpty)
        var (off, _) = Self.book()
        off.pantry.switchOff()
        #expect(Self.lunches(off, [P.tuesday]).ideas.isEmpty)
    }

    @Test func anOlderVaultHasLunchesOnAndNobodyAnswered() throws {
        let old = #"{"isOn":true,"items":[],"leftoversAWeek":3}"#
        let pantry = try JSONDecoder().decode(Pantry.self, from: Data(old.utf8))
        #expect(pantry.lunches == LunchSettings() && pantry.lunches.isOn && pantry.leftoversAWeek == 3)
        // An answer only a newer build knows is asked again, and the rest is kept.
        let sam = P.sam.id.uuidString, ella = P.ella.id.uuidString
        let odd = "{\"isOn\":true,\"lunches\":{\"isOn\":false,\"places\":{\"\(sam)\":\"onTheMoon\",\"\(ella)\":\"heated\"}}}"
        let read = try JSONDecoder().decode(Pantry.self, from: Data(odd.utf8)).lunches
        #expect(!read.isOn && read.place(of: P.sam.id) == nil && read.place(of: P.ella.id) == .heated)
    }

    // MARK: Whole fresh vegetables and fruit for a child

    static func mayHave(_ text: String) -> Bool? {
        var book = P.book([])
        P.say(text, on: P.sunday, &book)
        return book.pantry.items.first?.mayBeUsed(on: P.monday, byChild: true)
    }

    @Test func wholeFreshVegetablesAndFruitDoNotNeedAnAge() {
        for food in ["some carrots", "half a cabbage", "3 red onions", "1 kg potatoes", "broccoli", "brussels sprouts", "leeks", "a cauliflower", "cherry tomatoes",
                     "4 apples", "a punnet of strawberries", "bananas", "sweet potatoes", "2 peppers", "green beans"] {
            #expect(Self.mayHave(food) == true, "\(food)")
        }
    }

    @Test func everythingElseOfUnknownAgeStaysOff() {
        for food in ["mince", "salmon", "milk", "eggs", "cheddar", "bread", "salad", "bagged salad", "lettuce", "spinach", "rocket", "bean sprouts", "sliced carrots",
                     "chopped onions", "carrots (sliced)", "half a melon", "half a cucumber", "4 slices of melon", "potato salad", "cream", "chicken"] {
            #expect(Self.mayHave(food) != true, "\(food)")
        }
        for name in ["Roast potatoes", "Cooked carrots", "Mashed potato", "Alfalfa sprouts", "Sprouts", "Ottilie's surprise", "Fruit salad", "Apple pie", "Stuffed peppers",
                     "Leftover broccoli", "Chilli", "Squash", "Rice", "Carrot soup", "Garlic bread", "Carrot and coriander"] {
            #expect(!FreshProduce.isWhole(PantryItem(name: name, seenOn: P.sunday)), "\(name)")
        }
        #expect(!FreshProduce.isWhole(PantryItem(name: "Carrots", seenOn: P.sunday, isFrozen: true)))
        #expect(!FreshProduce.isWhole(PantryItem(name: "Tomatoes", amount: GroceryAmount(counts: ["tin": 1]), seenOn: P.sunday)))
    }

    /// Unknown is not old: one known to be too old, past its use by, or not sure to be there still isn't planned.
    @Test func aVegetableKnownToBeOldIsStillLeftOff() {
        let old = PantryItem(name: "Carrots", seenOn: P.sunday, boughtOn: "2026-12-20"), past = PantryItem(name: "Carrots", seenOn: P.sunday, useBy: P.sunday)
        #expect(!old.mayBeUsed(on: P.monday, byChild: true) && !past.mayBeUsed(on: P.monday, byChild: true))
        #expect(!PantryItem(name: "Carrots", seenOn: "2026-12-20").mayBeUsed(on: P.monday, byChild: true))
        let photo = PantryItem(name: "Carrots", origin: .photo, seenOn: P.sunday)
        #expect(photo.mayBeUsed(on: P.monday, byChild: true) && !photo.needsAgeForAChild && !photo.isAgeKnown)
        #expect(PantryTyped.words(added: [photo], children: ["Percy"]) == "Noted: carrots are in.")
    }

    @Test func aChildsDinnerUsesTheCabbageAndStillBuysTheMince() {
        var book = P.book([P.pie])
        P.say("500 g mince, 1 cabbage", on: P.sunday, &book)
        book.plan.add(P.dish(P.pie, [P.sam, P.percy]), on: P.monday, at: .dinner)
        let bought = P.shopping(book, [P.monday], people: [P.sam, P.percy]).needs.toBuy.map(\.key)
        #expect(bought.contains("mince") && !bought.contains("cabbage"))
    }
}
