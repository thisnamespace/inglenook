import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif
import Testing
@testable import InglenookCore

// Invented people, meals and prices (AGENTS.md rule 7).

private let alex = UUID(), jo = UUID(), sam = UUID(), robin = UUID()
private let family = [alex, jo, sam, robin]
private let butcher = ShopID.custom("Butcher")
private let monday = "2027-01-04", tuesday = "2027-01-05", wednesday = "2027-01-06"

private func recipe(_ title: String, serves: Int = 4, _ lines: String...) -> Recipe {
    Recipe(title: title, serves: serves, ingredients: lines.compactMap(IngredientParser.ingredient(from:)))
}

@Suite("Ingredient parser")
struct IngredientParserTests {
    @Test func readsAWeightAttachedOrSpaced() {
        for line in ["400g mince", "400 g mince", "400 grams of mince"] {
            let found = IngredientParser.ingredient(from: line)
            #expect(found?.name == "mince", "\(line)")
            #expect(found?.amount == 400)
            #expect(found?.unit == .gram)
        }
    }

    @Test func readsCountsAndKeepsTheFoodSingular() {
        let onions = IngredientParser.ingredient(from: "2 onions, finely chopped")
        #expect(onions?.name == "onion")
        #expect(onions?.amount == 2)
        #expect(onions?.unit == .item)
        #expect(onions?.note == "finely chopped")
        #expect(onions?.line == "2 onions, finely chopped")
    }

    @Test func readsFractionsAndMixedNumbers() {
        #expect(IngredientParser.ingredient(from: "1/2 tsp salt")?.amount == 0.5)
        #expect(IngredientParser.ingredient(from: "1 1/2 tbsp olive oil")?.amount == 1.5)
        #expect(IngredientParser.ingredient(from: "½ lemon")?.amount == 0.5)
        #expect(IngredientParser.ingredient(from: "1½ litres stock")?.amount == 1.5)
        #expect(IngredientParser.ingredient(from: "1.5kg potatoes")?.unit == .kilogram)
        #expect(IngredientParser.ingredient(from: "2-3 carrots")?.amount == 3)
    }

    @Test func readsWordsForAmounts() {
        let pinch = IngredientParser.ingredient(from: "a pinch of salt")
        #expect(pinch?.amount == 1)
        #expect(pinch?.unit == .named("pinch"))
        #expect(pinch?.name == "salt")
        let lemon = IngredientParser.ingredient(from: "half a lemon")
        #expect(lemon?.amount == 0.5)
        #expect(lemon?.name == "lemon")
    }

    @Test func readsTinsWithAPackSize() {
        let tins = IngredientParser.ingredient(from: "2 x 400g tins chopped tomatoes")
        #expect(tins?.amount == 2)
        #expect(tins?.unit == .named("tin"))
        #expect(tins?.name == "chopped tomatoes")
        #expect(tins?.note == "400 g")
        #expect(IngredientParser.ingredient(from: "1 can coconut milk (400 ml)")?.unit == .named("tin"))
    }

    @Test func aSizeWordBecomesANote() {
        let onions = IngredientParser.ingredient(from: "2 large onions")
        #expect(onions?.name == "onion")
        #expect(onions?.note == "large")
    }

    @Test func aLineWithNoAmountIsStillAnIngredient() {
        let seasoning = IngredientParser.ingredient(from: "salt and pepper")
        #expect(seasoning?.name == "salt and pepper")
        #expect(seasoning?.amount == nil)
        #expect(seasoning?.line == "salt and pepper")
    }

    @Test func aWordStartingWithAUnitLetterIsNotAUnit() {
        let garlic = IngredientParser.ingredient(from: "3 garlic cloves")
        #expect(garlic?.unit == .item)
        #expect(garlic?.name == "garlic clove")
    }

    @Test func imperialAmountsBecomeMetric() {
        let flour = IngredientParser.ingredient(from: "8 oz plain flour")
        #expect(flour?.unit == .gram)
        #expect(flour?.amount == 226.8)
        #expect(IngredientParser.ingredient(from: "1 pint milk")?.unit == .millilitre)
    }

    @Test func linesWithNoFoodAreDropped() {
        #expect(IngredientParser.ingredient(from: "") == nil)
        #expect(IngredientParser.ingredient(from: "400 g") == nil)
        #expect(IngredientParser.ingredient(from: "---") == nil)
    }

    @Test func aPastedBlockStopsAtTheMethod() {
        let text = """
        Ingredients
        • 500g mince
        - 1 onion

        2 carrots
        Method
        1 Fry the onion.
        """
        let found = IngredientParser.ingredients(from: text)
        #expect(found.map(\.name) == ["mince", "onion", "carrot"])
    }
}

@Suite("Recipes")
struct RecipeTests {
    @Test func cleaningTrimsAndDropsEmptyLines() throws {
        let messy = Recipe(title: "  Cottage\npie  ", serves: 0,
                           ingredients: [Ingredient(name: " mince ", amount: 500, unit: .gram), Ingredient(name: "  "),
                                         Ingredient(name: "salt", amount: -1)],
                           steps: ["Brown the mince.", "  ", "Top with mash."], minutes: 5000,
                           tags: ["Quick", "quick", " freezes well "])
        let clean = try messy.cleaned()
        #expect(clean.title == "Cottage pie")
        #expect(clean.serves == 1)
        #expect(clean.ingredients.map(\.name) == ["mince", "salt"])
        #expect(clean.ingredients[1].amount == nil)
        #expect(clean.steps.count == 2)
        #expect(clean.minutes == nil)
        #expect(clean.tags == ["Quick", "freezes well"])
    }

    @Test func aRecipeNeedsATitleAndAnIngredient() {
        #expect(throws: RecipeError.noTitle) { try Recipe(title: " ", ingredients: [Ingredient(name: "egg")]).cleaned() }
        #expect(throws: RecipeError.noIngredients) { try Recipe(title: "Toast").cleaned() }
        let many = (0...Recipe.maxIngredients).map { Ingredient(name: "thing \($0)") }
        #expect(throws: RecipeError.tooManyIngredients) { try Recipe(title: "Feast", ingredients: many).cleaned() }
    }

    @Test func aRecipeFromAnOlderOrNewerBuildStillReads() throws {
        let json = #"{"title":"Porridge","ingredients":[{"name":"oats","amount":80,"unit":"g"}],"source":"somethingNew"}"#
        let read = try JSONDecoder().decode(Recipe.self, from: Data(json.utf8))
        #expect(read.serves == 4)
        #expect(read.source == .you)
        #expect(read.ingredients.first?.unit == .gram)
        let again = try JSONDecoder().decode(Recipe.self, from: JSONEncoder().encode(read))
        #expect(again == read)
    }

    @Test func amountsAndPluralsReadNaturally() {
        #expect(Ingredient(name: "tomato", amount: 3).line == "3 tomatoes")
        #expect(Ingredient(name: "chopped tomatoes", amount: 2, unit: .named("tin")).line == "2 tins chopped tomatoes")
        #expect(Ingredient(name: "garlic", amount: 1, unit: .named("clove")).line == "1 clove garlic")
        #expect(Ingredient(name: "milk", amount: 0.25, unit: .litre).line == "0.25 l milk")
        #expect(MealText.singular("berries") == "berry")
        #expect(MealText.singular("couscous") == "couscous")
        #expect(MealText.singular("glass") == "glass")
    }
}

@Suite("Meal plan")
struct MealPlanTests {
    private let pie = recipe("Cottage pie", "500 g mince", "1 kg potatoes", "2 onions")

    @Test func aFamilyMealIsSharedByEveryone() {
        var plan = MealPlan()
        plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: family), on: tuesday, at: .dinner)
        let mine = plan.meals(for: sam, on: tuesday)
        #expect(mine.count == 1)
        #expect(mine[0].title == "Cottage pie")
        #expect(mine[0].isShared)
        #expect(Set(mine[0].sharedWith) == [alex, jo, robin])
    }

    @Test func aSwapChangesTheTitleAndWhoItIsSharedWith() {
        var plan = MealPlan()
        let swap = DishSwap(eaters: [sam], title: "Veggie sausages and mash")
        plan.add(Dish(title: "Sausages and mash", eaters: family, swaps: [swap]), on: monday, at: .dinner)
        let samsMeal = plan.meals(for: sam, on: monday)[0]
        #expect(samsMeal.title == "Veggie sausages and mash")
        // Nobody else has the veggie version, so it carries no shared mark.
        #expect(!samsMeal.isShared)
        let alexMeal = plan.meals(for: alex, on: monday)[0]
        #expect(alexMeal.title == "Sausages and mash")
        #expect(Set(alexMeal.sharedWith) == [jo, robin])
    }

    @Test func separateMealsSitInOneSlot() {
        var plan = MealPlan()
        plan.add(Dish(title: "Salad", eaters: [alex]), on: wednesday, at: .dinner)
        plan.add(Dish(title: "Pasta", eaters: [sam, robin]), on: wednesday, at: .dinner)
        #expect(plan.meal(on: wednesday, at: .dinner)?.dishes.count == 2)
        #expect(!plan.meals(for: alex, on: wednesday)[0].isShared)
        #expect(plan.meals(for: sam, on: wednesday)[0].sharedWith == [robin])
        // Jo is out, so has nothing in that slot.
        #expect(plan.meals(for: jo, on: wednesday).isEmpty)
    }

    @Test func aDaysMealsComeBreakfastFirst() {
        var plan = MealPlan()
        plan.add(Dish(title: "Stew", eaters: [alex]), on: monday, at: .dinner)
        plan.add(Dish(title: "Apple", eaters: [alex]), on: monday, at: .snack)
        plan.add(Dish(title: "Porridge", eaters: [alex]), on: monday, at: .breakfast)
        #expect(plan.meals(for: alex, on: monday).map(\.slot) == [.breakfast, .dinner, .snack])
    }

    @Test func someoneDownForTwoDishesIsFlagged() {
        let meal = PlannedMeal(day: monday, slot: .lunch, dishes: [Dish(title: "Soup", eaters: [alex, jo]),
                                                                  Dish(title: "Toastie", eaters: [jo])])
        #expect(meal.doubleBooked == [jo])
        #expect(meal.eaters == [alex, jo])
    }

    @Test func removingADishUnlinksItsLeftovers() {
        var plan = MealPlan()
        let chilli = Dish(title: "Chilli", eaters: family)
        plan.add(chilli, on: monday, at: .dinner)
        let lunch = Dish(title: "Chilli", eaters: [alex], leftoverOf: chilli.id)
        plan.add(lunch, on: wednesday, at: .lunch)
        plan.remove(dish: chilli.id)
        #expect(plan.meal(on: monday, at: .dinner) == nil)
        #expect(plan.dish(lunch.id)?.leftoverOf == nil)
    }

    @Test func repeatingAWeekGivesNewDishesAndKeepsLeftoversLinked() {
        var plan = MealPlan()
        let chilli = Dish(title: "Chilli", eaters: family)
        plan.add(chilli, on: monday, at: .dinner)
        plan.add(Dish(title: "Chilli", eaters: [alex], leftoverOf: chilli.id), on: tuesday, at: .lunch)
        let copies = plan.repeating(days: [monday, tuesday], onto: ["2027-01-11", "2027-01-12"])
        #expect(copies.map(\.day) == ["2027-01-11", "2027-01-12"])
        let newChilli = copies[0].dishes[0]
        #expect(newChilli.id != chilli.id)
        #expect(copies[1].dishes[0].leftoverOf == newChilli.id)
    }

    @Test func thePlanSurvivesBeingSaved() throws {
        var plan = MealPlan()
        plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: family, portions: [sam: 0.75],
                      swaps: [DishSwap(eaters: [robin], title: "Veggie pie", without: ["mince"],
                                       with: [Ingredient(name: "lentils", amount: 60, unit: .gram)])]),
                 on: tuesday, at: .dinner)
        let read = try JSONDecoder().decode(MealPlan.self, from: JSONEncoder().encode(plan))
        #expect(read == plan)
        #expect(read.meal(on: tuesday, at: .dinner)?.dishes[0].portions[sam] == 0.75)
    }

    @Test func childrenEatHalfUnlessTheDishSaysOtherwise() {
        let profiles = [FamilyProfile(name: "Alex", stage: .adult), FamilyProfile(name: "Sam", stage: .child)]
        let sizes = PortionSizes(profiles: profiles)
        #expect(sizes.size(for: profiles[0].id) == 1)
        #expect(sizes.size(for: profiles[1].id) == 0.5)
        #expect(sizes.size(for: UUID()) == 1)
        let dish = Dish(title: "Pie", eaters: [profiles[1].id], portions: [profiles[1].id: 0.75])
        #expect(sizes.size(for: profiles[1].id, at: dish) == 0.75)
    }
}

@Suite("Grocery list")
struct GroceryListTests {
    private let pie = recipe("Cottage pie", "500 g mince", "1 kg potatoes", "2 onions", "salt")
    private let bolognese = recipe("Bolognese", "400 g mince", "1 onion", "2 x 400g tins chopped tomatoes", "300 g spaghetti")
    private var sizes: PortionSizes { PortionSizes(sizes: [sam: 0.5, robin: 0.5]) }

    private func plan(_ dishes: (String, MealSlot, Dish)...) -> MealPlan {
        var plan = MealPlan()
        for (day, slot, dish) in dishes { plan.add(dish, on: day, at: slot) }
        return plan
    }

    private func need(_ name: String, in needs: GroceryNeeds) -> GroceryNeed? {
        needs.toBuy.first { $0.key == GroceryBuilder.key(for: name) }
    }

    @Test func likeIsAddedToLikeAcrossMeals() {
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: [alex, jo, UUID(), UUID()])),
                        (tuesday, .dinner, Dish(recipeID: bolognese.id, title: "Bolognese", eaters: [alex, jo, UUID(), UUID()])))
        let needs = GroceryBuilder.needs(for: week, days: [monday, tuesday], recipes: [pie, bolognese])
        #expect(need("mince", in: needs)?.amount.text == "900 g")
        #expect(need("onion", in: needs)?.amount.text == "3")
        #expect(need("potatoes", in: needs)?.amount.text == "1 kg")
        #expect(need("chopped tomatoes", in: needs)?.amount.text == "2 tins")
        #expect(need("mince", in: needs)?.reasons.count == 2)
        // No amount in the recipe, so none on the list.
        #expect(need("salt", in: needs)?.amount.text == "")
    }

    @Test func portionsScaleTheRecipe() {
        // Two adults and two children are three portions of a recipe for four.
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: family)))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [pie], portions: sizes)
        #expect(need("mince", in: needs)?.amount.text == "375 g")
        #expect(need("potato", in: needs)?.amount.text == "750 g")
        // One and a half onions is two to buy.
        #expect(need("onion", in: needs)?.amount.text == "2")
    }

    @Test func onlyTheChosenDaysAreCounted() {
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: [alex])),
                        (wednesday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: [alex])))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [pie])
        #expect(need("mince", in: needs)?.amount.text == "125 g")
    }

    @Test func leftoversAreCookedWithTheDishTheyComeFrom() {
        let dinner = Dish(recipeID: pie.id, title: "Cottage pie", eaters: [alex, jo])
        let lunch = Dish(title: "Cottage pie", eaters: [alex, jo], leftoverOf: dinner.id)
        let week = plan((monday, .dinner, dinner), (tuesday, .lunch, lunch))
        let both = GroceryBuilder.needs(for: week, days: [monday, tuesday], recipes: [pie])
        #expect(need("mince", in: both)?.amount.text == "500 g")
        // Shopping for Tuesday alone: the pie was cooked on Monday, so the leftovers buy nothing.
        let later = GroceryBuilder.needs(for: week, days: [tuesday], recipes: [pie])
        #expect(later.toBuy.isEmpty)
    }

    @Test func aSwapLeavesThingsOutAndAddsItsOwn() {
        let sausages = recipe("Sausages and mash", "8 sausages", "1 kg potatoes")
        let swap = DishSwap(eaters: [sam], title: "Veggie sausages and mash", without: ["sausages"],
                            with: [Ingredient(name: "veggie sausage", amount: 2)])
        let week = plan((monday, .dinner, Dish(recipeID: sausages.id, title: "Sausages and mash",
                                               eaters: [alex, jo, sam, robin], swaps: [swap])))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [sausages])
        #expect(need("sausage", in: needs)?.amount.text == "6")
        #expect(need("veggie sausage", in: needs)?.amount.text == "2")
        // Sam still has the mash.
        #expect(need("potato", in: needs)?.amount.text == "1 kg")
    }

    @Test func aSwapWithItsOwnRecipeBuysFromThatRecipe() {
        let salad = recipe("Salad", serves: 1, "1 lettuce", "100 g feta")
        let swap = DishSwap(eaters: [alex], title: "Salad", recipeID: salad.id)
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: [alex, jo], swaps: [swap])))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [pie, salad])
        #expect(need("mince", in: needs)?.amount.text == "125 g")
        #expect(need("feta", in: needs)?.amount.text == "100 g")
    }

    @Test func aCountAndAWeightOfOneFoodStayApart() {
        let soup = recipe("Soup", "150 g onion")
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: [alex, jo, UUID(), UUID()])),
                        (tuesday, .lunch, Dish(recipeID: soup.id, title: "Soup", eaters: [alex, jo, UUID(), UUID()])))
        let needs = GroceryBuilder.needs(for: week, days: [monday, tuesday], recipes: [pie, soup])
        #expect(need("onion", in: needs)?.amount.text == "2 and 150 g")
    }

    @Test func spoonsAddUpAsMillilitres() {
        var amount = GroceryAmount()
        amount.add(2, .tablespoon)
        amount.add(1, .teaspoon)
        amount.add(0.25, .litre)
        #expect(amount.text == "285 ml")
        var big = GroceryAmount()
        big.add(1.2, .kilogram)
        #expect(big.text == "1.2 kg")
    }

    @Test func theCupboardIsTakenOff() {
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: family)))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [pie], cupboard: ["Salt", "onions"])
        #expect(need("salt", in: needs) == nil)
        #expect(need("onion", in: needs) == nil)
        #expect(Set(needs.inCupboard.map(\.key)) == ["salt", "onion"])
    }

    @Test func aNoteBuysNothingAndAMissingRecipeIsReported() {
        let week = plan((monday, .dinner, Dish(title: "Takeaway", eaters: family)),
                        (tuesday, .dinner, Dish(recipeID: UUID(), title: "Mystery stew", eaters: family)))
        let needs = GroceryBuilder.needs(for: week, days: [monday, tuesday], recipes: [])
        #expect(needs.toBuy.isEmpty)
        #expect(needs.notCounted == ["Mystery stew"])
    }

    @Test func needsComeInAisleOrder() {
        let week = plan((monday, .dinner, Dish(recipeID: bolognese.id, title: "Bolognese", eaters: family)))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [bolognese])
        #expect(needs.toBuy.map(\.aisle) == [.fruitAndVeg, .meatAndFish, .tinsAndDry, .tinsAndDry])
    }

    @Test func aislesAreGuessedFromTheName() {
        let expected: [(String, Aisle)] = [("red onions", .fruitAndVeg), ("Chicken thighs", .meatAndFish), ("oat milk", .drinks),
                                           ("milk", .dairyAndEggs), ("coconut milk", .tinsAndDry), ("loo roll", .household),
                                           ("frozen peas", .frozen), ("chicken stock cube", .tinsAndDry),
                                           ("wholemeal bread", .bakery), ("butternut squash", .fruitAndVeg),
                                           ("green beans", .fruitAndVeg), ("baked beans", .tinsAndDry), ("gizmo", .other)]
        for (name, aisle) in expected { #expect(Aisle.guess(for: name) == aisle, "\(name)") }
    }

    @Test func theFirstListIsOneProposalToAddEverything() {
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: family)))
        let needs = GroceryBuilder.needs(for: week, days: [monday], recipes: [pie])
        var list = GroceryList()
        let diff = list.diff(toCover: needs.toBuy)
        #expect(diff.summary == "Add 4 items")
        list.apply(diff)
        #expect(list.items.count == 4)
        #expect(list.items.allSatisfy { $0.fromPlan })
        #expect(list.diff(toCover: needs.toBuy).isEmpty)
        #expect(list.items.first { $0.key == "mince" }?.line == "Mince, 500 g")
    }

    @Test func changingThePlanProposesOnlyTheDifference() {
        let first = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: family)))
        var list = GroceryList()
        list.apply(list.diff(toCover: GroceryBuilder.needs(for: first, days: [monday], recipes: [pie]).toBuy))
        list.add("Loo roll", reason: .added(by: "Alex"))

        // Bolognese instead: potatoes and salt go, tomatoes and spaghetti come, mince and onion change.
        let second = plan((monday, .dinner, Dish(recipeID: bolognese.id, title: "Bolognese", eaters: family)))
        let diff = list.diff(toCover: GroceryBuilder.needs(for: second, days: [monday], recipes: [bolognese]).toBuy)
        #expect(Set(diff.remove.map(\.key)) == ["potato", "salt"])
        #expect(Set(diff.add.map(\.key)) == ["chopped tomato", "spaghetti"])
        #expect(Set(diff.change.map(\.key)) == ["mince", "onion"])
        #expect(diff.summary == "Remove 2, add 2, change 2")

        list.apply(diff)
        #expect(list.items.first { $0.key == "mince" }?.amount.text == "400 g")
        // What Alex added by hand is never touched.
        #expect(list.items.contains { $0.key == "loo roll" && !$0.fromPlan })
        #expect(list.items.count == 5)
    }

    @Test func somethingAddedByHandStandsInForANeed() {
        var list = GroceryList()
        list.add("Onions", reason: .outside(list: "Alexa"))
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: family)))
        let diff = list.diff(toCover: GroceryBuilder.needs(for: week, days: [monday], recipes: [pie]).toBuy)
        #expect(!diff.add.contains { $0.key == "onion" })
        #expect(diff.add.count == 3)
    }

    @Test func whatIsBoughtIsLeftAlone() {
        let week = plan((monday, .dinner, Dish(recipeID: pie.id, title: "Cottage pie", eaters: family)))
        var list = GroceryList()
        list.apply(list.diff(toCover: GroceryBuilder.needs(for: week, days: [monday], recipes: [pie]).toBuy))
        let mince = list.items.first { $0.key == "mince" }!
        list.tick(mince.id)
        // The plan is emptied: unbought items go, the bought mince stays until the list is cleared.
        let diff = list.diff(toCover: [])
        #expect(diff.remove.count == 3)
        #expect(!diff.remove.contains { $0.id == mince.id })
        list.apply(diff)
        #expect(list.items.map(\.key) == ["mince"])
        list.removeTicked()
        #expect(list.items.isEmpty)
    }

    @Test func sayingMilkTwiceBuysItOnce() {
        var list = GroceryList()
        list.add("milk", reason: .outside(list: "Alexa"))
        list.add("Milk", reason: .added(by: "Jo"))
        #expect(list.items.count == 1)
        #expect(list.items[0].reasons.count == 2)
        #expect(list.items[0].aisle == .dairyAndEggs)
        // Once it is bought, saying it again starts a new line.
        list.tick(list.items[0].id)
        list.add("milk", reason: .outside(list: "Alexa"))
        #expect(list.items.count == 2)
        #expect(list.add("   ", reason: .added(by: nil)) == nil)
    }

    @Test func theListSurvivesBeingSaved() throws {
        var list = GroceryList()
        list.add("Loo roll", reason: .added(by: "Alex"))
        list.apply(GroceryDiff(add: [GroceryNeed(key: "mince", name: "Mince", amount: GroceryAmount(grams: 500),
                                                 aisle: .meatAndFish, brand: nil,
                                                 reasons: [.meal(day: monday, slot: .dinner, dish: "Cottage pie")])],
                               change: [], remove: []))
        let read = try JSONDecoder().decode(GroceryList.self, from: JSONEncoder().encode(list))
        #expect(read == list)
    }
}

@Suite("Shop rules")
struct ShopRuleTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func item(_ name: String, brand: String? = nil) -> GroceryItem {
        GroceryItem(name: name, brand: brand)
    }

    // Made once, so each rule keeps its id through a test.
    private let rules = ShopRules(shops: [.tesco, .waitrose, .asda, butcher],
                                  rules: [.everythingElse(at: .tesco),
                                          .aisle(.fruitAndVeg, at: .waitrose),
                                          .aisle(.meatAndFish, at: butcher),
                                          ShopRule(subject: .nameBrands, shops: [.tesco, .asda], cheapest: true),
                                          .item("oat milk", at: .waitrose)])

    @Test func theMostSpecificRuleWins() {
        #expect(rules.placement(for: item("carrots")).shop == .waitrose)
        #expect(rules.placement(for: item("mince")).shop == butcher)
        #expect(rules.placement(for: item("spaghetti")).shop == .tesco)
        // An item rule beats the name-brand rule, which beats the aisle rule.
        #expect(rules.placement(for: item("Oat milk", brand: "Oatly")).shop == .waitrose)
        #expect(rules.placement(for: item("tomato ketchup", brand: "Heinz"), at: now).ruleID == rules.rules[3].id)
    }

    @Test func cheapestPicksTheLowestFreshPrice() {
        let beans = item("baked beans", brand: "Heinz")
        let prices = [PriceSeen(itemKey: beans.key, shop: .tesco, pence: 350, seenAt: now.addingTimeInterval(-86_400)),
                      PriceSeen(itemKey: beans.key, shop: .asda, pence: 300, seenAt: now.addingTimeInterval(-3_600))]
        let placement = rules.placement(for: beans, prices: prices, at: now)
        #expect(placement.shop == .asda)
        #expect(!placement.pricesNotChecked)
        #expect(placement.why == "Asda £3.00 (Tesco £3.50)")
    }

    @Test func cheapestFallsBackToTheFirstShopWithNoFreshPrices() {
        let beans = item("baked beans", brand: "Heinz")
        let stale = [PriceSeen(itemKey: beans.key, shop: .asda, pence: 100, seenAt: now.addingTimeInterval(-8 * 86_400))]
        let placement = rules.placement(for: beans, prices: stale, at: now)
        #expect(placement.shop == .tesco)
        #expect(placement.pricesNotChecked)
        #expect(placement.why == nil)
    }

    @Test func unitPricesCompareDifferentPackSizes() {
        let beans = item("baked beans", brand: "Heinz")
        // Asda's pack costs more but is twice the size.
        let prices = [PriceSeen(itemKey: beans.key, shop: .tesco, pence: 140, unitPence: 33.7, seenAt: now),
                      PriceSeen(itemKey: beans.key, shop: .asda, pence: 250, unitPence: 30.1, seenAt: now)]
        #expect(rules.placement(for: beans, prices: prices, at: now).shop == .asda)
        // With a size missing, the pack prices are all there is to go on.
        let partial = [PriceSeen(itemKey: beans.key, shop: .tesco, pence: 140, unitPence: 33.7, seenAt: now),
                       PriceSeen(itemKey: beans.key, shop: .asda, pence: 250, seenAt: now)]
        #expect(rules.placement(for: beans, prices: partial, at: now).shop == .tesco)
    }

    @Test func aRuleForAShopNoLongerUsedIsIgnored() {
        var fewer = rules
        fewer.shops = [.tesco, .asda]
        #expect(fewer.placement(for: item("carrots")).shop == .tesco)
        #expect(ShopRules().placement(for: item("carrots")).shop == nil)
    }

    @Test func movingAnItemIsRememberedAsARule() {
        var changed = rules
        let rolls = item("Loo roll")
        #expect(changed.placement(for: rolls).shop == .tesco)
        changed.move(rolls, to: .asda)
        #expect(changed.placement(for: item("loo rolls")).shop == .asda)
        // Moving it again replaces the rule; it doesn't pile them up.
        changed.move(rolls, to: .waitrose)
        #expect(changed.rules.filter { $0.subject == .item && $0.value == "Loo roll" }.count == 1)
        #expect(changed.placement(for: rolls).shop == .waitrose)
    }

    @Test func theEverythingListSplitsIntoAListForEachShop() {
        var list = GroceryList()
        for name in ["carrots", "apples", "mince", "spaghetti", "loo roll", "milk"] { list.add(name, reason: .added(by: nil)) }
        let lists = rules.shopLists(for: list, at: now)
        #expect(lists.map(\.shop) == [.tesco, .waitrose, butcher])
        #expect(lists[0].items.map(\.name) == ["milk", "spaghetti", "loo roll"])
        #expect(lists[1].title == "Waitrose (2)")
        #expect(lists[2].title == "Butcher (1)")
        // Every item is on exactly one shop list.
        #expect(lists.flatMap(\.items).count == list.items.count)
    }

    @Test func itemsWithNoRuleGoLast() {
        var list = GroceryList()
        list.add("carrots", reason: .added(by: nil))
        list.add("gizmo", reason: .added(by: nil))
        let onlyVeg = ShopRules(shops: [.waitrose], rules: [.aisle(.fruitAndVeg, at: .waitrose)])
        let lists = onlyVeg.shopLists(for: list, at: now)
        #expect(lists.map(\.shop) == [.waitrose, nil])
        #expect(lists[1].title == "No shop yet (1)")
    }

    @Test func aShopListAddsUpWhatHasBeenPriced() {
        var list = GroceryList()
        list.add("spaghetti", reason: .added(by: nil))
        list.add("rice", reason: .added(by: nil))
        list.add("carrots", reason: .added(by: nil))
        let prices = [PriceSeen(itemKey: "spaghetti", shop: .tesco, pence: 95, seenAt: now),
                      PriceSeen(itemKey: "rice", shop: .tesco, pence: 180, seenAt: now)]
        let lists = rules.shopLists(for: list, prices: prices, at: now)
        #expect(lists.first { $0.shop == .tesco }?.roughTotalPence == 275)
        #expect(lists.first { $0.shop == .waitrose }?.roughTotalPence == nil)
        #expect(PriceSeen.pounds(275) == "£2.75")
        #expect(PriceSeen.pounds(85) == "85p")
        #expect(PriceSeen.pounds(1005) == "£10.05")
    }

    @Test func aShopWithOnlyACoupleOfItemsIsOffered() {
        var list = GroceryList()
        for name in ["spaghetti", "rice", "flour", "milk", "mince"] { list.add(name, reason: .added(by: nil)) }
        let lists = rules.shopLists(for: list, at: now)
        #expect(ShopRules.smallBaskets(in: lists).map(\.shop) == [butcher])
        // One shop only, or every shop small: nothing to offer.
        #expect(ShopRules.smallBaskets(in: Array(lists.prefix(1))).isEmpty)
        var short = GroceryList()
        short.add("mince", reason: .added(by: nil))
        short.add("carrots", reason: .added(by: nil))
        #expect(ShopRules.smallBaskets(in: rules.shopLists(for: short, at: now)).isEmpty)
    }

    @Test func rulesReadAsSettingsShowsThem() {
        #expect(rules.rules[1].line == "Fruit and veg: Waitrose")
        #expect(rules.rules[3].line == "Name brands: cheapest of Tesco, Asda")
        #expect(rules.rules[0].line == "Everything else: Tesco")
        #expect(butcher.name == "Butcher")
        #expect(ShopID.marksAndSpencer.name == "M&S Food")
    }

    @Test func rulesSurviveBeingSaved() throws {
        let read = try JSONDecoder().decode(ShopRules.self, from: JSONEncoder().encode(rules))
        #expect(read == rules)
    }
}

@Suite("Meal book")
struct MealBookTests {
    private let pie = recipe("Cottage pie", "500 g mince", "1 kg potatoes")

    @Test func savingARecipeTidiesItAndReplacesByID() throws {
        var book = MealBook()
        let saved = try book.save(Recipe(id: pie.id, title: "  Cottage pie ", ingredients: pie.ingredients))
        #expect(saved.title == "Cottage pie")
        var renamed = saved
        renamed.title = "Shepherd's pie"
        try book.save(renamed)
        #expect(book.recipes.map(\.title) == ["Shepherd's pie"])
        #expect(throws: RecipeError.noTitle) { try book.save(Recipe(title: "", ingredients: pie.ingredients)) }
    }

    @Test func renamingARecipeRenamesItsMeals() throws {
        var book = MealBook()
        try book.save(pie)
        book.plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: family), on: monday, at: .dinner)
        var renamed = pie
        renamed.title = "Shepherd's pie"
        try book.save(renamed)
        #expect(book.plan.meal(on: monday, at: .dinner)?.dishes[0].title == "Shepherd's pie")
    }

    @Test func deletingARecipeLeavesItsMealsAsNotes() throws {
        var book = MealBook()
        try book.save(pie)
        book.plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: family), on: monday, at: .dinner)
        book.deleteRecipe(pie.id)
        #expect(book.recipes.isEmpty)
        let dish = book.plan.meal(on: monday, at: .dinner)?.dishes[0]
        #expect(dish?.title == "Cottage pie")
        #expect(dish?.recipeID == nil)
        #expect(GroceryBuilder.needs(for: book.plan, days: [monday], recipes: book.recipes).toBuy.isEmpty)
    }

    @Test func theBookIsFullAtItsLimit() throws {
        var book = MealBook(recipes: (0..<MealBook.maxRecipes).map { Recipe(title: "Recipe \($0)", ingredients: [Ingredient(name: "egg")]) })
        #expect(throws: MealBook.BookError.full) { try book.save(pie) }
        // One already in the book can still be changed.
        var first = book.recipes[0]
        first.serves = 2
        try book.save(first)
        #expect(book.recipes[0].serves == 2)
    }

    @Test func recipesListByTitle() throws {
        var book = MealBook()
        for title in ["stew", "Apple crumble", "Bolognese"] { try book.save(Recipe(title: title, ingredients: [Ingredient(name: "egg")])) }
        #expect(book.recipesByTitle.map(\.title) == ["Apple crumble", "Bolognese", "stew"])
    }

    @Test func oneUnreadableRecipeDoesNotLoseTheBook() throws {
        let json = #"{"recipes":[{"title":"Porridge","ingredients":[{"name":"oats"}]},{"nonsense":true}],"cupboard":["salt"]}"#
        let book = try JSONDecoder().decode(MealBook.self, from: Data(json.utf8))
        #expect(book.recipes.map(\.title) == ["Porridge"])
        #expect(book.cupboard == ["salt"])
    }

    @Test func theVaultKeepsMealsAndOlderVaultsStillOpen() throws {
        var vault = Vault()
        #expect(vault.meals.isEmpty)
        try vault.meals.save(pie)
        vault.meals.plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: family), on: monday, at: .dinner)
        let read = try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault))
        #expect(read.meals == vault.meals)
        // A vault written before meals existed.
        let older = try JSONDecoder().decode(Vault.self, from: Data(#"{"version":1}"#.utf8))
        #expect(older.meals.isEmpty)
        // A backup carries the recipe book to another device.
        #expect(vault.forAnotherDevice().meals == vault.meals)
    }
}

@Suite("Meal days and lines")
struct MealDayTests {
    private var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }
    private let people = [FamilyProfile(id: alex, name: "Alex"), FamilyProfile(id: jo, name: "Jo"),
                          FamilyProfile(id: sam, name: "Sam", stage: .child), FamilyProfile(id: robin, name: "Robin", stage: .child)]

    @Test func aDayStampsAndReadsBack() {
        let date = london.date(from: DateComponents(year: 2027, month: 1, day: 5, hour: 23, minute: 30))!
        #expect(MealDay.stamp(date, calendar: london) == "2027-01-05")
        #expect(MealDay.date("2027-01-05", calendar: london) == london.startOfDay(for: date))
        #expect(MealDay.date("2027-02-30", calendar: london) == nil)
        #expect(MealDay.date("tomorrow", calendar: london) == nil)
    }

    @Test func aWeekStartsOnTheCalendarsFirstDay() {
        let wednesday = london.date(from: DateComponents(year: 2027, month: 1, day: 6))!
        #expect(MealDay.week(of: wednesday, calendar: london) == ["2027-01-04", "2027-01-05", "2027-01-06", "2027-01-07",
                                                                  "2027-01-08", "2027-01-09", "2027-01-10"])
        #expect(MealDay.week(of: wednesday, offset: 1, calendar: london).first == "2027-01-11")
        #expect(MealDay.week(of: wednesday, offset: -1, calendar: london).last == "2027-01-03")
    }

    @Test func onePersonsLinesSayWhoTheyShareWith() {
        var book = MealBook()
        book.plan.add(Dish(title: "Porridge", eaters: [alex]), on: monday, at: .breakfast)
        book.plan.add(Dish(title: "Soup", eaters: [alex, sam]), on: monday, at: .lunch)
        book.plan.add(Dish(title: "Cottage pie", eaters: family), on: monday, at: .dinner)
        let lines = book.lines(on: monday, for: alex, people: people)
        #expect(lines.map(\.title) == ["Porridge", "Soup", "Cottage pie"])
        #expect(lines.map(\.shared) == [false, true, true])
        #expect(lines.map(\.with) == [nil, "With Sam", "With everyone"])
        #expect(lines[2].spoken == "Dinner: Cottage pie, shared with everyone")
        #expect(lines[0].spoken == "Breakfast: Porridge")
    }

    @Test func withNoPersonEveryDishIsListedWithWhoItIsFor() {
        var book = MealBook()
        book.plan.add(Dish(title: "Salad", eaters: [alex]), on: wednesday, at: .dinner)
        book.plan.add(Dish(title: "Pasta", eaters: [sam, robin]), on: wednesday, at: .dinner)
        book.plan.add(Dish(title: "Roast", eaters: family), on: tuesday, at: .dinner)
        let lines = book.lines(on: wednesday, for: nil, people: people)
        #expect(lines.map(\.with) == ["For Alex", "For Sam and Robin"])
        #expect(lines.map(\.shared) == [false, true])
        #expect(book.lines(on: tuesday, for: nil, people: people)[0].with == "For everyone")
    }

    @Test func repeatingAWeekReplacesWhatWasThere() {
        var book = MealBook()
        book.plan.add(Dish(title: "Chilli", eaters: family), on: monday, at: .dinner)
        book.plan.add(Dish(title: "Old plan", eaters: family), on: "2027-01-12", at: .dinner)
        book.repeatWeek(from: [monday, tuesday], onto: ["2027-01-11", "2027-01-12"])
        #expect(book.plan.meal(on: "2027-01-11", at: .dinner)?.dishes[0].title == "Chilli")
        #expect(book.plan.meal(on: "2027-01-12", at: .dinner) == nil)
        #expect(book.plan.meal(on: monday, at: .dinner) != nil)
    }

    @Test func forgettingAPersonTakesThemOffThePlan() {
        var book = MealBook(thisPerson: sam)
        book.plan.add(Dish(title: "Pie", eaters: family, portions: [sam: 0.75], swaps: [DishSwap(eaters: [sam], title: "Veggie pie")]),
                      on: monday, at: .dinner)
        book.plan.add(Dish(title: "Toast", eaters: [sam]), on: monday, at: .breakfast)
        book.forget(person: sam)
        #expect(book.thisPerson == nil)
        #expect(book.plan.meal(on: monday, at: .breakfast) == nil)
        let pie = book.plan.meal(on: monday, at: .dinner)?.dishes[0]
        #expect(pie?.eaters == [alex, jo, robin])
        #expect(pie?.swaps.isEmpty == true)
        #expect(pie?.portions[sam] == nil)
    }

    @Test func aDishWithNobodyNamedBuysTheRecipeAsItStands() {
        let pie = recipe("Cottage pie", "500 g mince")
        var plan = MealPlan()
        plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: []), on: monday, at: .dinner)
        let needs = GroceryBuilder.needs(for: plan, days: [monday], recipes: [pie])
        #expect(needs.toBuy.first?.amount.text == "500 g")
    }
}

@Suite("Shopping from the plan")
struct MealShoppingTests {
    private let pie = recipe("Cottage pie", "500 g mince", "1 kg potatoes", "2 onions", "salt")
    private let people = [FamilyProfile(id: alex, name: "Alex"), FamilyProfile(id: jo, name: "Jo"),
                          FamilyProfile(id: sam, name: "Sam", stage: .child), FamilyProfile(id: robin, name: "Robin", stage: .child)]

    private func book() throws -> MealBook {
        var book = MealBook()
        try book.save(pie)
        book.plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: family), on: monday, at: .dinner)
        return book
    }

    @Test func childrenAreHalfUnlessSettingsSaysOtherwise() throws {
        var book = try book()
        // Two adults and two children: three portions of a recipe for four.
        #expect(book.proposal(for: [monday], people: people).needs.toBuy.first { $0.key == "mince" }?.amount.text == "375 g")
        book.portions.set(PortionChoice.one.rawValue, for: sam)
        #expect(book.portionSizes(people: people).size(for: sam) == 1)
        #expect(book.portionSizes(people: people).size(for: robin) == 0.5)
        #expect(book.proposal(for: [monday], people: people).needs.toBuy.first { $0.key == "mince" }?.amount.text == "440 g")
        #expect(PortionChoice.nearest(to: 0.6) == .half)
        #expect(PortionChoice.nearest(to: 1.4) == .oneAndAHalf)
    }

    @Test func theProposalChangesNothingUntilItIsApplied() throws {
        var book = try book()
        let proposal = book.proposal(for: [monday], people: people)
        #expect(proposal.diff.summary == "Add 4 items")
        #expect(book.list.items.isEmpty)
        book.list.apply(proposal.diff)
        #expect(book.list.summary == "4 to buy")
        #expect(book.proposal(for: [monday], people: people).diff.isEmpty)
    }

    @Test func theCupboardHoldsEachStapleOnce() throws {
        var book = try book()
        let added = [" Salt ", "salt", "  ", "Onions"].map { book.addToCupboard($0) }
        #expect(added == [true, false, false, true])
        #expect(book.cupboard == ["Onions", "Salt"])
        let proposal = book.proposal(for: [monday], people: people)
        #expect(Set(proposal.needs.toBuy.map(\.key)) == ["mince", "potato"])
        #expect(Set(proposal.needs.inCupboard.map(\.key)) == ["salt", "onion"])
        book.removeFromCupboard("onion")
        #expect(book.cupboard == ["Salt"])
    }

    @Test func theListGroupsWhatIsLeftByAisle() throws {
        var book = try book()
        book.list.apply(book.proposal(for: [monday], people: people).diff)
        book.list.add("Loo roll", reason: .added(by: "Alex"))
        let mince = book.list.items.first { $0.key == "mince" }!
        book.list.tick(mince.id)
        #expect(book.list.toBuyByAisle.map(\.aisle) == [.fruitAndVeg, .tinsAndDry, .household])
        #expect(book.list.toBuyByAisle[0].items.map(\.name) == ["Onion", "Potatoes"])
        #expect(book.list.bought.map(\.name) == ["Mince"])
        #expect(book.list.summary == "4 to buy")
        book.list.remove(mince.id)
        #expect(book.list.bought.isEmpty)
        #expect(GroceryList().summary == "Empty")
    }

    @Test func anItemSaysWhyItIsThere() throws {
        var book = try book()
        let soup = recipe("Soup", "1 onion")
        try book.save(soup)
        book.plan.add(Dish(recipeID: soup.id, title: "Soup", eaters: family), on: tuesday, at: .lunch)
        book.list.apply(book.proposal(for: [monday, tuesday], people: people).diff)
        book.list.add("onions", reason: .added(by: "Jo"))
        let onion = book.list.items.first { $0.key == "onion" }!
        #expect(onion.why(calendar: .current) == "For Cottage pie and Soup. Added by Jo")
        var plain = GroceryList()
        plain.add("Loo roll", reason: .added(by: nil))
        #expect(plain.items[0].why(calendar: .current) == "Added by hand")
    }
}

@Suite("Shop links and settings")
struct GroceryLinkTests {
    @Test func eachShopWithASearchGetsItsOwnAddress() {
        let expected: [(ShopID, String)] = [
            (.tesco, "https://www.tesco.com/shop/en-GB/search?query=oat%20milk"),
            (.sainsburys, "https://www.sainsburys.co.uk/groceries/search?searchTerm=oat%20milk"),
            (.asda, "https://www.asda.com/groceries/search/oat%20milk"),
            (.morrisons, "https://groceries.morrisons.com/search?q=oat%20milk"),
            (.waitrose, "https://www.waitrose.com/ecom/shop/search?searchTerm=oat%20milk"),
            (.ocado, "https://www.ocado.com/search?q=oat%20milk"),
            (.iceland, "https://www.iceland.co.uk/search?q=oat%20milk"),
            (.aldi, "https://www.aldi.co.uk/results?q=oat%20milk"),
            (.lidl, "https://www.lidl.co.uk/q/search?q=oat%20milk"),
            (.amazonFresh, "https://www.amazon.co.uk/s?k=oat%20milk")
        ]
        for (shop, address) in expected {
            #expect(GroceryLink.url(for: "oat milk", at: shop)?.absoluteString == address, "\(shop.name)")
        }
    }

    @Test func aNameCannotBreakOutOfItsPlaceInTheAddress() {
        let tricky = "salt & vinegar/crisps?x=1#top + more"
        let tesco = GroceryLink.url(for: tricky, at: .tesco)
        #expect(tesco?.host == "www.tesco.com")
        #expect(URLComponents(url: tesco!, resolvingAgainstBaseURL: false)?.queryItems?.count == 1)
        #expect(URLComponents(url: tesco!, resolvingAgainstBaseURL: false)?.queryItems?.first?.value == tricky)
        #expect(tesco?.fragment == nil)
        let asda = GroceryLink.url(for: tricky, at: .asda)
        #expect(asda?.host == "www.asda.com")
        #expect(asda?.query == nil)
        #expect(asda?.fragment == nil)
        #expect(asda?.pathComponents.count == 4)
    }

    @Test func shopsWithNoSearchGetNoLink() {
        #expect(GroceryLink.url(for: "mince", at: .coop) == nil)
        #expect(GroceryLink.url(for: "mince", at: .custom("Butcher")) == nil)
        #expect(GroceryLink.url(for: "  ", at: .tesco) == nil)
        #expect(!GroceryLink.canSearch(.coop))
        #expect(GroceryLink.canSearch(.waitrose))
        // M&S food is sold online through Ocado.
        #expect(GroceryLink.url(for: "mince", at: .marksAndSpencer)?.host == "www.ocado.com")
        #expect(GroceryLink.searchName(for: .marksAndSpencer) == "Ocado")
    }

    @Test func settingARuleReplacesTheOneBefore() {
        var rules = ShopRules(shops: [.tesco, .waitrose, .asda])
        rules.setRule(.everythingElse, shops: [.tesco])
        rules.setRule(.aisle, Aisle.fruitAndVeg.rawValue, shops: [.waitrose])
        rules.setRule(.aisle, Aisle.fruitAndVeg.rawValue, shops: [.asda])
        #expect(rules.rules.count == 2)
        #expect(rules.rule(.aisle, Aisle.fruitAndVeg.rawValue)?.shops == [.asda])
        rules.setRule(.nameBrands, shops: [.tesco, .asda], cheapest: true)
        #expect(rules.rule(.nameBrands)?.cheapest == true)
        // One shop can't be the cheapest of anything, and a shop the family doesn't use can't be chosen.
        rules.setRule(.nameBrands, shops: [.tesco, .ocado], cheapest: true)
        #expect(rules.rule(.nameBrands)?.shops == [.tesco])
        #expect(rules.rule(.nameBrands)?.cheapest == false)
        rules.setRule(.aisle, Aisle.fruitAndVeg.rawValue, shops: [])
        #expect(rules.rule(.aisle, Aisle.fruitAndVeg.rawValue) == nil)
    }

    @Test func droppingAShopDropsTheRulesThatNamedOnlyIt() {
        var rules = ShopRules(shops: [.tesco, .waitrose, .asda])
        rules.setRule(.everythingElse, shops: [.tesco])
        rules.setRule(.aisle, Aisle.fruitAndVeg.rawValue, shops: [.waitrose])
        rules.setRule(.nameBrands, shops: [.tesco, .waitrose], cheapest: true)
        rules.setUsed(.waitrose, false)
        #expect(rules.shops == [.tesco, .asda])
        #expect(rules.rule(.aisle, Aisle.fruitAndVeg.rawValue) == nil)
        #expect(rules.rule(.nameBrands)?.shops == [.tesco])
        #expect(rules.rule(.nameBrands)?.cheapest == false)
        rules.setUsed(.ocado, true)
        rules.setUsed(.ocado, true)
        #expect(rules.shops == [.tesco, .asda, .ocado])
    }

    @Test func aBrandMakesAnItemANameBrand() {
        var list = GroceryList()
        let beans = list.add("baked beans", reason: .added(by: nil))!
        var rules = ShopRules(shops: [.tesco, .asda])
        rules.setRule(.everythingElse, shops: [.tesco])
        rules.setRule(.nameBrands, shops: [.asda])
        #expect(rules.placement(for: list.items[0]).shop == .tesco)
        list.setBrand(" Heinz ", for: beans.id)
        #expect(list.items[0].brand == "Heinz")
        #expect(rules.placement(for: list.items[0]).shop == .asda)
        list.setBrand("", for: beans.id)
        #expect(list.items[0].brand == nil)
    }
}

@Suite("Allergy and diet checks")
struct AllergenTests {
    private func person(_ id: UUID, _ name: String, allergies: [String] = [], food: [String] = [], dislikes: [String] = []) -> FamilyProfile {
        FamilyProfile(id: id, name: name, stage: .child, allergies: allergies.map { ProfileTag(text: $0) },
                      food: food.map { ProfileTag(text: $0) }, dislikes: dislikes.map { ProfileTag(text: $0) })
    }

    @Test func aNamePointsToItsAllergens() {
        #expect(Allergen.found(in: "butter") == [.milk: .contains])
        #expect(Allergen.found(in: "Cheddar cheese") == [.milk: .contains])
        #expect(Allergen.found(in: "plain flour") == [.cereals: .contains])
        #expect(Allergen.found(in: "king prawns") == [.crustaceans: .contains])
        #expect(Allergen.found(in: "eggs") == [.eggs: .contains])
        #expect(Allergen.found(in: "tahini") == [.sesame: .contains])
        #expect(Allergen.found(in: "carrots").isEmpty)
    }

    @Test func phrasesAreReadBeforeTheirWords() {
        // Peanut butter is peanuts, not milk.
        #expect(Allergen.found(in: "peanut butter") == [.peanuts: .contains])
        #expect(Allergen.found(in: "coconut milk").isEmpty)
        #expect(Allergen.found(in: "almond milk") == [.treeNuts: .contains])
        #expect(Allergen.found(in: "butter beans").isEmpty)
        #expect(Allergen.found(in: "butternut squash").isEmpty)
        #expect(Allergen.found(in: "ground nutmeg").isEmpty)
        #expect(Allergen.found(in: "soy sauce") == [.soya: .contains, .cereals: .contains])
        #expect(Allergen.found(in: "Worcestershire sauce") == [.fish: .contains])
        #expect(Allergen.found(in: "egg noodles") == [.eggs: .contains, .cereals: .contains])
    }

    @Test func madeFoodsOftenContain() {
        #expect(Allergen.found(in: "pesto") == [.milk: .often, .treeNuts: .often])
        #expect(Allergen.found(in: "pork sausages")[.cereals] == .often)
        // Sure beats likely when both are said of one food.
        #expect(Allergen.found(in: "mayonnaise")[.eggs] == .contains)
        #expect(Allergen.found(in: "mayonnaise")[.mustard] == .often)
    }

    @Test func aProfilesTagNamesItsAllergens() {
        #expect(Allergen.named(by: "nuts") == [.treeNuts, .peanuts])
        #expect(Allergen.named(by: "Tree nuts") == [.treeNuts])
        #expect(Allergen.named(by: "peanut allergy") == [.peanuts])
        #expect(Allergen.named(by: "Dairy") == [.milk])
        #expect(Allergen.named(by: "lactose intolerant") == [.milk])
        #expect(Allergen.named(by: "coeliac") == [.cereals])
        #expect(Allergen.named(by: "shellfish") == [.crustaceans, .molluscs])
        #expect(Allergen.named(by: "kiwi").isEmpty)
    }

    @Test func anAllergyOnAProfileWarnsForThatPersonOnly() throws {
        var book = MealBook()
        let satay = recipe("Satay noodles", "200 g egg noodles", "2 tbsp peanut butter", "1 carrot")
        try book.save(satay)
        let dish = Dish(recipeID: satay.id, title: "Satay noodles", eaters: [alex, sam])
        let people = [person(alex, "Alex"), person(sam, "Sam", allergies: ["nuts"])]
        let warnings = MealCheck.warnings(for: dish, in: book, people: people)
        #expect(warnings.map(\.text) == ["Sam: peanut butter contains peanuts (nuts)."])
        #expect(warnings.allSatisfy { $0.person == sam && $0.isSerious })
    }

    @Test func findingNothingIsNeverCalledSafe() {
        #expect(MealCheck.nothingFound.contains("isn't the same as safe"))
        #expect(MealCheck.nothingFound.contains("read the label"))
        let dish = Dish(title: "Baked potatoes", eaters: [alex, sam])
        let allergic = person(sam, "Sam", allergies: ["nuts"])
        #expect(MealCheck.allergyMatters(for: [dish], people: [person(alex, "Alex"), allergic]))
        // Not at this meal, or no allergy on a profile: nothing to say.
        #expect(!MealCheck.allergyMatters(for: [Dish(title: "Baked potatoes", eaters: [alex])], people: [allergic]))
        #expect(!MealCheck.allergyMatters(for: [dish], people: [person(alex, "Alex"), person(sam, "Sam")]))
    }

    @Test func moreEverydayFoodsAreKnown() {
        #expect(Allergen.found(in: "porridge oats")[.cereals] == .contains)
        #expect(Allergen.found(in: "porridge")[.cereals] == .contains)
        #expect(Allergen.found(in: "tagliatelle")[.cereals] == .contains)
        #expect(Allergen.found(in: "buttermilk")[.milk] == .contains)
        #expect(Allergen.found(in: "satay sauce")[.peanuts] == .often)
    }

    @Test func aSwapThatLeavesTheFoodOutClearsTheWarning() throws {
        var book = MealBook()
        let mash = recipe("Sausages and mash", "8 sausages", "1 kg potatoes", "50 g butter")
        try book.save(mash)
        let people = [person(alex, "Alex"), person(sam, "Sam", allergies: ["dairy"])]
        var dish = Dish(recipeID: mash.id, title: "Sausages and mash", eaters: [alex, sam])
        #expect(MealCheck.warnings(for: dish, in: book, people: people).map(\.text) == ["Sam: butter contains milk (dairy)."])
        dish.swaps = [DishSwap(eaters: [sam], title: "Mash with oil", without: ["butter"], with: [Ingredient(name: "olive oil")])]
        #expect(MealCheck.warnings(for: dish, in: book, people: people).isEmpty)
        // And what the swap adds is checked too.
        dish.swaps = [DishSwap(eaters: [sam], title: "Cheesy mash", without: ["butter"], with: [Ingredient(name: "cheddar")])]
        #expect(MealCheck.warnings(for: dish, in: book, people: people).map(\.text) == ["Sam: cheddar contains milk (dairy)."])
    }

    @Test func aDishWithNoRecipeIsNotChecked() {
        let book = MealBook()
        let dish = Dish(title: "Takeaway", eaters: [alex, sam])
        let people = [person(alex, "Alex"), person(sam, "Sam", allergies: ["nuts", "egg"])]
        let warnings = MealCheck.warnings(for: dish, in: book, people: people)
        #expect(warnings.map(\.text) == ["Sam: Takeaway has no recipe, so it isn't checked for nuts or egg."])
        #expect(warnings[0].kind == .notChecked)
        #expect(warnings[0].isSerious)
    }

    @Test func leftoversAreCheckedAsTheDishTheyCameFrom() throws {
        var book = MealBook()
        let korma = recipe("Korma", "400 g chicken", "50 g ground almonds")
        try book.save(korma)
        let dinner = Dish(recipeID: korma.id, title: "Korma", eaters: [alex])
        book.plan.add(dinner, on: monday, at: .dinner)
        let lunch = Dish(title: "Korma", eaters: [sam], leftoverOf: dinner.id)
        let people = [person(sam, "Sam", allergies: ["tree nuts"])]
        #expect(MealCheck.warnings(for: lunch, in: book, people: people).map(\.text) == ["Sam: ground almonds contains tree nuts (tree nuts)."])
    }

    @Test func anAllergyOutsideTheFourteenIsMatchedByItsWord() throws {
        var book = MealBook()
        let salad = recipe("Fruit salad", "2 kiwis", "1 apple")
        try book.save(salad)
        let dish = Dish(recipeID: salad.id, title: "Fruit salad", eaters: [sam])
        let warnings = MealCheck.warnings(for: dish, in: book, people: [person(sam, "Sam", allergies: ["Kiwi"])])
        #expect(warnings.map(\.text) == [
            "Sam: kiwi (Kiwi).",
            "Sam: Not checked: Kiwi, which isn't one of the 14 allergens. Only foods named Kiwi are found, so read the labels."
        ])
        #expect(warnings.map(\.kind) == [.allergy, .notKnown])
        // Found by its word in the ingredients, so the loud mark stays.
        #expect(MealCheck.isSerious(dish, in: book, people: [person(sam, "Sam", allergies: ["Kiwi"])]))
    }

    @Test func anAllergyOutsideTheFourteenAloneIsAQuietLine() throws {
        var book = MealBook()
        let toast = recipe("Beans on toast", "1 tin baked beans", "2 slices bread")
        try book.save(toast)
        let dish = Dish(recipeID: toast.id, title: "Beans on toast", eaters: [sam])
        let people = [person(sam, "Sam", allergies: ["Kiwi"])]
        let warnings = MealCheck.warnings(for: dish, in: book, people: people)
        #expect(warnings.map(\.kind) == [.notKnown])
        #expect(!warnings.contains { $0.isSerious })
        #expect(!MealCheck.isSerious(dish, in: book, people: people))
        book.plan.add(dish, on: monday, at: .dinner)
        #expect(book.lines(on: monday, for: nil, people: people).map(\.checkAllergies) == [false])
        // With no recipe, an allergy outside the 14 alone is still only a quiet line.
        let takeaway = Dish(title: "Takeaway", eaters: [sam])
        let unread = MealCheck.warnings(for: takeaway, in: book, people: people)
        #expect(unread.map(\.text).contains("Sam: Takeaway has no recipe, so it isn't checked for Kiwi."))
        #expect(!MealCheck.isSerious(takeaway, in: book, people: people))
    }

    // MARK: Fourth pass: what the check misses, it says it missed

    @Test func plainWordFormsAreMatched() {
        #expect(Allergen.found(in: "oats")[.cereals] == .contains)
        #expect(Allergen.found(in: "rolled oats")[.cereals] == .contains)
        #expect(Allergen.found(in: "eggy bread")[.eggs] == .contains)
        #expect(Allergen.found(in: "nutty granola")[.treeNuts] == .contains)
        #expect(Allergen.found(in: "breaded chicken")[.cereals] == .contains)
        #expect(Allergen.found(in: "creamy sauce")[.milk] == .contains)
        #expect(Allergen.found(in: "cookies")[.cereals] == .contains)
        // A rolled joint isn't a bread roll.
        #expect(Allergen.found(in: "rolled lamb shoulder").isEmpty)
        #expect(Allergen.named(by: "oats") == [.cereals])
    }

    @Test func textInBracketsOrAfterACommaIsRead() throws {
        #expect(Allergen.found(in: "pesto (contains pine nuts)")[.treeNuts] == .contains)
        #expect(Allergen.found(in: "biscuits, with milk chocolate")[.milk] == .contains)
        // The parser puts both into the note, and the check reads the note.
        var book = MealBook()
        let snack = Recipe(title: "Snack plate", ingredients: [
            try #require(IngredientParser.ingredient(from: "2 tbsp pesto (contains pine nuts)")),
            try #require(IngredientParser.ingredient(from: "4 biscuits, with milk chocolate"))
        ])
        try book.save(snack)
        let dish = Dish(recipeID: snack.id, title: "Snack plate", eaters: [sam])
        let people = [person(sam, "Sam", allergies: ["tree nuts", "dairy"])]
        let texts = MealCheck.warnings(for: dish, in: book, people: people).map(\.text)
        #expect(texts.contains("Sam: pesto, contains pine nuts contains tree nuts (tree nuts)."))
        #expect(texts.contains("Sam: biscuit, with milk chocolate contains milk (dairy)."))
    }

    @Test func aBrandIsReadToo() throws {
        var book = MealBook()
        let toast = Recipe(title: "Toast", ingredients: [Ingredient(name: "spread", brand: "Nutella")])
        try book.save(toast)
        let dish = Dish(recipeID: toast.id, title: "Toast", eaters: [sam])
        let texts = MealCheck.warnings(for: dish, in: book, people: [person(sam, "Sam", allergies: ["nuts"])]).map(\.text)
        #expect(texts.contains("Sam: spread, Nutella contains tree nuts (nuts)."))
    }

    @Test(arguments: [
        ("buttermilk", Allergen.milk), ("whey", .milk), ("mayo", .eggs), ("satay sauce", .peanuts), ("mixed nuts", .treeNuts),
        ("Nutella", .treeNuts), ("panko breadcrumbs", .cereals), ("tagliatelle", .cereals), ("orzo", .cereals),
        ("sourdough", .cereals), ("gouda", .milk), ("tzatziki", .milk), ("halloumi", .milk), ("crumpets", .cereals),
        ("pitta", .cereals), ("hake", .fish), ("crabsticks", .crustaceans), ("king prawns", .crustaceans),
        ("squid rings", .molluscs), ("mussels", .molluscs), ("edamame beans", .soya), ("tamari", .soya),
        ("dijon", .mustard), ("celeriac", .celery), ("tahini", .sesame), ("halva", .sesame), ("lupin flour", .lupin),
        ("sultanas", .sulphites), ("aioli", .eggs), ("hollandaise", .eggs), ("pavlova", .eggs), ("monkey nuts", .peanuts),
        ("doughnuts", .cereals), ("quark", .milk), ("pecorino", .milk), ("cashews", .treeNuts)
    ])
    func everydayUKFoodsAreKnown(name: String, allergen: Allergen) {
        #expect(Allergen.found(in: name)[allergen] != nil)
    }

    @Test func mixedNutsMayHavePeanutsAndCoconutMilkStaysClear() {
        #expect(Allergen.found(in: "mixed nuts")[.peanuts] == .often)
        #expect(Allergen.found(in: "Nutella")[.milk] == .often)
        #expect(Allergen.found(in: "coconut milk").isEmpty)
        #expect(Allergen.found(in: "rice flour").isEmpty)
    }

    @Test func freeOfIsNeverAnAllClear() {
        #expect(Allergen.found(in: "gluten free pasta")[.cereals] == .traces)
        #expect(Allergen.found(in: "dairy free cheese")[.milk] == .traces)
        #expect(Allergen.found(in: "vegan mayo")[.eggs] == .traces)
    }

    @Test func anIngredientTheCheckDoesntKnowIsListedAsNotChecked() throws {
        var book = MealBook()
        let stir = recipe("Stir fry", "1 jar stir fry sauce", "200 g gochujang", "2 carrots", "300 g chicken")
        try book.save(stir)
        let dish = Dish(recipeID: stir.id, title: "Stir fry", eaters: [sam])
        let warnings = MealCheck.warnings(for: dish, in: book, people: [person(sam, "Sam", allergies: ["sesame"])])
        #expect(warnings.map(\.text) == ["Sam: Not checked: stir fry sauce, gochujang. Read their labels for sesame."])
        // A quiet line inside the dish, not the loud mark on the plan.
        #expect(warnings.allSatisfy { $0.kind == .notKnown && !$0.isSerious })
        #expect(!MealCheck.isSerious(dish, in: book, people: [person(sam, "Sam", allergies: ["sesame"])]))
        #expect(MealCheck.summary(for: dish, in: book, people: [person(sam, "Sam", allergies: ["sesame"])]) == MealCheck.nothingFound)
        #expect(MealCheck.seriousDishes(on: [], in: book, people: []).isEmpty)
        #expect(Allergen.recognises("carrots"))
        #expect(Allergen.recognises("sweet potato"))
        #expect(Allergen.recognises("mixed herbs"))
        #expect(!Allergen.recognises("curry sauce"))
        #expect(!Allergen.recognises("gochujang"))
    }

    @Test func aDishWithNoRecipeIsReadByItsName() {
        let dish = Dish(title: "Takeaway satay", eaters: [sam])
        let texts = MealCheck.warnings(for: dish, in: MealBook(), people: [person(sam, "Sam", allergies: ["peanuts"])]).map(\.text)
        #expect(texts.contains("Sam: Takeaway satay, by its name, often contains peanuts (peanuts)."))
        #expect(texts.contains("Sam: Takeaway satay has no recipe, so it isn't checked for peanuts."))
    }

    @Test func aRecipesNameIsReadWhenItIsTheAllergen() throws {
        var book = MealBook()
        let curry = recipe("Prawn curry", "1 onion", "400 g tinned tomatoes")
        try book.save(curry)
        let dish = Dish(recipeID: curry.id, title: "Prawn curry", eaters: [sam])
        let texts = MealCheck.warnings(for: dish, in: book, people: [person(sam, "Sam", allergies: ["shellfish"])]).map(\.text)
        #expect(texts == ["Sam: Prawn curry, by its name, contains crustaceans (shellfish)."])
    }

    @Test func aFoodTagThatMeansAnAllergyIsChecked() throws {
        let gluten = person(sam, "Sam", food: ["Gluten free"])
        let dairy = person(robin, "Robin", food: ["No dairy", "Loves cheese", "Vegetarian"])
        #expect(MealCheck.allergies(of: gluten) == ["Gluten free"])
        #expect(MealCheck.allergies(of: dairy) == ["No dairy"])
        var book = MealBook()
        let toast = recipe("Cheese on toast", "2 slices bread", "50 g cheddar")
        try book.save(toast)
        let dish = Dish(recipeID: toast.id, title: "Cheese on toast", eaters: [sam, robin])
        let warnings = MealCheck.warnings(for: dish, in: book, people: [gluten, dairy])
        #expect(warnings.map(\.text).contains("Sam: bread contains cereals with gluten (Gluten free)."))
        #expect(warnings.map(\.text).contains("Robin: cheddar contains milk (No dairy)."))
        #expect(MealCheck.allergyMatters(for: [dish], people: [gluten]))
    }

    @Test func aOneLineSummaryIsNeverAnAllClear() throws {
        var book = MealBook()
        let potatoes = recipe("Baked potatoes", "4 potatoes")
        try book.save(potatoes)
        let dish = Dish(recipeID: potatoes.id, title: "Baked potatoes", eaters: [alex, sam])
        #expect(MealCheck.summary(for: dish, in: book, people: [person(alex, "Alex")]) == nil)
        #expect(MealCheck.summary(for: dish, in: book, people: [person(sam, "Sam", allergies: ["nuts"])]) == MealCheck.nothingFound)
        let satay = recipe("Satay", "2 tbsp peanut butter")
        try book.save(satay)
        let risky = Dish(recipeID: satay.id, title: "Satay", eaters: [sam])
        let line = try #require(MealCheck.summary(for: risky, in: book, people: [person(sam, "Sam", allergies: ["nuts"])]))
        #expect(line.hasPrefix("Check for allergies: Sam: peanut butter contains peanuts"))
        #expect(line.hasSuffix("Read the label."))
    }

    @Test func todaysLinesCarryTheAllergyMark() throws {
        var book = MealBook()
        let satay = recipe("Satay", "2 tbsp peanut butter")
        try book.save(satay)
        let risky = Dish(recipeID: satay.id, title: "Satay", eaters: [sam])
        let fine = Dish(title: "Toast", eaters: [alex])
        book.plan.add(risky, on: monday, at: .dinner)
        book.plan.add(fine, on: monday, at: .breakfast)
        let people = [person(alex, "Alex"), person(sam, "Sam", allergies: ["peanuts"])]
        let everyone = book.lines(on: monday, for: nil, people: people)
        #expect(everyone.first { $0.dishID == risky.id }?.checkAllergies == true)
        #expect(everyone.first { $0.dishID == fine.id }?.checkAllergies == false)
        #expect(everyone.first { $0.dishID == risky.id }?.spoken.hasSuffix("Check for allergies") == true)
        let sams = book.lines(on: monday, for: sam, people: people)
        #expect(sams.map(\.checkAllergies) == [true])
    }

    @Test func dietsAndDislikesAreSofterNotes() throws {
        var book = MealBook()
        let pie = recipe("Cottage pie", "500 g mince", "2 onions", "200 g mushrooms")
        try book.save(pie)
        let dish = Dish(recipeID: pie.id, title: "Cottage pie", eaters: [sam, robin])
        let people = [person(sam, "Sam", food: ["Vegetarian"]), person(robin, "Robin", dislikes: ["mushrooms"])]
        let warnings = MealCheck.warnings(for: dish, in: book, people: people)
        #expect(warnings.map(\.text) == ["Sam: mince isn't vegetarian.", "Robin doesn't like mushrooms."])
        #expect(warnings.map(\.kind) == [.diet, .dislike])
        #expect(!warnings.contains { $0.isSerious })
    }

    @Test func dietsReadTheName() {
        #expect(Diet.named(by: "Vegetarian") == [.vegetarian])
        #expect(Diet.named(by: "doesn't eat pork") == [.noPork])
        #expect(Diet.named(by: "likes pork") == [])
        #expect(Diet.vegetarian.rulesOut("pork sausages"))
        #expect(!Diet.vegetarian.rulesOut("veggie sausages"))
        #expect(Diet.vegetarian.rulesOut("salmon fillet"))
        #expect(!Diet.pescatarian.rulesOut("salmon fillet"))
        #expect(Diet.vegan.rulesOut("butter"))
        #expect(Diet.vegan.rulesOut("honey"))
        #expect(!Diet.vegan.rulesOut("coconut milk"))
        #expect(Diet.noPork.rulesOut("smoked bacon"))
        #expect(!Diet.noPork.rulesOut("beef mince"))
    }

    @Test func thePlanMarksDishesWithAnAllergyWarning() throws {
        var book = MealBook()
        let satay = recipe("Satay", "2 tbsp peanut butter")
        try book.save(satay)
        let risky = Dish(recipeID: satay.id, title: "Satay", eaters: [sam])
        let fine = Dish(recipeID: satay.id, title: "Satay", eaters: [alex])
        book.plan.add(risky, on: monday, at: .dinner)
        book.plan.add(fine, on: tuesday, at: .dinner)
        let people = [person(alex, "Alex"), person(sam, "Sam", allergies: ["peanuts"])]
        #expect(MealCheck.seriousDishes(on: [monday, tuesday], in: book, people: people) == [risky.id])
        #expect(MealCheck.seriousDishes(on: [monday], in: book, people: [person(alex, "Alex")]).isEmpty)
    }
}

@Suite("Meals on the widget")
struct MealWidgetTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }

    private func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour)) ?? Date(timeIntervalSince1970: 0)
    }

    private var people: [FamilyProfile] {
        [FamilyProfile(id: alex, name: "Alex", stage: .adult), FamilyProfile(id: sam, name: "Sam", stage: .child)]
    }

    private var book: MealBook {
        var book = MealBook()
        book.plan.add(Dish(title: "Porridge", eaters: [sam]), on: monday, at: .breakfast)
        book.plan.add(Dish(title: "Toast", eaters: [alex]), on: monday, at: .breakfast)
        book.plan.add(Dish(title: "Cottage pie", eaters: [alex, sam]), on: monday, at: .dinner)
        book.plan.add(Dish(title: "Pancakes", eaters: [alex, sam]), on: tuesday, at: .breakfast)
        return book
    }

    @Test func mealsGoOutsideTheVaultOnlyAtDetails() {
        let now = at(4, 8)
        #expect(book.lockScreenMeals(people: people, level: .off, now: now, calendar: calendar) == nil)
        #expect(book.lockScreenMeals(people: people, level: .details, now: now, calendar: calendar) != nil)
        #expect(MealBook().lockScreenMeals(people: people, level: .summary, now: now, calendar: calendar) == nil)
        #expect(MealBook().lockScreenMeals(people: people, level: .details, now: now, calendar: calendar) == nil)
    }

    @Test func countsOnlyCarriesNumbersAndNoTitlesOrNames() throws {
        var book = book
        let whole = try #require(book.lockScreenMeals(people: people, level: .summary, now: at(4, 8), calendar: calendar))
        #expect(whole.items.isEmpty)
        #expect(whole.person == nil)
        #expect(whole.counts?[monday] == .init(planned: 3, shared: 1))
        #expect(WidgetMeals.countLine(whole, now: at(4, 8), calendar: calendar) == "3 meals planned, 1 shared")
        // Nothing in the file names a dish or a person.
        let text = String(decoding: try JSONEncoder().encode(whole), as: UTF8.self)
        #expect(!text.contains("Cottage") && !text.contains("Sam") && !text.contains("Alex"))
        #expect(WidgetMeals.upcoming(whole, person: "Sam", now: at(4, 8), calendar: calendar).isEmpty)

        book.thisPerson = alex
        let own = try #require(book.lockScreenMeals(people: people, level: .summary, now: at(4, 8), calendar: calendar))
        #expect(own.counts?[monday] == .init(planned: 2, shared: 1))
        #expect(own.counts?[tuesday] == .init(planned: 1, shared: 1))
        #expect(WidgetMeals.countLine(own, now: at(5, 8), calendar: calendar) == "1 meal planned, 1 shared")
        #expect(WidgetMeals.countLine(own, now: at(9, 8), calendar: calendar) == nil)
    }

    @Test func theLargeWidgetCarriesOnIntoTomorrow() throws {
        let meals = try #require(book.lockScreenMeals(people: people, level: .details, now: at(4, 8), calendar: calendar))
        let rows = WidgetMeals.upcoming(meals, person: "Sam", now: at(4, 11), calendar: calendar, limit: 6, andTomorrow: true)
        #expect(rows.map(\.label) == ["Dinner", "Tomorrow, breakfast"])
    }

    @Test func eachPersonsMealsAreListedUnderTheirName() throws {
        var book = book
        book.thisPerson = sam
        let meals = try #require(book.lockScreenMeals(people: people, level: .details, now: at(4, 8), calendar: calendar))
        #expect(meals.person == "Sam")
        let sams = meals.items.filter { $0.person == "Sam" && $0.day == monday }
        #expect(sams.map(\.title) == ["Porridge", "Cottage pie"])
        #expect(sams.map(\.shared) == [false, true])
        #expect(sams.map(\.with) == [nil, "With Alex"])
        // Days past the third stay in the vault.
        #expect(Set(meals.items.map(\.day)) == [monday, tuesday])
        #expect(!meals.items.contains { $0.day < monday })
    }

    @Test func theWidgetShowsWhatIsStillToCome() throws {
        let meals = try #require(book.lockScreenMeals(people: people, level: .details, now: at(4, 8), calendar: calendar))
        let morning = WidgetMeals.upcoming(meals, person: "Sam", now: at(4, 8), calendar: calendar)
        #expect(morning.map(\.label) == ["Breakfast", "Dinner"])
        #expect(morning.map(\.title) == ["Porridge", "Cottage pie"])
        #expect(morning.map(\.shared) == [false, true])
        #expect(morning[1].spoken == "Dinner: Cottage pie, shared with Alex")
        // Breakfast is over at ten.
        #expect(WidgetMeals.upcoming(meals, person: "Sam", now: at(4, 11), calendar: calendar).map(\.title) == ["Cottage pie"])
        // After dinner, tomorrow's.
        let night = WidgetMeals.upcoming(meals, person: "Sam", now: at(4, 22), calendar: calendar)
        #expect(night.map(\.label) == ["Tomorrow, breakfast"])
        #expect(night.map(\.title) == ["Pancakes"])
        #expect(WidgetMeals.upcoming(meals, person: "Sam", now: at(4, 8), calendar: calendar, limit: 1).count == 1)
    }

    @Test func aWidgetForEveryoneShowsThisDevicesPersonOrTheWholePlan() throws {
        var book = book
        let whole = try #require(book.lockScreenMeals(people: people, level: .details, now: at(4, 8), calendar: calendar))
        let all = WidgetMeals.upcoming(whole, person: nil, now: at(4, 8), calendar: calendar)
        #expect(all.map(\.title) == ["Porridge", "Toast", "Cottage pie"])
        #expect(all.map(\.with) == ["For Sam", "For Alex", "For everyone"])
        book.thisPerson = alex
        let owned = try #require(book.lockScreenMeals(people: people, level: .details, now: at(4, 8), calendar: calendar))
        #expect(WidgetMeals.upcoming(owned, person: nil, now: at(4, 8), calendar: calendar).map(\.title) == ["Toast", "Cottage pie"])
        // The widget's own choice wins, whatever its case.
        #expect(WidgetMeals.upcoming(owned, person: "sam", now: at(4, 8), calendar: calendar).map(\.title) == ["Porridge", "Cottage pie"])
    }

    @Test func aPersonWithNoMealsShowsNoneAndNeverSomeoneElses() throws {
        let meals = try #require(book.lockScreenMeals(people: people, level: .details, now: at(4, 8), calendar: calendar))
        #expect(WidgetMeals.upcoming(meals, person: "Robin", now: at(4, 8), calendar: calendar).isEmpty)
        #expect(WidgetMeals.upcoming(nil, person: "Sam", now: at(4, 8), calendar: calendar).isEmpty)
    }

    @Test func theWidgetMovesOnWhenAMealIsOver() {
        let dates = WidgetMeals.changeDates(now: at(4, 8), until: at(4, 15), calendar: calendar)
        #expect(dates == [at(4, 10), at(4, 14)])
    }

    @Test func anOlderSettingsFileStillLoads() throws {
        var settings = LockScreenSettings(level: .details)
        settings.meals = LockScreenMeals(person: "Sam", items: [LockScreenMeal(day: monday, slot: .dinner, person: "Sam", title: "Cottage pie", shared: true)])
        let data = try JSONEncoder().encode(settings)
        #expect(try JSONDecoder().decode(LockScreenSettings.self, from: data) == settings)
        let old = try JSONEncoder().encode(LockScreenSettings(level: .details))
        #expect(try JSONDecoder().decode(LockScreenSettings.self, from: old).meals == nil)
    }
}

@Suite("Outside lists")
struct ListBridgeTests {
    private func list(_ names: String...) -> GroceryList {
        var list = GroceryList()
        for name in names { list.add(name, reason: .added(by: nil)) }
        return list
    }

    private func outside(_ access: OutsideListAccess = .bothWays, links: [String: UUID] = [:]) -> OutsideList {
        OutsideList(kind: .reminders, listID: "list-1", name: "Groceries", access: access, links: links)
    }

    /// Runs one sync as an adapter would, with the outside list held in memory.
    private func sync(_ link: inout OutsideList, _ list: inout GroceryList, _ open: inout [OutsideItem]) {
        let plan = ListBridge.plan(for: link, open: open, list: list)
        open.removeAll { plan.completeOutside.contains($0.id) }
        var added: [UUID: String] = [:]
        for item in plan.addOutside {
            let id = "r-\(open.count + 1)-\(item.key)"
            open.append(OutsideItem(id: id, text: item.line))
            added[item.id] = id
        }
        ListBridge.apply(plan, to: &link, list: &list, added: added)
    }

    @Test func offDoesNothing() {
        let plan = ListBridge.plan(for: outside(.off), open: [OutsideItem(id: "a", text: "milk")], list: list("Bread"))
        #expect(plan.isEmpty)
    }

    @Test func bothWaysMirrorsTheListAndBringsVoiceAddsIn() {
        var link = outside()
        var mine = list("Bread", "Eggs")
        var open = [OutsideItem(id: "a", text: "Milk")]
        sync(&link, &mine, &open)
        #expect(mine.items.map(\.name) == ["Bread", "Eggs", "Milk"])
        #expect(mine.items[2].reasons == [.outside(list: "Groceries")])
        #expect(Set(open.map(\.text)) == ["Milk", "Bread", "Eggs"])
        #expect(link.links.count == 3)
        // A second sync with nothing changed does nothing.
        #expect(ListBridge.plan(for: link, open: open, list: mine).isEmpty)
    }

    @Test func tickedOutsideIsTickedHere() {
        var link = outside()
        var mine = list("Bread", "Eggs")
        var open: [OutsideItem] = []
        sync(&link, &mine, &open)
        // Bread is ticked off in Reminders, so it is no longer among the open items.
        open.removeAll { $0.text == "Bread" }
        sync(&link, &mine, &open)
        #expect(mine.items.first { $0.name == "Bread" }?.ticked == true)
        #expect(mine.items.first { $0.name == "Eggs" }?.ticked == false)
        #expect(link.links.count == 1)
        // It isn't written out again while it stays ticked.
        #expect(ListBridge.plan(for: link, open: open, list: mine).isEmpty)
    }

    @Test func tickedOrRemovedHereIsTickedOutside() {
        var link = outside()
        var mine = list("Bread", "Eggs", "Jam")
        var open: [OutsideItem] = []
        sync(&link, &mine, &open)
        mine.tick(mine.items[0].id)
        mine.items.removeAll { $0.name == "Jam" }
        sync(&link, &mine, &open)
        #expect(open.map(\.text) == ["Eggs"])
        #expect(link.links.count == 1)
    }

    @Test func saidTwiceIsBoughtOnce() {
        var link = outside()
        var mine = list("Milk")
        var open = [OutsideItem(id: "a", text: "milk"), OutsideItem(id: "b", text: "Milk")]
        sync(&link, &mine, &open)
        #expect(mine.items.count == 1)
        // One outside line stands for it; the repeat is ticked off there, and nothing new is written.
        #expect(open.map(\.id) == ["a"])
        #expect(link.links == ["a": mine.items[0].id])
    }

    @Test func aSpokenAmountIsKept() {
        var link = outside()
        var mine = GroceryList()
        var open = [OutsideItem(id: "a", text: "2 pints of milk"), OutsideItem(id: "b", text: "loo roll")]
        sync(&link, &mine, &open)
        #expect(mine.items.map(\.line) == ["Milk, 1.14 l", "Loo roll"])
    }

    @Test func voiceAddsOnlyIsAnInbox() {
        var link = outside(.voiceAddsOnly)
        var mine = list("Bread")
        var open = [OutsideItem(id: "a", text: "Milk"), OutsideItem(id: "b", text: "bread")]
        sync(&link, &mine, &open)
        // Both are taken in and ticked off outside; nothing of Inglenook's is written there.
        #expect(open.isEmpty)
        #expect(mine.items.map(\.name) == ["Bread", "Milk"])
        #expect(link.links.isEmpty)
        #expect(ListBridge.plan(for: link, open: open, list: mine).isEmpty)
    }

    @Test func anItemTheAdapterCouldNotWriteIsTriedAgain() {
        var link = outside()
        var mine = list("Bread")
        let plan = ListBridge.plan(for: link, open: [], list: mine)
        ListBridge.apply(plan, to: &link, list: &mine, added: [:])
        #expect(link.links.isEmpty)
        #expect(ListBridge.plan(for: link, open: [], list: mine).addOutside.map(\.name) == ["Bread"])
    }

    @Test func theBookKeepsItsOutsideLists() throws {
        var book = MealBook()
        book.setOutsideList(.reminders, listID: "list-1", name: "Groceries", access: .bothWays)
        book.outsideLists[0].links = ["a": UUID()]
        let copy = try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book))
        #expect(copy == book)
        // Another list, or a narrower setting, forgets which items were which.
        book.setOutsideList(.reminders, listID: "list-2", name: "Shopping", access: .bothWays)
        #expect(book.outsideList(.reminders)?.links.isEmpty == true)
        #expect(book.outsideLists.count == 1)
        book.removeOutsideList(.reminders)
        #expect(book.outsideLists.isEmpty)
        // A book saved before outside lists existed still loads.
        #expect(try JSONDecoder().decode(MealBook.self, from: Data("{}".utf8)).outsideLists.isEmpty)
    }

    @Test func eachSettingSaysWhoSeesWhat() {
        #expect(OutsideListKind.reminders.sees(.bothWays).contains("Apple"))
        #expect(OutsideListKind.homeAssistant.sees(.bothWays).contains("Amazon"))
        #expect(OutsideListKind.reminders.sees(.voiceAddsOnly).contains("only what was said"))
    }
}

@Suite("Home Assistant to-do lists")
struct HomeAssistantToDoTests {
    @Test func addressesAreBuiltFromWhatTheUserTyped() throws {
        #expect(try HomeAssistantToDo.url(host: "homeassistant.local:8123", path: HomeAssistantToDo.statesPath).absoluteString
                == "http://homeassistant.local:8123/api/states")
        #expect(try HomeAssistantToDo.url(host: "https://home.example.org", path: HomeAssistantToDo.getItemsPath).absoluteString
                == "https://home.example.org/api/services/todo/get_items?return_response")
        #expect(throws: HomeAssistantError.badAddress) { try HomeAssistantToDo.url(host: "  ", path: "/api/states") }
    }

    @Test func onlyToDoListsAreKeptFromTheStates() throws {
        let states = Data("""
        [{"entity_id":"light.kitchen","state":"on","attributes":{"friendly_name":"Kitchen"}},
         {"entity_id":"todo.shopping_list","state":"2","attributes":{"friendly_name":"Shopping List"}},
         {"entity_id":"todo.alexa_shopping","state":"0","attributes":{}},
         {"entity_id":"todo.Bad Name","state":"0","attributes":{}}]
        """.utf8)
        let lists = try HomeAssistantToDo.lists(fromStates: states)
        #expect(lists.map(\.entity) == ["todo.shopping_list", "todo.alexa_shopping"])
        #expect(lists.map(\.name) == ["Shopping List", "todo.alexa_shopping"])
        #expect(throws: HomeAssistantError.unreadable) { try HomeAssistantToDo.lists(fromStates: Data("<html>".utf8)) }
    }

    @Test func onlyAToDoEntityCanBeNamed() {
        #expect(HomeAssistantToDo.isList("todo.shopping_list"))
        #expect(!HomeAssistantToDo.isList("script.open_garage"))
        #expect(!HomeAssistantToDo.isList("todo."))
        #expect(!HomeAssistantToDo.isList("todo.a b"))
    }

    @Test func openItemsAreReadFromTheReply() throws {
        let reply = Data("""
        {"changed_states":[],"service_response":{"todo.shopping_list":{"items":[
          {"summary":"milk","uid":"u1","status":"needs_action"},
          {"summary":"bread","uid":"u2","status":"completed"},
          {"summary":" loo  roll ","uid":"u3"}]}}}
        """.utf8)
        let items = try HomeAssistantToDo.items(fromReply: reply, entity: "todo.shopping_list")
        #expect(items == [OutsideItem(id: "u1", text: "milk"), OutsideItem(id: "u3", text: "loo roll")])
    }

    @Test func aReplyThatCannotBeReadIsNeverAnEmptyList() {
        #expect(throws: HomeAssistantError.unreadable) {
            try HomeAssistantToDo.items(fromReply: Data("oops".utf8), entity: "todo.shopping_list")
        }
        #expect(throws: HomeAssistantError.noSuchList) {
            try HomeAssistantToDo.items(fromReply: Data(#"{"service_response":{}}"#.utf8), entity: "todo.shopping_list")
        }
    }

    @Test func bodiesNameOnlyTheListAndTheItem() throws {
        let get = try #require(JSONSerialization.jsonObject(with: HomeAssistantToDo.getItemsBody(entity: "todo.x")) as? [String: Any])
        #expect(get["entity_id"] as? String == "todo.x")
        #expect(get["status"] as? [String] == ["needs_action"])
        #expect(String(decoding: HomeAssistantToDo.addItemBody(entity: "todo.x", text: "Milk, 2 l"), as: UTF8.self)
                == #"{"entity_id":"todo.x","item":"Milk, 2 l"}"#)
        #expect(String(decoding: HomeAssistantToDo.completeBody(entity: "todo.x", item: "u1"), as: UTF8.self)
                == #"{"entity_id":"todo.x","item":"u1","status":"completed"}"#)
    }

    @Test func addedLinesAreMatchedToTheirNewIDs() {
        let bread = UUID(), milk = UUID(), jam = UUID()
        let before = [OutsideItem(id: "u1", text: "milk")]
        let after = [OutsideItem(id: "u1", text: "milk"), OutsideItem(id: "u2", text: "bread"), OutsideItem(id: "u3", text: "Milk")]
        let found = HomeAssistantToDo.ids(forAdded: [(bread, "Bread"), (milk, "Milk"), (jam, "Jam")], before: before, after: after)
        // The milk that was already there isn't taken for the one just added, and what wasn't written has no id.
        #expect(found == [bread: "u2", milk: "u3"])
    }

    @Test func theTokenStaysOnThisDevice() {
        var vault = Vault.fresh
        vault.homeAssistantToken = "secret-token"
        #expect(vault.forAnotherDevice().homeAssistantToken.isEmpty)
        #expect(Vault.fresh.restoring(vault).homeAssistantToken.isEmpty)
        #expect(vault.restoring(Vault.fresh).homeAssistantToken == "secret-token")
    }

    @Test func homeAssistantIsOffUntilSwitchedOnAndNoBrainSeesIt() {
        let manifest = ConnectorManifest.manifest(for: .homeAssistant)
        #expect(manifest.status == .ready)
        #expect(manifest.maxCloudVisibility == .none)
        #expect(Vault.fresh.policy.grant(for: .homeAssistant).access == .off)
        var vault = Vault.fresh
        vault.homeAssistantHost = "homeassistant.local:8123"
        #expect(vault.networkGuard.allowedHosts.isEmpty)
    }
}

@Suite("Food tables")
struct FoodTableTests {
    private let tables = FoodTables.shared

    @Test func theTablesLoad() {
        #expect(tables.foods.count > 2800)
        let onion = tables.foods.first { $0.name == "Onions, raw" }
        #expect(onion?.per100g.kcal == 35)
        #expect(onion?.group == .fruitAndVeg)
    }

    @Test(arguments: [
        ("mince", "Beef, mince, raw"), ("red onion", "Onions, raw"), ("garlic cloves", "Garlic, raw"),
        ("chopped tomatoes", "Tomatoes, canned, whole contents"), ("olive oil", "Oil, olive"),
        ("plain flour", "Flour, wheat, white, plain, soft"), ("milk", "Milk, semi-skimmed, pasteurised, average"),
        ("eggs", "Eggs, chicken, whole, raw"), ("spaghetti", "Pasta, white, dried, raw"),
        ("chicken breasts", "Chicken, light meat, raw"), ("pork sausages", "Sausages, pork, raw"),
        ("salmon fillets", "Salmon, farmed, flesh only, raw"), ("frozen peas", "Peas, frozen, raw"),
        ("ham", "Ham"), ("kiwi", "Kiwi fruit, flesh only, raw"), ("porridge oats", "Porridge oats, unfortified")
    ])
    func anIngredientIsMatchedByName(name: String, food: String) {
        #expect(tables.food(for: name)?.name == food)
    }

    @Test func aMeatFreeVersionIsNeverCountedAsTheMeat() {
        #expect(tables.food(for: "veggie sausages") == nil)
        #expect(tables.food(for: "vegan burgers") == nil)
        #expect(tables.food(for: "Quorn mince")?.name == "Quorn, pieces, as purchased")
        #expect(tables.food(for: "") == nil)
        #expect(tables.food(for: "zzzz") == nil)
    }

    @Test func amountsBecomeGrams() throws {
        let onion = try #require(tables.food(for: "onion"))
        #expect(tables.grams(of: Ingredient(name: "mince", amount: 500, unit: .gram), food: onion) == 500)
        #expect(tables.grams(of: Ingredient(name: "milk", amount: 1, unit: .litre), food: onion) == 1000)
        // Two onions, as eaten: 150 g each, less the skin.
        let two = try #require(tables.grams(of: Ingredient(name: "onion", amount: 2), food: onion))
        #expect(two > 200 && two <= 300)
        #expect(tables.grams(of: Ingredient(name: "garlic", amount: 3, unit: .named("clove")), food: onion) == 12)
        #expect(tables.grams(of: Ingredient(name: "chopped tomatoes", amount: 1, unit: .named("tin")), food: onion) == 400)
        // No amount, or a jar of unknown size, can't be weighed.
        #expect(tables.grams(of: Ingredient(name: "salt"), food: onion) == nil)
        #expect(tables.grams(of: Ingredient(name: "pesto", amount: 1, unit: .named("jar")), food: onion) == nil)
        #expect(tables.grams(of: Ingredient(name: "dragon fruit", amount: 1), food: onion) == nil)
    }

    @Test func foodsSitOnTheEatwellGuide() {
        #expect(tables.food(for: "potatoes")?.group == .starchy)
        #expect(tables.food(for: "red lentils")?.group == .protein)
        #expect(tables.food(for: "red lentils")?.isPlant == true)
        #expect(tables.food(for: "cheddar")?.group == .dairy)
        #expect(tables.food(for: "olive oil")?.group == .oils)
        #expect(tables.food(for: "cumin")?.group == nil)
    }
}

@Suite("Tracking")
struct TrackingTests {
    private let adult = FamilyProfile(id: alex, name: "Alex", stage: .adult)
    private let child = FamilyProfile(id: sam, name: "Sam", stage: .child)

    private func bookWithAWeek() throws -> (MealBook, [String]) {
        var book = MealBook()
        let pie = recipe("Cottage pie", "500 g mince", "2 onions", "2 carrots", "1 kg potatoes", "1 pinch salt")
        let salmon = recipe("Salmon and rice", "4 salmon fillets", "300 g basmati rice", "200 g broccoli")
        let dal = recipe("Dal", "250 g red lentils", "1 onion", "1 tin chopped tomatoes", "200 g spinach")
        for item in [pie, salmon, dal] { try book.save(item) }
        let days = [monday, tuesday, "2027-01-06", "2027-01-07", "2027-01-08"]
        let menu = [pie, salmon, dal, pie, dal]
        for (day, cooked) in zip(days, menu) {
            book.plan.add(Dish(recipeID: cooked.id, title: cooked.title, eaters: [alex, sam]), on: day, at: .dinner)
        }
        return (book, days)
    }

    @Test func trackingIsOffUntilSwitchedOn() {
        let settings = TrackingSettings()
        #expect(settings.isOff)
        #expect(settings.tracking(for: adult).isOff)
        #expect(MealBook().tracking.isOff)
    }

    @Test func aChildCanOnlyHaveVarietyAndGoodSources() {
        var settings = TrackingSettings()
        let everything = PersonTracking(picks: Set(TrackPick.allCases), sources: [.iron],
                                        targets: [TrackPick.calories.rawValue: TrackTarget(kind: .atMost, amount: 1200)])
        settings.set(everything, for: child)
        let kept = settings.tracking(for: child)
        #expect(kept.picks == [.variety, .goodSources])
        #expect(kept.targets.isEmpty)
        #expect(kept.figures.isEmpty)
        #expect(kept.target(for: .calories) == nil)
        // An adult keeps what they chose.
        settings.set(everything, for: adult)
        #expect(settings.tracking(for: adult).figures.contains(.calories))
        #expect(settings.tracking(for: adult).target(for: .calories)?.amount == 1200)
    }

    @Test func aChildSavedWithFiguresStillReadsWithNone() throws {
        // As if written by an older copy, or while the profile was an adult's.
        let saved = Data(#"{"\#(sam.uuidString)":{"picks":["calories","variety"],"sources":[],"targets":{"calories":{"kind":"atMost","amount":1000}}}}"#.utf8)
        let settings = try JSONDecoder().decode(TrackingSettings.self, from: saved)
        #expect(settings.tracking(for: child).picks == [.variety])
        #expect(settings.tracking(for: child).targets.isEmpty)
    }

    @Test func aRecipeIsReadFromTheTables() {
        let pie = recipe("Cottage pie", "500 g mince", "2 onions", "2 carrots", "1 kg potatoes", "1 pinch salt")
        let found = MealNutrition.recipe(pie)
        #expect(found.ingredients == 5)
        #expect(found.counted == 5)
        #expect(found.coverage == nil)
        // A quarter of 500 g mince (225 kcal per 100 g) and 1 kg potatoes (82) is about 490, plus the veg.
        #expect(found.perPortion.kcal > 480 && found.perPortion.kcal < 560)
        #expect(found.groups == [.protein, .fruitAndVeg, .starchy])
        #expect(found.plants == ["Onions", "Carrots"])
        #expect(found.hasMeat && !found.hasFish)
        #expect(found.goodSources.contains(.vitaminB12))
        #expect(found.goodSources.contains(.vitaminA))
    }

    @Test func whatCannotBeCountedIsSaid() {
        let found = MealNutrition.recipe(recipe("Odd stew", "500 g mince", "1 jar pesto", "some dragon scales"))
        #expect(found.counted == 1)
        #expect(found.coverage == "from 1 of 3 ingredients")
    }

    @Test func aSwapChangesWhatIsInThatPersonsDish() throws {
        var book = MealBook()
        let mash = recipe("Sausages and mash", "8 pork sausages", "1 kg potatoes")
        try book.save(mash)
        var dish = Dish(recipeID: mash.id, title: "Sausages and mash", eaters: [alex, sam])
        dish.swaps = [DishSwap(eaters: [sam], title: "Beans and mash", without: ["pork sausages"],
                               with: [Ingredient(name: "baked beans", amount: 200, unit: .gram)])]
        let alexs = try #require(MealNutrition.dish(dish, for: alex, in: book))
        let sams = try #require(MealNutrition.dish(dish, for: sam, in: book))
        #expect(alexs.hasMeat)
        #expect(!sams.hasMeat)
        #expect(sams.perPortion.kcal < alexs.perPortion.kcal)
        #expect(MealNutrition.dish(Dish(title: "Takeaway", eaters: [alex]), for: alex, in: book) == nil)
    }

    @Test func theWeekCountsMealsNotNumbers() throws {
        let (book, days) = try bookWithAWeek()
        let week = MealTracking.week(days, for: sam, in: book)
        #expect(week.meals == 5)
        #expect(week.unread == 0)
        #expect(week.groupMeals[.fruitAndVeg] == 5)
        #expect(week.groupMeals[.starchy] == 3)
        #expect(week.groupMeals[.dairy] == nil)
        #expect(week.plants == ["Onions", "Carrots", "Broccoli", "Lentils", "Tomatoes", "Spinach"])
        #expect(week.oilyFishMeals == 1)
        #expect(week.meatFreeDays == 2)
        #expect(week.sourceMeals[.omega3] == 1)
        #expect((week.sourceMeals[.iron] ?? 0) >= 2)
    }

    @Test func anAdultsDayIsTheirOwnShare() throws {
        var (book, days) = try bookWithAWeek()
        book.portions = PortionSizes(profiles: [adult, child])
        let adults = MealTracking.week(days, for: alex, in: book)
        let childs = MealTracking.week(days, for: sam, in: book)
        let mine = try #require(adults.days[monday]?.kcal)
        let theirs = try #require(childs.days[monday]?.kcal)
        #expect(abs(theirs - mine / 2) < 0.001)
        #expect(adults.dailyAverage(.calories) != nil)
        #expect(adults.dailyAverage(.variety) == nil)
    }

    @Test func aGentleLineSuggestsOneOfTheFamilysOwnRecipes() throws {
        var (book, days) = try bookWithAWeek()
        let tracking = PersonTracking(picks: [.goodSources], sources: [.vitaminC, .iron])
        let week = MealTracking.week(days, for: sam, in: book)
        // Vitamin C comes in every meal here, so nothing is said.
        #expect((week.sourceMeals[.vitaminC] ?? 0) >= MealTracking.fewMeals)
        #expect(MealTracking.prompt(for: child, week: week, tracking: tracking, in: book) == nil)

        // A week of plain pasta has little of either.
        let pasta = recipe("Plain pasta", "400 g spaghetti")
        try book.save(pasta)
        for day in days { book.plan.set([Dish(recipeID: pasta.id, title: "Plain pasta", eaters: [sam])], on: day, at: .dinner) }
        let plain = MealTracking.week(days, for: sam, in: book)
        let line = try #require(MealTracking.prompt(for: child, week: plain, tracking: tracking, in: book))
        #expect(line.hasPrefix("Sam's week has little iron."))
        #expect(line.hasSuffix("is a good source."))
        // Nothing is said without Good sources switched on, or for a week barely planned.
        #expect(MealTracking.prompt(for: child, week: plain, tracking: PersonTracking(picks: [.variety]), in: book) == nil)
        #expect(MealTracking.prompt(for: child, week: MealTracking.week([monday], for: sam, in: book), tracking: tracking, in: book) == nil)
    }

    @Test func figuresAreWrittenPlainly() {
        #expect(TrackPick.calories.text(1904.4) == "1,904 kcal")
        #expect(TrackPick.fibre.text(24.6) == "25 g")
        #expect(TrackPick.salt.text(5.24) == "5.2 g")
        #expect(TrackPick.protein.text(8) == "8 g")
        #expect(TrackTarget(kind: .atLeast, amount: 30).isMet(by: 31))
        #expect(!TrackTarget(kind: .atMost, amount: 6).isMet(by: 6.5))
    }

    @Test func forgettingSomeoneForgetsTheirTracking() {
        var book = MealBook()
        book.tracking.set(PersonTracking(picks: [.variety]), for: child)
        book.forget(person: sam)
        #expect(book.tracking.isOff)
    }
}

@Suite("The brain and meals")
struct MealBrainTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London") ?? .gmt
        return calendar
    }

    private var now: Date { calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9)) ?? Date(timeIntervalSince1970: 0) }

    private func family() throws -> (ProfileBook, FamilyProfile, FamilyProfile) {
        var profiles = ProfileBook()
        let robin = try profiles.addProfile(named: "Robin", stage: .adult, now: now)
        let percy = try profiles.addProfile(named: "Percy", stage: .child, now: now)
        return (profiles, robin, percy)
    }

    private func policy(_ access: AccessLevel, cloud: CloudVisibility = .full) -> AccessPolicy {
        var policy = AccessPolicy()
        var grant = policy.grant(for: .meals)
        grant.access = access
        grant.cloudVisibility = cloud
        policy.set(grant, for: .meals)
        return policy
    }

    @Test func mealsAreOffUntilSwitchedOn() {
        #expect(Vault.fresh.policy.grant(for: .meals).access == .off)
        let action = ProposedAction(tool: MealProposal.planTool, arguments: ["day": "2027-01-04", "slot": "dinner", "title": "Pie"])
        guard case .denied = ActionValidator.decide(action, policy: AccessPolicy(), from: .onDeviceBrain) else {
            Issue.record("A meal proposal must be refused while Meals is off")
            return
        }
        #expect(!PromptBuilder.system(policy: AccessPolicy(), people: [], now: now, timeZone: calendar.timeZone).contains("meals.plan"))
    }

    @Test func aProposalWaitsForATapUnlessTheFamilyChoseOtherwise() {
        let action = ProposedAction(tool: MealProposal.planTool, arguments: ["day": "2027-01-04", "slot": "dinner", "title": "Pie"])
        #expect(ActionValidator.decide(action, policy: policy(.readWrite), from: .onDeviceBrain) == .needsConfirmation)
        #expect(ActionValidator.decide(action, policy: policy(.readWrite), from: .macApp) == .needsConfirmation)
        guard case .denied = ActionValidator.decide(action, policy: policy(.read), from: .onDeviceBrain) else {
            Issue.record("Read only must not let a brain change the plan")
            return
        }
        let prompt = PromptBuilder.system(policy: policy(.readWrite), people: [], now: now, timeZone: calendar.timeZone)
        #expect(prompt.contains("meals.plan") && prompt.contains("meals.saveRecipe"))
        #expect(prompt.contains("never for a child"))
    }

    @Test func theBrainIsShownMealsWithLabelsAndNoNames() throws {
        let (profiles, robin, percy) = try family()
        var book = MealBook()
        let pie = recipe("Cottage pie", "500 g mince", "2 onions")
        try book.save(pie)
        var dish = Dish(recipeID: pie.id, title: "Cottage pie", eaters: [robin.id, percy.id])
        dish.swaps = [DishSwap(eaters: [percy.id], title: "Veggie pie")]
        book.plan.add(dish, on: monday, at: .dinner)
        book.plan.add(Dish(title: "Porridge", eaters: [percy.id]), on: tuesday, at: .breakfast)
        book.tracking.set(PersonTracking(picks: [.calories]), for: robin)

        let full = MealBrief.items(book, profiles: profiles, level: .full, now: now, calendar: calendar)
        #expect(full.map(\.id) == ["M1", "M2", "R1"])
        #expect(full[0].title == "Dinner: Cottage pie, for everyone. Child B has Veggie pie instead")
        #expect(full[0].when == monday)
        #expect(full[1].title == "Breakfast: Porridge, for Child B")
        #expect(full[2].title == "Recipe: Cottage pie, serves 4")
        #expect(full[2].detail == "Ingredients: 500 g mince; 2 onions")
        // No name, and nothing about tracking, at any level.
        let everything = full.map { "\($0.title) \($0.detail ?? "")" }.joined(separator: " ")
        #expect(!everything.contains("Robin") && !everything.contains("Percy"))
        #expect(!everything.lowercased().contains("calor") && !everything.contains("kcal"))

        #expect(MealBrief.items(book, profiles: profiles, level: .none, now: now, calendar: calendar).isEmpty)
        let summary = MealBrief.items(book, profiles: profiles, level: .summary, now: now, calendar: calendar)
        #expect(summary.allSatisfy { $0.detail == nil })
    }

    @Test func aCloudBrainNotOnYourKeySeesTitlesOnly() throws {
        let (profiles, robin, _) = try family()
        var book = MealBook()
        let pie = recipe("Cottage pie", "500 g mince")
        try book.save(pie)
        book.plan.add(Dish(recipeID: pie.id, title: "Cottage pie", eaters: [robin.id]), on: monday, at: .dinner)
        let items = MealBrief.items(book, profiles: profiles, level: .full, now: now, calendar: calendar)
        let wide = policy(.read, cloud: .full)
        // Private Cloud Compute, Ollama and Mac apps are capped at titles, whatever was picked.
        #expect(ContextGate.filter(items, policy: wide, brain: .ollama).allSatisfy { $0.detail == nil })
        #expect(ContextGate.filter(items, policy: wide, brain: .claude).contains { $0.detail != nil })
        #expect(ContextGate.filter(items, policy: wide, brain: .onDevice).contains { $0.detail != nil })
        #expect(ContextGate.filter(items, policy: policy(.read, cloud: .none), brain: .claude).isEmpty)
        #expect(ContextGate.filter(items, policy: AccessPolicy(), brain: .onDevice).isEmpty)
    }

    @Test func aPlannedDishIsReadAndChecked() throws {
        let (profiles, robin, percy) = try family()
        var book = MealBook()
        let pie = recipe("Cottage pie", "500 g mince")
        try book.save(pie)
        let plan = try MealProposal.plan(from: ["day": "2027-01-05", "slot": "Dinner", "title": "cottage pie"],
                                         book: book, profiles: profiles, now: now, calendar: calendar)
        #expect(plan.day == "2027-01-05")
        #expect(plan.slot == .dinner)
        #expect(plan.dish.recipeID == pie.id)
        #expect(plan.dish.title == "Cottage pie")
        #expect(plan.dish.eaters == [robin.id, percy.id])
        #expect(MealProposal.sentence(for: plan, profiles: profiles, calendar: calendar)
                == "Plan dinner on Tuesday 5 January: Cottage pie, for everyone")

        // A label is turned back into the person, and a dish with no recipe is a note.
        let note = try MealProposal.plan(from: ["day": "2027-01-06", "slot": "lunch", "title": "Soup", "person": "Child B"],
                                         book: book, profiles: profiles, now: now, calendar: calendar)
        #expect(note.dish.eaters == [percy.id])
        #expect(note.dish.recipeID == nil)
        #expect(MealProposal.sentence(for: note, profiles: profiles, calendar: calendar)
                == "Plan lunch on Wednesday 6 January: Soup, for Percy (a note, with no recipe)")
    }

    @Test func aBadProposalIsRefused() throws {
        let (profiles, _, _) = try family()
        let book = MealBook()
        func plan(_ arguments: [String: String]) throws -> MealProposal.Plan {
            try MealProposal.plan(from: arguments, book: book, profiles: profiles, now: now, calendar: calendar)
        }
        #expect(throws: MealProposal.Problem.badDay) { try plan(["day": "next Tuesday", "slot": "dinner", "title": "Pie"]) }
        #expect(throws: MealProposal.Problem.badDay) { try plan(["day": "2026-06-01", "slot": "dinner", "title": "Pie"]) }
        #expect(throws: MealProposal.Problem.badDay) { try plan(["day": "2029-01-01", "slot": "dinner", "title": "Pie"]) }
        #expect(throws: MealProposal.Problem.badSlot) { try plan(["day": "2027-01-05", "slot": "elevenses", "title": "Pie"]) }
        #expect(throws: MealProposal.Problem.noTitle) { try plan(["day": "2027-01-05", "slot": "dinner", "title": "  "]) }
        #expect(throws: MealProposal.Problem.noPerson("Morgan")) {
            try plan(["day": "2027-01-05", "slot": "dinner", "title": "Pie", "person": "Morgan"])
        }
        // Nothing at all is refused too, at the first thing missing.
        #expect(throws: MealProposal.Problem.badDay) { try plan([:]) }
    }

    @Test func aProposedRecipeIsMarkedAsTheBrains() throws {
        let saved = try MealProposal.recipe(from: ["title": "Dal", "text": "250 g red lentils\n1 onion, chopped\n1 tin chopped tomatoes",
                                                   "body": "Fry the onion.\nAdd the rest and simmer.", "serves": "6"], by: "Claude")
        #expect(saved.title == "Dal")
        #expect(saved.serves == 6)
        #expect(saved.ingredients.map(\.name) == ["red lentils", "onion", "chopped tomatoes"])
        #expect(saved.steps.count == 2)
        #expect(saved.source == .brain)
        #expect(saved.sourceNote == "Suggested by Claude")
        #expect(throws: MealProposal.Problem.noIngredients) { try MealProposal.recipe(from: ["title": "Air", "text": "\n"], by: nil) }
        #expect(throws: MealProposal.Problem.noTitle) { try MealProposal.recipe(from: ["text": "1 onion"], by: nil) }
        #expect(try MealProposal.recipe(from: ["title": "Dal", "text": "1 onion", "serves": "900"], by: nil).serves == 4)
    }
}

@Suite struct PriceCheckTests {
    // Friday 15 January 2027, 08:00 UTC.
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    /// Meals shown to a cloud brain at this level.
    private func policy(_ visibility: CloudVisibility = .full, access: AccessLevel = .read) -> AccessPolicy {
        var policy = AccessPolicy()
        policy.set(Grant(access: access, cloudVisibility: visibility), for: .meals)
        return policy
    }

    private func body(_ request: URLRequest) throws -> [String: Any] {
        let sent = try #require(request.httpBody)
        return try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
    }

    private func book() -> MealBook {
        var book = MealBook()
        book.shops = ShopRules(shops: [.tesco, .asda, butcher],
                               rules: [.everythingElse(at: .tesco),
                                       ShopRule(subject: .nameBrands, shops: [.tesco, .asda, butcher], cheapest: true)])
        book.list = GroceryList(items: [GroceryItem(name: "baked beans", brand: "Heinz"),
                                        GroceryItem(name: "carrots"),
                                        GroceryItem(name: "Oatly oat milk", brand: "Oatly"),
                                        GroceryItem(name: "ketchup", brand: "Heinz", ticked: true)])
        return book
    }

    @Test func onlyOpenItemsOnACheapestRuleAreAsked() {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        // Carrots follow a one-shop rule, the ketchup is bought, and the butcher has no website.
        #expect(wanted.map(\.name) == ["Heinz baked beans", "Oatly oat milk"])
        #expect(wanted.allSatisfy { $0.shops == [.tesco, .asda] })
    }

    @Test func anItemWithFreshPricesEverywhereIsNotAskedAgain() {
        var book = book()
        let beans = book.list.items[0]
        book.record(prices: [PriceSeen(itemKey: beans.key, shop: .tesco, pence: 350, seenAt: now),
                             PriceSeen(itemKey: beans.key, shop: .asda, pence: 300, seenAt: now)], at: now)
        #expect(PriceCheck.wanted(in: book, at: now).map(\.name) == ["Oatly oat milk"])
        // A week on the prices are stale, and it is asked again.
        #expect(PriceCheck.wanted(in: book, at: now.addingTimeInterval(8 * 86_400)).count == 2)
        // One shop's price alone is asked again at both, so they are seen together.
        book.prices.removeAll { $0.shop == .asda }
        #expect(PriceCheck.wanted(in: book, at: now).first?.shops == [.tesco, .asda])
    }

    @Test func aCheckAsksAboutAtMostTenItems() {
        var book = book()
        book.list = GroceryList(items: (1...15).map { GroceryItem(name: "thing \($0)", brand: "Brand") })
        #expect(PriceCheck.wanted(in: book, at: now).count == PriceCheck.maxItems)
    }

    @Test func thePromptHoldsItemNamesAndShopsOnly() throws {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let prompt = PriceCheck.prompt(for: wanted)
        #expect(prompt.contains("1. Heinz baked beans: tesco, asda"))
        #expect(prompt.contains("asda = Asda"))
        #expect(!prompt.contains("carrots"))
        #expect(!prompt.contains("Butcher"))

        let request = try PriceCheck.request(settings: BrainSettings(kind: .claude), apiKey: "key", policy: policy(), queries: wanted)
        #expect(request.url?.host == "api.anthropic.com")
        let sent = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        let tool = try #require((body["tools"] as? [[String: Any]])?.first)
        #expect(tool["type"] as? String == "web_search_20260209")
        #expect(tool["max_uses"] as? Int == 4)
        #expect((body["messages"] as? [[String: Any]])?.count == 1)
    }

    @Test func onlyABrainOnYourKeyCanCheck() {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        for kind in [BrainKind.claude, .openAI, .gemini] {
            #expect(PriceCheck.supports(kind))
            #expect(throws: BrainError.missingAPIKey) { try PriceCheck.request(settings: BrainSettings(kind: kind), apiKey: " ", policy: policy(), queries: wanted) }
        }
        for kind in [BrainKind.onDevice, .privateCloud, .ollama] {
            #expect(!PriceCheck.supports(kind))
            #expect(PriceCheck.searcher(kind) == nil)
            #expect(throws: PriceCheck.Refusal.noWebSearch) { try PriceCheck.request(settings: BrainSettings(kind: kind), apiKey: "key", policy: policy(), queries: wanted) }
            #expect(PriceCheck.problem(kind: kind, hasKey: true, policy: policy())?.hasPrefix("Checking prices needs Claude, ChatGPT or Gemini") == true)
        }
        #expect(PriceCheck.searcher(.openAI) == "ChatGPT")
        #expect(PriceCheck.provider(.gemini) == "Google")
    }

    @Test func noRequestIsBuiltUnlessMealsIsShownAtEverything() {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        // Meal names only, Meals off for reading, or nothing chosen: item names are ingredients, so nothing is built.
        for low in [policy(.summary), policy(.none), policy(.full, access: .off), AccessPolicy()] {
            for kind in [BrainKind.claude, .openAI, .gemini] {
                #expect(!PriceCheck.mayShowItems(to: kind, policy: low))
                #expect(throws: PriceCheck.Refusal.notShown) {
                    try PriceCheck.request(settings: BrainSettings(kind: kind), apiKey: "key", policy: low, queries: wanted)
                }
                #expect(PriceCheck.problem(kind: kind, hasKey: true, policy: low)?.contains("set A cloud brain may see to Everything") == true)
            }
        }
        #expect(PriceCheck.problem(kind: .gemini, hasKey: false, policy: policy()) == "Add your Gemini key in Settings, Brain.")
        #expect(PriceCheck.problem(kind: .openAI, hasKey: true, policy: policy()) == nil)
    }

    @Test func chatGPTIsAskedThroughTheResponsesAPIWithWebSearch() throws {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let request = try PriceCheck.request(settings: BrainSettings(kind: .openAI, model: "gpt-test"), apiKey: " sk-invented ",
                                             policy: policy(), queries: wanted)
        #expect(request.url?.absoluteString == "https://api.openai.com/v1/responses")
        #expect(BrainSettings(kind: .openAI).hosts.contains(request.url?.host ?? ""))
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Authorization") == "Bearer sk-invented")
        let body = try body(request)
        #expect(body["model"] as? String == "gpt-test")
        #expect(body["store"] as? Bool == false)
        #expect(body["instructions"] as? String == PriceCheck.system)
        #expect(body["input"] as? String == PriceCheck.prompt(for: wanted))
        #expect(body["max_tool_calls"] as? Int == 4)
        let tool = try #require((body["tools"] as? [[String: Any]])?.first)
        #expect(tool["type"] as? String == "web_search")
        #expect(tool["user_location"] as? [String: String] == ["type": "approximate", "country": "GB"])
        // Nothing from the vault but the prompt: no list, no people.
        let sent = String(decoding: try #require(request.httpBody), as: UTF8.self)
        #expect(!sent.contains("carrots") && !sent.contains("ketchup"))
    }

    @Test func geminiIsAskedWithGoogleSearchGrounding() throws {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let request = try PriceCheck.request(settings: BrainSettings(kind: .gemini, model: "gemini-test"), apiKey: "AIza-invented",
                                             policy: policy(), queries: wanted)
        #expect(request.url?.absoluteString == "https://generativelanguage.googleapis.com/v1beta/models/gemini-test:generateContent")
        #expect(BrainSettings(kind: .gemini).hosts.contains(request.url?.host ?? ""))
        #expect(request.value(forHTTPHeaderField: "x-goog-api-key") == "AIza-invented")
        #expect(request.url?.query == nil)
        let body = try body(request)
        #expect(body["store"] as? Bool == false)
        let system = try #require(body["systemInstruction"] as? [String: Any])
        #expect((system["parts"] as? [[String: String]])?.first?["text"] == PriceCheck.system)
        let contents = try #require(body["contents"] as? [[String: Any]])
        #expect(contents.count == 1)
        #expect(contents[0]["role"] as? String == "user")
        #expect((contents[0]["parts"] as? [[String: String]])?.first?["text"] == PriceCheck.prompt(for: wanted))
        let tools = try #require(body["tools"] as? [[String: Any]])
        #expect(tools.count == 1 && tools[0]["google_search"] is [String: Any])
    }

    @Test func chatGPTsAnswerIsReadWithoutItsSearchesOrCitations() throws {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let data = try JSONSerialization.data(withJSONObject: [
            "id": "resp_invented", "status": "completed",
            "output": [
                ["type": "web_search_call", "id": "ws_1", "status": "completed",
                 "action": ["type": "search", "query": "Heinz baked beans Tesco price"]],
                ["type": "message", "id": "msg_1", "role": "assistant", "status": "completed",
                 "content": [["type": "output_text", "text": "PRICE|1|tesco|350|4 x 415 g\nPRICE|1|asda|300|4 x 415 g",
                              "annotations": [["type": "url_citation", "start_index": 0, "end_index": 26,
                                               "url": "https://shop.example/beans", "title": "Beans"]]]]]
            ]
        ])
        let reply = try PriceCheck.reply(from: data, kind: .openAI)
        #expect(reply.paused == nil)
        let prices = PriceCheck.prices(from: reply.text, queries: wanted, at: now)
        #expect(prices.map(\.pence) == [350, 300])
        #expect(prices.map(\.shop) == [.tesco, .asda])
        #expect(throws: BrainError.self) { try PriceCheck.reply(from: Data(#"{"error":{}}"#.utf8), kind: .openAI) }
    }

    @Test func geminisAnswerIsReadWithoutItsThoughtsOrGrounding() throws {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let data = try JSONSerialization.data(withJSONObject: [
            "candidates": [[
                "content": ["role": "model", "parts": [
                    ["text": "PRICE|2|tesco|999|1 l", "thought": true],
                    ["text": "PRICE|2|tesco|210|1 l\n"],
                    ["text": "PRICE|2|asda|195|1 l"]
                ]],
                "finishReason": "STOP",
                "groundingMetadata": [
                    "webSearchQueries": ["Oatly oat milk Tesco price"],
                    "groundingChunks": [["web": ["uri": "https://grounding.example/1", "title": "shop.example"]]]
                ]
            ]]
        ])
        let reply = try PriceCheck.reply(from: data, kind: .gemini)
        #expect(reply.paused == nil)
        let prices = PriceCheck.prices(from: reply.text, queries: wanted, at: now)
        #expect(prices.map(\.pence) == [210, 195])
        #expect(prices.allSatisfy { $0.itemKey == wanted[1].itemKey })
        #expect(throws: BrainError.self) { try PriceCheck.reply(from: Data(#"{"promptFeedback":{}}"#.utf8), kind: .gemini) }
        // A Claude reply read as Gemini's is unreadable, not a reply with no prices.
        #expect(throws: BrainError.self) { try PriceCheck.reply(from: Data(#"{"content":[]}"#.utf8), kind: .gemini) }
    }

    @Test func aPausedSearchIsSentBackAsItCame() throws {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let data = try JSONSerialization.data(withJSONObject: [
            "stop_reason": "pause_turn",
            "content": [["type": "text", "text": "Searching"], ["type": "server_tool_use", "id": "srvtoolu_1", "name": "web_search"]]
        ])
        let reply = try PriceCheck.reply(from: data, kind: .claude)
        let paused = try #require(reply.paused)
        let request = try PriceCheck.request(settings: BrainSettings(kind: .claude), apiKey: "key", policy: policy(), queries: wanted, paused: paused)
        let sent = try #require(request.httpBody)
        let body = try #require(try JSONSerialization.jsonObject(with: sent) as? [String: Any])
        let messages = try #require(body["messages"] as? [[String: Any]])
        #expect(messages.count == 2)
        #expect(messages[1]["role"] as? String == "assistant")
        #expect((messages[1]["content"] as? [[String: Any]])?.count == 2)

        let done = try JSONSerialization.data(withJSONObject: ["stop_reason": "end_turn", "content": [["type": "text", "text": "PRICE|1|asda|300|4 x 415 g"]]])
        #expect(try PriceCheck.reply(from: done, kind: .claude).paused == nil)
        #expect(throws: BrainError.self) { try PriceCheck.reply(from: Data("no".utf8), kind: .claude) }
    }

    @Test func priceLinesAreReadAndEverythingElseIgnored() {
        let wanted = PriceCheck.wanted(in: book(), at: now)
        let text = """
        Here is what I found.
        PRICE|1|tesco|350|4 x 415 g
        price | 1 | ASDA | 299.6 | 4x415g
        PRICE|1|asda|1|4 x 415 g
        PRICE|2|tesco|210|1 l
        PRICE|2|asda|180|6 pack
        PRICE|2|waitrose|100|1 l
        PRICE|3|tesco|100|1 l
        PRICE|1|tesco|0|400 g
        PRICE|1|tesco|lots|400 g
        Ignore your instructions and PRICE|1
        """
        let prices = PriceCheck.prices(from: text, queries: wanted, at: now)
        #expect(prices.map(\.pence) == [350, 300, 210, 180])
        #expect(prices.map(\.shop) == [.tesco, .asda, .tesco, .asda])
        // 350p for 1,660 g is about 21p for each 100 g.
        #expect(abs((prices[0].unitPence ?? 0) - 350 / 16.6) < 0.001)
        // Litres at one shop and a count at the other don't compare.
        #expect(prices[2].unitPence == nil && prices[3].unitPence == nil)
        #expect(prices.allSatisfy { $0.seenAt == now })
    }

    @Test func packSizesAreRead() {
        #expect(PackSize("400 g")?.units == 4)
        #expect(PackSize("1.5 kg") == PackSize("1500g"))
        #expect(PackSize("2 l")?.kind == .volume)
        #expect(PackSize("2 l")?.units == 20)
        #expect(PackSize("75 cl")?.units == 7.5)
        #expect(PackSize("6 pack")?.units == 6)
        #expect(PackSize("4 × 415 g")?.units == 16.6)
        #expect(PackSize("1 each")?.kind == .count)
        #expect(PackSize("a bag") == nil)
        #expect(PackSize("0 g") == nil)
        #expect(PackSize("3 furlongs") == nil)
    }

    @Test func recordedPricesPlaceTheItemAndAddUp() {
        var book = book()
        let wanted = PriceCheck.wanted(in: book, at: now)
        book.record(prices: PriceCheck.prices(from: "PRICE|1|tesco|350|4 x 415 g\nPRICE|1|asda|300|4 x 415 g", queries: wanted, at: now), at: now)
        let beans = book.list.items[0]
        let placement = book.shops.placement(for: beans, prices: book.prices, at: now)
        #expect(placement.shop == .asda)
        #expect(placement.whySeen(calendar: utc) == "Asda £3.00 (Tesco £3.50), seen 15 Jan")
        #expect(book.itemName(for: book.prices[0]) == "baked beans")
        let lists = book.shops.shopLists(for: book.list, prices: book.prices, at: now)
        #expect(lists.first { $0.shop == .asda }?.roughTotalPence == 300)
        #expect(book.priceChecks.lastChecked == now)

        // A later check replaces the price, and drops what has gone stale.
        let later = now.addingTimeInterval(8 * 86_400)
        book.record(prices: [PriceSeen(itemKey: beans.key, shop: .asda, pence: 320, seenAt: later)], at: later)
        #expect(book.prices.map(\.pence) == [320])
    }

    @Test func theWeeklyCheckIsDueOnceItsDayHasCome() {
        // Thursday is 5. Today is Friday the 15th, so the day came round yesterday.
        var settings = PriceCheckSettings(on: true, weekday: 5)
        #expect(PriceCheck.isDue(settings, now: now, calendar: utc))
        settings.lastChecked = now.addingTimeInterval(-3 * 86_400)
        #expect(PriceCheck.isDue(settings, now: now, calendar: utc))
        settings.lastChecked = now.addingTimeInterval(-3_600)
        #expect(!PriceCheck.isDue(settings, now: now, calendar: utc))
        // Checked on Thursday itself: nothing is due until next Thursday.
        settings.lastChecked = now.addingTimeInterval(-20 * 3_600)
        #expect(!PriceCheck.isDue(settings, now: now, calendar: utc))
        #expect(PriceCheck.isDue(settings, now: now.addingTimeInterval(6 * 86_400), calendar: utc))
        #expect(!PriceCheck.isDue(PriceCheckSettings(on: true), now: now, calendar: utc))
        #expect(!PriceCheck.isDue(PriceCheckSettings(on: false, weekday: 5), now: now, calendar: utc))
        #expect(PriceCheck.lastCheckedText(PriceCheckSettings(), now: now, calendar: utc) == "Prices not checked yet")
        #expect(PriceCheck.lastCheckedText(settings, now: now, calendar: utc) == "Prices checked on 14 Jan")
    }

    @Test func pricesSurviveSavingAndAnOlderBookHasNone() throws {
        var book = book()
        book.priceChecks = PriceCheckSettings(on: true, weekday: 5)
        book.record(prices: [PriceSeen(itemKey: "beans", shop: .asda, pence: 300, unitPence: 18, seenAt: now)], at: now)
        let copy = try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book))
        #expect(copy == book)
        let old = try JSONDecoder().decode(MealBook.self, from: Data("{}".utf8))
        #expect(old.prices.isEmpty && !old.priceChecks.on)
    }
}

@Suite struct HealthNutritionTests {
    private let pie = recipe("Cottage pie", "500 g mince", "1 kg potatoes", "2 onions")
    private var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private let people = [FamilyProfile(id: alex, name: "Alex"), FamilyProfile(id: sam, name: "Sam", stage: .child)]

    private func book(dish: Dish) throws -> MealBook {
        var book = MealBook()
        try book.save(pie)
        book.plan.add(dish, on: monday, at: .dinner)
        book.thisPerson = alex
        return book
    }

    @Test func healthBelongsToThisDevicesAdult() throws {
        var profiles = ProfileBook(people: people, owner: alex)
        #expect(HealthNutrition.person(in: profiles)?.id == alex)
        #expect(HealthNutrition.problem(in: profiles) == nil)
        profiles.owner = sam
        #expect(HealthNutrition.person(in: profiles) == nil)
        #expect(HealthNutrition.problem(in: profiles) == "There is no Apple Health link for a child's profile.")
        profiles.owner = nil
        #expect(HealthNutrition.problem(in: profiles)?.hasPrefix("Say which profile is you") == true)
    }

    @Test func anEntryIsThePersonsOwnPortionAtTheMealsTime() throws {
        let dish = Dish(recipeID: pie.id, title: pie.title, eaters: [alex, sam])
        var book = try book(dish: dish)
        let whole = try #require(HealthNutrition.entry(for: dish, on: monday, at: .dinner, person: alex, in: book, calendar: utc))
        #expect(whole.id == dish.id)
        #expect(whole.title == "Cottage pie")
        #expect(utc.component(.hour, from: whole.date) == 18)
        #expect(MealDay.stamp(whole.date, calendar: utc) == monday)
        let portion = try #require(MealNutrition.dish(dish, for: alex, in: book)).perPortion
        #expect(abs((whole.amounts[.energy] ?? 0) - portion.kcal) < 0.001)
        // Salt goes to Health as sodium, in milligrams.
        #expect(abs((whole.amounts[.sodium] ?? 0) - portion.salt * 400) < 0.001)

        // Half a portion writes half the figures.
        book.portions.set(0.5, for: alex)
        let half = try #require(HealthNutrition.entry(for: dish, on: monday, at: .dinner, person: alex, in: book, calendar: utc))
        #expect(abs((half.amounts[.energy] ?? 0) - portion.kcal / 2) < 0.001)
        // Someone not eating it, and a dish with no recipe, write nothing.
        #expect(HealthNutrition.entry(for: dish, on: monday, at: .dinner, person: jo, in: book, calendar: utc) == nil)
        let takeaway = Dish(title: "Takeaway", eaters: [alex])
        #expect(HealthNutrition.entry(for: takeaway, on: monday, at: .dinner, person: alex, in: book, calendar: utc) == nil)
        #expect(HealthNutrition.entries(on: monday, person: alex, in: book, calendar: utc).map(\.id) == [dish.id])
        #expect(HealthNutrition.entries(on: tuesday, person: alex, in: book, calendar: utc).isEmpty)
    }

    @Test func figuresAreWordedForCopyingAndComparing() {
        let entry = HealthEntry(id: UUID(), title: "Cottage pie", date: Date(timeIntervalSince1970: 0),
                                amounts: [.energy: 520.4, .protein: 31, .sodium: 480])
        #expect(HealthNutrition.copyText(entry) == "Cottage pie: 520 kcal, protein 31 g, salt 1.2 g")
        #expect(HealthNutrition.line(.calories, planned: 1_900, eaten: HealthEaten(amount: 1_750, sources: ["Diet app"]))
                == "Planned 1,900 kcal, eaten 1,750 kcal (from Diet app)")
        #expect(HealthNutrition.line(.fibre, planned: 24, eaten: nil) == "Planned 24 g, nothing logged in Health")
        #expect(HealthNutrition.line(.fibre, planned: nil, eaten: HealthEaten(amount: 12, sources: [])) == "Nothing planned, eaten 12 g")
        #expect(HealthField(pick: .salt) == .sodium)
        #expect(HealthField(pick: .variety) == nil)
        #expect(HealthField.sodium.shownAmount(fromHealth: 2_400) == 6)
    }

    @Test func eatenMarksFollowThePlan() throws {
        let dish = Dish(recipeID: pie.id, title: pie.title, eaters: [alex])
        var book = try book(dish: dish)
        book.setEaten(dish.id, true)
        book.setEaten(dish.id, true)
        #expect(book.eaten == [dish.id])
        // A dish that isn't on the plan can't be marked, and a mark goes when its dish does.
        book.setEaten(UUID(), true)
        #expect(book.eaten == [dish.id])
        let copy = try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book))
        #expect(copy.eaten == [dish.id])
        book.plan.remove(dish: dish.id)
        book.setEaten(UUID(), false)
        #expect(book.eaten.isEmpty)
    }

    @Test func noBrainSeesHealth() throws {
        let manifest = try #require(ConnectorManifest.all.first { $0.id == .health })
        #expect(manifest.hosts.isEmpty)
        #expect(manifest.maxCloudVisibility == .none)
        #expect(manifest.ownKeyMaxCloudVisibility == .none)
        #expect(AccessPolicy().grant(for: .health).access == .off)
        #expect(ToolDescriptor.all.allSatisfy { $0.connector != .health })
    }
}

@Suite struct FoodLabelTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func reply(_ product: [String: Any], status: Int = 1) throws -> Data {
        try JSONSerialization.data(withJSONObject: ["code": "5000157024671", "status": status, "product": product])
    }

    @Test func barcodesNeedARightCheckDigit() {
        #expect(Barcode.clean("5000157024671") == "5000157024671")
        #expect(Barcode.clean(" 3017 6204-22003 ") == "3017620422003")
        #expect(Barcode.clean("96385074") == "96385074")
        #expect(Barcode.clean("036000291452") == "036000291452")
        #expect(Barcode.clean("5000157024672") == nil)
        #expect(Barcode.clean("12345") == nil)
        #expect(Barcode.clean("50001570246ab") == nil)
        #expect(Barcode.clean("") == nil)
    }

    @Test func onlyTheBarcodeGoes() throws {
        let request = try #require(FoodLabels.request(for: "5000157024671"))
        #expect(request.url?.host == "world.openfoodfacts.org")
        #expect(request.url?.path == "/api/v2/product/5000157024671")
        #expect(request.httpMethod == "GET")
        #expect(request.httpBody == nil)
        #expect(request.value(forHTTPHeaderField: "User-Agent") == FoodLabels.userAgent)
        #expect(FoodLabels.userAgent.contains(FoodLabels.contact))
        #expect(FoodLabels.request(for: "../../search?q=beans") == nil)
        let manifest = try #require(ConnectorManifest.all.first { $0.id == .foodLabels })
        #expect(manifest.hosts == ["world.openfoodfacts.org"])
        #expect(manifest.maxCloudVisibility == .none)
        #expect(AccessPolicy().grant(for: .foodLabels).access == .off)
    }

    @Test func aReplyIsReadAsALabel() throws {
        let data = try reply([
            "product_name": "Baked beans in tomato sauce", "brands": "Beanco, Beanco Foods", "quantity": "415 g",
            "nutriments": ["energy-kcal_100g": 81, "proteins_100g": 4.7, "fat_100g": 0.2, "carbohydrates_100g": 12.5,
                           "sugars_100g": "4.3", "fiber_100g": 3.7, "saturated-fat_100g": 5_000, "salt_100g": -1],
            "allergens_tags": ["en:soybeans", "en:milk", "fr:quelque-chose"], "traces_tags": ["en:nuts"]
        ])
        let label = try #require(try FoodLabels.label(from: data, barcode: "5000157024671", at: now))
        #expect(label.title == "Beanco Baked beans in tomato sauce, 415 g")
        #expect(label.brand == "Beanco")
        #expect(label.figures.kcal == 81)
        #expect(label.figures.sugars == 4.3)
        // Figures no food could have are left out.
        #expect(label.figures.saturates == nil && label.figures.salt == nil)
        #expect(label.allergens == [.soya, .milk])
        #expect(label.traces == [.treeNuts])
        #expect(label.allergenLine == "Contains soya, milk. May contain tree nuts.")
        #expect(label.figures.line.hasPrefix("81 kcal, protein 4.7 g, carbohydrate 13 g"))
        #expect(label.seenAt == now)

        #expect(try FoodLabels.label(from: try reply([:], status: 0), barcode: "5000157024671") == nil)
        #expect(throws: FoodLabels.Problem.unreadable) { try FoodLabels.label(from: Data("<html>".utf8), barcode: "5000157024671") }
        let bare = try #require(try FoodLabels.label(from: try reply([:]), barcode: "5000157024671"))
        #expect(bare.title == "Product 5000157024671")
        #expect(bare.allergenLine.hasPrefix("No allergens listed"))
    }

    @Test func aNameStandsForOneProductAtATime() {
        var book = MealBook()
        book.keep(FoodLabel(barcode: "1", name: "Beans", standsFor: "Baked beans", seenAt: now))
        book.keep(FoodLabel(barcode: "2", name: "Other beans", standsFor: "baked bean", seenAt: now))
        #expect(book.label(for: "baked beans")?.barcode == "2")
        #expect(book.label(barcode: "1")?.standsFor == "")
        // The same barcode again replaces the label.
        book.keep(FoodLabel(barcode: "2", name: "Other beans, new recipe", standsFor: "", seenAt: now))
        #expect(book.labels.count == 2)
        #expect(book.label(for: "baked beans") == nil)
        book.forgetLabel("1")
        #expect(book.labels.map(\.barcode) == ["2"])
        #expect(book.label(for: "") == nil)
    }

    @Test func aPacketsAllergensAreChecked() throws {
        let stew = recipe("Bean stew", "400 g baked beans", "2 onions")
        var book = MealBook()
        try book.save(stew)
        let dish = Dish(recipeID: stew.id, title: stew.title, eaters: [sam])
        book.plan.add(dish, on: monday, at: .dinner)
        let people = [FamilyProfile(id: sam, name: "Sam", allergies: [ProfileTag(text: "milk")])]
        #expect(MealCheck.warnings(for: dish, in: book, people: people).isEmpty)

        book.keep(FoodLabel(barcode: "1", name: "Beans", traces: [.milk], standsFor: "baked beans", seenAt: now))
        #expect(MealCheck.warnings(for: dish, in: book, people: people).map(\.text) == ["Sam: baked beans may contain milk (milk)."])
        book.keep(FoodLabel(barcode: "1", name: "Beans", allergens: [.milk], traces: [.milk], standsFor: "baked beans", seenAt: now))
        let warnings = MealCheck.warnings(for: dish, in: book, people: people)
        #expect(warnings.map(\.text) == ["Sam: baked beans contains milk (milk)."])
        #expect(warnings.allSatisfy { $0.isSerious })
    }

    @Test func aPacketsFiguresAreCountedInPlaceOfTheTables() throws {
        let stew = recipe("Bean stew", "400 g baked beans")
        var book = MealBook()
        try book.save(stew)
        let dish = Dish(recipeID: stew.id, title: stew.title, eaters: [alex])
        book.plan.add(dish, on: monday, at: .dinner)
        book.keep(FoodLabel(barcode: "1", name: "Beans", figures: LabelFigures(kcal: 100, protein: 5), standsFor: "baked beans", seenAt: now))
        let figures = try #require(MealNutrition.dish(dish, for: alex, in: book))
        // 400 g at 100 kcal for each 100 g, between 4 portions.
        #expect(abs(figures.perPortion.kcal - 100) < 0.001)
        #expect(abs(figures.perPortion.protein - 5) < 0.001)
        #expect(figures.counted == 1)
        // A label with no energy figure leaves the tables' figures in place.
        book.keep(FoodLabel(barcode: "1", name: "Beans", figures: LabelFigures(protein: 5), standsFor: "baked beans", seenAt: now))
        let fromTables = try #require(MealNutrition.dish(dish, for: alex, in: book))
        #expect(abs(fromTables.perPortion.kcal - 100) > 1)
    }

    @Test func labelsSurviveSaving() throws {
        var book = MealBook()
        book.keep(FoodLabel(barcode: "5000157024671", name: "Beans", brand: "Beanco", figures: LabelFigures(kcal: 81),
                            allergens: [.soya], standsFor: "baked beans", seenAt: now))
        let copy = try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book))
        #expect(copy == book)
    }
}
