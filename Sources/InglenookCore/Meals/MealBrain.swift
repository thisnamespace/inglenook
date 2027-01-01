import Foundation

// Meals and groceries, step 10 (docs/plans/meals.md, section 11): the brain and meals. A source of
// its own, Meals, off until switched on (rule 3). With it on, the brain is shown the coming meals
// and the recipe book, and may propose a dish for the plan or a recipe to save. Every proposal
// passes `ActionValidator` and is checked here before it is shown (rule 4). Tracking, the
// shopping list, shops and prices are never shown to a brain.

/// What the brain is shown about meals.
public enum MealBrief {
    public static let daysAhead = 14
    public static let maxRecipes = 60

    /// One item for each dish over the coming days, then one for each recipe.
    /// - Nothing: no items.
    /// - Titles only (`.summary`): the day, the slot, the dish and who it is for by label, such as
    ///   "Child B", and each recipe's name. No names and no ingredients.
    /// - Everything (`.full`): each recipe's ingredients too, in the item's detail, which
    ///   `ContextGate` drops at Titles only.
    public static func items(_ book: MealBook, profiles: ProfileBook, level: CloudVisibility, now: Date, calendar: Calendar) -> [ContextItem] {
        guard level > .none else { return [] }
        // A cookery book's words are its writer's, so what a brain proposes after them waits for a tap (rule 4).
        let fromBooks = Set(book.recipes.filter { $0.source == .book }.map(\.id))
        var items: [ContextItem] = []
        var number = 0
        for offset in 0..<daysAhead {
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let day = MealDay.stamp(date, calendar: calendar)
            for meal in book.plan.meals(on: day) {
                for dish in meal.dishes {
                    number += 1
                    items.append(item(for: dish, at: meal.slot, on: day, id: "M\(number)", profiles: profiles, fromBooks: fromBooks))
                }
            }
        }
        for (index, recipe) in book.recipesByTitle.prefix(maxRecipes).enumerated() {
            items.append(item(for: recipe, id: "R\(index + 1)", level: level))
        }
        return items
    }

    /// One dish on the plan, by its day, its meal and who it is for, as a label.
    /// - Parameter fromBooks: the recipes read from a cookery book, whose words are its writer's.
    static func item(for dish: Dish, at slot: MealSlot, on day: String, id: String, profiles: ProfileBook, fromBooks: Set<Recipe.ID>) -> ContextItem {
        let labels = profiles.labels
        let everyone = Set(profiles.people.map(\.id))
        // Labels, never names: the profiles item says which label is whom, if the brain may know.
        let eaters = dish.eaters.compactMap { labels.label(for: $0) }
        let whom = eaters.isEmpty ? "" : Set(dish.eaters) == everyone && everyone.count > 1
            ? ", for everyone" : ", for " + eaters.joined(separator: ", ")
        var title = "\(slot.label): \(MealText.oneLine(dish.title))\(whom)"
        for swap in dish.swaps {
            let who = swap.eaters.compactMap { labels.label(for: $0) }.joined(separator: ", ")
            if !who.isEmpty { title += ". \(who) has \(MealText.oneLine(swap.title)) instead" }
        }
        return ContextItem(id: id, source: .meals, title: title, when: day, fromOthers: dish.recipeID.map { fromBooks.contains($0) } ?? false)
    }

    /// One recipe: its name, and its ingredients in the detail, which `ContextGate` drops at Titles only.
    static func item(for recipe: Recipe, id: String, level: CloudVisibility) -> ContextItem {
        var parts = ["Recipe: \(MealText.oneLine(recipe.title))", "serves \(recipe.serves)"]
        if let minutes = recipe.minutes { parts.append("\(minutes) minutes") }
        if !recipe.tags.isEmpty { parts.append(recipe.tags.joined(separator: ", ")) }
        let ingredients = recipe.ingredients.map(\.line).joined(separator: "; ")
        return ContextItem(id: id, source: .meals, title: parts.joined(separator: ", "),
                           detail: level == .full && !ingredients.isEmpty ? "Ingredients: \(ingredients)" : nil,
                           fromOthers: recipe.source == .book)
    }
}

/// A brain's proposal about meals, read and checked by plain code before the family sees it.
public enum MealProposal {
    public static let planTool = "meals.plan"
    public static let recipeTool = "meals.saveRecipe"
    /// Adds to Inglenook's own shopping list. It only adds: taking something off is the family's own tap.
    public static let shopTool = "meals.shop"
    /// The most things one proposal may add to the shopping list.
    public static let maxShoppingItems = 20
    /// A brain may plan this far ahead, and no further back than yesterday.
    public static let maxDaysAhead = 60

    public enum Problem: Error, Equatable, Sendable {
        case badDay, badSlot, noTitle, noPerson(String), noIngredients, book(String), noShopping

        /// What went wrong, to follow "The brain": "named a day Inglenook can't plan".
        public var reason: String {
            switch self {
            case .badDay: "named a day Inglenook can't plan"
            case .badSlot: "named a meal that isn't breakfast, lunch, dinner or a snack"
            case .noTitle: "left out what the dish is"
            case .noPerson(let who): "named someone without a profile: \(ProposalSentence.clean(who))"
            case .noIngredients: "sent a recipe with no ingredients Inglenook could read"
            case .book(let why): "sent a recipe that can't be saved. \(why)"
            case .noShopping: "left out what to add to the shopping list"
            }
        }
    }

    /// Reads a `meals.shop` proposal: the things to add, one or several separated by commas or
    /// lines, each cut to a line of the list. At most `maxShoppingItems`; repeats are left out.
    public static func shopping(from arguments: [String: String]) throws -> [String] {
        var seen = Set<String>()
        let names = (arguments["text"] ?? "")
            .split(whereSeparator: { $0 == "," || $0 == ";" || $0.isNewline })
            .map { String(MealText.oneLine(String($0)).prefix(GroceryItem.maxNameLength)) }
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty && seen.insert(GroceryBuilder.key(for: $0)).inserted }
        guard !names.isEmpty else { throw Problem.noShopping }
        return Array(names.prefix(maxShoppingItems))
    }

    /// The card for a `meals.shop` proposal: "Add to the shopping list: milk, eggs and bread".
    public static func shoppingSentence(_ names: [String]) -> String {
        "Add to the shopping list: " + Recipients.list(names.map(ProposalSentence.clean))
    }

    /// A dish to put on the plan.
    public struct Plan: Sendable, Hashable {
        public var day: String
        public var slot: MealSlot
        public var dish: Dish
    }

    /// Reads a `meals.plan` proposal. The dish is cooked from one of the family's recipes when its
    /// title matches one; otherwise it is a note that buys nothing. With no person named it is
    /// for everyone.
    public static func plan(from arguments: [String: String], book: MealBook, profiles: ProfileBook, now: Date,
                            calendar: Calendar) throws -> Plan {
        let day = (arguments["day"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(10)
        guard let date = MealDay.date(String(day), calendar: calendar),
              let earliest = calendar.date(byAdding: .day, value: -1, to: calendar.startOfDay(for: now)),
              let latest = calendar.date(byAdding: .day, value: maxDaysAhead, to: now),
              date >= earliest, date <= latest else { throw Problem.badDay }
        let named = MealText.folded(arguments["slot"] ?? "")
        guard let slot = MealSlot.allCases.first(where: { $0.rawValue == named || MealText.folded($0.label) == named }) else {
            throw Problem.badSlot
        }
        let title = String(MealText.oneLine(arguments["title"] ?? "").prefix(Dish.maxTitleLength))
        guard !title.isEmpty else { throw Problem.noTitle }

        var eaters: [UUID] = []
        let people = (arguments["person"] ?? "").replacingOccurrences(of: " and ", with: ",")
            .split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        if people.isEmpty || people.contains(where: { ["everyone", "all", "family", "the family"].contains(MealText.folded($0)) }) {
            eaters = profiles.people.map(\.id)
        } else {
            for person in people {
                guard let profile = profiles.resolve(person) else { throw Problem.noPerson(person) }
                if !eaters.contains(profile.id) { eaters.append(profile.id) }
            }
        }
        let recipe = book.recipes.first { MealText.folded($0.title) == MealText.folded(title) }
        return Plan(day: String(day), slot: slot,
                    dish: Dish(recipeID: recipe?.id, title: recipe?.title ?? title, eaters: eaters))
    }

    /// Reads a `meals.saveRecipe` proposal into a recipe marked as the brain's.
    public static func recipe(from arguments: [String: String], by brain: String?) throws -> Recipe {
        let title = MealText.oneLine(arguments["title"] ?? "")
        guard !title.isEmpty else { throw Problem.noTitle }
        let ingredients = IngredientParser.ingredients(from: arguments["text"] ?? "")
        guard !ingredients.isEmpty else { throw Problem.noIngredients }
        let steps = (arguments["body"] ?? "").split(whereSeparator: \.isNewline).map { MealText.oneLine(String($0)) }.filter { !$0.isEmpty }
        let serves = Int((arguments["serves"] ?? "").trimmingCharacters(in: .whitespaces)).flatMap { (1...50).contains($0) ? $0 : nil } ?? 4
        let recipe = Recipe(title: title, serves: serves, ingredients: ingredients, steps: steps, source: .brain,
                            sourceNote: brain.map { "Suggested by \($0)" })
        do {
            return try recipe.cleaned()
        } catch let error as RecipeError {
            throw Problem.book(error.message)
        }
    }

    /// The card's sentence for a dish: "Plan dinner on Monday 4 January: Cottage pie, for Alex and Sam".
    public static func sentence(for plan: Plan, profiles: ProfileBook, calendar: Calendar) -> String {
        let when = MealDay.date(plan.day, calendar: calendar).map { date -> String in
            let formatter = DateFormatter()
            formatter.calendar = calendar
            formatter.timeZone = calendar.timeZone
            formatter.locale = Locale(identifier: "en_GB")
            formatter.dateFormat = "EEEE d MMMM"
            return formatter.string(from: date)
        } ?? plan.day
        let names = plan.dish.eaters.compactMap { id in profiles.people.first { $0.id == id }?.name }
        let everyone = names.count > 1 && names.count == profiles.people.count
        let whom = names.isEmpty ? "" : everyone ? ", for everyone"
            : ", for " + (names.count == 1 ? names[0] : names.dropLast().joined(separator: ", ") + " and " + (names.last ?? ""))
        let note = plan.dish.recipeID == nil ? " (a note, with no recipe)" : ""
        return "Plan \(plan.slot.label.lowercased()) on \(when): \(ProposalSentence.clean(plan.dish.title))\(whom)\(note)"
    }
}

/// "Ask for meal ideas" on the week of meals: a question put through Ask in the user's name, to the
/// brain chosen for Meal ideas. Each dish it proposes is a `meals.plan` action that waits for a tap.
public enum MealIdeas {
    /// The question for a week shown as `MealDay` stamps, such as "2027-01-04". Nil for no days.
    /// - Parameter evenings: how much room each evening has, one word a day and nothing about why.
    public static func prompt(days: [String], evenings: [String: EveningRoom] = [:]) -> String? {
        guard let first = days.first, let last = days.last else { return nil }
        let words = days.compactMap { day in evenings[day].map { "\(day) \($0.label.lowercased())" } }
        let room = words.isEmpty ? "" : " How the evenings look: " + words.joined(separator: ", ") + ". "
            + "On a busy one choose something on the table in 25 minutes or less, or leftovers; a slower dish suits a free one. "
            + "Where a dinner makes enough, propose its leftovers as the next day's lunch too, if that lunch is empty."
        return "Suggest a dinner for each day from \(first) to \(last) that has none planned, "
            + "using recipes from the book where they fit and varying them through the week. "
            + "Propose each as a \(MealProposal.planTool) action for me to confirm, and say in one short line why it suits us." + room
    }
}

/// What Ask says once a brain's things are on the shopping list.
public enum ShoppingWords {
    /// "Added 3 things to the shopping list. Milk was on it already."
    public static func done(added: Int, already: [String]) -> String {
        var words = added == 0 ? "Nothing new for the shopping list."
            : "Added \(added == 1 ? "1 thing" : "\(added) things") to the shopping list."
        if !already.isEmpty {
            let names = Recipients.list(already.map(ProposalSentence.clean))
            words += " \(names) \(already.count == 1 ? "was" : "were") on it already."
        }
        return words
    }
}
