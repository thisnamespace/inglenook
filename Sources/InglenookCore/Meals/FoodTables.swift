import Foundation

// Meals and groceries, step 8 (docs/plans/meals.md, section 6): what is in the food. The UK food
// tables (CoFID, Open Government Licence v3.0) are built in, so every figure is worked out on the
// device and nothing is looked up. Plain code matches an ingredient's name to a food in the tables.
// A guide, not advice: the match is by name, and a recipe's own cooking changes what is in it.

/// What 100 g of a food, or a portion of a dish, holds.
public struct Nutrition: Sendable, Hashable {
    public var kcal = 0.0
    public var protein = 0.0
    public var fat = 0.0
    public var carbohydrate = 0.0
    public var sugars = 0.0
    public var fibre = 0.0
    public var saturates = 0.0
    /// Grams of salt, from sodium.
    public var salt = 0.0
    /// Grams of n-3 fat.
    public var omega3 = 0.0
    public var calcium = 0.0
    public var iron = 0.0
    public var iodine = 0.0
    public var vitaminA = 0.0
    public var vitaminD = 0.0
    public var vitaminB12 = 0.0
    public var folate = 0.0
    public var vitaminC = 0.0

    public init() {}

    public mutating func add(_ other: Nutrition, times factor: Double = 1) {
        guard factor.isFinite, factor > 0 else { return }
        kcal += other.kcal * factor
        protein += other.protein * factor
        fat += other.fat * factor
        carbohydrate += other.carbohydrate * factor
        sugars += other.sugars * factor
        fibre += other.fibre * factor
        saturates += other.saturates * factor
        salt += other.salt * factor
        omega3 += other.omega3 * factor
        calcium += other.calcium * factor
        iron += other.iron * factor
        iodine += other.iodine * factor
        vitaminA += other.vitaminA * factor
        vitaminD += other.vitaminD * factor
        vitaminB12 += other.vitaminB12 * factor
        folate += other.folate * factor
        vitaminC += other.vitaminC * factor
    }

    public func times(_ factor: Double) -> Nutrition {
        var scaled = Nutrition()
        scaled.add(self, times: factor)
        return scaled
    }
}

/// The Eatwell Guide's groups, for Variety.
public enum FoodGroup: String, Codable, Sendable, CaseIterable, Hashable {
    case fruitAndVeg, starchy, protein, dairy, oils, treats

    public var label: String {
        switch self {
        case .fruitAndVeg: "Fruit and vegetables"
        case .starchy: "Potatoes, bread, rice and pasta"
        case .protein: "Beans, fish, eggs and meat"
        case .dairy: "Dairy and alternatives"
        case .oils: "Oils and spreads"
        case .treats: "Foods high in fat, salt or sugar"
        }
    }
}

/// One food from the tables.
public struct TableFood: Sendable, Hashable {
    public var code: String
    public var name: String
    /// CoFID's group code, such as "DG" for vegetables.
    public var groupCode: String
    /// The share of the food as bought that is eaten, where the tables give it.
    public var edible: Double
    /// For 100 g of the edible part.
    public var per100g: Nutrition

    /// Where it sits on the Eatwell Guide, or nil for herbs, drinks, sauces and the like.
    public var group: FoodGroup? {
        let code = groupCode
        if ["AM", "AN", "AS", "AT", "AO"].contains(code) { return .treats }
        if code.hasPrefix("A") { return .starchy }
        if ["BP", "BR", "BH", "BV"].contains(code) { return .treats }
        if code.hasPrefix("BT") { return .oils }
        if code.hasPrefix("B") { return .dairy }
        if code.hasPrefix("C") { return .protein }
        if code.hasPrefix("DA") { return .starchy }
        if code == "DB" { return .protein }
        if code.hasPrefix("D") { return .fruitAndVeg }
        if code == "FC" || code == "PE" { return nil }
        if code.hasPrefix("F") { return .fruitAndVeg }
        if code.hasPrefix("G") || code.hasPrefix("J") || code.hasPrefix("M") { return .protein }
        if code.hasPrefix("O") { return .oils }
        if code.hasPrefix("S") { return .treats }
        return nil
    }

    /// True for a fruit, a vegetable or a pulse, which count towards different plants eaten.
    public var isPlant: Bool { group == .fruitAndVeg || groupCode == "DB" }
    public var isFish: Bool { groupCode.hasPrefix("J") }
    public var isMeat: Bool { groupCode.hasPrefix("M") }
}

/// The food tables, and the matching of an ingredient's name to a food in them.
public struct FoodTables: Sendable {
    public static let shared = FoodTables(table: CoFIDData.table)
    public static let credit = "Figures are from the UK food tables (McCance and Widdowson's Composition of Foods Integrated Dataset, 2021). Contains public sector information licensed under the Open Government Licence v3.0."

    public let foods: [TableFood]
    /// Each food's words: those before the first comma, and all of them.
    private let heads: [Set<String>]
    private let words: [Set<String>]
    private let index: [String: [Int]]

    init(table: String) {
        var foods: [TableFood] = []
        for line in table.split(separator: "\n") {
            let cells = line.split(separator: "\t", omittingEmptySubsequences: false).map(String.init)
            guard cells.count == 21 else { continue }
            func value(_ column: Int) -> Double { Double(cells[column]) ?? 0 }
            var per = Nutrition()
            per.kcal = value(4)
            per.protein = value(5)
            per.fat = value(6)
            per.carbohydrate = value(7)
            per.sugars = value(8)
            per.fibre = value(9)
            per.saturates = value(10)
            per.omega3 = value(11)
            per.salt = value(12) * 2.5 / 1000
            per.calcium = value(13)
            per.iron = value(14)
            per.iodine = value(15)
            per.vitaminA = value(16)
            per.vitaminD = value(17)
            per.vitaminB12 = value(18)
            per.folate = value(19)
            per.vitaminC = value(20)
            let edible = Double(cells[3]) ?? 1
            foods.append(TableFood(code: cells[0], name: cells[1], groupCode: cells[2],
                                   edible: edible > 0 && edible <= 1 ? edible : 1, per100g: per))
        }
        self.foods = foods
        heads = foods.map { Set(Self.tokens(String($0.name.split(separator: ",").first ?? ""))) }
        words = foods.map { Set(Self.tokens($0.name)) }
        var index: [String: [Int]] = [:]
        for (number, set) in words.enumerated() { for word in set { index[word, default: []].append(number) } }
        self.index = index
    }

    static func tokens(_ text: String) -> [String] {
        MealText.folded(text).split(whereSeparator: { !$0.isLetter && !$0.isNumber }).map { MealText.singular(String($0)) }
    }

    /// Words in an ingredient's name that say how it is cut or sold, not what it is.
    private static let fillers: Set<String> = [
        "fresh", "freshly", "chopped", "diced", "sliced", "grated", "peeled", "crushed", "minced", "finely", "roughly",
        "large", "small", "medium", "big", "ripe", "organic", "free", "range", "boneless", "skinless", "trimmed", "of",
        "a", "an", "the", "and", "or", "to", "taste", "for", "serving", "optional", "good", "quality", "extra", "virgin",
        "lean", "whole", "baby", "mixed", "cooked", "frozen", "tin", "tinned", "can", "canned", "pack", "packet", "jar"
    ]

    /// How an ingredient is usually written, to the words the tables use for it.
    private static let aliases: [String: [String]] = [
        "mince": ["beef", "mince", "raw"], "beef mince": ["beef", "mince", "raw"], "minced beef": ["beef", "mince", "raw"],
        "lamb mince": ["lamb", "mince", "raw"], "pork mince": ["pork", "mince", "raw"], "turkey mince": ["turkey", "mince", "raw"],
        "flour": ["flour", "wheat", "white", "plain"], "plain flour": ["flour", "wheat", "white", "plain"],
        "self raising flour": ["flour", "wheat", "white", "self", "raising"], "self-raising flour": ["flour", "wheat", "white", "self", "raising"],
        "bread flour": ["flour", "wheat", "bread", "white"], "strong flour": ["flour", "wheat", "bread", "white"],
        "wholemeal flour": ["flour", "wheat", "wholemeal"],
        "olive oil": ["oil", "olive"], "vegetable oil": ["oil", "vegetable", "average"], "sunflower oil": ["oil", "sunflower"],
        "rapeseed oil": ["oil", "rapeseed"], "sesame oil": ["oil", "sesame"], "coconut oil": ["oil", "coconut"], "oil": ["oil", "vegetable", "average"],
        "tomato": ["tomato", "standard", "raw"], "cherry tomato": ["tomato", "cherry", "raw"],
        "chopped tomato": ["tomato", "canned", "whole", "content"], "tinned tomato": ["tomato", "canned", "whole", "content"],
        "plum tomato": ["tomato", "canned", "whole", "content"], "passata": ["tomato", "canned", "whole", "content"],
        "tomato puree": ["tomato", "puree"], "tomato paste": ["tomato", "puree"],
        "milk": ["milk", "semi", "skimmed", "pasteurised", "average"], "semi skimmed milk": ["milk", "semi", "skimmed", "pasteurised", "average"],
        "whole milk": ["milk", "whole", "pasteurised", "average"], "skimmed milk": ["milk", "skimmed", "pasteurised", "average"],
        "egg": ["egg", "chicken", "whole", "raw"], "butter": ["butter", "salted"], "unsalted butter": ["butter", "unsalted"],
        "cheddar": ["cheese", "cheddar", "english"], "cheddar cheese": ["cheese", "cheddar", "english"], "cheese": ["cheese", "cheddar", "english"],
        "parmesan": ["cheese", "parmesan"], "mozzarella": ["cheese", "mozzarella"], "feta": ["cheese", "feta"], "halloumi": ["cheese", "halloumi"],
        "double cream": ["cream", "dairy", "double"], "single cream": ["cream", "dairy", "single"], "cream": ["cream", "dairy", "single"],
        "yoghurt": ["yogurt", "whole", "milk", "plain"], "yogurt": ["yogurt", "whole", "milk", "plain"],
        "natural yoghurt": ["yogurt", "whole", "milk", "plain"], "greek yoghurt": ["yogurt", "greek", "plain"], "greek yogurt": ["yogurt", "greek", "plain"],
        "onion": ["onion", "raw"], "red onion": ["onion", "raw"], "spring onion": ["onion", "spring", "raw"], "shallot": ["shallot", "raw"],
        "garlic": ["garlic", "raw"], "garlic clove": ["garlic", "raw"], "carrot": ["carrot", "old", "raw"],
        "potato": ["potato", "old", "raw"], "new potato": ["potato", "new", "raw"], "sweet potato": ["sweet", "potato", "raw"],
        "pepper": ["pepper", "capsicum", "red", "raw"], "red pepper": ["pepper", "capsicum", "red", "raw"],
        "green pepper": ["pepper", "capsicum", "green", "raw"], "yellow pepper": ["pepper", "capsicum", "yellow", "raw"],
        "chilli": ["pepper", "capsicum", "chilli", "red", "raw"], "red chilli": ["pepper", "capsicum", "chilli", "red", "raw"],
        "mushroom": ["mushroom", "white", "raw"], "spinach": ["spinach", "baby", "raw"], "broccoli": ["broccoli", "green", "raw"],
        "courgette": ["courgette", "raw"], "aubergine": ["aubergine", "raw"], "leek": ["leek", "raw"], "celery": ["celery", "raw"],
        "pea": ["pea", "frozen"], "sweetcorn": ["sweetcorn", "kernel"], "cucumber": ["cucumber", "raw"], "lettuce": ["lettuce", "average", "raw"],
        "pasta": ["pasta", "white", "dried", "raw"], "spaghetti": ["pasta", "white", "dried", "raw"], "penne": ["pasta", "white", "dried", "raw"],
        "fusilli": ["pasta", "white", "dried", "raw"], "macaroni": ["pasta", "white", "dried", "raw"], "lasagne sheet": ["pasta", "white", "dried", "raw"],
        "noodle": ["noodle", "egg", "dried", "raw"], "egg noodle": ["noodle", "egg", "dried", "raw"], "rice noodle": ["noodle", "rice", "dried"],
        "rice": ["rice", "white", "long", "grain", "raw"], "basmati rice": ["rice", "white", "basmati", "raw"],
        "long grain rice": ["rice", "white", "long", "grain", "raw"], "brown rice": ["rice", "brown", "wholegrain", "raw"],
        "risotto rice": ["rice", "white", "arborio", "raw"], "arborio rice": ["rice", "white", "arborio", "raw"],
        "bread": ["bread", "white", "average"], "white bread": ["bread", "white", "average"], "wholemeal bread": ["bread", "wholemeal", "average"],
        "oat": ["oat", "rolled"], "porridge oat": ["oat", "rolled"], "sugar": ["sugar", "white"], "caster sugar": ["sugar", "white"],
        "brown sugar": ["sugar", "brown"], "icing sugar": ["sugar", "icing"],
        "chicken": ["chicken", "meat", "average", "raw"], "chicken breast": ["chicken", "light", "meat", "raw"], "chicken thigh": ["chicken", "dark", "meat", "raw"],
        "sausage": ["sausage", "pork", "raw"], "pork sausage": ["sausage", "pork", "raw"], "bacon": ["bacon", "rasher", "back", "raw"],
        "back bacon": ["bacon", "rasher", "back", "raw"], "streaky bacon": ["bacon", "rasher", "streaky", "raw"], "ham": ["ham"],
        "salmon": ["salmon", "farmed", "raw"], "salmon fillet": ["salmon", "farmed", "raw"], "cod": ["cod", "raw"], "cod fillet": ["cod", "raw"],
        "haddock": ["haddock", "raw"], "tuna": ["tuna", "canned", "brine"], "prawn": ["prawn", "raw"], "king prawn": ["prawn", "king", "raw"],
        "mackerel": ["mackerel", "raw"], "sardine": ["sardine", "raw"],
        "kidney bean": ["bean", "red", "kidney", "canned"], "chickpea": ["bean", "chick", "pea", "canned"], "butter bean": ["bean", "butter", "canned"],
        "baked bean": ["baked", "bean", "canned", "tomato", "sauce"], "lentil": ["lentil", "red", "split", "dried", "raw"],
        "red lentil": ["lentil", "red", "split", "dried", "raw"], "green lentil": ["lentil", "green", "brown", "dried", "raw"],
        "coconut milk": ["coconut", "milk", "retail"], "stock cube": ["stock", "cube", "chicken"], "chicken stock cube": ["stock", "cube", "chicken"],
        "beef stock cube": ["stock", "cube", "beef"], "vegetable stock cube": ["stock", "cube", "vegetable"],
        "lemon": ["lemon", "whole"], "lime": ["lime", "peeled"], "apple": ["apple", "eating", "raw"], "banana": ["banana", "flesh", "only"],
        "peanut butter": ["peanut", "butter", "smooth"], "honey": ["honey"], "soy sauce": ["soy", "sauce"], "mayonnaise": ["mayonnaise", "retail"]
    ]

    /// Words in a table food's name that say it has been cooked or made up, which a recipe's raw
    /// ingredient usually hasn't.
    private static let prepared: Set<String> = [
        "boiled", "fried", "grilled", "baked", "stewed", "roasted", "roast", "microwaved", "homemade", "retail", "takeaway",
        "stuffed", "steamed", "braised", "casseroled", "barbecued", "toasted", "reheated", "heated", "cooked", "pickled",
        "dried", "canned", "frozen", "battered", "coated", "smoked", "weighed", "sauce", "with", "in", "made", "infant"
    ]

    /// The food in the tables an ingredient's name most likely means, or nil when none fits.
    public func food(for name: String) -> TableFood? {
        let key = GroceryBuilder.key(for: name)
        guard !key.isEmpty else { return nil }
        let all = Self.tokens(key)
        // A meat-free version is never counted as the meat it stands in for.
        if !Set(all).isDisjoint(with: ["veggie", "vegetarian", "vegan", "meatless", "plant", "quorn"]) {
            guard all.contains("quorn") || all.contains("mince") || all.contains("piece") else { return nil }
            return best(for: ["quorn", "piece"]).map { foods[$0] }
        }
        let plain = all.filter { !Self.fillers.contains($0) }
        // The whole name first, then without the filler words, then its last word: "red onion" is an onion.
        let tries: [[String]] = [
            Self.aliases[key], Self.aliases[plain.joined(separator: " ")], all, plain,
            plain.count > 2 ? Array(plain.suffix(2)) : nil,
            plain.last.flatMap { Self.aliases[$0] }, plain.last.map { [$0] }
        ].compactMap { $0 }.filter { !$0.isEmpty }
        for query in tries {
            if let found = best(for: query) { return foods[found] }
        }
        return nil
    }

    private func best(for query: [String]) -> Int? {
        let wanted = Set(query)
        // Start from the rarest word, so few foods are looked at.
        guard let rarest = wanted.min(by: { (index[$0]?.count ?? 0) < (index[$1]?.count ?? 0) }),
              let candidates = index[rarest] else { return nil }
        var bestScore = Int.min
        var bestIndex: Int?
        for number in candidates where wanted.isSubset(of: words[number]) {
            let head = heads[number]
            // The food must be named for it: "onion" is "Onions, raw", not "Liver and onions".
            guard !wanted.isDisjoint(with: head) else { continue }
            var score = wanted.intersection(head).count * 10
            if head.isSubset(of: wanted) { score += 15 }
            let extra = words[number].subtracting(wanted)
            score -= extra.count
            score -= extra.intersection(Self.prepared).count * 6
            if words[number].contains("raw"), !wanted.contains("raw") { score += 3 }
            if words[number].contains("average") { score += 2 }
            if score > bestScore || (score == bestScore && foods[number].name.count < foods[bestIndex ?? number].name.count) {
                bestScore = score
                bestIndex = number
            }
        }
        return bestIndex
    }

    // MARK: - How much of it

    /// What one of a thing usually weighs, in grams as bought, by the food's own word.
    private static let itemGrams: [String: Double] = [
        "onion": 150, "shallot": 25, "carrot": 80, "potato": 175, "egg": 57, "tomato": 85, "pepper": 160, "chilli": 15,
        "lemon": 85, "lime": 65, "orange": 160, "apple": 130, "banana": 150, "pear": 150, "courgette": 200, "leek": 160,
        "mushroom": 15, "aubergine": 300, "cucumber": 300, "parsnip": 120, "avocado": 190, "sausage": 57, "breast": 150,
        "thigh": 110, "fillet": 130, "chop": 150, "steak": 200, "tortilla": 60, "wrap": 60, "pitta": 60, "bagel": 85,
        "roll": 60, "bun": 60, "naan": 130, "garlic": 4, "sweetcorn": 200, "lettuce": 300, "cabbage": 800, "cauliflower": 700,
        "broccoli": 350, "swede": 600, "squash": 900, "mango": 300, "peach": 110, "plum": 55, "satsuma": 70, "celery": 40
    ]

    /// What one of a named amount usually weighs, in grams.
    private static let unitGrams: [String: Double] = [
        "clove": 4, "slice": 36, "rasher": 30, "sprig": 2, "handful": 30, "knob": 15, "pinch": 0.5, "stick": 40, "bunch": 25,
        "sheet": 18, "cube": 10, "tin": 400, "fillet": 130, "loaf": 800, "head": 300
    ]

    /// The grams an ingredient's amount comes to, as eaten, or nil when it can't be told:
    /// no amount, or a pack or a jar of unknown size.
    public func grams(of ingredient: Ingredient, food: TableFood) -> Double? {
        guard let amount = ingredient.amount, amount.isFinite, amount > 0 else { return nil }
        switch ingredient.unit.dimension {
        case .mass(let grams): return amount * grams
        // Close enough for milk, stock and oil; the tables are per 100 g.
        case .volume(let millilitres): return amount * millilitres
        case .count(let unit):
            let words = Self.tokens(ingredient.name)
            if unit.isEmpty {
                guard let each = words.reversed().lazy.compactMap({ Self.itemGrams[$0] }).first else { return nil }
                return amount * each * food.edible
            }
            if unit == "tin", words.contains("tuna") { return amount * 110 }
            if unit == "tin", words.contains("bean") || words.contains("chickpea") || words.contains("lentil") { return amount * 240 }
            if unit == "head", words.contains("garlic") { return amount * 40 }
            guard let each = Self.unitGrams[unit] else { return nil }
            return amount * each
        }
    }
}
