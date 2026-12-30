import Foundation

// Leftovers, by the Food Standards Agency's rules and never by a brain (Michael, 29 Dec 2026). In the fridge they
// are eaten within two days or frozen, and rice within one, at dinner or at lunch. They are reheated once, so a dish made from leftovers
// never makes a leftover. They keep the allergens of the dish they came from, and they never cost anyone a
// portion: a dish is cooked bigger for them, or there was enough left for a whole meal.

/// What was left of a dinner.
public struct KeptLeftover: Codable, Sendable, Hashable, Identifiable {
    public enum Much: String, Codable, Sendable, Hashable {
        /// Something, but not a meal for everyone.
        case some
        /// Another meal for the family.
        case enough
    }

    /// The dish it is what is left of.
    public var id: UUID
    public var title: String
    /// When it was cooked.
    public var day: String
    public var slot: MealSlot
    public var much: Much
    /// What was in it, kept here so its allergens go with it if the recipe is changed or deleted. Nil when it had no recipe.
    public var ingredients: [Ingredient]?
    /// Rice is in it, or may be: it has a day and not two.
    public var holdsRice: Bool
    /// The day it went in the freezer.
    public var frozenOn: String?

    public init(id: UUID, title: String, day: String, slot: MealSlot, much: Much, ingredients: [Ingredient]?, holdsRice: Bool, frozenOn: String? = nil) {
        self.id = id
        self.title = title
        self.day = day
        self.slot = slot
        self.much = much
        self.ingredients = ingredients
        self.holdsRice = holdsRice
        self.frozenOn = frozenOn
    }

    enum CodingKeys: String, CodingKey { case id, title, day, slot, much, ingredients, holdsRice, frozenOn }

    /// Read so that anything missing leaves it the more careful way: some and not enough, with rice in it.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        day = try c.decode(String.self, forKey: .day)
        slot = (try? c.decodeIfPresent(MealSlot.self, forKey: .slot)) ?? .breakfast
        much = (try? c.decodeIfPresent(Much.self, forKey: .much)) ?? Much.some
        ingredients = (try? c.decodeIfPresent([Ingredient].self, forKey: .ingredients)) ?? nil
        holdsRice = (try? c.decodeIfPresent(Bool.self, forKey: .holdsRice)) ?? true
        frozenOn = (try? c.decodeIfPresent(String.self, forKey: .frozenOn)) ?? nil
    }

    var hours: Int { holdsRice ? LeftoverRules.riceHours : LeftoverRules.fridgeHours }

    /// Whether it may be eaten at a meal: any later one from the freezer, or one near enough from the fridge.
    public func mayBeEaten(on day: String, at slot: MealSlot) -> Bool {
        guard let hours = LeftoverRules.hours(from: self.day, self.slot, to: day, slot), hours > 0 else { return false }
        return frozenOn != nil || hours <= self.hours
    }

    /// The last day it may be eaten from the fridge.
    private var lastDays: Int { (LeftoverRules.hour(slot) + hours) / 24 }

    /// Only while it is still good to eat: freezing stops the clock and doesn't turn it back.
    public func mayBeFrozen(on today: String) -> Bool {
        guard frozenOn == nil, let kept = MealDay.days(from: day, to: today) else { return false }
        return (0...lastDays).contains(kept)
    }

    public func isPast(on today: String) -> Bool {
        guard frozenOn == nil, let kept = MealDay.days(from: day, to: today) else { return false }
        return kept > lastDays
    }

    /// "Monday": the day to have eaten or frozen it by.
    public var eatBy: String { MealDay.weekday(day, plus: lastDays) ?? "tomorrow" }

    /// The line under it in the lists.
    public func note(today: String) -> String {
        if frozenOn != nil { return "Thaw it in the fridge and eat it within a day. Reheat it once." }
        if isPast(on: today) { return "Kept too long now. Throw it away." }
        return "Eat it by \(eatBy), or freeze it. Reheat it once."
    }
}

public enum LeftoverRules {
    public static let fridgeHours = 48
    public static let riceHours = 24

    /// About when a meal is eaten, to count the hours between two.
    static func hour(_ slot: MealSlot) -> Int {
        switch slot {
        case .breakfast: 8
        case .lunch: 13
        case .snack: 16
        case .dinner: 18
        }
    }

    static func hours(from day: String, _ slot: MealSlot, to other: String, _ otherSlot: MealSlot) -> Int? {
        MealDay.days(from: day, to: other).map { $0 * 24 + hour(otherSlot) - hour(slot) }
    }

    private static let riceWords: Set<String> = ["rice", "risotto", "paella", "biryani", "pilaf", "pilau", "kedgeree", "jambalaya", "basmati", "arborio",
                                                 "congee", "sushi", "nasi"]
    /// Foods with rice in the name that aren't cooked rice.
    private static let notRice = ["rice vinegar", "rice wine", "rice noodle", "rice flour", "rice paper", "rice milk", "rice cracker", "rice cake",
                                  "rice vermicelli", "cauliflower rice"]

    /// Whether there is cooked rice in a dish. With no recipe to read it is taken that there is.
    static func holdsRice(title: String, ingredients: [Ingredient]?) -> Bool {
        guard let ingredients else { return true }
        return ([title] + ingredients.map(\.name)).contains { name in
            var key = " " + MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) }.joined(separator: " ") + " "
            for other in notRice { key = key.replacingOccurrences(of: " \(other) ", with: " ") }
            return !riceWords.isDisjoint(with: key.split(separator: " ").map(String.init))
        }
    }

    /// Whether a planned dish's leftovers may be eaten at a later meal: near enough, and not reheated already.
    public static func allows(_ source: Dish, cookedOn day: String, at slot: MealSlot, eatenOn other: String, at otherSlot: MealSlot, in book: MealBook) -> Bool {
        guard !source.isFromLeftovers, let gone = hours(from: day, slot, to: other, otherSlot) else { return false }
        let limit = holdsRice(title: source.title, ingredients: book.everything(in: source)) ? riceHours : fridgeHours
        return (1...limit).contains(gone)
    }
}

extension Dish {
    /// Eaten or cooked from what an earlier dish left. Reheated once by then, so nothing of it is kept.
    public var isFromLeftovers: Bool { leftoverOf != nil || madeFrom != nil }
}

/// One dinner becoming the next: Sunday's roast in Monday's curry.
public enum LeftoverChain {
    private static let meats: Set<String> = ["chicken", "turkey", "beef", "lamb", "pork", "ham", "duck"]
    /// Cuts by the meat they are.
    private static let cuts = ["gammon": "ham", "brisket": "beef", "topside": "beef", "silverside": "beef"]
    /// Words that say it isn't plain meat to carve or to put in a dish.
    private static let otherwise: Set<String> = ["stock", "mince", "minced", "sausage", "burger", "gravy", "cube", "bacon", "meatball", "soup", "fat", "dripping",
                                                 "chop", "steak", "rib", "wing", "drumstick", "liver", "pate", "seasoning", "flavour", "crisp", "ready", "kiev", "nugget"]
    private static let roastWords: Set<String> = ["roast", "roasted", "pulled", "joint", "gammon", "brisket"]
    private static let jointWords: Set<String> = ["whole", "joint", "brisket", "shoulder", "leg", "gammon", "topside", "silverside", "crown"]

    private static func words(_ text: String) -> Set<String> {
        Set(MealText.folded(text).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) })
    }

    private static func meat(in ingredient: Ingredient) -> String? {
        let words = words(ingredient.name)
        guard words.isDisjoint(with: otherwise) else { return nil }
        return words.compactMap { meats.contains($0) ? $0 : cuts[$0] }.min()
    }

    /// The plain cooked meat a dish is carved from, when it leaves some to cook with. Nil for a dish with it in a sauce.
    static func carved(from recipe: Recipe, title: String) -> (meat: String, ingredient: Ingredient)? {
        let isRoast = !words(title).union(words(recipe.title)).isDisjoint(with: roastWords)
        for ingredient in recipe.ingredients {
            guard let kind = meat(in: ingredient) else { continue }
            if isRoast || !words(MealCheck.text(of: ingredient)).isDisjoint(with: jointWords) { return (kind, ingredient) }
        }
        return nil
    }

    /// What of a recipe comes from an earlier dish, and that dish's own ingredient, which is cooked bigger for it.
    /// Nil when they have nothing to share.
    static func shared(from source: Recipe, title: String, into recipe: Recipe) -> (from: Ingredient, into: [Ingredient])? {
        guard source.id != recipe.id, let joint = carved(from: source, title: title), carved(from: recipe, title: recipe.title) == nil else { return nil }
        let into = recipe.ingredients.filter { meat(in: $0) == joint.meat && $0.amount != nil }
        return into.isEmpty ? nil : (joint.ingredient, into)
    }
}

extension MealPlan {
    /// The meal a dish is planned for.
    public func place(of dish: UUID) -> PlannedMeal? { meals.first { $0.dishes.contains { $0.id == dish } } }

    /// The dishes waiting on what is left of another, from a day on.
    func dependents(of dish: UUID, from day: String) -> [Dish] {
        meals.filter { $0.day >= day }.flatMap(\.dishes).filter { $0.leftoverOf == dish || $0.madeFrom == dish }
    }

    /// There wasn't enough left, so what was planned from it is cooked from its own recipe and bought for.
    /// - Parameter keeping: a dish there is enough for after all.
    mutating func cookAfresh(_ dish: UUID, recipe: UUID?, from day: String, keeping: UUID? = nil) {
        for meal in meals where meal.day >= day {
            let dishes = meal.dishes.map { planned -> Dish in
                guard planned.id != keeping else { return planned }
                var copy = planned
                if copy.madeFrom == dish { copy.madeFrom = nil }
                if copy.leftoverOf == dish {
                    copy.leftoverOf = nil
                    copy.recipeID = recipe
                }
                return copy
            }
            if dishes != meal.dishes { set(dishes, on: meal.day, at: meal.slot) }
        }
    }
}

/// "Any left?", after dinner.
public enum AnyLeft: String, Sendable, CaseIterable, Hashable {
    case none, some, enough

    public var label: String {
        switch self {
        case .none: "None"
        case .some: "Some"
        case .enough: "Enough for another meal"
        }
    }
}

/// A dinner that has been eaten and may have left something.
public struct EatenDish: Sendable, Hashable, Identifiable {
    public var dish: Dish
    public var day: String
    public var slot: MealSlot
    public var id: UUID { dish.id }
    /// Its name in a sentence: "Any left of the cottage pie?"
    public var name: String { MealBook.dishInSentence(dish.title) }
}

extension MealBook {
    /// Everything that may be in any version of a dish: its recipe, and each swap's. Nil with no recipe to read.
    func everything(in dish: Dish) -> [Ingredient]? {
        guard let recipe = dish.recipeID.flatMap({ self.recipe($0) }) else { return nil }
        return recipe.ingredients + dish.swaps.flatMap { swap in swap.recipeID.flatMap { self.recipe($0)?.ingredients } ?? swap.with }
    }

    /// What a dish made from leftovers has in it because of them, for the allergy check. Nil when that can't be
    /// read, so the dish isn't taken as checked. Empty for any other dish.
    func carried(by dish: Dish) -> [Ingredient]? {
        guard let source = dish.madeFrom ?? dish.leftoverOf else { return [] }
        let planned = plan.dish(source).flatMap { everything(in: $0) }
        let kept = pantry.leftover(of: source)?.ingredients
        guard planned != nil || kept != nil else { return nil }
        return (kept ?? []) + (planned ?? []).filter { !(kept ?? []).contains($0) }
    }

    /// Words that say a dinner wasn't cooked here.
    private static let out: Set<String> = ["out", "at", "restaurant", "pub", "cafe", "nothing", "party", "away"]

    /// The dinner to ask "Any left?" about: tonight's from 7 in the evening, or last night's until noon. Nil with Use what
    /// we have off, once it is answered or put away, and for a dish that was leftovers itself.
    public func dinnerToAsk(now: Date, calendar: Calendar) -> EatenDish? {
        guard pantry.isOn else { return nil }
        let hour = calendar.component(.hour, from: now), today = MealDay.stamp(now, calendar: calendar)
        let day: String
        if hour >= 19 {
            day = today
        } else if hour < 12, let before = calendar.date(byAdding: .day, value: -1, to: now) {
            day = MealDay.stamp(before, calendar: calendar)
        } else {
            return nil
        }
        guard day >= pantry.since ?? today else { return nil }
        return plan.meal(on: day, at: .dinner)?.dishes.first(where: mayLeaveSomething).map { EatenDish(dish: $0, day: day, slot: .dinner) }
    }

    private func mayLeaveSomething(_ dish: Dish) -> Bool {
        !dish.isFromLeftovers && !pantry.isAsked(dish.id) && Self.out.isDisjoint(with: MealText.folded(dish.title).split { !$0.isLetter }.map(String.init))
    }

    /// Meals of the last two days whose leftovers would still be good and haven't been put down, to add by hand.
    public func couldHaveLeft(now: Date, calendar: Calendar) -> [EatenDish] {
        let today = MealDay.stamp(now, calendar: calendar), hour = calendar.component(.hour, from: now)
        return plan.meals.filter { meal in
            guard let gone = MealDay.days(from: meal.day, to: today) else { return false }
            return (0...2).contains(gone) && (gone > 0 || hour >= LeftoverRules.hour(meal.slot))
        }.flatMap { meal in
            meal.dishes.filter { dish in
                pantry.leftover(of: dish.id) == nil && !dish.isFromLeftovers && !kept(dish, on: meal.day, at: meal.slot, much: .some).isPast(on: today)
            }.map { EatenDish(dish: $0, day: meal.day, slot: meal.slot) }
        }.reversed()
    }

    private func kept(_ dish: Dish, on day: String, at slot: MealSlot, much: KeptLeftover.Much) -> KeptLeftover {
        let ingredients = everything(in: dish)
        return KeptLeftover(id: dish.id, title: dish.title, day: day, slot: slot, much: much, ingredients: ingredients,
                            holdsRice: LeftoverRules.holdsRice(title: dish.title, ingredients: ingredients))
    }

    /// Notes the answer. When there isn't another meal in it, what was planned from it is cooked afresh and bought
    /// for, so no one's portion is stretched. "Some" still does for a lunch one adult is down for. Returns the titles
    /// of the dishes that changes.
    @discardableResult
    public mutating func answer(_ left: AnyLeft, for eaten: EatenDish, today: String, people: [FamilyProfile] = []) -> [String] {
        guard !eaten.dish.isFromLeftovers else { return [] }
        pantry.markAsked(eaten.id, on: eaten.day)
        let lunch = left == .some ? lunchStillCovered(by: eaten.id, from: today, people: people) : nil
        let waiting = plan.dependents(of: eaten.id, from: today).filter { $0.id != lunch }.map(\.title)
        switch left {
        case .none: pantry.removeLeftover(eaten.id)
        case .some: pantry.keep(kept(eaten.dish, on: eaten.day, at: eaten.slot, much: .some))
        case .enough: pantry.keep(kept(eaten.dish, on: eaten.day, at: eaten.slot, much: .enough))
        }
        guard left != .enough else { return [] }
        plan.cookAfresh(eaten.id, recipe: eaten.dish.recipeID, from: today, keeping: lunch)
        return waiting
    }

    /// Puts the question away without an answer.
    public mutating func skipAsking(about eaten: EatenDish) { pantry.markAsked(eaten.id, on: eaten.day) }

    /// The dishes a new one could be the leftovers of, near enough to be eaten then.
    public func mayBeLeftovers(of source: Dish, cookedOn day: String, at slot: MealSlot, eatenOn other: String, at otherSlot: MealSlot) -> Bool {
        if let kept = pantry.leftover(of: source.id), kept.frozenOn != nil { return kept.mayBeEaten(on: other, at: otherSlot) }
        return LeftoverRules.allows(source, cookedOn: day, at: slot, eatenOn: other, at: otherSlot, in: self)
    }
}

// MARK: Said under a dinner, and before it is cooked

extension MealBook {
    private static let kitchenWords: Set<String> = ["roast", "baked", "slow", "cottage", "grilled", "fried", "braised", "pulled", "homemade", "creamy", "spicy",
                                                    "leftover", "easy", "quick", "one", "stuffed", "sweet", "warm", "cold", "vegetable", "veggie"]

    /// A dish's name in a sentence: "Sunday's roast chicken", but "Sunday's Thai curry".
    static func dishInSentence(_ title: String) -> String {
        let first = title.split(separator: " ").first.map(String.init) ?? ""
        let isPlain = kitchenWords.contains(first.lowercased()) || Aisle.guess(for: first) != .other
        return isPlain ? title.prefix(1).lowercased() + title.dropFirst() : title
    }

    /// "Sunday's roast chicken", for a dish made from what it left. Nil for any other dish, for one from the freezer,
    /// and with Use what we have off.
    func earlierDish(for dish: Dish) -> String? {
        guard pantry.isOn, let source = dish.madeFrom ?? dish.leftoverOf, pantry.leftover(of: source)?.frozenOn == nil else { return nil }
        let from = plan.place(of: source).map { (day: $0.day, title: plan.dish(source)?.title ?? "") }
            ?? pantry.leftover(of: source).map { (day: $0.day, title: $0.title) }
        guard let from, let weekday = MealDay.weekday(from.day) else { return nil }
        return "\(weekday)'s \(Self.dishInSentence(from.title))"
    }

    /// "Uses Sunday's roast chicken", "Uses the mince and cabbage", or nil. Only with Use what we have on, and only
    /// for a day still to come.
    func usesLine(for dish: Dish, on day: String, today: String, people: [FamilyProfile]) -> String? {
        guard pantry.isOn else { return nil }
        if let source = dish.madeFrom ?? dish.leftoverOf {
            if let kept = pantry.leftover(of: source), kept.frozenOn != nil { return "From the freezer" }
            return earlierDish(for: dish).map { "Uses \($0)" }
        }
        guard day >= today, let recipe = dish.recipeID.flatMap({ self.recipe($0) }) else { return nil }
        let foods = Set(recipe.ingredients.map { PantryFood.key(for: $0.name) }), child = isForAChild(dish.eaters, people: people)
        var seen = Set<String>()
        let using = pantry.listed(on: day).filter {
            $0.wantsUsing(on: day) && $0.mayBeUsed(on: day, byChild: child) && foods.contains($0.food) && seen.insert($0.food).inserted
        }
        return using.isEmpty ? nil : "Uses the " + Recipients.list(using.prefix(2).map(\.nameInSentence))
    }

    /// Whether a child is eating, or someone who may be one. A dish with nobody named is for everyone.
    func isForAChild(_ eaters: [UUID], people: [FamilyProfile]) -> Bool {
        people.contains { $0.mayBeChild && (eaters.isEmpty || eaters.contains($0.id)) }
    }

    /// What to cook more of, because a later meal is planned from this one: "Cook enough for Tuesday's lunch too, 1.5 more
    /// portions.", "Cook 500 g more chicken for Monday's curry."
    public func cookMore(for dish: Dish, people: [FamilyProfile]) -> [String] {
        guard pantry.isOn, let recipe = dish.recipeID.flatMap({ self.recipe($0) }) else { return [] }
        let sizes = portionSizes(people: people)
        return plan.meals.flatMap { meal in
            meal.dishes.compactMap { later -> String? in
                let when = "\(MealDay.weekday(meal.day) ?? "the next day")'s"
                if later.leftoverOf == dish.id {
                    let portions = Set(later.eaters).reduce(0) { $0 + sizes.size(for: $1, at: later) }
                    return "Cook enough for \(when) \(meal.slot.label.lowercased()) too" + (portions > 0 ? ", \(MealText.amount(portions)) more \(portions == 1 ? "portion" : "portions")." : ".")
                }
                guard later.madeFrom == dish.id, let next = later.recipeID.flatMap({ self.recipe($0) }),
                      let shared = LeftoverChain.shared(from: recipe, title: dish.title, into: next) else { return nil }
                var amount = GroceryAmount()
                let share = later.eaters.isEmpty ? 1 : Set(later.eaters).reduce(0) { $0 + sizes.size(for: $1, at: later) } / Double(max(next.serves, 1))
                for ingredient in shared.into { if let size = ingredient.amount { amount.add(size, ingredient.unit, times: share) } }
                return "Cook \(amount.text) more \(PantryFood.inSentence(shared.from.name)) for \(when) \(Self.dishInSentence(later.title))."
            }
        }
    }
}
