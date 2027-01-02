import Foundation

// Meals and groceries, step 1 (docs/plans/meals.md, section 7): the grocery list. Plain code adds
// up what the planned meals need, takes off what is in the cupboard, and works out what to add,
// change and remove on the one list that holds everything. Shop lists are views of it (ShopRules).

/// Where in a shop an item is found. Shop rules can send a whole aisle to one shop.
public enum Aisle: String, Codable, CodingKeyRepresentable, Sendable, CaseIterable, Hashable {
    case fruitAndVeg, meatAndFish, dairyAndEggs, bakery, tinsAndDry, frozen, drinks, household, other

    public var label: String {
        switch self {
        case .fruitAndVeg: "Fruit and veg"
        case .meatAndFish: "Meat and fish"
        case .dairyAndEggs: "Dairy and eggs"
        case .bakery: "Bakery"
        case .tinsAndDry: "Tins and dry goods"
        case .frozen: "Frozen"
        case .drinks: "Drinks"
        case .household: "Household"
        case .other: "Everything else"
        }
    }

    /// The aisle a food is most likely in, from its name alone. Used for recipe ingredients and for
    /// things added by hand or by voice, which have no recipe behind them.
    public static func guess(for name: String) -> Aisle {
        let words = MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) }
        let singular = " " + words.joined(separator: " ") + " "
        // Whole phrases first, so "coconut milk" is a tin and "oat milk" is a drink.
        for (phrase, aisle) in phrases where singular.contains(" " + phrase + " ") { return aisle }
        if words.contains("frozen") { return .frozen }
        // The last word is usually the food itself: "red onion" is an onion, "chicken stock" is stock.
        for word in words.reversed() {
            if let aisle = byWord[word] { return aisle }
        }
        return .other
    }

    /// Last words that are a food or a household thing in one place and something else in another: a cake tin, a tablet.
    private static let twoMeanings: Set<String> = ["tin", "tablet", "bulb", "foil", "spread", "powder", "paste", "seed", "cleaner", "sponge", "oil"]

    /// Whether a name read from a letter is plainly something a food shop sells: satsumas are, and wrapping paper and
    /// a cake tin aren't. By its last word, which is usually the thing itself.
    public static func isPlainlyShopping(_ name: String) -> Bool {
        let words = MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) }
        guard let last = words.last, words.count <= 4 else { return false }
        if phrases.contains(where: { $0.0 == words.joined(separator: " ") }) { return true }
        return !twoMeanings.contains(last) && guess(for: last) != .other
    }

    /// Phrases in the singular, as `guess` compares them.
    private static let phrases: [(String, Aisle)] = [
        ("coconut milk", .tinsAndDry), ("chopped tomato", .tinsAndDry), ("tomato puree", .tinsAndDry),
        ("tomato ketchup", .tinsAndDry), ("baked bean", .tinsAndDry), ("kidney bean", .tinsAndDry),
        ("butter bean", .tinsAndDry), ("peanut butter", .tinsAndDry), ("stock cube", .tinsAndDry),
        ("olive oil", .tinsAndDry), ("soy sauce", .tinsAndDry), ("curry paste", .tinsAndDry),
        ("black pepper", .tinsAndDry), ("salt and pepper", .tinsAndDry), ("sweetcorn", .tinsAndDry),
        ("ice cream", .frozen), ("fish finger", .frozen), ("oven chip", .frozen),
        ("orange juice", .drinks), ("apple juice", .drinks), ("oat milk", .drinks), ("almond milk", .drinks),
        ("soya milk", .drinks), ("loo roll", .household), ("toilet roll", .household), ("kitchen roll", .household),
        ("washing up liquid", .household), ("bin bag", .household), ("cling film", .household),
        ("spring onion", .fruitAndVeg), ("sweet potato", .fruitAndVeg), ("green bean", .fruitAndVeg),
        ("runner bean", .fruitAndVeg), ("garlic bread", .bakery)
    ]

    private static let byWord: [String: Aisle] = {
        let groups: [(Aisle, [String])] = [
            (.fruitAndVeg, ["apple", "banana", "orange", "lemon", "lime", "pear", "grape", "berry", "strawberry", "raspberry",
                            "blueberry", "melon", "mango", "pineapple", "avocado", "tomato", "potato", "onion", "shallot",
                            "garlic", "ginger", "carrot", "parsnip", "swede", "leek", "celery", "pepper", "chilli", "courgette",
                            "aubergine", "cucumber", "lettuce", "salad", "spinach", "kale", "cabbage", "broccoli", "cauliflower",
                            "sprout", "pea", "mushroom", "squash", "beetroot", "radish", "herb", "basil", "parsley", "coriander",
                            "mint", "thyme", "rosemary", "satsuma", "clementine", "plum", "peach", "kiwi", "rocket", "fennel"]),
            (.meatAndFish, ["chicken", "beef", "mince", "lamb", "pork", "sausage", "bacon", "ham", "gammon", "turkey", "steak",
                            "chorizo", "salmon", "cod", "haddock", "tuna", "prawn", "mackerel", "fish", "burger", "meatball",
                            "duck", "pancetta", "salami"]),
            (.dairyAndEggs, ["milk", "butter", "cheese", "cheddar", "mozzarella", "parmesan", "feta", "halloumi", "yoghurt",
                             "yogurt", "cream", "egg", "creme", "fraiche", "margarine", "spread", "paneer", "custard"]),
            (.bakery, ["bread", "loaf", "roll", "bun", "bagel", "wrap", "tortilla", "pitta", "naan", "crumpet", "croissant",
                       "muffin", "baguette", "cake", "scone"]),
            (.tinsAndDry, ["rice", "pasta", "spaghetti", "penne", "noodle", "flour", "sugar", "salt", "oil", "vinegar", "stock",
                           "lentil", "chickpea", "bean", "tin", "passata", "puree", "sauce", "ketchup", "mayonnaise", "mustard",
                           "honey", "jam", "marmalade", "cereal", "oat", "porridge", "cracker", "biscuit", "crisp", "nut",
                           "almond", "raisin", "sultana", "spice", "cumin", "paprika", "turmeric", "cinnamon", "oregano",
                           "couscous", "quinoa", "tea", "coffee", "chocolate", "cocoa", "yeast", "gravy", "soup", "paste",
                           "pesto", "seed", "breadcrumb", "powder", "seasoning", "pickle", "olive"]),
            (.frozen, ["chip", "waffle", "pizza"]),
            (.drinks, ["juice", "squash", "water", "lemonade", "cola", "wine", "beer", "cordial", "smoothie"]),
            (.household, ["soap", "shampoo", "toothpaste", "detergent", "bleach", "sponge", "foil", "tissue", "nappy", "wipe",
                          "battery", "bulb", "conditioner", "deodorant", "dishwasher", "tablet", "cleaner"])
        ]
        var map: [String: Aisle] = [:]
        // Earlier groups win, so "squash" is a vegetable before it is a drink.
        for (aisle, words) in groups { for word in words where map[word] == nil { map[word] = aisle } }
        return map
    }()
}

/// An amount of one food, added up across meals: "650 g", "2 tins", or "2 and 150 g" when a recipe
/// counts it and another weighs it.
public struct GroceryAmount: Codable, Sendable, Hashable {
    /// Grams, when any of it was weighed.
    public var grams: Double
    /// Millilitres, when any of it was poured.
    public var millilitres: Double
    /// Counts by what was counted: "" for plain items, "tin", "clove" and so on.
    public var counts: [String: Double]

    public init(grams: Double = 0, millilitres: Double = 0, counts: [String: Double] = [:]) {
        self.grams = grams
        self.millilitres = millilitres
        self.counts = counts
    }

    public var isEmpty: Bool { grams <= 0 && millilitres <= 0 && counts.values.allSatisfy { $0 <= 0 } }

    /// Adds an ingredient's amount, scaled. Weights and volumes are converted to grams and
    /// millilitres; a count is never converted to a weight, because "2 onions" isn't "150 g onion".
    public mutating func add(_ amount: Double, _ unit: IngredientUnit, times factor: Double = 1) {
        guard amount.isFinite, amount > 0, factor.isFinite, factor > 0 else { return }
        switch unit.dimension {
        case .mass(let grams): self.grams += amount * grams * factor
        case .volume(let millilitres): self.millilitres += amount * millilitres * factor
        case .count(let name): counts[name, default: 0] += amount * factor
        }
    }

    public mutating func add(_ other: GroceryAmount) {
        grams += other.grams
        millilitres += other.millilitres
        for (name, count) in other.counts { counts[name, default: 0] += count }
    }

    /// The amount to buy, rounded the way a shopper would: counts up to a whole one, weights and
    /// volumes to the nearest 5 once past 50.
    public var rounded: GroceryAmount {
        func tidy(_ value: Double) -> Double {
            guard value > 0 else { return 0 }
            return value < 50 ? max(1, value.rounded()) : (value / 5).rounded() * 5
        }
        return GroceryAmount(grams: tidy(grams), millilitres: tidy(millilitres),
                             counts: counts.compactMapValues { $0 > 0 ? max(1, ($0 - 0.01).rounded(.up)) : nil })
    }

    /// "650 g", "1.2 kg", "2 tins", "2 and 150 g". Empty when the recipes gave no amount.
    public var text: String {
        let amount = rounded
        var parts: [String] = []
        for name in amount.counts.keys.sorted() {
            guard let count = amount.counts[name] else { continue }
            let label = IngredientUnit(rawValue: name).label(for: count)
            parts.append(label.isEmpty ? MealText.amount(count) : "\(MealText.amount(count)) \(label)")
        }
        if amount.grams > 0 {
            parts.append(amount.grams >= 1000 ? "\(MealText.amount(amount.grams / 1000)) kg" : "\(MealText.amount(amount.grams)) g")
        }
        if amount.millilitres > 0 {
            parts.append(amount.millilitres >= 1000 ? "\(MealText.amount(amount.millilitres / 1000)) l"
                                                    : "\(MealText.amount(amount.millilitres)) ml")
        }
        return parts.joined(separator: " and ")
    }
}

/// Why an item is on the list.
public enum GroceryReason: Codable, Sendable, Hashable {
    /// A planned meal needs it.
    case meal(day: String, slot: MealSlot, dish: String)
    /// Someone added it in Inglenook. The name is theirs, or nil on a device that doesn't know.
    case added(by: String?)
    /// It came in from an outside list, such as one a voice assistant adds to.
    case outside(list: String)
    /// A brain proposed it in Ask, and the family confirmed it or chose to allow it.
    case ask

    /// "Tuesday's dinner" is made by the app, which knows the calendar; this is the plain form.
    public var text: String {
        switch self {
        case .meal(_, let slot, let dish): "For \(dish) (\(slot.label.lowercased()))"
        case .added(let person): person.map { "Added by \($0)" } ?? "Added by hand"
        case .outside(let list): "Added from \(list)"
        case .ask: "Added from the conversation"
        }
    }
}

/// One food the planned meals need, before it is on the list.
public struct GroceryNeed: Sendable, Hashable, Identifiable {
    /// The food's name folded and in the singular, so "Onions" and "onion" are one need.
    public var key: String
    /// The name as the list shows it: "Onion".
    public var name: String
    public var amount: GroceryAmount
    public var aisle: Aisle
    /// Set when a recipe asked for a brand.
    public var brand: String?
    public var reasons: [GroceryReason]
    /// How much each dish asks for, in the order the meals come.
    public var uses: [GroceryUse] = []

    public var id: String { key }

    /// The part of it one dish needs. Nil when it needs none.
    func only(_ dish: UUID) -> GroceryNeed? {
        var copy = self
        copy.uses = uses.filter { $0.dishID == dish }
        guard !copy.uses.isEmpty else { return nil }
        copy.amount = copy.uses.reduce(into: GroceryAmount()) { $0.add($1.amount) }
        return copy
    }
}

/// What one dish needs of a food.
public struct GroceryUse: Sendable, Hashable {
    public var dishID: UUID
    /// The day it is cooked.
    public var day: String
    /// Who it is for, with anyone having the leftovers. Empty when nobody is named, which is everyone.
    public var eaters: [UUID]
    /// Empty when the recipe gives no amount.
    public var amount: GroceryAmount
}

/// One line of the list that holds everything.
public struct GroceryItem: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 60

    public var id: UUID
    public var key: String
    public var name: String
    public var amount: GroceryAmount
    public var aisle: Aisle
    public var brand: String?
    public var reasons: [GroceryReason]
    public var ticked: Bool
    /// True when the meal plan put it here. Only these are ever changed or removed by the plan;
    /// anything a person or a voice assistant added is left alone.
    public var fromPlan: Bool
    public var addedAt: Date
    /// Set when a shop didn't have it, and where it is bought instead this time (`NotInShop`).
    public var missed: MissedItem?
    public var buyAt: ShopID?

    public init(id: UUID = UUID(), name: String, amount: GroceryAmount = GroceryAmount(), aisle: Aisle? = nil,
                brand: String? = nil, reasons: [GroceryReason] = [], ticked: Bool = false, fromPlan: Bool = false,
                addedAt: Date = Date()) {
        let clean = String(MealText.oneLine(name).prefix(Self.maxNameLength))
        self.id = id
        self.key = GroceryBuilder.key(for: clean)
        self.name = clean
        self.amount = amount
        self.aisle = aisle ?? Aisle.guess(for: clean)
        self.brand = brand
        self.reasons = reasons
        self.ticked = ticked
        self.fromPlan = fromPlan
        self.addedAt = addedAt
    }

    /// As the list shows it: "Mince, 650 g", or just "Loo roll".
    public var line: String {
        let amountText = amount.text
        return amountText.isEmpty ? name : "\(name), \(amountText)"
    }
}

/// What the meal plan asks to change on the list. Shown as one proposal and applied on a tap;
/// removing is a delete, so it always waits for that tap (rule 4).
public struct GroceryDiff: Sendable, Hashable {
    public var add: [GroceryNeed]
    /// Items already on the list whose amount or reasons change, as they will be afterwards.
    public var change: [GroceryItem]
    /// Items the plan put on the list and no longer needs.
    public var remove: [GroceryItem]

    public var isEmpty: Bool { add.isEmpty && change.isEmpty && remove.isEmpty }

    /// "Add 23 items", "Remove 2, add 3", "Change 1".
    public var summary: String {
        func items(_ count: Int) -> String { count == 1 ? "1 item" : "\(count) items" }
        var parts: [String] = []
        if !remove.isEmpty { parts.append("remove \(remove.count)") }
        if !add.isEmpty { parts.append("add \(parts.isEmpty ? items(add.count) : String(add.count))") }
        if !change.isEmpty { parts.append("change \(change.count)") }
        guard let first = parts.first else { return "Nothing to change" }
        return ([first.prefix(1).uppercased() + first.dropFirst()] + parts.dropFirst()).joined(separator: ", ")
    }
}

/// The one list that holds everything: what the meals need, and whatever anyone adds.
public struct GroceryList: Codable, Sendable, Hashable {
    public var items: [GroceryItem]

    public init(items: [GroceryItem] = []) {
        self.items = items
    }

    /// Adds something by hand or from an outside list. If it is already on the list and not yet
    /// bought, the reason is added to that line, so "milk" said twice is bought once.
    @discardableResult
    public mutating func add(_ name: String, reason: GroceryReason, at now: Date = Date()) -> GroceryItem? {
        let item = GroceryItem(name: name, reasons: [reason], addedAt: now)
        guard !item.name.isEmpty else { return nil }
        if let index = items.firstIndex(where: { $0.key == item.key && !$0.ticked }) {
            if !items[index].reasons.contains(reason) { items[index].reasons.append(reason) }
            return items[index]
        }
        items.append(item)
        return item
    }

    /// Adds several things, as `add` adds one. Says which went on as new lines, to take back with
    /// Undo, and which were on the list already.
    public mutating func add(_ names: [String], reason: GroceryReason, at now: Date = Date()) -> (added: [UUID], already: [String]) {
        var added: [UUID] = []
        var already: [String] = []
        for name in names {
            let before = items.count
            guard let item = add(name, reason: reason, at: now) else { continue }
            if items.count > before { added.append(item.id) } else { already.append(item.name) }
        }
        return (added, already)
    }

    /// Takes back lines added a moment ago, by Undo. One ticked off since is left: it was bought.
    public mutating func removeUnticked(_ ids: [UUID]) {
        let removing = Set(ids)
        items.removeAll { removing.contains($0.id) && !$0.ticked }
    }

    public mutating func tick(_ id: UUID, _ ticked: Bool = true) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].ticked = ticked
        // Found after all.
        if ticked { items[index].missed = nil }
    }

    /// Clears what has been bought, after a shop.
    public mutating func removeTicked() {
        items.removeAll(where: \.ticked)
    }

    /// What has to change so the list covers these needs. Items a person added are never changed or
    /// removed; if one already covers a need by name, the need is left to it. A plan item that is
    /// ticked and still needed is left as it is: it has been bought.
    /// - Parameter ticksCover: false when what was bought has been counted already, as part of what is in (`Pantry`).
    public func diff(toCover needs: [GroceryNeed], ticksCover: Bool = true) -> GroceryDiff {
        var diff = GroceryDiff(add: [], change: [], remove: [])
        let wanted = Dictionary(needs.map { ($0.key, $0) }, uniquingKeysWith: { first, _ in first })
        var covered = Set<String>()

        for item in items where item.fromPlan {
            guard let need = wanted[item.key] else {
                // Bought already: nothing to take back.
                if !item.ticked { diff.remove.append(item) }
                continue
            }
            if item.ticked, !ticksCover { continue }
            covered.insert(item.key)
            guard !item.ticked else { continue }
            if item.amount.rounded != need.amount.rounded || item.reasons != need.reasons || item.brand != need.brand {
                var changed = item
                changed.amount = need.amount
                changed.reasons = need.reasons
                changed.brand = need.brand
                diff.change.append(changed)
            }
        }
        // Something a person added by the same name stands in for the need, so it isn't doubled.
        for item in items where !item.fromPlan && !item.ticked { covered.insert(item.key) }
        diff.add = needs.filter { !covered.contains($0.key) }
        return diff
    }

    /// Applies a diff the user has confirmed.
    public mutating func apply(_ diff: GroceryDiff, at now: Date = Date()) {
        let removing = Set(diff.remove.map(\.id))
        items.removeAll { removing.contains($0.id) && $0.fromPlan }
        for changed in diff.change {
            guard let index = items.firstIndex(where: { $0.id == changed.id && $0.fromPlan }) else { continue }
            items[index] = changed
        }
        for need in diff.add {
            var item = GroceryItem(name: need.name, amount: need.amount, aisle: need.aisle, brand: need.brand,
                                   reasons: need.reasons, fromPlan: true, addedAt: now)
            item.key = need.key
            items.append(item)
        }
    }
}

/// What the builder worked out for a set of days.
public struct GroceryNeeds: Sendable, Hashable {
    /// What to buy, in aisle order and then by name.
    public var toBuy: [GroceryNeed]
    /// What the meals need that the cupboard already holds.
    public var inCupboard: [GroceryNeed]
    /// Dishes that couldn't be counted, by title: the recipe is gone, or the dish is only a note.
    public var notCounted: [String]
    /// What the meals need that is in already, as far as anyone has said (`Pantry`). Empty with Use what we have off.
    public var haveIn: [PantryCover] = []
}

/// Adds up what the planned meals need.
public enum GroceryBuilder {
    /// The name two spellings of one food share: folded, in the singular, with no stray words.
    public static func key(for name: String) -> String {
        MealText.folded(name).split(separator: " ").map { MealText.singular(String($0)) }.joined(separator: " ")
    }

    /// Everything the meals on these days need.
    ///
    /// - A recipe that serves 4 and is eaten by portions adding up to 3 buys three quarters of it.
    /// - A dish that is the leftovers of another buys nothing itself; its portions are cooked with the
    ///   dish it comes from, if that dish is among these days.
    /// - A dish made from what an earlier one left buys everything but that: it is cooked with the earlier
    ///   dish, if that is among these days, and is in the fridge already if it isn't.
    /// - A dish with no eaters named buys the recipe as it stands.
    /// - A swap with its own recipe buys from that recipe for its eaters; otherwise they have the
    ///   dish's recipe less the swap's `without`, plus its `with` for each of their portions.
    public static func needs(for plan: MealPlan, days: [String], recipes: [Recipe], portions: PortionSizes = PortionSizes(),
                             cupboard: Set<String> = []) -> GroceryNeeds {
        let book = Dictionary(recipes.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let chosen = Set(days)
        let meals = plan.meals.filter { chosen.contains($0.day) }
        let cooked = Set(meals.flatMap(\.dishes).filter { $0.leftoverOf == nil }.map(\.id))

        // Portions eaten later as leftovers, by the dish they are cooked with.
        var leftoverPortions: [UUID: Double] = [:]
        var leftoverEaters: [UUID: [UUID]] = [:]
        for dish in meals.flatMap(\.dishes) {
            guard let source = dish.leftoverOf, cooked.contains(source) else { continue }
            leftoverPortions[source, default: 0] += Set(dish.eaters).reduce(0) { $0 + portions.size(for: $1, at: dish) }
            leftoverEaters[source, default: []] += dish.eaters
        }

        var totals: [String: GroceryNeed] = [:]
        var order: [String] = []
        var notCounted: [String] = []

        func add(_ ingredient: Ingredient, times factor: Double, reason: GroceryReason, to dish: Dish, on day: String) {
            guard factor > 0 else { return }
            let key = Self.key(for: ingredient.name)
            guard !key.isEmpty else { return }
            if totals[key] == nil {
                let shown = ingredient.name.prefix(1).uppercased() + ingredient.name.dropFirst()
                totals[key] = GroceryNeed(key: key, name: String(shown), amount: GroceryAmount(),
                                          aisle: Aisle.guess(for: ingredient.name), brand: ingredient.brand, reasons: [])
                order.append(key)
            }
            var used = GroceryAmount()
            if let amount = ingredient.amount {
                totals[key]?.amount.add(amount, ingredient.unit, times: factor)
                used.add(amount, ingredient.unit, times: factor)
            }
            if let index = totals[key]?.uses.firstIndex(where: { $0.dishID == dish.id }) {
                totals[key]?.uses[index].amount.add(used)
            } else {
                // With nobody named it is for everyone, whoever has the leftovers.
                let eaters = dish.eaters.isEmpty ? [] : dish.eaters + (leftoverEaters[dish.id] ?? [])
                totals[key]?.uses.append(GroceryUse(dishID: dish.id, day: day, eaters: eaters, amount: used))
            }
            if totals[key]?.brand == nil { totals[key]?.brand = ingredient.brand }
            if totals[key]?.reasons.contains(reason) == false { totals[key]?.reasons.append(reason) }
        }

        for meal in meals {
            for dish in meal.dishes where dish.leftoverOf == nil {
                let reason = GroceryReason.meal(day: meal.day, slot: meal.slot, dish: dish.title)
                guard let recipeID = dish.recipeID, let recipe = book[recipeID] else {
                    if dish.recipeID != nil { notCounted.append(dish.title) }
                    continue
                }
                // A dish with nobody named is cooked as the recipe stands, for a family with no profiles yet.
                var mainPortions = (leftoverPortions[dish.id] ?? 0) + (dish.eaters.isEmpty ? Double(max(recipe.serves, 1)) : 0)
                var withoutPortions: [String: Double] = [:]

                for person in Set(dish.eaters) {
                    let size = portions.size(for: person, at: dish)
                    guard let swap = dish.swap(for: person) else {
                        mainPortions += size
                        continue
                    }
                    if let swapID = swap.recipeID {
                        // A whole other recipe for this person.
                        guard let other = book[swapID] else {
                            if !notCounted.contains(swap.title) { notCounted.append(swap.title) }
                            continue
                        }
                        for ingredient in other.ingredients { add(ingredient, times: size / Double(max(other.serves, 1)), reason: reason, to: dish, on: meal.day) }
                    } else {
                        mainPortions += size
                        for name in swap.without { withoutPortions[key(for: name), default: 0] += size }
                        for ingredient in swap.with { add(ingredient, times: size, reason: reason, to: dish, on: meal.day) }
                    }
                }

                let serves = Double(max(recipe.serves, 1))
                let source = dish.madeFrom.flatMap { plan.dish($0) }
                let shared = source.flatMap { from in
                    from.recipeID.flatMap { book[$0] }.flatMap { LeftoverChain.shared(from: $0, title: from.title, into: recipe) }
                }
                for ingredient in recipe.ingredients {
                    let factor = max(0, mainPortions - (withoutPortions[key(for: ingredient.name)] ?? 0)) / serves
                    guard let source, let shared, shared.into.contains(ingredient) else {
                        add(ingredient, times: factor, reason: reason, to: dish, on: meal.day)
                        continue
                    }
                    // Cooked with the dish it comes from, as more of what that dish has in it.
                    guard cooked.contains(source.id), let day = plan.place(of: source.id)?.day else { continue }
                    var more = ingredient
                    more.name = shared.from.name
                    more.brand = shared.from.brand
                    add(more, times: factor, reason: reason, to: source, on: day)
                }
            }
        }

        let stocked = Set(cupboard.map(key(for:)))
        let all = order.compactMap { totals[$0] }.filter { !$0.reasons.isEmpty }
        let aisles = Aisle.allCases
        let sorted = all.sorted { first, second in
            let a = aisles.firstIndex(of: first.aisle) ?? 0, b = aisles.firstIndex(of: second.aisle) ?? 0
            return a != b ? a < b : first.name.localizedCaseInsensitiveCompare(second.name) == .orderedAscending
        }
        return GroceryNeeds(toBuy: sorted.filter { !stocked.contains($0.key) },
                            inCupboard: sorted.filter { stocked.contains($0.key) }, notCounted: notCounted)
    }
}
