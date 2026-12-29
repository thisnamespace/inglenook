import Foundation

// Food photos: the foods on a plate, how much of each, and what that may come to. For the adult whose
// device it is and nobody else: there is no way in here for a child. A photo can't say what is in food,
// only roughly what it is, so the answer is always a range said to be an estimate. The tests hold the
// words to that, and to being kind.

/// One food on the plate: what it is, and about how many grams. A model may start it off; the person
/// puts it right. Deliberately not `Codable`: a figure here can't be written into the vault (rule 6).
public struct PlateFood: Sendable, Hashable, Identifiable {
    public static let maxNameLength = 40
    public static let maxFoods = 15
    public static let gramsRange = 1...1_500
    /// No food has more than this in 100 g: it is what pure fat has.
    static let mostPer100g = 900.0

    public let id: UUID
    /// As it stands in the field, so what is being typed isn't tidied under the person's fingers.
    public private(set) var name: String
    /// Nil until someone says how much.
    public private(set) var grams: Int?
    /// Claude's figure for 100 g, and the name it was given for: it goes with that name and no other.
    private var given: Double?
    private var givenFor = ""

    /// A row to type in.
    public init(id: UUID = UUID()) {
        self.id = id
        name = ""
    }

    /// What a model named. Nil when the name isn't one: those words came from a picture, which can hold
    /// anything, so only something short that reads as a food's name is taken, and it is only ever shown.
    /// - Parameter kcal: for the whole of `grams`.
    public init?(named words: String, grams: Double?, kcal: Double? = nil) {
        guard let name = Self.name(from: words) else { return nil }
        id = UUID()
        self.name = name
        if let grams, grams.isFinite, Double(Self.gramsRange.lowerBound)...Double(Self.gramsRange.upperBound) ~= grams {
            self.grams = Int(grams.rounded())
            if let kcal, kcal.isFinite, kcal >= 0, kcal / grams * 100 <= Self.mostPer100g {
                given = kcal / grams * 100
                givenFor = MealText.folded(name)
            }
        }
    }

    public var tidyName: String { MealText.oneLine(name) }
    public var isBlank: Bool { tidyName.isEmpty }

    public mutating func rename(_ text: String) {
        name = String(text.filter { !$0.isNewline }.prefix(Self.maxNameLength))
    }

    public mutating func setGrams(_ grams: Int?) {
        self.grams = grams.flatMap { $0 < Self.gramsRange.lowerBound ? nil : min($0, Self.gramsRange.upperBound) }
    }

    /// Kilocalories in 100 g: what Claude gave for this very food, or else the UK food tables, or nil. A
    /// gap is said to be one, never filled with a guess.
    func per100g(_ tables: FoodTables) -> Double? {
        if let given, MealText.folded(name) == givenFor { return given }
        return PlateTables.kcal(for: name, tables: tables)
    }

    /// Words a model sent, as a food's name, or nil. Letters, digits and what a menu uses between them.
    static func name(from words: String) -> String? {
        let line = MealText.oneLine(words)
        let lower = line.lowercased()
        guard !["://", "www.", "@", "http"].contains(where: lower.contains) else { return nil }
        let kept = line.filter { $0.isLetter || $0.isNumber || " ,'\u{2019}-&()%.".contains($0) }
        let name = MealText.oneLine(kept)
        // Longer than a name can be isn't cut down to one: it was something else.
        guard name.count <= maxNameLength, name.split(separator: " ").count <= 6, name.contains(where: \.isLetter) else { return nil }
        return name
    }
}

/// The food tables, asked about food on a plate. They are mostly about food as it is bought, and rice
/// as bought has nearly three times what cooked rice has, so what is eaten cooked is looked up cooked.
enum PlateTables {
    /// How food on a plate is usually named, to its line in the tables.
    static let cooked: [String: String] = [
        "rice": "Rice, white, long grain, boiled in unsalted water",
        "white rice": "Rice, white, long grain, boiled in unsalted water",
        "basmati rice": "Rice, white, basmati, boiled in unsalted water",
        "brown rice": "Rice, brown, wholegrain, boiled in unsalted water",
        "fried rice": "Rice, egg fried, takeaway", "egg fried rice": "Rice, egg fried, takeaway",
        "pilau rice": "Rice, pilau, plain, homemade",
        "pasta": "Pasta, white, dried, boiled in unsalted water",
        "penne": "Pasta, white, dried, boiled in unsalted water",
        "fusilli": "Pasta, white, twists, fusilli, dried, boiled in unsalted water",
        "macaroni": "Pasta, white, dried, boiled in unsalted water",
        "spaghetti": "Pasta, white, spaghetti, dried, boiled in unsalted water",
        "noodle": "Noodles, egg, medium, dried, boiled in unsalted water",
        "egg noodle": "Noodles, egg, medium, dried, boiled in unsalted water",
        "rice noodle": "Noodles, rice, fine, dried, boiled in unsalted water",
        "couscous": "Couscous, plain, cooked", "porridge": "Porridge, made with milk and water",
        "potato": "Potatoes, old, boiled in unsalted water, flesh only",
        "boiled potato": "Potatoes, old, boiled in unsalted water, flesh only",
        "new potato": "Potatoes, new and salad, boiled in unsalted water, flesh and skin",
        "mash": "Potatoes, old, mashed with butter", "mashed potato": "Potatoes, old, mashed with butter",
        "roast potato": "Potatoes, old, roasted in sunflower oil, flesh only",
        "baked potato": "Potatoes, old, baked, flesh and skin", "jacket potato": "Potatoes, old, baked, flesh and skin",
        "chip": "Potato chips, homemade, fried in sunflower oil", "fry": "Potato chips, fine cut, from fast food outlets",
        "french fry": "Potato chips, fine cut, from fast food outlets", "potato wedge": "Potato wedges, retail, cooked",
        "chicken": "Chicken, meat, average, roasted", "roast chicken": "Chicken, meat, average, roasted",
        "chicken breast": "Chicken, breast, grilled without skin, meat only",
        "grilled chicken": "Chicken, breast, grilled without skin, meat only",
        "turkey": "Turkey, meat, average, roasted", "salmon": "Salmon, farmed, flesh only, baked", "cod": "Cod, flesh only, baked",
        "battered fish": "Cod, in batter, fried, takeaway", "prawn": "Prawns, standard, purchased cooked",
        "sausage": "Sausages, pork, chilled, grilled", "bacon": "Bacon rashers, back, grilled",
        "steak": "Beef, rump steak, grilled, lean only", "beef": "Beef, sirloin joint, roasted, lean",
        "roast beef": "Beef, sirloin joint, roasted, lean", "burger": "Burger, hamburger, takeaway",
        "cheeseburger": "Burger, cheeseburger, takeaway",
        "curry": "Curry, chicken, average, takeaway", "chicken curry": "Curry, chicken, average, takeaway",
        "chilli": "Chilli con carne, homemade", "chilli con carne": "Chilli con carne, homemade",
        "bolognese": "Bolognese sauce (with meat), homemade", "bolognese sauce": "Bolognese sauce (with meat), homemade",
        "spaghetti bolognese": "Spaghetti bolognese, homemade", "lasagne": "Lasagne, homemade",
        "cottage pie": "Pie, Cottage, homemade", "shepherd's pie": "Shepherd's pie, homemade",
        "pizza": "Pizza, cheese and tomato, retail", "omelette": "Omelette, plain, homemade",
        "egg": "Eggs, chicken, whole, boiled", "boiled egg": "Eggs, chicken, whole, boiled",
        "fried egg": "Eggs, chicken, whole, fried in sunflower oil", "poached egg": "Eggs, chicken, whole, poached",
        "scrambled egg": "Eggs, chicken, scrambled, with semi-skimmed milk",
        "bean": "Baked beans, canned in tomato sauce", "baked bean": "Baked beans, canned in tomato sauce",
        "green bean": "Beans, green, boiled in unsalted water", "lentil": "Lentils, red, split, dried, boiled in unsalted water",
        "chickpea": "Beans, chick peas, canned, re-heated, drained", "kidney bean": "Beans, red kidney, canned in water, re-heated, drained",
        "pea": "Peas, frozen, boiled in unsalted water", "carrot": "Carrots, old, boiled in unsalted water",
        "broccoli": "Broccoli, green, boiled in unsalted water", "cauliflower": "Cauliflower, boiled in unsalted water",
        "cabbage": "Cabbage, average, boiled in unsalted water", "sweetcorn": "Sweetcorn kernels, canned in water, drained",
        "salad": "Salad, green", "green salad": "Salad, green", "mushroom": "Mushrooms, white, fried in rapeseed oil",
        "toast": "Bread, white, toasted", "naan": "Bread, naan, retail", "hummus": "Houmous", "houmous": "Houmous",
        "avocado": "Avocado, Hass, flesh only", "croissant": "Croissants", "gravy": "Gravy instant granules, made up with water",
        "quiche": "Quiche, Lorraine, shortcrust pastry, retail", "ice cream": "Ice cream, dairy, vanilla, soft scoop",
        "tuna": "Tuna, canned in brine, drained", "falafel": "Falafel, fried in rapeseed oil, homemade"
    ]

    /// The same, by the words of each name as the tables' matching reads them.
    private static let byWords = Dictionary(cooked.map { (FoodTables.tokens($0.key).joined(separator: " "), $0.value) },
                                            uniquingKeysWith: { first, _ in first })

    /// Kilocalories in 100 g, or nil when the tables have nothing that is plainly this food.
    static func kcal(for name: String, tables: FoodTables) -> Double? {
        let words = FoodTables.tokens(name)
        guard !words.isEmpty else { return nil }
        if let line = byWords[words.joined(separator: " ")] { return tables.foods.first { $0.name == line }?.per100g.kcal }
        guard let food = tables.food(for: name) else { return nil }
        // The tables' own matching falls back to a name's last word, which suits an ingredient: a red onion
        // is an onion. On a plate it would take a Caesar salad for lettuce, so every word has to be there.
        guard Set(words).isSubset(of: FoodTables.tokens(food.name)) else { return nil }
        // Dry grain, pasta and pulses aren't what is on a plate, and cooked they hold far less.
        let uncooked = !Set(FoodTables.tokens(food.name)).isDisjoint(with: ["raw", "dried"])
        return uncooked && food.per100g.kcal >= 250 ? nil : food.per100g.kcal
    }
}

/// What a plate may come to: always a range, never one figure.
public struct PlateEstimate: Sendable, Hashable {
    /// How far a guess from a photo can be out, either way. One study found models about 36% out on
    /// average (docs/plans/health.md), so the range is no narrower than that.
    static let spread = 0.36

    public let low: Int
    public let high: Int
    /// The foods with no figure or no amount, left out and said to be.
    public let uncounted: [String]

    /// Nil when no food could be counted.
    public init?(_ foods: [PlateFood], tables: FoodTables = .shared) {
        var total = 0.0
        var counted = false
        var left: [String] = []
        for food in foods where !food.isBlank {
            if let grams = food.grams, let per = food.per100g(tables) {
                total += per * Double(grams) / 100
                counted = true
            } else {
                left.append(food.tidyName)
            }
        }
        guard counted, total.isFinite, total >= 5 else { return nil }
        low = Self.toTen(total * (1 - Self.spread), .down)
        high = Self.toTen(total * (1 + Self.spread), .up)
        uncounted = left
    }

    private static func toTen(_ value: Double, _ rule: FloatingPointRoundingRule) -> Int { Int((value / 10).rounded(rule)) * 10 }

    /// Where the figure to confirm starts, for the person to change. Only ever shown in the field they confirm.
    public var middle: Int { Self.toTen(Double(low + high) / 2, .toNearestOrAwayFromZero) }

    public var words: String { "Somewhere from \(TrackPick.calories.text(Double(low))) to \(TrackPick.calories.text(Double(high))). An estimate." }

    public var uncountedWords: String? {
        uncounted.isEmpty ? nil : "Not counted, for want of a figure or an amount: \(uncounted.joined(separator: ", "))."
    }

    public static let about = "A photo can't show what is in a dish or under it, so this can be a long way out. A guide, not advice."
}

/// Words that suggest someone is having a hard time with eating. Plain code on the device, as
/// `DistressCheck` is, and as careful: only phrases that are hard to read any other way. When one is there
/// the figures go and the calm card shows (`DistressCard`), and nothing is kept or sent.
public enum FoodPhotoCare {
    static let phrases: [String] = [
        "make myself sick", "making myself sick", "made myself sick", "make myself throw up", "making myself throw up", "made myself throw up",
        "starve myself", "starving myself", "purging", "binged and purged", "binge and purge", "bingeing and purging",
        "dont deserve to eat", "do not deserve to eat", "not allowed to eat", "scared to eat", "afraid to eat",
        "havent eaten for days", "have not eaten for days", "not eaten in days", "stopped eating", "eating disorder"
    ]

    public static func needsCare(_ text: String) -> Bool {
        if DistressCheck.spots(text) { return true }
        let words = " " + DistressCheck.normalise(text) + " "
        return phrases.contains { words.contains(" \($0) ") }
    }
}

/// A meal being put together from a photo, or typed: its foods, whether the person has said they are right,
/// and the one figure they agree to. In memory only.
public struct PhotoMealDraft: Sendable, Equatable {
    /// More than one meal can be, so a slip of the finger isn't saved.
    public static let figureRange = 1...5_000

    public private(set) var foods: [PlateFood] = []
    /// The person has looked at the foods and the amounts and said they are right. Any change takes it back.
    public private(set) var foodsConfirmed = false
    /// The figure as typed. It starts in the middle of the range once the foods are confirmed.
    public private(set) var figureText = ""
    /// Something typed suggested a hard time with eating: no figure is shown, kept or sent for this meal.
    public private(set) var needsCare = false

    public init() {}

    private mutating func changed() {
        foodsConfirmed = false
        figureText = ""
        if foods.contains(where: { FoodPhotoCare.needsCare($0.name) }) { needsCare = true }
    }

    /// What a model named takes the place of what was there.
    public mutating func setFoods(_ next: [PlateFood]) {
        foods = Array(next.prefix(PlateFood.maxFoods))
        changed()
    }

    public mutating func addFood() {
        guard foods.count < PlateFood.maxFoods else { return }
        foods.append(PlateFood())
        changed()
    }

    public mutating func remove(_ id: PlateFood.ID) {
        foods.removeAll { $0.id == id }
        changed()
    }

    public mutating func rename(_ id: PlateFood.ID, to text: String) {
        guard let index = foods.firstIndex(where: { $0.id == id }), foods[index].name != text else { return }
        foods[index].rename(text)
        changed()
    }

    public mutating func setGrams(_ grams: Int?, of id: PlateFood.ID) {
        guard let index = foods.firstIndex(where: { $0.id == id }), foods[index].grams != grams else { return }
        foods[index].setGrams(grams)
        changed()
    }

    public var named: [PlateFood] { foods.filter { !$0.isBlank } }

    /// At least one food, and an amount for each.
    public var canConfirmFoods: Bool { !needsCare && !named.isEmpty && named.allSatisfy { $0.grams != nil } }

    public mutating func confirmFoods(tables: FoodTables = .shared) {
        guard canConfirmFoods else { return }
        foods = named
        foodsConfirmed = true
        figureText = estimate(tables: tables).map { String($0.middle) } ?? ""
    }

    public mutating func setFigure(_ text: String) {
        figureText = String(text.filter { $0.isASCII && $0.isNumber }.prefix(4))
    }

    /// Nil while the figures are hidden, whatever the foods.
    public func estimate(tables: FoodTables = .shared) -> PlateEstimate? {
        needsCare ? nil : PlateEstimate(foods, tables: tables)
    }

    /// The one figure, and only once the foods and amounts are confirmed.
    public var figure: Int? {
        guard foodsConfirmed, !needsCare, let figure = Int(figureText), Self.figureRange.contains(figure) else { return nil }
        return figure
    }

    /// "Rice, chicken curry", for the list of meals logged and for the entry in Health.
    public var title: String {
        String(named.map(\.tidyName).joined(separator: ", ").prefix(PhotoMeal.maxTitleLength))
    }
}
