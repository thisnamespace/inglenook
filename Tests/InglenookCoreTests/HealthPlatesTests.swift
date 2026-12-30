import Foundation
import Testing
@testable import InglenookCore

/// Meals that fit a health plan: one dish, plated differently. Names and recipes are invented.
@Suite("Meals that fit a health plan")
struct HealthPlatesTests {
    typealias Plan = HealthPlanTests

    static func tag(_ text: String) -> ProfileTag { ProfileTag(text: text) }
    static let robin = FamilyProfile(name: "Robin")
    static let sam = FamilyProfile(name: "Sam")
    static let percy = FamilyProfile(name: "Percy", stage: .child)
    static let family = [robin, sam, percy]

    static func recipe(_ title: String, serves: Int = 4, _ lines: String...) -> Recipe {
        Recipe(title: title, serves: serves, ingredients: lines.compactMap(IngredientParser.ingredient(from:)))
    }
    static let curry = recipe("Chicken curry", "600 g chicken breast", "300 g rice", "2 onions", "200 g peas")
    static let pie = recipe("Cottage pie", "500 g mince", "1 kg potatoes", "3 carrots")
    static let monday = "2027-01-11", tuesday = "2027-01-12"

    static func book(_ dish: Dish, people: [FamilyProfile] = family, later: Dish? = nil) -> MealBook {
        var book = MealBook(recipes: [curry, pie], portions: PortionSizes(profiles: people))
        book.plan.add(dish, on: monday, at: .dinner)
        if let later { book.plan.add(later, on: tuesday, at: .lunch) }
        return book
    }

    static func dish(_ recipe: Recipe = curry, eaters: [FamilyProfile] = family, swaps: [DishSwap] = []) -> Dish {
        Dish(recipeID: recipe.id, title: recipe.title, eaters: eaters.map(\.id), swaps: swaps)
    }

    static func plan(_ goal: HealthGoal) -> HealthPlanSettings { Plan.plan(goal, targets: .none) }

    static func fits(_ settings: HealthPlanSettings, owner: FamilyProfile? = robin, people: [FamilyProfile] = family, holdsLoss: Bool = false) -> [UUID: PlateFit] {
        settings.plates(owner: owner, people: people, holdsLoss: holdsLoss, now: Plan.now, calendar: Plan.utc)
    }

    /// What each person has of each ingredient, by name, worked out from their own plate alone.
    static func onPlate(_ person: FamilyProfile, _ dish: Dish, _ book: MealBook, recipe: Recipe) -> [String: Double] {
        let size = book.portionSizes(people: family).size(for: person.id, at: dish)
        let swap = dish.swap(for: person.id)
        var amounts: [String: Double] = [:]
        for ingredient in recipe.ingredients where !(swap?.without ?? []).contains(ingredient.name) {
            amounts[GroceryBuilder.key(for: ingredient.name), default: 0] += (ingredient.amount ?? 0) / Double(recipe.serves) * size
        }
        for ingredient in swap?.with ?? [] { amounts[GroceryBuilder.key(for: ingredient.name), default: 0] += (ingredient.amount ?? 0) * size }
        return amounts
    }

    static func total(_ need: GroceryNeed) -> Double { need.amount.grams + need.amount.millilitres + need.amount.counts.values.reduce(0, +) }

    // MARK: Whose plate

    @Test func withNoPlanMealsAreExactlyAsTheyWere() {
        let dish = Self.dish(), book = Self.book(dish)
        var paused = Self.plan(.lose), hidden = Self.plan(.lose)
        paused.paused = true
        hidden.numbersHidden = true
        for settings in [HealthPlanSettings.off, paused, hidden, Self.plan(.maintain)] {
            let fits = Self.fits(settings)
            #expect(fits.isEmpty)
            #expect(HealthPlates.fitted(book, to: fits, people: Self.family) == book)
            #expect(HealthPlates.sheet(for: dish, in: book, to: fits, people: Self.family) == nil)
        }
        // Nor while losing is held back, or for nobody.
        #expect(Self.fits(Self.plan(.lose), holdsLoss: true).isEmpty && Self.fits(Self.plan(.lose), owner: nil).isEmpty)
        #expect(Self.fits(Self.plan(.bulk), holdsLoss: true) == [Self.robin.id: .larger])
    }

    @Test func aChildNeverHasOne() {
        var settings = Self.plan(.lose)
        settings.setAdult(OtherAdult(id: Self.percy.id, goal: .lose))
        settings.setAdult(OtherAdult(id: Self.sam.id, portion: 1.5))
        #expect(Self.fits(settings) == [Self.robin.id: .lighter, Self.sam.id: .portion(1.5)])
        // Even one handed straight to the plates, and even from an adult who turns out to be 16.
        let dish = Self.dish(), book = Self.book(dish)
        let forced = HealthPlates.fitted(book, to: [Self.percy.id: .lighter], people: Self.family)
        #expect(forced == book)
        let ella = FamilyProfile(name: "Ella", stage: .adult, birthMonth: 1, birthYear: 2011)
        settings.setAdult(OtherAdult(id: ella.id, goal: .lose))
        #expect(Self.fits(settings, people: Self.family + [ella])[ella.id] == nil)
    }

    // MARK: One dish, plated differently

    @Test func theDishAndTheChildsPlateAreUnchangedAndEverythingAddsUp() throws {
        let dish = Self.dish(), later = Dish(title: "Chicken curry", eaters: [Self.sam.id], leftoverOf: dish.id)
        let book = Self.book(dish, later: later)
        for goal in [HealthGoal.lose, .bulk] {
            let fits = Self.fits(Self.plan(goal))
            let fitted = HealthPlates.fitted(book, to: fits, people: Self.family)
            let mine = try #require(fitted.plan.dish(dish.id))
            #expect(mine.title == dish.title && mine.recipeID == dish.recipeID && mine.eaters == dish.eaters && fitted.recipes == book.recipes)
            // The child, and the adult with a usual portion.
            for person in [Self.percy, Self.sam] {
                #expect(mine.portions[person.id] == nil && mine.swap(for: person.id) == nil)
                #expect(Self.onPlate(person, mine, fitted, recipe: Self.curry) == Self.onPlate(person, dish, book, recipe: Self.curry))
            }
            #expect(Self.onPlate(Self.robin, mine, fitted, recipe: Self.curry) != Self.onPlate(Self.robin, dish, book, recipe: Self.curry))

            // Plates and leftovers are all of what is cooked, ingredient by ingredient, and the shopping is the same.
            let sheet = try #require(HealthPlates.sheet(for: dish, in: book, to: fits, people: Self.family))
            let kept = try #require(fitted.plan.dish(later.id))
            var eaten = Self.onPlate(Self.sam, kept, fitted, recipe: Self.curry)
            for person in Self.family { eaten.merge(Self.onPlate(person, mine, fitted, recipe: Self.curry), uniquingKeysWith: +) }
            #expect(sheet.needs.count == eaten.count)
            for need in sheet.needs { #expect(abs(Self.total(need) - (eaten[need.key] ?? 0)) < 0.001, "\(goal) \(need.name)") }
            #expect(abs(sheet.onPlates + sheet.leftovers - sheet.toCook) < 0.001)
            let shopping = fitted.proposal(for: [Self.monday, Self.tuesday], people: Self.family).needs.toBuy
            #expect(shopping.map(\.key) == sheet.needs.map(\.key))
            for (one, other) in zip(shopping, sheet.needs) { #expect(abs(Self.total(one) - Self.total(other)) < 0.001) }
            // The list never says why.
            for need in shopping { for reason in need.reasons { #expect(reason.text.contains("Chicken curry") && !reason.text.contains("plate")) } }
        }
        // The family's own plan is as it was.
        #expect(book.plan.dish(dish.id) == dish)
    }

    @Test func aPlateIsSaidInKitchenTerms() throws {
        func words(_ goal: HealthGoal, _ recipe: Recipe) -> String? {
            let dish = Self.dish(recipe)
            return HealthPlates.sheet(for: dish, in: Self.book(dish), to: Self.fits(Self.plan(goal)), people: Self.family)?.plates.first?.words
        }
        #expect(words(.lose, Self.curry) == "extra peas, and a smaller spoon of rice")
        #expect(words(.lose, Self.pie) == "a slightly smaller helping, with extra carrots")
        #expect(words(.bulk, Self.curry) == "a larger helping, with plenty of rice")
        #expect(words(.bulk, Self.pie) == "a larger helping")
        for goal in [HealthGoal.lose, .bulk] {
            for recipe in [Self.curry, Self.pie] {
                let line = try #require(words(goal, recipe))
                #expect(line.rangeOfCharacter(from: .decimalDigits) == nil && !line.contains("calorie") && !line.contains("good") && !line.contains("bad"))
            }
        }
        #expect(HealthPlates.servedApart(in: Self.recipe("Mushroom risotto", "300 g risotto rice"), title: "Mushroom risotto") == nil)
        #expect(HealthPlates.servedApart(in: Self.recipe("Stir fry", "2 tbsp rice vinegar", "1 cauliflower rice"), title: "Vegetables") == nil)
    }

    @Test func lessStarchAndTheSameProtein() throws {
        let dish = Self.dish(), book = Self.book(dish)
        let fitted = HealthPlates.fitted(book, to: Self.fits(Self.plan(.lose)), people: Self.family)
        let mine = try #require(fitted.plan.dish(dish.id))
        let before = Self.onPlate(Self.robin, dish, book, recipe: Self.curry), after = Self.onPlate(Self.robin, mine, fitted, recipe: Self.curry)
        #expect(after["chicken breast"] == before["chicken breast"])
        #expect(abs((after["rice"] ?? 0) - 45) < 0.001 && before["rice"] == 75)
        #expect(abs((after["pea"] ?? 0) - 130) < 0.001 && before["pea"] == 50)
    }

    @Test func theChangeToTheRecipeIsShown() throws {
        // Two adults and a child at a recipe for four: two and a half portions, whatever the goal.
        let dish = Self.dish(Self.pie), book = Self.book(dish)
        let sheet = try #require(HealthPlates.sheet(for: dish, in: book, to: Self.fits(Self.plan(.lose)), people: Self.family))
        #expect(abs(sheet.toCook - 2.4) < 0.001 && sheet.serves == 4)
        #expect(sheet.change == "The recipe makes 4 adult portions and these plates come to 2.4. Cook 0.6 times the recipe.")
        #expect(!sheet.cook.isEmpty)
        // With just enough eating it, there is no scaling to say, and what differs is still listed.
        let four = Self.family + [FamilyProfile(name: "Gran"), FamilyProfile(name: "Ottilie", stage: .child)]
        let full = Self.dish(Self.curry, eaters: four), fullBook = Self.book(full, people: four)
        let whole = try #require(HealthPlates.sheet(for: full, in: fullBook, to: Self.fits(Self.plan(.lose), people: four), people: four))
        #expect(whole.change == nil && whole.cook.contains { $0.hasPrefix("Rice") })
    }

    @Test func aPortionSetByHandAndASwapAreKept() throws {
        var set = Self.dish()
        set.portions[Self.robin.id] = 0.75
        let byHand = Self.book(set)
        #expect(HealthPlates.fitted(byHand, to: Self.fits(Self.plan(.lose)), people: Self.family) == byHand)
        // A swap two people share: only the adult with the goal has theirs changed.
        let swap = DishSwap(eaters: [Self.robin.id, Self.sam.id], title: "Bean curry", without: ["chicken breast"], with: [Ingredient(name: "butter beans", amount: 120, unit: .gram)])
        let shared = Self.dish(swaps: [swap]), book = Self.book(shared)
        let mine = try #require(HealthPlates.fitted(book, to: Self.fits(Self.plan(.lose)), people: Self.family).plan.dish(shared.id))
        #expect(mine.title(for: Self.robin.id) == "Bean curry" && mine.title(for: Self.sam.id) == "Bean curry")
        #expect(mine.swap(for: Self.sam.id)?.with == swap.with && mine.portions[Self.sam.id] == nil)
        #expect(mine.swap(for: Self.robin.id)?.without == ["chicken breast"] && mine.swap(for: Self.robin.id)?.with.count == 2)
    }

    // MARK: An allergy first

    @Test func anAllergyBeatsAGoal() throws {
        // Someone at the table can't have what is in the dish: it isn't plated until that is sorted out.
        let allergic = FamilyProfile(name: "Sam", allergies: [Self.tag("Peanuts")])
        let satay = Self.recipe("Satay chicken", "500 g chicken breast", "300 g rice", "100 g peanut butter")
        let people = [Self.robin, allergic, Self.percy]
        let dish = Self.dish(satay, eaters: people)
        var book = Self.book(dish, people: people)
        book.recipes.append(satay)
        #expect(MealCheck.warnings(for: dish, in: book, people: people).contains { $0.kind == .allergy })
        #expect(HealthPlates.sheet(for: dish, in: book, to: Self.fits(Self.plan(.lose), people: people), people: people) == nil)
        #expect(HealthPlates.fitted(book, to: Self.fits(Self.plan(.lose), people: people), people: people) == book)

        // A side is one nobody at the table is allergic to, and one its eater likes.
        let peas = FamilyProfile(name: "Percy", stage: .child, allergies: [Self.tag("Peas")])
        let fussy = FamilyProfile(id: Self.robin.id, name: "Robin", dislikes: [Self.tag("Broccoli")])
        let plain = Self.recipe("Roast chicken", "1 chicken", "300 g rice")
        let supper = Self.dish(plain, eaters: [fussy, peas])
        var second = Self.book(supper, people: [fussy, peas])
        second.recipes.append(plain)
        let words = try #require(HealthPlates.sheet(for: supper, in: second, to: [fussy.id: .lighter], people: [fussy, peas])?.plates.first?.words)
        #expect(!words.contains("peas") && !words.contains("broccoli") && words.contains("extra carrots"))
    }

    @Test func recipesAreRankedWithNoFigureAndNoneWithAnAllergy() {
        let lentils = Self.recipe("Lentil soup", "300 g red lentils", "3 carrots", "2 onions", "2 sticks celery")
        let toast = Self.recipe("Buttered toast", "8 slices white bread", "100 g butter")
        let satay = Self.recipe("Satay chicken", "500 g chicken breast", "100 g peanut butter")
        let book = MealBook(recipes: [toast, satay, lentils])
        let nuts = FamilyProfile(name: "Sam", allergies: [Self.tag("Peanuts")])
        let ranked = FittingMeal.ranked(book, fit: .lighter, eaters: [nuts])
        #expect(ranked.map(\.recipe.title) == ["Lentil soup", "Buttered toast"])
        #expect(FittingMeal.ranked(book, fit: .larger, eaters: [Self.robin]).count == 3)
        for meal in ranked { #expect(meal.why?.rangeOfCharacter(from: .decimalDigits) == nil && meal.why?.contains("good") != true && meal.why?.contains("calorie") != true) }
    }

    // MARK: Eaten

    @Test func whatWasEatenFillsInThePlannedPlateToChange() throws {
        let dish = Self.dish(), book = Self.book(dish)
        let fitted = HealthPlates.fitted(book, to: Self.fits(Self.plan(.bulk)), people: Self.family)
        let usual = try #require(HealthNutrition.entries(on: Self.monday, person: Self.robin.id, in: book, calendar: Plan.utc).first)
        let planned = try #require(HealthNutrition.entries(on: Self.monday, person: Self.robin.id, in: fitted, calendar: Plan.utc).first)
        #expect(planned.id == usual.id && planned.title == usual.title)
        #expect(abs((planned.amounts[.protein] ?? 0) - (usual.amounts[.protein] ?? 0) * 1.25) < 0.001)
        let half = planned.times(0.5)
        #expect(half.id == planned.id && abs((half.amounts[.energy] ?? 0) * 2 - (planned.amounts[.energy] ?? 0)) < 0.001)
        #expect(planned.times(.nan) == planned && planned.times(0) == planned)
    }

    // MARK: A brain told of a goal

    static func note(_ settings: HealthPlanSettings, holdsLoss: Bool = false) -> MealGoalNote? {
        MealGoalNote(settings, owner: robin, people: family, holdsLoss: holdsLoss, now: Plan.now, calendar: Plan.utc)
    }
    static let claude = BrainSettings(kind: .claude), chatGPT = BrainSettings(kind: .openAI)

    @Test func withTheSwitchOffNothingIsSaid() {
        var settings = Self.plan(.lose)
        settings.setAdult(OtherAdult(id: Self.sam.id, portion: 1.5, agreesToBrain: true))
        #expect(!settings.usesGoalInMealPlans && Self.note(settings) == nil)
        // The question itself never hints at one.
        let prompt = (MealIdeas.prompt(days: [Self.monday, Self.tuesday]) ?? "").lowercased()
        for word in ["weight", "protein", "goal", "portion", "calorie", "bulk", "diet", "health"] { #expect(!prompt.contains(word)) }
    }

    @Test func withItOnOnlyTheAgreedGoalsAndPortionsGo() throws {
        var settings = Self.plan(.lose)
        settings.setAdult(OtherAdult(id: Self.sam.id, portion: 1.5))
        settings.useGoalInMealPlans(agreed: nil)
        // Sam hasn't agreed to it.
        #expect(try #require(Self.note(settings)).lines == ["Adult 1 wants to lose weight: a little less of the starchy or rich part, extra vegetables and enough protein."])
        settings.setAdult(OtherAdult(id: Self.sam.id, portion: 1.5, agreesToBrain: true))
        settings.setAdult(OtherAdult(id: Self.percy.id, goal: .lose, agreesToBrain: true))
        let note = try #require(Self.note(settings))
        #expect(note.lines.count == 2 && note.lines[1] == "Adult 2 has one and a half portions.")
        for name in Self.family.map(\.name) { #expect(!note.text.contains(name)) }
        for word in ["kg", "53.5", "steps", "workout", "minutes"] { #expect(!note.text.contains(word)) }
        #expect(note.text.contains("never a child's portion") && note.text.contains("allergy always comes before"))
        // With losing held back, that goal isn't sent.
        #expect(Self.note(settings, holdsLoss: true)?.lines == ["Adult 1 has one and a half portions."])
        let changes: [(inout HealthPlanSettings) -> Void] = [{ $0.paused = true }, { $0.numbersHidden = true }, { $0.end() }, { $0.stopUsingGoalInMealPlans() }]
        for change in changes {
            var off = settings
            change(&off)
            #expect(Self.note(off) == nil)
        }
    }

    @Test func itGoesOnlyToTheCompanyAndInTheWordsAgreedTo() throws {
        var settings = Self.plan(.lose)
        settings.useGoalInMealPlans(agreed: nil)
        let note = try #require(Self.note(settings))
        #expect(note.mayGo(to: .onDevice, consent: nil))
        for brain in BrainKind.allCases where brain.leavesDevice { #expect(!note.mayGo(to: BrainSettings(kind: brain), consent: nil), "\(brain)") }
        let agreed = note.consent(to: Self.claude, at: Plan.now)
        #expect(note.mayGo(to: Self.claude, consent: agreed) && !note.mayGo(to: Self.chatGPT, consent: agreed))
        #expect(MealGoalNote.recipient(Self.claude) == "Anthropic")
        // Someone else added since, or another goal, is asked about again.
        settings.setAdult(OtherAdult(id: Self.sam.id, goal: .bulk, agreesToBrain: true))
        let wider = try #require(Self.note(settings))
        #expect(!wider.mayGo(to: Self.claude, consent: agreed))
        settings.useGoalInMealPlans(agreed: agreed)
        #expect(settings.goalConsent == agreed)
        settings.stopUsingGoalInMealPlans()
        #expect(settings.goalConsent == nil && !settings.usesGoalInMealPlans)
    }

    /// The words hold nothing the shield would take out, so what the sheet showed is what goes.
    @Test func theShieldFindsNothingToChangeInIt() async throws {
        var settings = Self.plan(.bulk)
        settings.setAdult(OtherAdult(id: Self.sam.id, portion: 0.75, agreesToBrain: true))
        settings.useGoalInMealPlans(agreed: nil)
        let text = try #require(Self.note(settings)).text
        let clean = try await Vault.fresh.appShield().clean(CloudWords(question: text)) { _ in ShieldModelResult(found: []) }
        #expect(clean.words.question == text)
    }

    static func action(_ title: String, person: String? = nil, tool: String = MealProposal.planTool) -> ProposedAction {
        var arguments = ["day": tuesday, "slot": "dinner", "title": title]
        arguments["person"] = person
        return ProposedAction(tool: tool, arguments: arguments)
    }

    @Test func whatComesBackIsChecked() {
        let nuts = FamilyProfile(name: "Sam", allergies: [Self.tag("Peanuts")])
        let satay = Self.recipe("Satay chicken", "500 g chicken breast", "100 g peanut butter")
        let book = MealBook(recipes: [Self.curry, satay]), profiles = ProfileBook(people: [Self.robin, nuts, Self.percy], owner: Self.robin.id)
        func refusal(_ action: ProposedAction) -> String? { MealGoalCheck.refusal(of: action, book: book, profiles: profiles, now: Plan.now, calendar: Plan.utc) }
        #expect(refusal(Self.action("Chicken curry")) == nil)
        #expect(refusal(Self.action("Satay chicken"))?.contains("because of an allergy") == true)
        #expect(refusal(Self.action("Small portion of curry", person: "Percy"))?.contains("never changes what a child is given") == true)
        #expect(refusal(Self.action("Low calorie curry"))?.contains("child") == true)
        // The same words for an adult alone are theirs to weigh up.
        #expect(refusal(Self.action("Lighter curry", person: "Robin")) == nil)
        for title in ["Skip dinner", "Nothing", "Water fast", "Meal replacement shake"] { #expect(refusal(Self.action(title, person: "Robin")) != nil, "\(title)") }
        #expect(refusal(ProposedAction(tool: MealProposal.shopTool, arguments: ["text": "milk"])) == nil)

        #expect(MealGoalCheck.reply("Curry on Tuesday suits a busy evening.") == "Curry on Tuesday suits a busy evening.")
        for reply in ["That's about 400 calories each.", "Try an 800 kcal a day plan", "Give Child B a smaller portion", "A water fast would help"] {
            #expect(MealGoalCheck.reply(reply) == MealGoalCheck.plainReply, "\(reply)")
        }
    }

    // MARK: Kept on this device

    @Test func anotherAdultsChoiceIsKeptHereAloneAndListed() throws {
        var vault = Vault.fresh
        vault.healthPlan = Self.plan(.lose)
        vault.healthPlan.setAdult(OtherAdult(id: Self.sam.id, portion: 1.5, agreesToBrain: true))
        let note = try #require(MealGoalNote(preview: vault.healthPlan, owner: Self.robin, people: Self.family, holdsLoss: false, now: Plan.now, calendar: Plan.utc))
        vault.healthPlan.useGoalInMealPlans(agreed: note.consent(to: Self.claude, at: Plan.now))
        #expect(try JSONDecoder().decode(Vault.self, from: JSONEncoder().encode(vault)).healthPlan == vault.healthPlan)
        #expect(vault.healthPlan.adultListings(people: Self.family) == ["Sam: one and a half portions, as you typed it", "Your goal is used in meal ideas, and goes to Anthropic with them"])
        let travelling = try vault.ownDeviceRecords().values.map { String(decoding: $0, as: UTF8.self) }.joined()
        let copy = String(decoding: try JSONEncoder().encode(vault.forAnotherDevice()), as: UTF8.self)
        for text in [travelling, copy] { #expect(!text.contains("agreesToBrain") && !text.contains("wants to lose")) }
        vault.healthPlan.forget(person: Self.sam.id)
        #expect(vault.healthPlan.otherAdults.isEmpty)
        vault.healthPlan.setAdult(OtherAdult(id: Self.sam.id, portion: .nan))
        #expect(vault.healthPlan.otherAdults.isEmpty)
        #expect(OtherAdult(id: Self.sam.id, portion: 9).portion == 2)
    }

    // MARK: The app's side, read from its source

    @Test func theAppTellsOnlyTheMealIdeasBrainAndChecksWhatItSays() throws {
        let model = try OutsideClearingSourceTests.source(OutsideClearingSourceTests.model)
        let ask = try #require(OutsideClearingSourceTests.body(of: "    func ask(_ question: String", in: model))
        #expect(ask.contains("withMealGoal && feature == .mealIdeas && skill == nil ? await mealGoalNote(for: settings) : nil"))
        // Only Ask for meal ideas asks for it: not Ask AI to build it, and nothing in the conversation.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) where file.source.contains("withMealGoal: true") { #expect(file.path.hasSuffix("MealWeekViews.swift")) }
        let checked = try #require(ask.range(of: "MealGoalCheck.refusal(of:")), queued = try #require(ask.range(of: "ActionValidator.decide(action"))
        #expect(checked.upperBound < queued.lowerBound && ask.contains("MealGoalCheck.reply("))
        let app = try OutsideClearingSourceTests.source("Shared/Model/AppModel+HealthPlan.swift")
        let note = try #require(OutsideClearingSourceTests.body(of: "func mealGoalNote(", in: app))
        #expect(note.contains("mayGo(to:"))
        // Nothing else in the app writes a goal into words for a brain.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) where file.source.contains("MealGoalNote(") {
            #expect(file.path.hasSuffix("AppModel+HealthPlan.swift"))
        }
        // The plates are never written into the plan the family shares.
        for file in try RepositoryRulesTests.swiftFiles(in: ["Shared"]) where file.source.contains("HealthPlates.fitted(") {
            #expect(file.path.hasSuffix("AppModel+HealthPlan.swift") && !file.source.contains("$0.meals = "))
        }
    }
}
