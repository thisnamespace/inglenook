import Foundation

/// Everything about meals the vault keeps: the recipe book, the plan, the list that holds
/// everything, the cupboard and the shop rules. The family's own entries, listed in Settings,
/// Meals and What Inglenook knows, where each can be changed or deleted (rule 6).
public struct MealBook: Codable, Sendable, Equatable {
    public static let maxRecipes = 500
    public static let maxCupboardItems = 200

    public var recipes: [Recipe]
    public var plan: MealPlan
    public var list: GroceryList
    /// Staples the family always keeps, such as salt and oil. They are left off the list.
    public var cupboard: [String]
    public var shops: ShopRules
    public var portions: PortionSizes
    /// Whose meals Today and the widget show, as a profile id, set in Meals, Recipes and choices. Nil shows
    /// everyone's. Apple Health follows the owner (`ProfileBook.owner`), not this.
    public var thisPerson: UUID?
    /// Lists outside Inglenook the shopping list is kept in step with, so the family can add by
    /// voice: Reminders for Siri, Home Assistant for Alexa. None until one is switched on.
    public var outsideLists: [OutsideList]
    /// What each person has chosen to track. Off for everyone until switched on.
    public var tracking: TrackingSettings
    /// Prices a brain's web search has seen, for "Cheapest of" rules. Each is kept for a week.
    public var prices: [PriceSeen]
    /// Whether prices are checked, and on which day.
    public var priceChecks: PriceCheckSettings
    /// The dishes this device's person has marked as eaten, for Apple Health.
    public var eaten: [UUID]
    /// Product labels looked up by barcode, from Open Food Facts. Each is kept so it is asked for once.
    public var labels: [FoodLabel]
    /// How busy the family said an evening is, by day, where they changed Inglenook's own word for
    /// it. Dropped two weeks after the day.
    public var evenings: [String: EveningRoom] = [:]
    /// Who eats somewhere else, on which days and meals. Change one with `setElsewhere`.
    public internal(set) var eatsElsewhere: [EatsElsewhere] = []

    /// What the family usually buys, offered when a list is made (`UsualBuys`). Change it with `addUsual`.
    public internal(set) var usuals: [String] = []
    /// What is in the kitchen, and the leftovers (`Pantry`). Off and empty to start with, and shown to no brain but
    /// as the foods on the list someone taps to send (`OddBits`).
    public var pantry = Pantry()
    /// The dinners the family likes, some of them only a name (`FavouriteDish`). Shown to no brain.
    public internal(set) var favourites: [FavouriteDish] = []

    public mutating func removeElsewhere(_ id: EatsElsewhere.ID) { eatsElsewhere.removeAll { $0.id == id } }

    public static let empty = MealBook()

    public init(recipes: [Recipe] = [], plan: MealPlan = MealPlan(), list: GroceryList = GroceryList(),
                cupboard: [String] = [], shops: ShopRules = ShopRules(), portions: PortionSizes = PortionSizes(),
                thisPerson: UUID? = nil, outsideLists: [OutsideList] = [],
                tracking: TrackingSettings = TrackingSettings(), prices: [PriceSeen] = [],
                priceChecks: PriceCheckSettings = PriceCheckSettings(), eaten: [UUID] = [],
                labels: [FoodLabel] = []) {
        self.eaten = eaten
        self.labels = labels
        self.tracking = tracking
        self.prices = prices
        self.priceChecks = priceChecks
        self.outsideLists = outsideLists
        self.recipes = recipes
        self.plan = plan
        self.list = list
        self.cupboard = cupboard
        self.shops = shops
        self.portions = portions
        self.thisPerson = thisPerson
    }

    enum CodingKeys: String, CodingKey { case recipes, plan, list, cupboard, shops, portions, thisPerson, outsideLists, tracking, prices, priceChecks, eaten, labels, evenings, eatsElsewhere, usuals, pantry, favourites }

    /// Each part is read on its own, and each recipe on its own, so one thing a newer build wrote
    /// that this one can't read doesn't lose the rest of the book.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        recipes = (try? c.decodeIfPresent([Lenient<Recipe>].self, forKey: .recipes))?.compactMap(\.value) ?? []
        plan = (try? c.decodeIfPresent(MealPlan.self, forKey: .plan)) ?? MealPlan()
        list = (try? c.decodeIfPresent(GroceryList.self, forKey: .list)) ?? GroceryList()
        cupboard = (try? c.decodeIfPresent([String].self, forKey: .cupboard)) ?? []
        shops = (try? c.decodeIfPresent(ShopRules.self, forKey: .shops)) ?? ShopRules()
        portions = (try? c.decodeIfPresent(PortionSizes.self, forKey: .portions)) ?? PortionSizes()
        thisPerson = try? c.decodeIfPresent(UUID.self, forKey: .thisPerson)
        outsideLists = (try? c.decodeIfPresent([Lenient<OutsideList>].self, forKey: .outsideLists))?.compactMap(\.value) ?? []
        tracking = (try? c.decodeIfPresent(TrackingSettings.self, forKey: .tracking)) ?? TrackingSettings()
        prices = (try? c.decodeIfPresent([Lenient<PriceSeen>].self, forKey: .prices))?.compactMap(\.value) ?? []
        priceChecks = (try? c.decodeIfPresent(PriceCheckSettings.self, forKey: .priceChecks)) ?? PriceCheckSettings()
        eaten = (try? c.decodeIfPresent([UUID].self, forKey: .eaten)) ?? []
        labels = (try? c.decodeIfPresent([Lenient<FoodLabel>].self, forKey: .labels))?.compactMap(\.value) ?? []
        evenings = ((try? c.decodeIfPresent([String: Lenient<EveningRoom>].self, forKey: .evenings)) ?? [:]).compactMapValues(\.value)
        eatsElsewhere = (try? c.decodeIfPresent([Lenient<EatsElsewhere>].self, forKey: .eatsElsewhere))?.compactMap(\.value) ?? []
        usuals = (try? c.decodeIfPresent([String].self, forKey: .usuals)) ?? []
        pantry = (try? c.decodeIfPresent(Pantry.self, forKey: .pantry)) ?? Pantry()
        favourites = (try? c.decodeIfPresent([Lenient<FavouriteDish>].self, forKey: .favourites))?.compactMap(\.value) ?? []
    }

    public var isEmpty: Bool { self == .empty }

    /// The recipes by title, as the book lists them.
    public var recipesByTitle: [Recipe] {
        recipes.sorted { $0.title.localizedCaseInsensitiveCompare($1.title) == .orderedAscending }
    }

    public func recipe(_ id: UUID) -> Recipe? {
        recipes.first { $0.id == id }
    }

    public enum BookError: Error, Equatable, Sendable {
        case full

        public var message: String {
            "The recipe book holds up to \(MealBook.maxRecipes) recipes. Delete one first."
        }
    }

    /// Saves a recipe, tidied by `Recipe.cleaned()`: a new one is added, and one already in the
    /// book is replaced. Dishes cooked from it take its new title.
    @discardableResult
    public mutating func save(_ recipe: Recipe) throws -> Recipe {
        let clean = try recipe.cleaned()
        if let index = recipes.firstIndex(where: { $0.id == clean.id }) {
            recipes[index] = clean
            plan.retitle(recipe: clean.id, to: clean.title)
        } else {
            guard recipes.count < Self.maxRecipes else { throw BookError.full }
            recipes.append(clean)
        }
        matchFavourites(to: clean)
        return clean
    }

    /// Deletes a recipe. Meals planned from it stay on the plan as notes, with nothing to buy.
    public mutating func deleteRecipe(_ id: UUID) {
        recipes.removeAll { $0.id == id }
        plan.forget(recipe: id)
        // Still a favourite, by its name.
        for index in favourites.indices where favourites[index].recipeID == id { favourites[index].recipeID = nil }
    }
}

extension MealPlan {
    /// Unlinks a deleted recipe: its dishes and swaps keep their titles and buy nothing.
    mutating func forget(recipe id: UUID) {
        rewriteDishes { dish in
            if dish.recipeID == id { dish.recipeID = nil }
            for index in dish.swaps.indices where dish.swaps[index].recipeID == id { dish.swaps[index].recipeID = nil }
        }
    }

    /// Links a recipe put back to the dishes and swaps that had it, where they still carry its name.
    mutating func link(recipe: Recipe, to links: DeletedThing.RecipeLinks) {
        rewriteDishes { dish in
            if links.dishes.contains(dish.id), dish.recipeID == nil, dish.title == recipe.title { dish.recipeID = recipe.id }
            for index in dish.swaps.indices where links.swaps.contains(dish.swaps[index].id) && dish.swaps[index].recipeID == nil {
                dish.swaps[index].recipeID = recipe.id
            }
        }
    }

    /// Gives dishes cooked from a recipe its new title, where they still carried the old one.
    mutating func retitle(recipe id: UUID, to title: String) {
        rewriteDishes { dish in
            if dish.recipeID == id { dish.title = title }
        }
    }

    private mutating func rewriteDishes(_ change: (inout Dish) -> Void) {
        for meal in meals {
            let dishes = meal.dishes.map { dish in
                var copy = dish
                change(&copy)
                return copy
            }
            if dishes != meal.dishes { set(dishes, on: meal.day, at: meal.slot) }
        }
    }
}
