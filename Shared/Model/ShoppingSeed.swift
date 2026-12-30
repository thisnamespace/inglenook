#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedShopping" beside "-InglenookSeedBoard": two shops, a list with something each shop
/// didn't have, what the family usually buys, a recipe, and Sam tracking three figures. All invented, and
/// only in the throwaway vault a UI test runs with (rule 7).
enum ShoppingSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedShopping")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        var book = vault.meals
        let pie = Recipe(title: "Fish pie", serves: 4, ingredients: ["400 g salmon", "1 kg potatoes", "300 ml milk", "200 g peas", "parsley"]
            .compactMap(IngredientParser.ingredient(from:)))
        _ = try? book.save(pie)
        let day = MealDay.stamp(now, calendar: .current)
        let people = vault.profiles.people
        var dish = Dish(recipeID: pie.id, title: pie.title, eaters: people.map(\.id))
        if let sam = people.first(where: { $0.name == "Sam" }) {
            dish.portions[sam.id] = PortionChoice.oneAndAHalf.rawValue
            book.tracking.set(PersonTracking(picks: [.calories, .protein, .salt]), for: sam)
        }
        book.plan.set([dish], on: day, at: .dinner)
        book.shops = ShopRules(shops: [.tesco, .asda], rules: [.everythingElse(at: .tesco)])
        for name in ["Milk", "Bananas", "Porridge oats", "Washing up liquid"] { book.addUsual(name) }
        book.list.add(["Bread", "Tinned tomatoes", "Fennel", "Cumin seeds"], reason: .added(by: nil), at: now)
        if let fennel = book.list.items.first(where: { $0.name == "Fennel" }) {
            book.list.keepForNextShop(fennel.id, missedAt: .tesco, at: now)
        }
        if let cumin = book.list.items.first(where: { $0.name == "Cumin seeds" }) {
            book.list.buy(cumin.id, at: .asda, missedAt: .tesco, at: now)
        }
        vault.meals = book
        return vault
    }
}
#endif
