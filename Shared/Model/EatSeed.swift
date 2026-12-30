#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookUITestMode -InglenookSeedFavourites": an invented family's favourites, some with a recipe and some only a
/// name, with a few months of dinners behind them and none for tonight (rule 7). "allergy" after it gives Ella a nut
/// allergy. "-InglenookSeedRecipePages" opens "Read from a cookery book" with invented pages, as if just read: one that
/// looks right, one over two pages, one with a line that was hard to read and one that is no recipe.
enum EatSeed {
    private static let arguments = ProcessInfo.processInfo.arguments
    static let isOn = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedFavourites")
    static let hasPages = arguments.contains("-InglenookUITestMode") && arguments.contains("-InglenookSeedRecipePages")
    private static var hasAllergy: Bool { arguments.contains("allergy") }

    static func vault(_ fresh: Vault, now: Date = Date()) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        func stamp(_ offset: Int) -> String { MealDay.stamp(calendar.date(byAdding: .day, value: offset, to: now) ?? now, calendar: calendar) }
        let ella = FamilyProfile(name: "Ella", allergies: hasAllergy ? [ProfileTag(text: "nuts")] : [])
        vault.profiles.people = [FamilyProfile(name: "Sam", likes: [ProfileTag(text: "leeks")]), ella, FamilyProfile(name: "Robin", stage: .child)]
        let everyone = vault.profiles.people.map(\.id)
        func recipe(_ title: String, _ minutes: Int, _ lines: String) -> Recipe {
            Recipe(title: title, serves: 4, ingredients: IngredientParser.ingredients(from: lines), minutes: minutes)
        }
        let pie = recipe("Leek and bean pie", 50, "3 leeks\n400 g butter beans\n1 sheet pastry")
        let pasta = recipe("Tomato pasta", 20, "400 g pasta\n2 tins tomatoes\n1 onion")
        let noodles = recipe("Peanut noodles", 15, "300 g rice noodles\n3 tbsp peanut butter\n1 lime")
        for new in [pie, pasta, noodles] {
            _ = try? vault.meals.save(new)
            vault.meals.setFavourite(new.id, true, at: now)
        }
        for name in ["Sausages and mash", "Fish fingers and peas", "Stew"] { vault.meals.addFavourite(name, at: now) }
        let past: [(day: Int, dish: Dish)] = [
            (-60, Dish(recipeID: pie.id, title: pie.title, eaters: everyone)), (-20, Dish(recipeID: pasta.id, title: pasta.title, eaters: everyone)),
            (-33, Dish(title: "Sausages and mash", eaters: everyone)), (-3, Dish(title: "Stew", eaters: everyone))
        ]
        for one in past { vault.meals.plan.add(one.dish, on: stamp(one.day), at: .dinner) }
        vault.meals.plan.set([], on: stamp(0), at: .dinner)
        vault.meals.shops = ShopRules(shops: [.waitrose, .tesco])
        return vault
    }

    /// Lines down a column, from a place on the page.
    private static func column(_ lines: [String], x: Double, y: Double, unsure: Set<Int> = []) -> [PrintedLine] {
        lines.enumerated().map { index, text in
            PrintedLine(text, box: PageBox(x: x, y: y + Double(index) * 28, width: Double(text.count) * 9, height: 20), isSure: !unsure.contains(index))
        }
    }

    private static func title(_ text: String) -> PrintedLine { PrintedLine(text, box: PageBox(x: 60, y: 60, width: 600, height: 50)) }

    private static func page(_ parts: [PrintedLine]...) -> [PrintedLine] { parts.flatMap { $0 } }

    static var pages: [[PrintedLine]] {
        let soup = page([title("Carrot and lentil soup")], column(["Serves 4", "Ready in 35 minutes"], x: 60, y: 130),
                        column(["Ingredients", "1 kg carrots", "200 g red lentils", "1 onion, chopped", "1 l vegetable stock"], x: 60, y: 230),
                        column(["Method", "1 Fry the onion in a little oil.", "2 Add the rest and simmer for", "25 minutes, then blend it."], x: 440, y: 230))
        let pot = page([title("Sunday bean pot")], column(["Serves 6"], x: 60, y: 130),
                       column(["2 tins beans", "3 carrots", "1 onion", "2 tbsp paprika"], x: 60, y: 200))
        let over = column(["Chop the onion and cook it gently for ten minutes.", "Add the rest and simmer for an hour."], x: 60, y: 120)
        let rice = page([title("Lemon rice")], column(["Ingredients", "3OO g rice", "2 lemons", "1 bunch parsley"], x: 60, y: 200, unsure: [1]),
                        column(["Method", "1 Boil the rice until it is tender.", "2 Stir in the lemon and parsley."], x: 440, y: 200))
        let garden = column(["Notes on the garden, and a list of", "what was planted in the spring,", "with dates and the weather that week", "written down each evening"],
                            x: 60, y: 120)
        return [soup, pot, over, rice, garden]
    }
}
#endif
