#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookUITestMode -InglenookSeedPantry": Use what we have on, with invented recipes, foods and leftovers, last
/// night's roast and tonight's dinner (rule 7). "-InglenookSeedPantry empty" is it switched on with nothing noted, and
/// "-InglenookSeedDinnerTime" beside it takes it as 8 in the evening, when home asks "Any left?".
enum PantrySeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedPantry")
    static let isDinnerTime = isOn && arguments.contains("-InglenookSeedDinnerTime")

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: now) ?? now }
        func stamp(_ offset: Int) -> String { MealDay.stamp(day(offset), calendar: calendar) }
        // Since the day before last, so last night's dinner counts.
        vault.meals.useWhatWeHave(now: day(-2), calendar: calendar)
        if let flag = arguments.firstIndex(of: "-InglenookSeedPantry"), flag + 1 < arguments.count, arguments[flag + 1] == "empty" { return vault }

        if vault.profiles.people.count < 2 { vault.profiles.people += [FamilyProfile(name: "Ella"), FamilyProfile(name: "Percy", stage: .child)] }
        let everyone = vault.profiles.people.map(\.id)
        func recipe(_ title: String, _ minutes: Int, _ lines: String) -> Recipe {
            Recipe(title: title, serves: 4, ingredients: IngredientParser.ingredients(from: lines), minutes: minutes)
        }
        let roast = recipe("Roast chicken", 100, "2 kg chicken\n1 kg potatoes\n500 g carrots")
        let curry = recipe("Chicken curry", 40, "600 g chicken breast\n300 g rice\n2 onions")
        let pie = recipe("Cottage pie", 60, "500 g mince\n1 kg potatoes\n1 cabbage")
        let pasta = recipe("Tomato pasta", 20, "400 g pasta\n2 tins tomatoes")
        for new in [roast, curry, pie, pasta] { try? vault.meals.save(new) }
        let last = Dish(recipeID: roast.id, title: roast.title, eaters: everyone)
        for offset in [-1, 0] { vault.meals.plan.set([], on: stamp(offset), at: .dinner) }
        vault.meals.plan.add(last, on: stamp(-1), at: .dinner)
        // With no recipe, so that nothing is taken off what is in, whatever time the test runs.
        vault.meals.plan.add(Dish(title: "Fish and chips", eaters: everyone), on: stamp(0), at: .dinner)
        if let eaten = vault.meals.couldHaveLeft(now: now, calendar: calendar).first(where: { $0.id == last.id }) {
            vault.meals.answer(.enough, for: eaten, today: stamp(0))
        }
        let frozen = Dish(title: "Lentil soup", eaters: everyone)
        vault.meals.plan.add(frozen, on: stamp(-1), at: .lunch)
        if let eaten = vault.meals.couldHaveLeft(now: now, calendar: calendar).first(where: { $0.id == frozen.id }) {
            vault.meals.answer(.enough, for: eaten, today: stamp(0))
            vault.meals.pantry.freeze(frozen.id, today: stamp(0))
        }
        for item in [
            PantryItem(name: "Mince", amount: GroceryAmount(grams: 500), origin: .bought, seenOn: stamp(0), boughtOn: stamp(0), useBy: stamp(2)),
            PantryItem(name: "Cabbage", amount: GroceryAmount(counts: ["": 0.5]), seenOn: stamp(0), needsUsing: true),
            PantryItem(name: "Pasta", amount: GroceryAmount(grams: 250), seenOn: stamp(-1)),
            PantryItem(name: "Rice", seenOn: stamp(-1)),
            PantryItem(name: "Milk", amount: GroceryAmount(millilitres: 1000), origin: .bought, seenOn: stamp(-20), boughtOn: stamp(-20)),
        ] { vault.meals.pantry.say(item) }
        vault.policy.set(Grant(access: .read, cloudVisibility: .full), for: .meals)
        return FridgePhotoSeed.vault(vault)
    }
}
#endif
