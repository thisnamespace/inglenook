#if DEBUG
import Foundation
import InglenookCore

/// "-InglenookSeedShopping" beside "-InglenookSeedBoard": two shops, a list with something each shop
/// didn't have, what the family usually buys, a recipe, Percy's wish list, and Sam tracking three figures. All invented, and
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
        if let percy = people.first(where: { $0.name == "Percy" }) {
            if let telescope = vault.wishes.add("Beginner's telescope", for: percy.id, targetPence: 2_000, at: now) {
                vault.wishes.change(telescope.id) {
                    $0.see(WishPrice(pence: 2_499, shop: "Meadow Toys", seenAt: now))
                    $0.see(WishPrice(pence: 1_899, shop: "Harbour Books", seenAt: now))
                }
            }
            vault.wishes.add("Roller skates", for: percy.id, targetPence: 3_500, at: now)
            vault.wishes.add("A book about whales", for: percy.id, at: now)
        }
        return vault
    }
}
#endif
