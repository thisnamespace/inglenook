import Foundation

// Meals and groceries, step 7 (docs/plans/meals.md, section 5): allergy and diet checks, by plain
// code and never by a brain. Each ingredient is checked by name against the 14 allergens UK food
// law names, and against what each eater's profile says. A help, not a promise: a name can't say
// what is in a packet, so every screen that shows these also says to read the label.

/// The 14 allergens that must be declared on food sold in the UK.
public enum Allergen: String, Codable, Sendable, CaseIterable, Hashable {
    case cereals, crustaceans, eggs, fish, peanuts, soya, milk, treeNuts, celery, mustard, sesame, sulphites, lupin, molluscs

    /// As a warning names it: "contains milk", "often contains cereals with gluten".
    public var label: String {
        switch self {
        case .cereals: "cereals with gluten"
        case .crustaceans: "crustaceans"
        case .eggs: "egg"
        case .fish: "fish"
        case .peanuts: "peanuts"
        case .soya: "soya"
        case .milk: "milk"
        case .treeNuts: "tree nuts"
        case .celery: "celery"
        case .mustard: "mustard"
        case .sesame: "sesame"
        case .sulphites: "sulphites"
        case .lupin: "lupin"
        case .molluscs: "molluscs"
        }
    }

    /// How sure a name makes it.
    public enum Certainty: Sendable, Hashable, Comparable {
        /// A scanned packet says it may contain traces. "May contain".
        case traces
        /// A made food that usually has it in, such as pesto for milk. "Often contains".
        case often
        /// The food is the allergen, such as butter for milk. "Contains".
        case contains
    }

    /// The allergens a food's name points to. Whole phrases are read first, so peanut butter is
    /// peanuts and not milk, and coconut milk is neither.
    public static func found(in name: String) -> [Allergen: Certainty] {
        var words = MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) }
        var found: [Allergen: Certainty] = [:]
        func note(_ allergens: [Allergen], _ certainty: Certainty) {
            for allergen in allergens { found[allergen] = max(found[allergen] ?? .often, certainty) }
        }

        // Phrases, longest first, each taken out once read so its words aren't read again.
        for (phrase, allergens, certainty) in phrases {
            let parts = phrase.split(separator: " ").map(String.init)
            guard parts.count <= words.count else { continue }
            var start = 0
            while start + parts.count <= words.count {
                if Array(words[start..<start + parts.count]) == parts {
                    note(allergens, certainty)
                    words.removeSubrange(start..<start + parts.count)
                } else {
                    start += 1
                }
            }
        }
        for word in words {
            if let allergens = sure[word] { note(allergens, .contains) }
            if let allergens = likely[word] { note(allergens, .often) }
        }
        return found
    }

    /// Phrases in the singular. An empty list clears words that would otherwise mislead.
    private static let phrases: [(String, [Allergen], Certainty)] = [
        ("peanut butter", [.peanuts], .contains), ("coconut milk", [], .contains), ("coconut cream", [], .contains),
        ("oat milk", [.cereals], .contains), ("almond milk", [.treeNuts], .contains), ("soya milk", [.soya], .contains),
        ("soy milk", [.soya], .contains), ("rice milk", [], .contains), ("cocoa butter", [], .contains),
        ("butter bean", [], .contains), ("butternut squash", [], .contains), ("water chestnut", [], .contains),
        ("soy sauce", [.soya, .cereals], .contains), ("soya sauce", [.soya, .cereals], .contains),
        ("fish sauce", [.fish], .contains), ("oyster sauce", [.molluscs], .contains),
        ("worcestershire sauce", [.fish], .contains), ("egg noodle", [.eggs, .cereals], .contains),
        ("rice noodle", [], .contains), ("pine nut", [.treeNuts], .contains), ("cream cracker", [.cereals], .contains),
        ("cream of tartar", [], .contains), ("ice cream", [.milk], .contains), ("stock cube", [.celery], .often),
        ("curry paste", [.crustaceans, .fish], .often), ("dried fruit", [.sulphites], .often),
        ("gluten free", [], .contains), ("dairy free", [], .contains), ("nutmeg", [], .contains)
    ].sorted { $0.0.split(separator: " ").count > $1.0.split(separator: " ").count }

    private static func table(_ groups: [(Allergen, [String])]) -> [String: [Allergen]] {
        var map: [String: [Allergen]] = [:]
        for (allergen, words) in groups { for word in words { map[word, default: []].append(allergen) } }
        return map
    }

    /// Words that are the allergen itself.
    private static let sure: [String: [Allergen]] = table([
        (.cereals, ["wheat", "flour", "bread", "breadcrumb", "pasta", "spaghetti", "penne", "macaroni", "lasagne", "noodle",
                    "couscous", "barley", "rye", "oat", "semolina", "bulgur", "spelt", "cracker", "biscuit", "croissant",
                    "bagel", "pitta", "naan", "tortilla", "wrap", "crumpet", "baguette", "roll", "bun", "pastry", "loaf",
                    "porridge", "oatmeal", "oatcake", "ciabatta", "focaccia", "sourdough", "chapati", "crouton", "seitan",
                    "panko", "udon", "ramen", "tagliatelle", "fusilli", "linguine", "fettuccine", "ravioli", "tortellini",
                    "farfalle", "rigatoni", "orzo"]),
        (.crustaceans, ["prawn", "shrimp", "crab", "lobster", "langoustine", "crayfish", "scampi"]),
        (.eggs, ["egg", "mayonnaise", "meringue", "omelette", "frittata"]),
        (.fish, ["fish", "salmon", "cod", "haddock", "tuna", "mackerel", "sardine", "anchovy", "trout", "bass", "plaice",
                 "pollock", "kipper", "herring"]),
        (.peanuts, ["peanut", "groundnut"]),
        (.soya, ["soya", "soy", "tofu", "edamame", "miso", "tempeh"]),
        (.milk, ["milk", "butter", "cheese", "cheddar", "mozzarella", "parmesan", "feta", "halloumi", "paneer", "cream",
                 "yoghurt", "yogurt", "custard", "ghee", "mascarpone", "ricotta", "brie", "stilton", "fraiche",
                 "buttermilk", "camembert", "gouda", "gruyere", "emmental", "whey", "kefir"]),
        (.treeNuts, ["almond", "hazelnut", "walnut", "cashew", "pecan", "pistachio", "macadamia", "brazil", "chestnut", "nut",
                     "marzipan", "praline", "frangipane"]),
        (.celery, ["celery", "celeriac"]),
        (.mustard, ["mustard"]),
        (.sesame, ["sesame", "tahini", "hummus", "houmous"]),
        (.sulphites, ["wine", "cider", "sultana", "raisin", "apricot"]),
        (.lupin, ["lupin"]),
        (.molluscs, ["mussel", "oyster", "squid", "calamari", "clam", "scallop", "octopus", "snail", "cockle", "whelk"])
    ])

    /// Made foods that usually have an allergen in them.
    private static let likely: [String: [Allergen]] = table([
        (.cereals, ["sausage", "burger", "meatball", "gravy", "stuffing", "pizza", "cake", "scone", "muffin", "pie",
                    "crumble", "beer", "cereal", "granola", "muesli", "nugget", "finger", "gnocchi", "malt"]),
        (.peanuts, ["satay"]),
        (.eggs, ["cake", "muffin", "pancake", "quiche", "brioche"]),
        (.milk, ["chocolate", "pesto", "cake", "scone", "pizza", "quiche", "korma"]),
        (.treeNuts, ["pesto", "korma", "granola", "muesli", "nougat"]),
        (.soya, ["sausage", "burger"]),
        (.sulphites, ["sausage", "burger", "vinegar", "pickle"]),
        (.celery, ["stock", "gravy", "soup"]),
        (.mustard, ["mayonnaise", "dressing", "piccalilli"]),
        (.fish, ["caesar"])
    ])

    /// The allergens a profile's allergy tag means, such as "nuts" or "dairy". Empty when the tag
    /// is something else, such as "kiwi", which is then matched by its own word.
    public static func named(by tag: String) -> Set<Allergen> {
        let words = Set(MealText.folded(tag).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) })
        var found = Set<Allergen>()
        for (allergen, names) in tagWords where !words.isDisjoint(with: names) { found.insert(allergen) }
        // "Nuts" on its own is taken to mean peanuts as well as tree nuts: the safer reading.
        if words.contains("nut"), !words.contains("tree") { found.insert(.peanuts) }
        return found
    }

    private static let tagWords: [(Allergen, Set<String>)] = [
        (.cereals, ["gluten", "wheat", "coeliac", "celiac", "cereal", "barley", "rye", "oat"]),
        (.crustaceans, ["crustacean", "shellfish", "prawn", "crab", "shrimp", "lobster"]),
        (.eggs, ["egg"]),
        (.fish, ["fish"]),
        (.peanuts, ["peanut", "groundnut"]),
        (.soya, ["soya", "soy"]),
        (.milk, ["milk", "dairy", "lactose"]),
        (.treeNuts, ["nut", "almond", "hazelnut", "walnut", "cashew", "pecan", "pistachio"]),
        (.celery, ["celery"]),
        (.mustard, ["mustard"]),
        (.sesame, ["sesame"]),
        (.sulphites, ["sulphite", "sulfite"]),
        (.lupin, ["lupin"]),
        (.molluscs, ["mollusc", "shellfish", "mussel", "squid", "oyster"])
    ]
}

/// A way of eating a profile's food tag names, which rules some foods out.
public enum Diet: String, Sendable, CaseIterable, Hashable {
    case vegetarian, vegan, pescatarian, noPork, noBeef

    public var label: String {
        switch self {
        case .vegetarian: "vegetarian"
        case .vegan: "vegan"
        case .pescatarian: "pescatarian"
        case .noPork: "no pork"
        case .noBeef: "no beef"
        }
    }

    /// The diets a food tag names: "Vegetarian", "doesn't eat pork", "vegan".
    public static func named(by tag: String) -> Set<Diet> {
        let folded = " " + MealText.folded(tag) + " "
        var found = Set<Diet>()
        if folded.contains("vegan") { found.insert(.vegan) }
        if folded.contains("vegetarian") || folded.contains(" veggie ") { found.insert(.vegetarian) }
        if folded.contains("pescatarian") || folded.contains("pescetarian") { found.insert(.pescatarian) }
        let avoids = folded.contains(" no ") || folded.contains("n't") || folded.contains(" not ") || folded.contains(" avoid")
        if avoids, folded.contains("pork") { found.insert(.noPork) }
        if avoids, folded.contains("beef") { found.insert(.noBeef) }
        return found
    }

    private static let pork: Set<String> = ["pork", "bacon", "ham", "gammon", "sausage", "chorizo", "pancetta", "salami",
                                            "prosciutto", "lardon", "chipolata"]
    private static let beef: Set<String> = ["beef", "steak", "mince", "burger", "brisket", "oxtail"]
    private static let meat: Set<String> = pork.union(beef).union(["chicken", "lamb", "turkey", "duck", "meatball", "venison",
                                                                   "gelatine", "lard", "suet", "liver", "kidney"])
    private static let fishWords: Set<Allergen> = [.fish, .crustaceans, .molluscs]

    /// True when a food's name says it doesn't fit. Words such as "veggie" or "vegan" in the name
    /// clear meat words, so veggie sausages pass.
    public func rulesOut(_ name: String) -> Bool {
        let words = Set(MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) })
        let meatFree = !words.isDisjoint(with: ["veggie", "vegetarian", "vegan", "meatless", "quorn", "plant"])
        let allergens = Allergen.found(in: name)
        let hasFish = allergens.contains { Self.fishWords.contains($0.key) && $0.value == .contains }
        let hasMeat = !meatFree && !words.isDisjoint(with: Self.meat)
        switch self {
        case .noPork: return !meatFree && !words.isDisjoint(with: Self.pork)
        case .noBeef: return !meatFree && !words.isDisjoint(with: Self.beef)
        case .pescatarian: return hasMeat
        case .vegetarian: return hasMeat || hasFish
        case .vegan:
            let animal = allergens.contains { [.milk, .eggs].contains($0.key) && $0.value == .contains }
            return hasMeat || hasFish || (animal && !words.contains("vegan")) || words.contains("honey")
        }
    }
}

/// Something about a dish worth a look before it is cooked for someone.
public struct MealWarning: Sendable, Hashable, Identifiable {
    public enum Kind: Int, Sendable, Hashable, Comparable {
        case allergy, notChecked, diet, dislike

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var kind: Kind
    public var person: UUID
    /// "Sam: mince contains milk (dairy allergy)." A full sentence, ready to show.
    public var text: String

    public var id: String { "\(kind.rawValue)|\(person.uuidString)|\(text)" }

    /// True for the kinds that put a mark on the plan: an allergy, or a dish that couldn't be checked for one.
    public var isSerious: Bool { kind == .allergy || kind == .notChecked }
}

/// Checks a dish against the profiles of the people eating it.
public enum MealCheck {
    public static let caution = "A help, not a promise. Names can't say what is in a packet, so read the label."

    /// Said for a dish an allergic person is eating when the check found nothing, so silence is
    /// never taken as an all-clear.
    public static let nothingFound = "Nothing was found in the ingredient names, which isn't the same as safe. This check misses some foods, so read the label."

    /// Whether someone eating one of these has an allergy on their profile.
    public static func allergyMatters(for dishes: [Dish], people: [FamilyProfile]) -> Bool {
        people.contains { person in
            person.allergies.contains { !$0.text.isEmpty } && dishes.contains { $0.eaters.contains(person.id) }
        }
    }

    /// What each eater will have, with their swap applied. Nil when there is no recipe to read.
    static func ingredients(for person: UUID, at dish: Dish, in book: MealBook) -> [Ingredient]? {
        let swap = dish.swap(for: person)
        if let other = swap?.recipeID { return book.recipe(other)?.ingredients }
        // Leftovers are the dish they came from.
        let recipeID = dish.recipeID ?? dish.leftoverOf.flatMap { book.plan.dish($0)?.recipeID }
        guard let recipe = recipeID.flatMap({ book.recipe($0) }) else { return nil }
        guard let swap else { return recipe.ingredients }
        let without = Set(swap.without.map(GroceryBuilder.key(for:)))
        return recipe.ingredients.filter { !without.contains(GroceryBuilder.key(for: $0.name)) } + swap.with
    }

    /// Every warning for a dish, allergies first. People with nothing on their profile get none.
    public static func warnings(for dish: Dish, in book: MealBook, people: [FamilyProfile]) -> [MealWarning] {
        var warnings: [MealWarning] = []
        for person in people where dish.eaters.contains(person.id) {
            let allergies = person.allergies.map(\.text).filter { !$0.isEmpty }
            let diets = Set(person.food.flatMap { Diet.named(by: $0.text) })
            let dislikes = person.dislikes.map(\.text).filter { !$0.isEmpty }
            guard !allergies.isEmpty || !diets.isEmpty || !dislikes.isEmpty else { continue }

            guard let ingredients = ingredients(for: person.id, at: dish, in: book) else {
                if !allergies.isEmpty {
                    let what = dish.title(for: person.id)
                    warnings.append(MealWarning(kind: .notChecked, person: person.id,
                                                text: "\(person.name): \(what) has no recipe, so it isn't checked for \(list(allergies))."))
                }
                continue
            }

            for ingredient in ingredients {
                var found = Allergen.found(in: ingredient.name)
                // A scanned packet standing for this ingredient says more than its name can.
                if let label = book.label(for: ingredient.name) {
                    for allergen in label.traces { found[allergen] = max(found[allergen] ?? .traces, .traces) }
                    for allergen in label.allergens { found[allergen] = .contains }
                }
                let words = Set(GroceryBuilder.key(for: ingredient.name).split(separator: " ").map(String.init))
                for allergy in allergies {
                    let named = Allergen.named(by: allergy)
                    if named.isEmpty {
                        // Not one of the 14, such as kiwi: matched by its own words.
                        let tagWords = GroceryBuilder.key(for: allergy).split(separator: " ").map(String.init)
                            .filter { !["allergy", "allergic", "to", "intolerance", "intolerant", "free", "no"].contains($0) }
                        if !tagWords.isEmpty, tagWords.allSatisfy(words.contains) {
                            warnings.append(MealWarning(kind: .allergy, person: person.id,
                                                        text: "\(person.name): \(ingredient.name) (\(allergy))."))
                        }
                        continue
                    }
                    for allergen in Allergen.allCases where named.contains(allergen) {
                        guard let certainty = found[allergen] else { continue }
                        let verb = certainty == .contains ? "contains" : certainty == .traces ? "may contain" : "often contains"
                        warnings.append(MealWarning(kind: .allergy, person: person.id,
                                                    text: "\(person.name): \(ingredient.name) \(verb) \(allergen.label) (\(allergy))."))
                    }
                }
                for diet in Diet.allCases where diets.contains(diet) && diet.rulesOut(ingredient.name) {
                    warnings.append(MealWarning(kind: .diet, person: person.id,
                                                text: "\(person.name): \(ingredient.name) isn't \(diet.label)."))
                    break
                }
                for dislike in dislikes {
                    let tagWords = GroceryBuilder.key(for: dislike).split(separator: " ").map(String.init)
                    if !tagWords.isEmpty, tagWords.allSatisfy(words.contains) {
                        warnings.append(MealWarning(kind: .dislike, person: person.id,
                                                    text: "\(person.name) doesn't like \(dislike)."))
                    }
                }
            }
        }
        var seen = Set<String>()
        return warnings.filter { seen.insert($0.id).inserted }.sorted { $0.kind < $1.kind }
    }

    /// The ids of dishes on these days with an allergy warning or an unchecked dish, for the mark on the plan.
    public static func seriousDishes(on days: [String], in book: MealBook, people: [FamilyProfile]) -> Set<UUID> {
        guard people.contains(where: { !$0.allergies.isEmpty }) else { return [] }
        let chosen = Set(days)
        var marked = Set<UUID>()
        for meal in book.plan.meals where chosen.contains(meal.day) {
            for dish in meal.dishes where warnings(for: dish, in: book, people: people).contains(where: \.isSerious) {
                marked.insert(dish.id)
            }
        }
        return marked
    }

    private static func list(_ items: [String]) -> String {
        items.count < 2 ? (items.first ?? "") : items.dropLast().joined(separator: ", ") + " or " + (items.last ?? "")
    }
}
