import Foundation

// Meals and groceries, step 1 (docs/plans/meals.md): the week of meals. Each slot holds one or more
// dishes and each dish has its own eaters, so a slot can be a family meal, a family meal with a
// swap for someone, or separate meals. People are profile ids (`FamilyProfile.id`).

/// The meals in a day. Every slot is planned (Michael, 22 Dec 2026).
public enum MealSlot: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable, Comparable {
    case breakfast, lunch, dinner, snack

    public var label: String {
        switch self {
        case .breakfast: "Breakfast"
        case .lunch: "Lunch"
        case .dinner: "Dinner"
        case .snack: "Snacks"
        }
    }

    private var order: Int { Self.allCases.firstIndex(of: self) ?? 0 }

    public static func < (lhs: MealSlot, rhs: MealSlot) -> Bool { lhs.order < rhs.order }
}

/// A different version of a dish for some of its eaters: "Sam has veggie sausages".
public struct DishSwap: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    /// Who has the swap. They must be eaters of the dish.
    public var eaters: [UUID]
    /// What they have instead, as the plan and the widget show it: "Veggie sausages and mash".
    public var title: String
    /// A whole other recipe for them. When set, `without` and `with` are ignored.
    public var recipeID: UUID?
    /// Ingredients of the dish's recipe they don't have, by name.
    public var without: [String]
    /// What they have in their place, each amount being for one portion.
    public var with: [Ingredient]

    public init(id: UUID = UUID(), eaters: [UUID], title: String, recipeID: UUID? = nil, without: [String] = [],
                with: [Ingredient] = []) {
        self.id = id
        self.eaters = eaters
        self.title = title
        self.recipeID = recipeID
        self.without = without
        self.with = with
    }
}

/// One thing on the table at a meal, and who is eating it.
public struct Dish: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 80

    public var id: UUID
    /// The recipe it is cooked from. Nil for a note such as "Takeaway", which buys nothing.
    public var recipeID: UUID?
    /// As the plan shows it. A recipe's dish carries the recipe's title.
    public var title: String
    /// The profiles eating it.
    public var eaters: [UUID]
    /// A portion size for an eater at this dish, where it differs from their usual one.
    public var portions: [UUID: Double]
    public var swaps: [DishSwap]
    /// Set when this is the leftovers of an earlier dish: that dish is cooked bigger, and this one
    /// buys nothing of its own.
    public var leftoverOf: UUID?
    /// Set when this is cooked from its own recipe with what an earlier dish left, such as a curry from
    /// Sunday's roast. That dish is cooked bigger, and this one buys everything else (`LeftoverChain`).
    public var madeFrom: UUID?

    public init(id: UUID = UUID(), recipeID: UUID? = nil, title: String, eaters: [UUID], portions: [UUID: Double] = [:],
                swaps: [DishSwap] = [], leftoverOf: UUID? = nil, madeFrom: UUID? = nil) {
        self.id = id
        self.recipeID = recipeID
        self.title = title
        self.eaters = eaters
        self.portions = portions
        self.swaps = swaps
        self.leftoverOf = leftoverOf
        self.madeFrom = madeFrom
    }

    enum CodingKeys: String, CodingKey { case id, recipeID, title, eaters, portions, swaps, leftoverOf, madeFrom }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        recipeID = try c.decodeIfPresent(UUID.self, forKey: .recipeID)
        title = try c.decode(String.self, forKey: .title)
        eaters = try c.decodeIfPresent([UUID].self, forKey: .eaters) ?? []
        let sizes = try c.decodeIfPresent([String: Double].self, forKey: .portions) ?? [:]
        portions = Dictionary(sizes.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } },
                              uniquingKeysWith: { first, _ in first })
        swaps = try c.decodeIfPresent([DishSwap].self, forKey: .swaps) ?? []
        leftoverOf = try c.decodeIfPresent(UUID.self, forKey: .leftoverOf)
        madeFrom = try c.decodeIfPresent(UUID.self, forKey: .madeFrom)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encodeIfPresent(recipeID, forKey: .recipeID)
        try c.encode(title, forKey: .title)
        try c.encode(eaters, forKey: .eaters)
        // Keyed by text, so the JSON is an object and not a list of pairs.
        try c.encode(Dictionary(portions.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first }),
                     forKey: .portions)
        try c.encode(swaps, forKey: .swaps)
        try c.encodeIfPresent(leftoverOf, forKey: .leftoverOf)
        try c.encodeIfPresent(madeFrom, forKey: .madeFrom)
    }

    /// True when more than one person is eating it, which is what the shared mark shows.
    public var isShared: Bool { Set(eaters).count > 1 }

    /// The swap this person has, if any.
    public func swap(for person: UUID) -> DishSwap? {
        guard eaters.contains(person) else { return nil }
        return swaps.first { $0.eaters.contains(person) }
    }

    /// What this person is having: the swap's title if they have one, or the dish's.
    public func title(for person: UUID) -> String {
        swap(for: person)?.title ?? title
    }
}

/// One slot on one day.
public struct PlannedMeal: Codable, Sendable, Hashable, Identifiable {
    /// The day as "2026-12-22", as check-ins keep it.
    public var day: String
    public var slot: MealSlot
    public var dishes: [Dish]

    public var id: String { "\(day)/\(slot.rawValue)" }

    public init(day: String, slot: MealSlot, dishes: [Dish] = []) {
        self.day = day
        self.slot = slot
        self.dishes = dishes
    }

    /// Everyone eating at this meal, each once.
    public var eaters: Set<UUID> { Set(dishes.flatMap(\.eaters)) }

    /// People down for more than one dish here, which is usually a slip.
    public var doubleBooked: Set<UUID> {
        var seen = Set<UUID>()
        var twice = Set<UUID>()
        for dish in dishes {
            for person in Set(dish.eaters) where !seen.insert(person).inserted { twice.insert(person) }
        }
        return twice
    }
}

/// What one person is having at one meal, for Today, the Board and the widget.
public struct PersonMeal: Sendable, Hashable, Identifiable {
    public var day: String
    public var slot: MealSlot
    /// What they are having, with their swap applied.
    public var title: String
    /// The other people having the same dish. Empty when the meal is theirs alone.
    public var sharedWith: [UUID]
    public var dishID: UUID

    public var id: UUID { dishID }

    /// True when the shared mark shows beside it.
    public var isShared: Bool { !sharedWith.isEmpty }
}

/// The family's planned meals. Days are "2026-12-22"; the plan holds any number of them.
public struct MealPlan: Codable, Sendable, Hashable {
    public private(set) var meals: [PlannedMeal]

    public init(meals: [PlannedMeal] = []) {
        self.meals = []
        for meal in meals { set(meal.dishes, on: meal.day, at: meal.slot) }
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.singleValueContainer()
        self.init(meals: try c.decode([PlannedMeal].self))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.singleValueContainer()
        try c.encode(meals)
    }

    public func meal(on day: String, at slot: MealSlot) -> PlannedMeal? {
        meals.first { $0.day == day && $0.slot == slot }
    }

    /// The day's meals, breakfast first.
    public func meals(on day: String) -> [PlannedMeal] {
        meals.filter { $0.day == day }.sorted { $0.slot < $1.slot }
    }

    /// Replaces what is planned for a slot. No dishes clears it.
    public mutating func set(_ dishes: [Dish], on day: String, at slot: MealSlot) {
        meals.removeAll { $0.day == day && $0.slot == slot }
        guard !dishes.isEmpty else { return }
        meals.append(PlannedMeal(day: day, slot: slot, dishes: dishes))
        meals.sort { ($0.day, $0.slot) < ($1.day, $1.slot) }
    }

    /// Adds a dish to a slot, beside whatever is there.
    public mutating func add(_ dish: Dish, on day: String, at slot: MealSlot) {
        set((meal(on: day, at: slot)?.dishes ?? []) + [dish], on: day, at: slot)
    }

    /// The other dishes at a meal that someone eating this one is down for as well.
    public func others(than dish: Dish, on day: String, at slot: MealSlot) -> [Dish] {
        let eaters = Set(dish.eaters)
        return (meal(on: day, at: slot)?.dishes ?? []).filter { $0.id != dish.id && !eaters.isDisjoint(with: $0.eaters) }
    }

    /// Whether a dish reads as something different for some of the table, rather than something to go
    /// with the meal: every other dish its eaters are down for still has someone else having it.
    public func looksDifferent(_ dish: Dish, on day: String, at slot: MealSlot) -> Bool {
        let others = others(than: dish, on: day, at: slot)
        return !others.isEmpty && others.allSatisfy { !Set($0.eaters).isSubset(of: dish.eaters) }
    }

    /// Adds a dish or saves a change to it. With `instead`, its eaters have it instead of the other
    /// dishes at that meal, and a dish nobody is left having comes off the plan.
    public mutating func put(_ dish: Dish, on day: String, at slot: MealSlot, instead: Bool) {
        let replaced = instead ? others(than: dish, on: day, at: slot) : []
        var dishes = meal(on: day, at: slot)?.dishes ?? []
        if let index = dishes.firstIndex(where: { $0.id == dish.id }) { dishes[index] = dish } else { dishes.append(dish) }
        let eaters = Set(dish.eaters)
        let changed = Dictionary(replaced.map { ($0.id, $0.without(eaters)) }, uniquingKeysWith: { first, _ in first })
        set(dishes.map { changed[$0.id] ?? $0 }, on: day, at: slot)
        for other in changed.values where other.eaters.isEmpty { remove(dish: other.id) }
    }

    /// Takes a dish off the plan, and unlinks any leftovers made from it.
    public mutating func remove(dish id: UUID) {
        for meal in meals where meal.dishes.contains(where: { $0.id == id }) {
            set(meal.dishes.filter { $0.id != id }, on: meal.day, at: meal.slot)
        }
        for meal in meals where meal.dishes.contains(where: { $0.leftoverOf == id || $0.madeFrom == id }) {
            let unlinked = meal.dishes.map { dish in
                var copy = dish
                if copy.leftoverOf == id { copy.leftoverOf = nil }
                if copy.madeFrom == id { copy.madeFrom = nil }
                return copy
            }
            set(unlinked, on: meal.day, at: meal.slot)
        }
    }

    public func dish(_ id: UUID) -> Dish? {
        meals.lazy.flatMap(\.dishes).first { $0.id == id }
    }

    /// What one person is having on a day, breakfast first. A slot they aren't eating at is left out.
    public func meals(for person: UUID, on day: String) -> [PersonMeal] {
        meals(on: day).flatMap { meal in
            meal.dishes.filter { $0.eaters.contains(person) }.map { dish in
                // "Shared" means the same thing on the plate: people on the same swap, or on none.
                let mine = dish.swap(for: person)?.id
                let others = dish.eaters.filter { $0 != person && dish.swap(for: $0)?.id == mine }
                var seen = Set<UUID>()
                return PersonMeal(day: day, slot: meal.slot, title: dish.title(for: person),
                                  sharedWith: others.filter { seen.insert($0).inserted }, dishID: dish.id)
            }
        }
    }

    /// Copies one week's meals onto another, for "Repeat last week". Days are matched in order, new
    /// ids are given, and leftovers still point at the copied dish they came from.
    public func repeating(days source: [String], onto target: [String]) -> [PlannedMeal] {
        var newIDs: [UUID: UUID] = [:]
        let copies: [PlannedMeal] = zip(source, target).flatMap { from, to in
            meals(on: from).map { meal in
                PlannedMeal(day: to, slot: meal.slot, dishes: meal.dishes.map { dish in
                    var copy = dish
                    copy.id = UUID()
                    newIDs[dish.id] = copy.id
                    return copy
                })
            }
        }
        return copies.map { meal in
            var linked = meal
            linked.dishes = meal.dishes.map { dish in
                var copy = dish
                // Leftovers of a dish outside the copied days have nothing to point at.
                copy.leftoverOf = dish.leftoverOf.flatMap { newIDs[$0] }
                copy.madeFrom = dish.madeFrom.flatMap { newIDs[$0] }
                return copy
            }
            return linked
        }
    }
}

/// How much each person eats, as a share of an adult portion.
public struct PortionSizes: Codable, Sendable, Hashable {
    public static let adult = 1.0
    public static let child = 0.5

    /// Sizes by profile id. Anyone missing eats an adult portion.
    public var sizes: [String: Double]

    public init(sizes: [UUID: Double] = [:]) {
        self.sizes = Dictionary(sizes.map { ($0.key.uuidString, $0.value) }, uniquingKeysWith: { first, _ in first })
    }

    /// The usual sizes for a family: an adult portion each, and half for a child.
    public init(profiles: [FamilyProfile]) {
        self.init(sizes: Dictionary(profiles.map { ($0.id, $0.stage == .child ? Self.child : Self.adult) },
                                    uniquingKeysWith: { first, _ in first }))
    }

    public func size(for person: UUID) -> Double {
        let size = sizes[person.uuidString] ?? Self.adult
        return size.isFinite && size > 0 ? size : Self.adult
    }

    public mutating func set(_ size: Double, for person: UUID) {
        sizes[person.uuidString] = size
    }

    /// One person's portion of a dish: the dish's own size for them if it has one.
    public func size(for person: UUID, at dish: Dish) -> Double {
        if let own = dish.portions[person], own.isFinite, own > 0 { return own }
        return size(for: person)
    }
}

extension Dish {
    /// The dish without these people: their portions and swaps go too.
    func without(_ people: Set<UUID>) -> Dish {
        var copy = self
        copy.eaters.removeAll { people.contains($0) }
        for person in people { copy.portions[person] = nil }
        copy.swaps = copy.swaps.compactMap { swap in
            var kept = swap
            kept.eaters.removeAll { people.contains($0) }
            return kept.eaters.isEmpty ? nil : kept
        }
        return copy
    }
}
