import Foundation

// Meals and groceries, step 8 (docs/plans/meals.md, section 6): Tracking. Off for everyone until
// switched on, and each person picks what they track. A child's profile can have Variety and Good
// sources and nothing else: a child's calories are never counted or shown (Michael, 22 Dec 2026).
// Everything is worked out on the device from the built-in food tables.

/// Something a person can choose to track.
public enum TrackPick: String, Codable, Sendable, CaseIterable, Hashable {
    case variety, goodSources, fibre, protein, calories, carbohydrate, sugars, fat, saturates, salt

    public var label: String {
        switch self {
        case .variety: "Variety"
        case .goodSources: "Good sources"
        case .fibre: "Fibre"
        case .protein: "Protein"
        case .calories: "Calories"
        case .carbohydrate: "Carbohydrate"
        case .sugars: "Sugars"
        case .fat: "Fat"
        case .saturates: "Saturated fat"
        case .salt: "Salt"
        }
    }

    /// The picks with no numbers about the person: counts of meals only. The only ones a child can have.
    public var isCountsOnly: Bool { self == .variety || self == .goodSources }

    public var unit: String { self == .calories ? "kcal" : "g" }

    /// The figure this pick reads. Nil for the counts-only picks.
    public func amount(in nutrition: Nutrition) -> Double? {
        switch self {
        case .variety, .goodSources: nil
        case .fibre: nutrition.fibre
        case .protein: nutrition.protein
        case .calories: nutrition.kcal
        case .carbohydrate: nutrition.carbohydrate
        case .sugars: nutrition.sugars
        case .fat: nutrition.fat
        case .saturates: nutrition.saturates
        case .salt: nutrition.salt
        }
    }

    /// "1,900 kcal", "24 g", "5.2 g".
    public func text(_ amount: Double) -> String {
        let rounded = self == .salt || amount < 10 ? (amount * 10).rounded() / 10 : amount.rounded()
        let number = rounded == rounded.rounded() ? String(Int(rounded)) : String(rounded)
        var grouped = ""
        let whole = number.split(separator: ".").first.map(String.init) ?? number
        for (offset, digit) in whole.reversed().enumerated() {
            if offset > 0, offset % 3 == 0 { grouped.insert(",", at: grouped.startIndex) }
            grouped.insert(digit, at: grouped.startIndex)
        }
        return grouped + number.dropFirst(whole.count) + " " + unit
    }
}

/// A nutrient a meal can be a good source of.
public enum GoodSource: String, Codable, Sendable, CaseIterable, Hashable {
    case iron, calcium, vitaminA, vitaminC, vitaminD, vitaminB12, folate, iodine, omega3

    public var label: String {
        switch self {
        case .iron: "iron"
        case .calcium: "calcium"
        case .vitaminA: "vitamin A"
        case .vitaminC: "vitamin C"
        case .vitaminD: "vitamin D"
        case .vitaminB12: "vitamin B12"
        case .folate: "folate"
        case .iodine: "iodine"
        case .omega3: "omega-3"
        }
    }

    /// The least an adult portion must hold to count: 15% of the reference intake on UK food
    /// labels, which is the bar for calling a food a source. Omega-3 has no reference intake, so
    /// it uses the bar for that claim, 0.3 g.
    public var threshold: Double {
        switch self {
        case .iron: 14 * 0.15
        case .calcium: 800 * 0.15
        case .vitaminA: 800 * 0.15
        case .vitaminC: 80 * 0.15
        case .vitaminD: 5 * 0.15
        case .vitaminB12: 2.5 * 0.15
        case .folate: 200 * 0.15
        case .iodine: 150 * 0.15
        case .omega3: 0.3
        }
    }

    func amount(in nutrition: Nutrition) -> Double {
        switch self {
        case .iron: nutrition.iron
        case .calcium: nutrition.calcium
        case .vitaminA: nutrition.vitaminA
        case .vitaminC: nutrition.vitaminC
        case .vitaminD: nutrition.vitaminD
        case .vitaminB12: nutrition.vitaminB12
        case .folate: nutrition.folate
        case .iodine: nutrition.iodine
        case .omega3: nutrition.omega3
        }
    }

    /// The nutrients an adult portion of this is a good source of.
    public static func found(in portion: Nutrition) -> Set<GoodSource> {
        Set(allCases.filter { $0.amount(in: portion) >= $0.threshold })
    }
}

/// A target a person may set for a figure they track. Without one the figure is just shown.
public struct TrackTarget: Codable, Sendable, Hashable {
    public enum Kind: String, Codable, Sendable, CaseIterable, Hashable {
        case atLeast, atMost

        public var label: String { self == .atLeast ? "At least" : "At most" }
    }

    public var kind: Kind
    /// A day's amount, in the pick's unit.
    public var amount: Double

    public init(kind: Kind, amount: Double) {
        self.kind = kind
        self.amount = amount
    }

    public func isMet(by amount: Double) -> Bool {
        kind == .atLeast ? amount >= self.amount : amount <= self.amount
    }
}

/// What one person tracks. Empty means tracking is off for them.
public struct PersonTracking: Codable, Sendable, Hashable {
    public var picks: Set<TrackPick>
    /// The nutrients Good sources counts for them.
    public var sources: Set<GoodSource>
    /// Targets by pick.
    public var targets: [String: TrackTarget]

    public init(picks: Set<TrackPick> = [], sources: Set<GoodSource> = [], targets: [String: TrackTarget] = [:]) {
        self.picks = picks
        self.sources = sources
        self.targets = targets
    }

    public static let off = PersonTracking()

    public var isOff: Bool { picks.isEmpty }

    public func target(for pick: TrackPick) -> TrackTarget? {
        picks.contains(pick) && !pick.isCountsOnly ? targets[pick.rawValue] : nil
    }

    /// The same choices cut down to what a child may have: Variety and Good sources, no figures
    /// and no targets.
    public var forAChild: PersonTracking {
        PersonTracking(picks: picks.filter(\.isCountsOnly), sources: sources, targets: [:])
    }

    /// The figures tracked, in a fixed order.
    public var figures: [TrackPick] { TrackPick.allCases.filter { picks.contains($0) && !$0.isCountsOnly } }
}

/// Everyone's tracking choices, kept in the vault.
public struct TrackingSettings: Codable, Sendable, Hashable {
    /// By profile id. Anyone missing has tracking off.
    private var people: [String: PersonTracking]

    public init() { people = [:] }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        people = (try? c.decode([String: PersonTracking].self)) ?? [:]
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(people)
    }

    public var isOff: Bool { people.values.allSatisfy(\.isOff) }

    /// What this person tracks. For a child, or someone nobody has said is an adult, it is always cut down to the
    /// counts-only picks, whatever was saved, so a child who was an adult in an older copy still has no figures.
    public func tracking(for person: FamilyProfile) -> PersonTracking {
        let saved = people[person.id.uuidString] ?? .off
        return person.mayBeChild ? saved.forAChild : saved
    }

    public mutating func set(_ tracking: PersonTracking, for person: FamilyProfile) {
        let kept = person.mayBeChild ? tracking.forAChild : tracking
        people[person.id.uuidString] = kept.isOff && kept.sources.isEmpty ? nil : kept
    }

    public mutating func forget(person: UUID) {
        people[person.uuidString] = nil
    }

    /// True when anything is kept for this person.
    func has(person: UUID) -> Bool { people[person.uuidString] != nil }
}

/// What is in one person's version of a dish.
public struct DishNutrition: Sendable, Hashable {
    /// For one adult portion: the recipe divided by how many it serves.
    public var perPortion = Nutrition()
    /// How many of the ingredients were found in the tables with an amount that could be weighed.
    public var counted = 0
    public var ingredients = 0
    public var groups: Set<FoodGroup> = []
    /// The different fruit, vegetables and pulses in it, by the tables' own names.
    public var plants: Set<String> = []
    public var hasMeat = false
    public var hasFish = false
    public var hasOilyFish = false

    /// "from 7 of 9 ingredients", or nil when every ingredient was counted.
    public var coverage: String? {
        counted < ingredients ? "from \(counted) of \(ingredients) ingredients" : nil
    }

    public var goodSources: Set<GoodSource> { GoodSource.found(in: perPortion) }
}

public enum MealNutrition {
    private static let oilyFish: Set<String> = ["salmon", "mackerel", "sardine", "herring", "trout", "pilchard", "kipper",
                                                "sprat", "anchovy", "whitebait"]

    /// What is in a set of ingredients, each share of them being `share` of the whole.
    static func add(_ ingredients: [Ingredient], share: Double, to result: inout DishNutrition, tables: FoodTables,
                    labels: MealBook? = nil) {
        for ingredient in ingredients {
            result.ingredients += 1
            let food = tables.food(for: ingredient.name)
            if let food {
                if let group = food.group { result.groups.insert(group) }
                if food.isPlant { result.plants.insert(String(food.name.split(separator: ",").first ?? Substring(food.name))) }
                if food.isMeat { result.hasMeat = true }
                if food.isFish {
                    result.hasFish = true
                    if !Set(FoodTables.tokens(food.name)).isDisjoint(with: oilyFish), !food.name.contains("canned in brine") {
                        result.hasOilyFish = true
                    }
                }
            }
            // A scanned packet's own figures come before the tables' figures for a food of that name.
            let packet = labels?.label(for: ingredient.name).flatMap { label in
                label.figures.hasEnergy ? TableFood(code: "", name: label.name, groupCode: "", edible: 1, per100g: label.figures.nutrition) : nil
            }
            guard let source = packet ?? food, let grams = tables.grams(of: ingredient, food: food ?? source) else { continue }
            result.counted += 1
            result.perPortion.add(source.per100g, times: grams / 100 * share)
        }
    }

    /// One adult portion of a recipe as it stands.
    public static func recipe(_ recipe: Recipe, tables: FoodTables = .shared) -> DishNutrition {
        var result = DishNutrition()
        add(recipe.ingredients, share: 1 / Double(max(recipe.serves, 1)), to: &result, tables: tables)
        return result
    }

    /// One adult portion of a dish as this person has it, with their swap applied. Nil when there
    /// is no recipe to read, such as a note or a takeaway.
    public static func dish(_ dish: Dish, for person: UUID, in book: MealBook, tables: FoodTables = .shared) -> DishNutrition? {
        let swap = dish.swap(for: person)
        if let other = swap?.recipeID.flatMap({ book.recipe($0) }) { return recipe(other, tables: tables) }
        let recipeID = dish.recipeID ?? dish.leftoverOf.flatMap { book.plan.dish($0)?.recipeID }
        guard let recipe = recipeID.flatMap({ book.recipe($0) }) else { return nil }
        var result = DishNutrition()
        let without = Set((swap?.without ?? []).map(GroceryBuilder.key(for:)))
        let kept = recipe.ingredients.filter { !without.contains(GroceryBuilder.key(for: $0.name)) }
        add(kept, share: 1 / Double(max(recipe.serves, 1)), to: &result, tables: tables, labels: book)
        // What a swap adds is written for one portion.
        add(swap?.with ?? [], share: 1, to: &result, tables: tables, labels: book)
        return result
    }
}

/// One person's week, as Tracking shows it.
public struct WeekTracking: Sendable, Hashable {
    /// Meals cooked from a recipe, which could be read.
    public var meals = 0
    /// Meals with no recipe, which couldn't.
    public var unread = 0
    public var groupMeals: [FoodGroup: Int] = [:]
    public var plants: Set<String> = []
    public var oilyFishMeals = 0
    public var meatFreeDays = 0
    public var sourceMeals: [GoodSource: Int] = [:]
    /// The person's own share of each day, by day. Only ever shown to an adult who tracks a figure.
    public var days: [String: Nutrition] = [:]
    public var counted = 0
    public var ingredients = 0

    /// "from 41 of 50 ingredients", or nil when every ingredient was counted.
    public var coverage: String? {
        counted < ingredients ? "from \(counted) of \(ingredients) ingredients" : nil
    }

    /// The average over the days that have a meal planned.
    public func dailyAverage(_ pick: TrackPick) -> Double? {
        let amounts = days.values.compactMap { pick.amount(in: $0) }
        return amounts.isEmpty ? nil : amounts.reduce(0, +) / Double(amounts.count)
    }
}

public enum MealTracking {
    /// What these days hold for one person.
    public static func week(_ days: [String], for person: UUID, in book: MealBook, tables: FoodTables = .shared) -> WeekTracking {
        var week = WeekTracking()
        for day in days {
            var planned = false
            var meat = false
            var total = Nutrition()
            for meal in book.plan.meals(on: day) {
                for dish in meal.dishes where dish.eaters.contains(person) {
                    planned = true
                    guard let found = MealNutrition.dish(dish, for: person, in: book, tables: tables) else {
                        week.unread += 1
                        continue
                    }
                    week.meals += 1
                    week.counted += found.counted
                    week.ingredients += found.ingredients
                    for group in found.groups { week.groupMeals[group, default: 0] += 1 }
                    week.plants.formUnion(found.plants)
                    if found.hasOilyFish { week.oilyFishMeals += 1 }
                    if found.hasMeat || found.hasFish { meat = true }
                    for source in found.goodSources { week.sourceMeals[source, default: 0] += 1 }
                    total.add(found.perPortion, times: book.portions.size(for: person, at: dish))
                }
            }
            if planned {
                week.days[day] = total
                if !meat { week.meatFreeDays += 1 }
            }
        }
        return week
    }

    /// The fewest meals in a week that should hold a good source of something before a prompt is worth it.
    public static let fewMeals = 2
    /// A week needs this many readable meals before anything is said about it.
    public static let mealsBeforePrompting = 5

    /// At most one gentle line about a person's week, with a suggestion from the family's own
    /// recipes when one fits: "Sam's week has little vitamin C. Fruit salad is a good source."
    public static func prompt(for person: FamilyProfile, week: WeekTracking, tracking: PersonTracking, in book: MealBook,
                              tables: FoodTables = .shared) -> String? {
        guard tracking.picks.contains(.goodSources), week.meals >= mealsBeforePrompting else { return nil }
        for source in GoodSource.allCases where tracking.sources.contains(source) && week.sourceMeals[source, default: 0] < fewMeals {
            var line = "\(person.name)'s week has little \(source.label)."
            if let idea = book.recipesByTitle.first(where: { MealNutrition.recipe($0, tables: tables).goodSources.contains(source) }) {
                line += " \(idea.title) is a good source."
            }
            return line
        }
        return nil
    }
}
