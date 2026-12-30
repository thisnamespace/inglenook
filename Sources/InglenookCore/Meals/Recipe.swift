import Foundation

// Meals and groceries, step 1 (docs/plans/meals.md, roadmap 2.14): the recipe book's model.
// Recipes are the family's own entries, kept in the vault and listed in What Inglenook knows.
// Everything here is plain code, so it works with no brain (rule 12).

/// What an amount is measured in. Kept as short text so new units from a newer build still read.
public struct IngredientUnit: RawRepresentable, Codable, Sendable, Hashable {
    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    public static let gram = IngredientUnit(rawValue: "g")
    public static let kilogram = IngredientUnit(rawValue: "kg")
    public static let millilitre = IngredientUnit(rawValue: "ml")
    public static let litre = IngredientUnit(rawValue: "l")
    public static let teaspoon = IngredientUnit(rawValue: "tsp")
    public static let tablespoon = IngredientUnit(rawValue: "tbsp")
    /// A plain count: "2 onions".
    public static let item = IngredientUnit(rawValue: "")

    /// A counted thing with a name, such as a tin or a clove. Always singular.
    public static func named(_ name: String) -> IngredientUnit {
        IngredientUnit(rawValue: MealText.folded(name))
    }

    /// What kind of amount this is, and how to turn it into the kind's base unit.
    public enum Dimension: Sendable, Hashable {
        /// Weighed. The factor turns an amount into grams.
        case mass(Double)
        /// Poured. The factor turns an amount into millilitres.
        case volume(Double)
        /// Counted, by the name given: "" for plain items, or "tin", "clove" and so on.
        case count(String)
    }

    public var dimension: Dimension {
        switch rawValue {
        case "g": .mass(1)
        case "kg": .mass(1000)
        case "ml": .volume(1)
        case "l": .volume(1000)
        case "tsp": .volume(5)
        case "tbsp": .volume(15)
        default: .count(rawValue)
        }
    }

    /// As a recipe shows it after the amount: "g", "tbsp", "tins". Empty for a plain count.
    public func label(for amount: Double) -> String {
        switch dimension {
        case .mass, .volume: rawValue
        case .count(let name): name.isEmpty ? "" : (amount > 1 ? MealText.plural(name) : name)
        }
    }
}

/// One line of a recipe: "400 g mince", "2 onions, finely chopped", "salt".
public struct Ingredient: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 60
    /// More than anyone cooks with, in any unit. A larger one is a slip, or not a real recipe.
    public static let maxAmount: Double = 100_000
    public static let maxNoteLength = 80

    public var id: UUID
    /// The food itself, with no amount or preparation: "mince", "onion".
    public var name: String
    /// Nil when the recipe gives none, as with "salt and pepper".
    public var amount: Double?
    public var unit: IngredientUnit
    /// Preparation or pack size: "finely chopped", "400 g".
    public var note: String?
    /// Set when a particular brand is wanted, which makes this a name-brand item for shop rules.
    public var brand: String?

    public init(id: UUID = UUID(), name: String, amount: Double? = nil, unit: IngredientUnit = .item,
                note: String? = nil, brand: String? = nil) {
        self.id = id
        self.name = name
        self.amount = amount
        self.unit = unit
        self.note = note
        self.brand = brand
    }

    enum CodingKeys: String, CodingKey { case id, name, amount, unit, note, brand }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try c.decode(String.self, forKey: .name)
        amount = try c.decodeIfPresent(Double.self, forKey: .amount)
        unit = try c.decodeIfPresent(IngredientUnit.self, forKey: .unit) ?? .item
        note = try c.decodeIfPresent(String.self, forKey: .note)
        brand = try c.decodeIfPresent(String.self, forKey: .brand)
    }

    /// As the recipe shows it: "400 g mince", "2 onions, finely chopped", "salt".
    public var line: String {
        var text = ""
        if let amount, amount > 0 {
            text = MealText.amount(amount)
            let label = unit.label(for: amount)
            if !label.isEmpty { text += " " + label }
            text += " "
        }
        let counted = unit == .item && (amount ?? 0) > 1
        text += counted ? MealText.plural(name) : name
        if let note, !note.isEmpty { text += ", " + note }
        return text
    }
}

/// Where a recipe came from, shown beside it and in What Inglenook knows.
public enum RecipeSource: String, Codable, Sendable, CaseIterable, Hashable {
    /// Typed or pasted by someone in the family.
    case you
    /// Read on the device from a page, PDF or photo shared to Inglenook.
    case capture
    /// Proposed by a brain and saved on a tap.
    case brain
    /// Shared by another adult in the family.
    case family
    /// Read on the device from photos of a cookery book's pages, checked and saved on a tap. `sourceNote` says which book.
    case book

    public var label: String {
        switch self {
        case .you: "Added by you"
        case .capture: "From something you shared"
        case .brain: "Suggested by a brain"
        case .family: "Shared by your family"
        case .book: "From a cookery book"
        }
    }
}

public enum RecipeError: Error, Equatable, Sendable {
    case noTitle
    case noIngredients
    case tooManyIngredients
    case tooManySteps

    public var message: String {
        switch self {
        case .noTitle: "Give the recipe a name."
        case .noIngredients: "Add at least one ingredient."
        case .tooManyIngredients: "A recipe can have up to \(Recipe.maxIngredients) ingredients."
        case .tooManySteps: "A recipe can have up to \(Recipe.maxSteps) steps."
        }
    }
}

/// One recipe in the family's book.
public struct Recipe: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 80
    public static let maxIngredients = 60
    public static let maxSteps = 40
    public static let maxStepLength = 600
    public static let maxTags = 12
    public static let maxServes = 40

    public var id: UUID
    public var title: String
    /// How many adult portions the amounts make.
    public var serves: Int
    public var ingredients: [Ingredient]
    public var steps: [String]
    /// Time from start to table, when known.
    public var minutes: Int?
    /// Short labels such as "vegetarian", "quick" or "freezes well".
    public var tags: [String]
    public var source: RecipeSource
    /// The brain or app that proposed it, the page it was shared from, or the cookery book and its page. Nil for one typed by hand.
    public var sourceNote: String?
    public var createdAt: Date

    public init(id: UUID = UUID(), title: String, serves: Int = 4, ingredients: [Ingredient] = [], steps: [String] = [],
                minutes: Int? = nil, tags: [String] = [], source: RecipeSource = .you, sourceNote: String? = nil,
                createdAt: Date = Date()) {
        self.id = id
        self.title = title
        self.serves = serves
        self.ingredients = ingredients
        self.steps = steps
        self.minutes = minutes
        self.tags = tags
        self.source = source
        self.sourceNote = sourceNote
        self.createdAt = createdAt
    }

    enum CodingKeys: String, CodingKey { case id, title, serves, ingredients, steps, minutes, tags, source, sourceNote, createdAt }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        title = try c.decode(String.self, forKey: .title)
        serves = try c.decodeIfPresent(Int.self, forKey: .serves) ?? 4
        ingredients = try c.decodeIfPresent([Ingredient].self, forKey: .ingredients) ?? []
        steps = try c.decodeIfPresent([String].self, forKey: .steps) ?? []
        minutes = try c.decodeIfPresent(Int.self, forKey: .minutes)
        tags = try c.decodeIfPresent([String].self, forKey: .tags) ?? []
        // A source from a newer build reads as the family's own.
        source = (try? c.decodeIfPresent(RecipeSource.self, forKey: .source)) ?? .you
        sourceNote = try c.decodeIfPresent(String.self, forKey: .sourceNote)
        createdAt = try c.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date(timeIntervalSince1970: 0)
    }

    /// The recipe as it is saved: text on one line and cut to length, empty lines dropped, serves
    /// kept within range. Throws when there is nothing to cook from. Whatever wrote the recipe, a
    /// person or a brain, it passes through here first.
    public func cleaned() throws -> Recipe {
        var copy = self
        copy.title = String(MealText.oneLine(title).prefix(Self.maxTitleLength))
        guard !copy.title.isEmpty else { throw RecipeError.noTitle }
        copy.serves = min(max(serves, 1), Self.maxServes)
        copy.ingredients = ingredients.compactMap { ingredient in
            var item = ingredient
            item.name = String(MealText.oneLine(ingredient.name).prefix(Ingredient.maxNameLength))
            guard !item.name.isEmpty else { return nil }
            if let amount = ingredient.amount, !(amount > 0 && amount <= Ingredient.maxAmount) { item.amount = nil }
            item.note = MealText.optional(ingredient.note, max: Ingredient.maxNoteLength)
            item.brand = MealText.optional(ingredient.brand, max: Ingredient.maxNameLength)
            return item
        }
        guard !copy.ingredients.isEmpty else { throw RecipeError.noIngredients }
        guard copy.ingredients.count <= Self.maxIngredients else { throw RecipeError.tooManyIngredients }
        copy.steps = steps.map { String(MealText.oneLine($0).prefix(Self.maxStepLength)) }.filter { !$0.isEmpty }
        guard copy.steps.count <= Self.maxSteps else { throw RecipeError.tooManySteps }
        if let minutes, !(1...1440).contains(minutes) { copy.minutes = nil }
        var seen = Set<String>()
        copy.tags = tags.map { String(MealText.oneLine($0).prefix(ProfileTag.maxLength)) }
            .filter { !$0.isEmpty && seen.insert(MealText.folded($0)).inserted }
        copy.tags = Array(copy.tags.prefix(Self.maxTags))
        copy.sourceNote = MealText.optional(sourceNote, max: 120)
        return copy
    }
}

/// Text helpers shared by recipes, the plan and the grocery list.
enum MealText {
    static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
            .split(separator: " ", omittingEmptySubsequences: true).joined(separator: " ")
    }

    static func folded(_ text: String) -> String {
        oneLine(text).folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
    }

    static func optional(_ text: String?, max: Int) -> String? {
        guard let text else { return nil }
        let clean = String(oneLine(text).prefix(max))
        return clean.isEmpty ? nil : clean
    }

    /// "2", "1.5", "0.25": up to two decimal places, with no trailing zeros.
    static func amount(_ value: Double) -> String {
        // Kept within reach of an `Int`: one that isn't stops the app each time it is shown, and it may be
        // in a vault saved before amounts had a limit.
        let hundredths = Int((min(max(value.isFinite ? value : 0, 0), 1_000_000_000) * 100).rounded())
        let whole = hundredths / 100
        let fraction = hundredths % 100
        if fraction == 0 { return String(whole) }
        let digits = fraction % 10 == 0 ? String(fraction / 10) : (fraction < 10 ? "0\(fraction)" : String(fraction))
        return "\(whole).\(digits)"
    }

    private static let irregularPlurals = ["loaf": "loaves", "leaf": "leaves", "knob": "knobs", "half": "halves"]
    private static let uncountable: Set<String> = ["garlic", "rice", "pasta", "spinach", "broccoli", "celery", "bread",
                                                   "milk", "butter", "cheese", "mince", "salt", "pepper", "water"]

    /// A simple English plural for a food or a unit name: "onion" to "onions", "tomato" to "tomatoes".
    static func plural(_ word: String) -> String {
        let lower = word.lowercased()
        guard let last = lower.split(separator: " ").last.map(String.init) else { return word }
        if uncountable.contains(last) || last.hasSuffix("s") && !last.hasSuffix("ss") { return word }
        let stem = String(word.dropLast(last.count))
        if let irregular = irregularPlurals[last] { return stem + irregular }
        if last.hasSuffix("ch") || last.hasSuffix("sh") || last.hasSuffix("ss") || last.hasSuffix("x") { return word + "es" }
        if last.hasSuffix("o"), ["tomato", "potato", "mango"].contains(last) { return word + "es" }
        if last.hasSuffix("y"), let before = last.dropLast().last, !"aeiou".contains(before) {
            return String(word.dropLast()) + "ies"
        }
        return word + "s"
    }

    private static let irregularSingulars = ["loaves": "loaf", "leaves": "leaf", "halves": "half", "tomatoes": "tomato",
                                             "potatoes": "potato", "mangoes": "mango"]
    /// Words that end in "s" but are already singular, or have no singular worth making.
    private static let keepsItsS: Set<String> = ["couscous", "hummus", "houmous", "asparagus", "molasses", "swiss",
                                                 "oats", "greens"]

    /// The singular of a food or unit name, for telling "onions" and "onion" apart from nothing.
    static func singular(_ word: String) -> String {
        guard let last = word.split(separator: " ").last.map(String.init) else { return word }
        let stem = String(word.dropLast(last.count))
        if let irregular = irregularSingulars[last] { return stem + irregular }
        if keepsItsS.contains(last) || last.count < 4 || !last.hasSuffix("s") || last.hasSuffix("ss") { return word }
        if last.hasSuffix("ies") { return stem + String(last.dropLast(3)) + "y" }
        if last.hasSuffix("ches") || last.hasSuffix("shes") || last.hasSuffix("xes") || last.hasSuffix("sses") {
            return stem + String(last.dropLast(2))
        }
        return stem + String(last.dropLast())
    }
}
