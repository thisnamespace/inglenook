import Foundation

// Meals that fit a health plan (Michael's yes in principle, 28 Dec 2026): one family dish, plated
// differently. A goal changes only that adult's own plate, on this device. It never changes the dish, a
// child's portion or what the family sees, and an allergy always comes first. All plain code.
//
// The change is worked out each time from the plan and the recipe, and is never written into the meal plan,
// which is shared with the family and other devices (`VisitorBook.countedIn` does the same for a visitor).
// It takes the goal and nothing Apple Health answered about activity, so a missed workout can't change dinner.

/// Another adult's goal or portion, typed in by hand. Never their weight.
public struct OtherAdult: Codable, Sendable, Hashable, Identifiable {
    public static let portions = 0.5...2.0

    /// Their profile.
    public var id: UUID
    public var goal: HealthGoal?
    public private(set) var portion: Double?
    /// They have said a brain may be told, with "Use my goal in meal plans" on. Asked for apart from the rest.
    public var agreesToBrain: Bool

    public init(id: UUID, goal: HealthGoal? = nil, portion: Double? = nil, agreesToBrain: Bool = false) {
        self.id = id
        self.goal = goal
        self.portion = portion.flatMap { $0.isFinite ? min(max($0, Self.portions.lowerBound), Self.portions.upperBound) : nil }
        self.agreesToBrain = agreesToBrain
    }

    enum CodingKeys: String, CodingKey { case id, goal, portion, agreesToBrain }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(id: try c.decode(UUID.self, forKey: .id), goal: (try? c.decodeIfPresent(HealthGoal.self, forKey: .goal)) ?? nil,
                  portion: (try? c.decodeIfPresent(Double.self, forKey: .portion)) ?? nil,
                  agreesToBrain: (try? c.decodeIfPresent(Bool.self, forKey: .agreesToBrain)) ?? false)
    }

    /// "losing weight", "one and a half portions". Nil when nothing differs for them.
    public var words: String? {
        if let portion { return PlateFit.portion(portion).amount }
        return switch goal {
        case .lose: "losing weight"
        case .bulk: "bulking"
        case .maintain, nil: nil
        }
    }

    var fit: PlateFit? { portion.map(PlateFit.portion) ?? goal.flatMap(PlateFit.init) }
}

/// How one adult's plate differs from their usual one.
public enum PlateFit: Sendable, Hashable {
    /// More vegetables, a little less of the starchy part and all of the protein.
    case lighter
    /// A larger helping, protein and starch alike.
    case larger
    /// A portion typed in, as a share of an adult's.
    case portion(Double)

    public init?(_ goal: HealthGoal) {
        switch goal {
        case .lose: self = .lighter
        case .bulk: self = .larger
        case .maintain: return nil
        }
    }

    /// "one and a half portions".
    var amount: String {
        guard case .portion(let size) = self else { return "" }
        return switch PortionChoice(rawValue: size) {
        case .half: "half a portion"
        case .threeQuarters: "three quarters of a portion"
        case .one: "one portion"
        case .oneAndAHalf: "one and a half portions"
        case .two: "two portions"
        case nil: "\(MealText.amount(size)) portions"
        }
    }
}

extension HealthPlanSettings {
    /// Whose plate differs, and how. Empty with no plan, or with one that is paused or hidden, so meals then
    /// work as they always did. Never holds a child, whoever typed one in.
    /// - Parameters:
    ///   - owner: the adult whose device this is (`HealthPlanSafety.adult`).
    ///   - holdsLoss: their weight has fallen far or fast enough, or isn't known yet, so nothing encourages losing more.
    public func plates(owner: FamilyProfile?, people: [FamilyProfile], holdsLoss: Bool, now: Date, calendar: Calendar) -> [UUID: PlateFit] {
        guard isActive, let owner else { return [:] }
        var fits: [UUID: PlateFit] = [:]
        for adult in otherAdults where adult.id != owner.id {
            guard let person = people.first(where: { $0.id == adult.id }), HealthPlanSafety.isAdult(person, now: now, calendar: calendar) else { continue }
            fits[adult.id] = adult.fit
        }
        if let goal, !(goal == .lose && holdsLoss) { fits[owner.id] = PlateFit(goal) }
        return fits
    }
}

/// One adult's plate at one dish.
public struct HealthPlate: Sendable, Hashable, Identifiable {
    public var person: UUID
    /// In kitchen terms: "extra broccoli, and a smaller spoon of rice".
    public var words: String
    public var id: UUID { person }
}

/// A dish with its plates, and what to cook so that they and any leftovers use all of it.
public struct PlateSheet: Sendable, Hashable {
    /// The dish as this device adds it up. Never written to the plan.
    public var dish: Dish
    public var plates: [HealthPlate]
    /// Adult portions the recipe makes as written.
    public var serves: Double
    /// Adult portions on everyone's plates, and kept for leftovers.
    public var onPlates: Double
    public var leftovers: Double
    /// Each ingredient as the plates and the leftovers need it, sides included.
    public var needs: [GroceryNeed]
    /// The same for the recipe as written.
    public var asWritten: [GroceryNeed]

    /// What to cook, line by line: "Rice, 270 g". Empty when it is the recipe as written.
    public var cook: [String] {
        func lines(_ needs: [GroceryNeed]) -> [String] { needs.map { $0.amount.text.isEmpty ? $0.name : "\($0.name), \($0.amount.text)" } }
        return lines(needs) == lines(asWritten) ? [] : lines(needs)
    }

    public var toCook: Double { onPlates + leftovers }

    /// "The recipe makes 4 portions and this comes to 3.4, so cook 0.85 of it." Nil when they are the same.
    public var change: String? {
        guard abs(toCook - serves) > 0.01 else { return nil }
        let kept = leftovers > 0 ? ", with \(MealText.amount(leftovers)) kept for leftovers" : ""
        return "The recipe makes \(MealText.amount(serves)) adult portions and these plates come to \(MealText.amount(toCook))\(kept). Cook \(MealText.amount(toCook / serves)) times the recipe."
    }
}

public enum HealthPlates {
    /// One of the 5 A Day, in grams.
    static let side = 80.0
    static let lessStarch = 0.6
    static let smaller = 0.9
    static let larger = 1.25

    /// The book as this device adds it up: for the shopping, and for what is on your own plate. The same book
    /// when nobody's plate differs.
    /// - Parameter days: the only days looked at, or nil for every one.
    public static func fitted(_ book: MealBook, to fits: [UUID: PlateFit], people: [FamilyProfile], on days: [String]? = nil) -> MealBook {
        guard !fits.isEmpty else { return book }
        var copy = book
        for meal in book.plan.meals where days?.contains(meal.day) ?? true {
            copy.plan.set(meal.dishes.map { fit($0, in: book, to: fits, people: people).dish }, on: meal.day, at: meal.slot)
        }
        return copy
    }

    /// A dish's plates and what to cook. Nil when nobody's plate at it differs, or it has no recipe to plate from.
    public static func sheet(for dish: Dish, in book: MealBook, to fits: [UUID: PlateFit], people: [FamilyProfile]) -> PlateSheet? {
        let fitted = fit(dish, in: book, to: fits, people: people)
        guard !fitted.plates.isEmpty, dish.leftoverOf == nil, let recipe = dish.recipeID.flatMap(book.recipe) else { return nil }
        let sizes = book.portionSizes(people: people)
        // Someone having another recipe altogether isn't fed from this one.
        let eating = Set(fitted.dish.eaters).filter { fitted.dish.swap(for: $0)?.recipeID == nil }
        let kept = book.plan.meals.flatMap(\.dishes).filter { $0.leftoverOf == dish.id }.map { fit($0, in: book, to: fits, people: people).dish }
        // Another dish made with what is left of this one: its share is cooked now too, such as more of a roast.
        let made = book.plan.meals.flatMap(\.dishes).filter { $0.madeFrom == dish.id }.map { fit($0, in: book, to: fits, people: people).dish }
        // And what this one has from an earlier dish is there already.
        let before = dish.madeFrom.flatMap { book.plan.dish($0) }.map { [$0] } ?? []
        // Added up the way the shopping list is, so the two always agree.
        func needs(_ dish: Dish, later: [Dish] = []) -> [GroceryNeed] {
            let days = ["2000-01-01", "2000-01-02", "2000-01-03"]
            let plan = MealPlan(meals: zip(days, [before, [dish], later]).map { PlannedMeal(day: $0, slot: .dinner, dishes: $1) })
            return GroceryBuilder.needs(for: plan, days: days, recipes: book.recipes, portions: sizes).toBuy.compactMap { $0.only(dish.id) }
        }
        return PlateSheet(dish: fitted.dish, plates: fitted.plates, serves: Double(max(recipe.serves, 1)),
                          onPlates: eating.reduce(0) { $0 + sizes.size(for: $1, at: fitted.dish) },
                          leftovers: kept.reduce(0) { total, later in total + Set(later.eaters).reduce(0) { $0 + sizes.size(for: $1, at: later) } },
                          needs: needs(fitted.dish, later: kept + made),
                          asWritten: needs(Dish(recipeID: recipe.id, title: recipe.title, eaters: [], madeFrom: dish.madeFrom)))
    }

    /// The plates at a dish that is leftovers, which has no cooking of its own.
    public static func plates(for dish: Dish, in book: MealBook, to fits: [UUID: PlateFit], people: [FamilyProfile]) -> [HealthPlate] {
        fit(dish, in: book, to: fits, people: people).plates
    }

    static func fit(_ dish: Dish, in book: MealBook, to fits: [UUID: PlateFit], people: [FamilyProfile]) -> (dish: Dish, plates: [HealthPlate]) {
        let recipeID = dish.recipeID ?? dish.leftoverOf.flatMap { book.plan.dish($0)?.recipeID }
        guard !fits.isEmpty, !dish.eaters.isEmpty, let recipe = recipeID.flatMap(book.recipe) else { return (dish, []) }
        // An allergy comes first: a dish with one found in it for anyone eating it is left for that to be sorted out.
        let before = MealCheck.warnings(for: dish, in: book, people: people)
        guard !before.contains(where: { $0.kind == .allergy }) else { return (dish, []) }
        var result = dish
        var plates: [HealthPlate] = []
        for person in people where dish.eaters.contains(person.id) {
            // Never a child's, and never a portion the family set for this dish by hand.
            guard let fit = fits[person.id], !person.mayBeChild, dish.portions[person.id] == nil else { continue }
            var next = result
            guard let words = plate(fit, for: person, at: &next, recipe: recipe, in: book, people: people) else { continue }
            let after = MealCheck.warnings(for: next, in: book, people: people)
            guard Set(after.filter { $0.kind != .dislike }).isSubset(of: before) else { continue }
            result = next
            plates.append(HealthPlate(person: person.id, words: words))
        }
        return (result, plates)
    }

    /// Changes one person's own plate, and says how. Everyone else's part of the dish is as it was.
    private static func plate(_ fit: PlateFit, for person: FamilyProfile, at dish: inout Dish, recipe: Recipe, in book: MealBook, people: [FamilyProfile]) -> String? {
        let usual = book.portions.size(for: person.id)
        switch fit {
        case .portion(let size):
            guard abs(size - usual) > 0.01 else { return nil }
            dish.portions[person.id] = size
            return fit.amount
        case .larger:
            dish.portions[person.id] = usual * larger
            let starch = dish.swap(for: person.id) == nil ? servedApart(in: recipe, title: dish.title) : nil
            return "a larger helping" + (starch.map { ", with plenty of \(spoken($0))" } ?? "")
        case .lighter:
            // Leftovers have nothing bought for them, and another recipe altogether can't be added to here.
            let own = dish.swap(for: person.id)
            guard dish.leftoverOf == nil, own?.recipeID == nil else {
                dish.portions[person.id] = usual * smaller
                return "a slightly smaller helping"
            }
            let veg = vegetable(for: person, at: dish, recipe: recipe, in: book, people: people)
            var mine = DishSwap(eaters: [person.id], title: dish.title(for: person.id), without: own?.without ?? [], with: own?.with ?? [])
            var size = usual
            let words: String
            if own == nil, let starch = servedApart(in: recipe, title: dish.title), let amount = starch.amount {
                mine.without.append(starch.name)
                var less = starch
                less.id = UUID()
                less.amount = amount / Double(max(recipe.serves, 1)) * lessStarch
                mine.with.append(less)
                words = (veg.map { "extra \($0), and " } ?? "") + "a smaller spoon of \(spoken(starch))"
            } else {
                size = usual * smaller
                words = "a slightly smaller helping" + (veg.map { ", with extra \($0)" } ?? "")
            }
            // What a swap adds is written for one portion, and this is a side for one plate.
            if let veg { mine.with.append(Ingredient(name: veg, amount: side / size, unit: .gram)) }
            dish.portions[person.id] = size
            take(person.id, outOf: &dish)
            dish.swaps.append(mine)
            return words
        }
    }

    private static func take(_ person: UUID, outOf dish: inout Dish) {
        dish.swaps = dish.swaps.compactMap { swap in
            var kept = swap
            kept.eaters.removeAll { $0 == person }
            return kept.eaters.isEmpty ? nil : kept
        }
    }

    // MARK: What is in the dish

    private static let apart: Set<String> = ["rice", "couscous", "bulgur", "chip", "naan", "spaghetti", "tagliatelle"]
    /// Dishes where the starch is cooked in, so it can't be spooned separately.
    private static let together: Set<String> = ["pie", "bake", "risotto", "paella", "lasagne", "lasagna", "soup", "stew", "casserole", "gratin", "hash", "salad",
                                                "pilaf", "biryani", "fried", "pudding", "traybake", "jambalaya", "kedgeree", "stir", "stuffed"]

    /// The starchy part, where it is served beside the rest and has an amount.
    static func servedApart(in recipe: Recipe, title: String) -> Ingredient? {
        guard together.isDisjoint(with: MealText.folded(title).split { !$0.isLetter }.map(String.init)) else { return nil }
        return recipe.ingredients.first { ingredient in
            let words = GroceryBuilder.key(for: ingredient.name).split(separator: " ").map(String.init)
            guard (ingredient.amount ?? 0) > 0, let last = words.last, !words.contains("cauliflower") else { return false }
            return apart.contains(last) || words == ["new", "potato"]
        }
    }

    private static func spoken(_ starch: Ingredient) -> String {
        let name = MealText.folded(starch.name)
        return name == "new potato" ? "new potatoes" : name.hasSuffix("chip") ? name + "s" : name
    }

    private static let vegetables = ["broccoli", "carrots", "green beans", "peas", "courgette", "cauliflower", "cabbage"]

    /// A plain vegetable for the side: one that is in the dish already if there is one, and only one that
    /// suits everybody at the table, since it is served beside them.
    static func vegetable(for person: FamilyProfile, at dish: Dish, recipe: Recipe, in book: MealBook, people: [FamilyProfile]) -> String? {
        let inDish = Set(recipe.ingredients.map { GroceryBuilder.key(for: $0.name) })
        let ordered = vegetables.filter { inDish.contains(GroceryBuilder.key(for: $0)) } + vegetables.filter { !inDish.contains(GroceryBuilder.key(for: $0)) }
        return ordered.first { name in
            let side = Recipe(title: "Side", serves: 1, ingredients: [Ingredient(name: name, amount: Self.side, unit: .gram)])
            let warnings = MealCheck.warnings(for: Dish(recipeID: side.id, title: "Side", eaters: dish.eaters), in: MealBook(recipes: [side], labels: book.labels), people: people)
            return !warnings.contains { $0.kind == .allergy || $0.kind == .notChecked || $0.kind == .diet || $0.kind == .dislike && $0.person == person.id }
        }
    }
}

/// Saved recipes in the order they suit a plan. Only an order and a few plain words: no figure, and nothing
/// called good or bad. One with an allergy in it for anyone eating is never in the list.
public struct FittingMeal: Sendable, Hashable, Identifiable {
    public var recipe: Recipe
    public var why: String?
    public var id: UUID { recipe.id }

    public static func ranked(_ book: MealBook, fit: PlateFit?, eaters: [FamilyProfile], tables: FoodTables = .shared) -> [FittingMeal] {
        let scored = book.recipesByTitle.compactMap { recipe -> (meal: FittingMeal, score: Double)? in
            let warnings = MealCheck.warnings(for: Dish(recipeID: recipe.id, title: recipe.title, eaters: eaters.map(\.id)), in: book, people: eaters)
            guard !warnings.contains(where: { $0.kind == .allergy || $0.kind == .diet || $0.kind == .dislike }) else { return nil }
            let found = MealNutrition.recipe(recipe, tables: tables)
            // Too little of it known to say anything: it goes last, with no reason given.
            guard found.counted * 2 >= found.ingredients, found.counted > 0 else { return (FittingMeal(recipe: recipe), -1) }
            let portion = found.perPortion, plants = Double(found.plants.count)
            let score = fit == .larger ? portion.protein / 10 + portion.carbohydrate / 40 + plants / 4
                : max(0, plants + portion.fibre / 5 + portion.protein / 15 - portion.saturates / 8)
            var reasons: [String] = []
            if portion.protein >= 20 { reasons.append("plenty of protein") }
            if plants >= 3 { reasons.append("a few different vegetables or pulses") }
            if fit == .larger, portion.carbohydrate >= 60 { reasons.append("filling") }
            return (FittingMeal(recipe: recipe, why: reasons.isEmpty ? nil : Recipients.list(reasons)), score)
        }
        return scored.enumerated().sorted { ($1.element.score, $0.offset) < ($0.element.score, $1.offset) }.map(\.element.meal)
    }

    init(recipe: Recipe, why: String? = nil) {
        self.recipe = recipe
        self.why = why
    }
}

extension HealthEntry {
    /// The same meal at another size, for someone who ate more or less than was planned.
    public func times(_ share: Double) -> HealthEntry {
        var copy = self
        copy.amounts = amounts.mapValues { $0 * (share.isFinite && share > 0 ? share : 1) }
        return copy
    }
}

extension Vault {
    /// Someone listed as another adult turned out to be the person whose device this is (`SamePerson.swift`), so what was
    /// typed in for them as another adult goes.
    mutating func noLongerAnotherAdult(_ id: FamilyProfile.ID) { healthPlan.forget(person: id) }
}
