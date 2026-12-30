import Foundation

// Meals and recipes the adults share (Michael, 26 Dec 2026): one week of meals, one recipe book and
// who eats elsewhere, the same on both phones. Off until each adult switches it on.
//
// Each recipe, each meal of a day and each "eats elsewhere" is its own record, so two phones changing
// different ones never conflict. People go as family members, never as profiles. Portion sizes,
// allergies, tracking and prices stay on each phone, and each phone checks a dish against the
// allergies it knows.

/// A recipe as the family shares it: what to buy and what to do. Not which brain or page it came from.
public struct SharedRecipe: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var title: String
    public var serves: Int
    public var ingredients: [Ingredient]
    public var steps: [String]
    public var minutes: Int?
    public var tags: [String]

    public init(_ recipe: Recipe) {
        id = recipe.id
        title = recipe.title
        serves = recipe.serves
        ingredients = recipe.ingredients
        steps = recipe.steps
        minutes = recipe.minutes
        tags = recipe.tags
    }

    /// The recipe for this phone's book. One already here keeps its own source and date.
    public func recipe(keeping old: Recipe?, now: Date) -> Recipe {
        Recipe(id: id, title: title, serves: serves, ingredients: ingredients, steps: steps, minutes: minutes, tags: tags,
               source: old?.source ?? .family, sourceNote: old?.sourceNote, createdAt: old?.createdAt ?? now)
    }

    func validate() throws {
        let recipe = recipe(keeping: nil, now: Date(timeIntervalSince1970: 0))
        guard let cleaned = try? recipe.cleaned(), cleaned == recipe else { throw FamilyModelError.invalid("Recipe breaks a limit") }
    }
}

/// One meal of one day: its dishes, and which members are having each.
public struct SharedMeal: Codable, Sendable, Hashable {
    public static let maxDishes = 12
    public static let maxEaters = 40
    public static let maxSwaps = 12

    public struct Swap: Codable, Sendable, Hashable {
        public var id: UUID
        public var eaters: [UUID]
        public var title: String
        public var recipeID: UUID?
        public var without: [String]
        public var with: [Ingredient]
    }

    public struct Dish: Codable, Sendable, Hashable {
        public var id: UUID
        public var recipeID: UUID?
        public var title: String
        /// Family members (`FamilyMember.id`).
        public var eaters: [UUID]
        public var swaps: [Swap]
        public var leftoverOf: UUID?
        /// Missing from a phone with an older version.
        public var madeFrom: UUID?
    }

    public var day: String
    public var slot: MealSlot
    public var dishes: [Dish]

    /// A word that never appears outside the seal: Apple sees the record's name, which is a hash of this.
    static func nameKey(day: String, slot: MealSlot) -> String { "\(day)|\(slot.rawValue)" }

    func validate() throws {
        try FamilyLimits.day(day)
        guard (1...Self.maxDishes).contains(dishes.count), Set(dishes.map(\.id)).count == dishes.count else {
            throw FamilyModelError.invalid("Too many dishes, or one listed twice")
        }
        for dish in dishes {
            try FamilyLimits.text(dish.title, max: InglenookCore.Dish.maxTitleLength, what: "Dish")
            guard dish.eaters.count <= Self.maxEaters, dish.swaps.count <= Self.maxSwaps else {
                throw FamilyModelError.invalid("Too many eaters or swaps")
            }
            for swap in dish.swaps {
                try FamilyLimits.text(swap.title, max: InglenookCore.Dish.maxTitleLength, what: "Swap")
                guard swap.eaters.count <= Self.maxEaters, swap.without.count <= Recipe.maxIngredients, swap.with.count <= Recipe.maxIngredients,
                      swap.without.allSatisfy({ $0.count <= Ingredient.maxNameLength }),
                      swap.with.allSatisfy({ $0.name.count <= Ingredient.maxNameLength }) else {
                    throw FamilyModelError.invalid("Swap breaks a limit")
                }
            }
        }
    }
}

/// Who has which meals somewhere else, by member.
public struct SharedEatsElsewhere: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    public var memberID: UUID
    public var place: String
    public var weekdays: [Int]
    public var slots: [MealSlot]

    public init(_ entry: EatsElsewhere, memberID: UUID) {
        id = entry.id
        self.memberID = memberID
        place = entry.place
        weekdays = entry.weekdays.sorted()
        slots = entry.slots.sorted()
    }

    func validate() throws {
        guard place.count <= EatsElsewhere.maxPlaceLength, !weekdays.isEmpty, !slots.isEmpty,
              weekdays.allSatisfy({ (1...7).contains($0) }), Set(weekdays).count == weekdays.count, Set(slots).count == slots.count else {
            throw FamilyModelError.invalid("Eats elsewhere breaks a limit")
        }
    }
}

/// Which of this phone's profiles is which member. A profile not linked to a member, such as a
/// grandparent who visits, never leaves the phone.
public struct FamilyMealPeople: Sendable, Hashable {
    let members: [UUID: UUID]
    let profiles: [UUID: UUID]

    public init(_ book: ProfileBook) {
        self.init(pairs: book.people.compactMap { profile in profile.memberID.map { (profile.id, $0) } })
    }

    init(pairs: [(profile: UUID, member: UUID)]) {
        members = Dictionary(pairs.map { ($0.profile, $0.member) }, uniquingKeysWith: { first, _ in first })
        profiles = Dictionary(pairs.map { ($0.member, $0.profile) }, uniquingKeysWith: { first, _ in first })
    }

    func shared(_ meal: PlannedMeal) -> SharedMeal? {
        let dishes = meal.dishes.compactMap { dish -> SharedMeal.Dish? in
            // Only for someone who isn't in the family: it stays here.
            guard !isPrivate(dish) else { return nil }
            let swaps = dish.swaps.compactMap { swap -> SharedMeal.Swap? in
                let eaters = swap.eaters.compactMap { members[$0] }
                guard !eaters.isEmpty else { return nil }
                return SharedMeal.Swap(id: swap.id, eaters: eaters, title: swap.title, recipeID: swap.recipeID, without: swap.without, with: swap.with)
            }
            return SharedMeal.Dish(id: dish.id, recipeID: dish.recipeID, title: dish.title, eaters: dish.eaters.compactMap { members[$0] },
                                   swaps: swaps, leftoverOf: dish.leftoverOf, madeFrom: dish.madeFrom)
        }
        return dishes.isEmpty ? nil : SharedMeal(day: meal.day, slot: meal.slot, dishes: dishes)
    }

    /// Puts back the members this phone has no profile for, who it couldn't show, so a change made here
    /// doesn't take them off.
    func keepingUnknown(_ meal: SharedMeal, from old: SharedMeal?) -> SharedMeal {
        guard let old else { return meal }
        var copy = meal
        for index in copy.dishes.indices {
            guard let before = old.dishes.first(where: { $0.id == copy.dishes[index].id }) else { continue }
            copy.dishes[index].eaters += before.eaters.filter { profiles[$0] == nil && !copy.dishes[index].eaters.contains($0) }
        }
        return copy
    }

    /// The family's meal on this phone. This phone's own portions, and anyone eating who isn't in the
    /// family, stay as they were.
    func planned(_ meal: SharedMeal, keeping old: PlannedMeal?) -> [Dish] {
        let dishes = meal.dishes.map { dish -> Dish in
            let mine = old?.dishes.first { $0.id == dish.id }
            let eaters = dish.eaters.compactMap { profiles[$0] } + (mine?.eaters.filter { members[$0] == nil } ?? [])
            let swaps = dish.swaps.compactMap { swap -> DishSwap? in
                let before = mine?.swaps.first { $0.id == swap.id }
                let eating = swap.eaters.compactMap { profiles[$0] } + (before?.eaters.filter { members[$0] == nil } ?? [])
                return eating.isEmpty ? nil : DishSwap(id: swap.id, eaters: eating, title: swap.title, recipeID: swap.recipeID, without: swap.without, with: swap.with)
            }
            let ownSwaps = mine?.swaps.filter { swap in !swap.eaters.isEmpty && swap.eaters.allSatisfy { members[$0] == nil } } ?? []
            return Dish(id: dish.id, recipeID: dish.recipeID, title: dish.title, eaters: eaters,
                        portions: mine?.portions.filter { eaters.contains($0.key) } ?? [:], swaps: swaps + ownSwaps, leftoverOf: dish.leftoverOf, madeFrom: dish.madeFrom)
        }
        return dishes + (old?.dishes.filter(isPrivate) ?? [])
    }

    func isPrivate(_ dish: Dish) -> Bool {
        !dish.eaters.isEmpty && dish.eaters.allSatisfy { members[$0] == nil }
    }

    /// Everything in a meal book that the family shares, by record name.
    func items(of book: MealBook) -> [String: FamilyItem] {
        var items: [FamilyItem] = book.recipes.map { .recipe(SharedRecipe($0)) }
        items += book.plan.meals.compactMap { shared($0).map(FamilyItem.meal) }
        items += book.eatsElsewhere.compactMap { entry in
            guard entry.isComplete, let member = members[entry.person] else { return nil }
            return .eatsElsewhere(SharedEatsElsewhere(entry, memberID: member))
        }
        return Dictionary(items.map { ($0.recordName, $0) }, uniquingKeysWith: { first, _ in first })
    }
}

extension FamilyReplica {
    /// Shares what changed in this phone's meals, straight after the change, so a later sync can't
    /// put back what was just taken off. Anything the gate refuses stays on this phone, and its reason
    /// is returned to be shown.
    /// - Parameter held: record names waiting for the user's tap (`FamilyState.mealsHeld`), left out.
    @discardableResult
    public mutating func shareMeals(from old: MealBook, to new: MealBook, people: FamilyMealPeople, choices: FamilySharingChoices,
                                    except held: Set<String> = [], now: Date = Date()) -> [String] {
        guard choices.meals, phase == .member else { return [] }
        let before = people.items(of: old), after = people.items(of: new)
        var refused: [String] = []
        for (name, item) in after.sorted(by: { $0.key < $1.key }) where before[name] != item && !held.contains(name) {
            attempt(name, &refused) { try $0.share($0.keepingUnknownEaters(item, name: name, people: people), choices: choices, now: now) }
        }
        for (name, item) in before.sorted(by: { $0.key < $1.key })
        where after[name] == nil && !held.contains(name) && entries[name]?.record.deleted == false {
            attempt(name, &refused) { try $0.unshare(item, now: now) }
        }
        return refused
    }

    /// Switching sharing on: what the family already has is taken as it is, and the rest of this
    /// phone's meals and recipes are added to it. Call `MealBook.receive` afterwards.
    @discardableResult
    public mutating func startSharingMeals(_ book: MealBook, people: FamilyMealPeople, choices: FamilySharingChoices, now: Date = Date()) -> [String] {
        guard choices.meals, phase == .member else { return [] }
        var refused: [String] = []
        for (name, item) in people.items(of: book).sorted(by: { $0.key < $1.key }) where entries[name] == nil {
            attempt(name, &refused) { try $0.share(item, choices: choices, now: now) }
        }
        return refused
    }

    /// Shares these meals and recipes as they are on this phone now, whatever was shared before: the
    /// changes held for the user's tap (`FamilyState.shareHeldMeals`). One that is gone here is taken
    /// back from the family; one the family already has as it is here sends nothing.
    @discardableResult
    public mutating func shareMeals(named names: Set<String>, from book: MealBook, people: FamilyMealPeople,
                                    choices: FamilySharingChoices, now: Date = Date()) -> [String] {
        guard choices.meals, phase == .member else { return [] }
        let items = people.items(of: book)
        var refused: [String] = []
        for name in names.sorted() {
            let live = entries[name].flatMap { $0.record.deleted ? nil : $0.record.item }
            if let item = items[name] {
                let shared = keepingUnknownEaters(item, name: name, people: people)
                if shared == live {
                    keptHere?.remove(name)
                    continue
                }
                attempt(name, &refused) { try $0.share(shared, choices: choices, now: now) }
            } else if let live {
                attempt(name, &refused) { try $0.unshare(live, now: now) }
            }
        }
        return refused
    }

    private mutating func attempt(_ name: String, _ refused: inout [String], _ change: (inout FamilyReplica) throws -> Void) {
        do {
            try change(&self)
            keptHere?.remove(name)
        } catch {
            // What the family holds under this name is older than what is here, so it must not come back over it.
            keptHere = (keptHere ?? []).union([name])
            let reason = if case .refused(let words)? = error as? FamilyReplicaError { words } else { "This is too long to share, so it stays on this phone." }
            if !refused.contains(reason) { refused.append(reason) }
        }
    }

    private func keepingUnknownEaters(_ item: FamilyItem, name: String, people: FamilyMealPeople) -> FamilyItem {
        guard case .meal(let meal) = item, let entry = entries[name], !entry.record.deleted, case .meal(let old) = entry.record.item else { return item }
        return .meal(people.keepingUnknown(meal, from: old))
    }

    /// What other phones last wrote about meals, live or taken back. What this phone wrote is already here.
    /// - Parameter held: record names this phone changed and holds for a tap: the family's copy must not replace them.
    func othersMeals(except held: Set<String> = []) -> [FamilyRecord] {
        entries.compactMap { name, entry in
            guard entry.record.deviceID != deviceID, keptHere?.contains(name) != true, !held.contains(name) else { return nil }
            return ["recipe.", "meal.", "elsewhere."].contains { name.hasPrefix($0) } ? entry.record : nil
        }.sorted { $0.name < $1.name }
    }
}

extension MealBook {
    /// Takes in what the other adults' phones changed: recipes, meals and who eats elsewhere, added,
    /// changed or taken off. Nothing else in the book is touched.
    /// - Parameter held: record names this phone holds for a tap, left as they are here.
    public mutating func receive(from family: FamilyReplica, people: FamilyMealPeople, keeping held: Set<String> = [], now: Date = Date()) {
        for record in family.othersMeals(except: held) {
            guard let item = record.item else {
                takeOff(record.name, people: people)
                continue
            }
            switch item {
            case .recipe(let shared):
                if let index = recipes.firstIndex(where: { $0.id == shared.id }) {
                    recipes[index] = shared.recipe(keeping: recipes[index], now: now)
                } else {
                    recipes.append(shared.recipe(keeping: nil, now: record.at ?? now))
                }
            case .meal(let shared):
                let old = plan.meal(on: shared.day, at: shared.slot)
                let dishes = people.planned(shared, keeping: old)
                if dishes != old?.dishes ?? [] { plan.set(dishes, on: shared.day, at: shared.slot) }
            case .eatsElsewhere(let shared):
                let index = eatsElsewhere.firstIndex { $0.id == shared.id }
                guard let person = people.profiles[shared.memberID] else {
                    if let index { eatsElsewhere.remove(at: index) }
                    continue
                }
                let entry = EatsElsewhere(id: shared.id, person: person, place: shared.place, weekdays: Set(shared.weekdays), slots: Set(shared.slots))
                if let index { eatsElsewhere[index] = entry } else if eatsElsewhere.count < EatsElsewhere.most { eatsElsewhere.append(entry) }
            default:
                continue
            }
        }
    }

    /// Another adult took this recipe, meal or entry back. The record says only its name, so this
    /// phone finds its own copy by it. A dish that is only this phone's stays.
    private mutating func takeOff(_ name: String, people: FamilyMealPeople) {
        if let recipe = recipes.first(where: { FamilyItem.recipeName($0.id) == name }) {
            deleteRecipe(recipe.id)
        } else if let meal = plan.meals.first(where: { FamilyItem.mealName(day: $0.day, slot: $0.slot) == name }) {
            let kept = meal.dishes.filter(people.isPrivate)
            if kept != meal.dishes { plan.set(kept, on: meal.day, at: meal.slot) }
        } else {
            eatsElsewhere.removeAll { FamilyItem.elsewhereName($0.id) == name }
        }
    }
}
