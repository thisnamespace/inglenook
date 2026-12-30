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
    /// peanuts and not milk, and coconut milk is neither. Every word is read, in brackets or after
    /// a comma too, and in its plain forms, so "oats" finds oat and "nutty" finds nut. A food that
    /// says it is free of an allergen, such as "dairy free", is never cleared: it may still have
    /// traces, so it is put at "may contain".
    public static func found(in name: String) -> [Allergen: Certainty] {
        var words = MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map { forms(of: String($0)) }
        var found: [Allergen: Certainty] = [:]
        var freeOf = Set<Allergen>()
        func note(_ allergens: [Allergen], _ certainty: Certainty) {
            for allergen in allergens { found[allergen] = max(found[allergen] ?? certainty, certainty) }
        }

        // Phrases, longest first, each taken out once read so its words aren't read again.
        for phrase in phrases where phrase.words.count <= words.count {
            var start = 0
            while start + phrase.words.count <= words.count {
                let here = words[start..<start + phrase.words.count]
                if zip(here, phrase.words).allSatisfy({ $0.contains($1) }) {
                    note(phrase.contains, .contains)
                    note(phrase.often, .often)
                    freeOf.formUnion(phrase.freeOf)
                    words.removeSubrange(start..<start + phrase.words.count)
                } else {
                    start += 1
                }
            }
        }
        for forms in words {
            for form in forms {
                if let allergens = sure[form] { note(allergens, .contains) }
                if let allergens = likely[form] { note(allergens, .often) }
                if let allergens = freeWords[form] { freeOf.formUnion(allergens) }
            }
        }
        for allergen in freeOf where found[allergen] != nil { found[allergen] = .traces }
        return found
    }

    /// The forms a word may be listed under: itself, its singular, and plain endings taken off, so
    /// "oats", "eggy", "nutty", "breaded" and "creamy" find oat, egg, nut, bread and cream.
    static func forms(of word: String) -> [String] {
        var forms = [word]
        func add(_ form: String) { if form.count >= 3, !forms.contains(form) { forms.append(form) } }
        func addStem(_ stem: String) {
            add(stem)
            add(stem + "e")
            // "nutty", "battered": the doubled letter goes too.
            if let last = stem.last, stem.dropLast().last == last, !"aeiou".contains(last) { add(String(stem.dropLast())) }
        }
        add(MealText.singular(word))
        if word.count > 3, word.hasSuffix("s"), !word.hasSuffix("ss") { add(String(word.dropLast())) }
        if word.count > 4, word.hasSuffix("es") { add(String(word.dropLast(2))) }
        if word.count >= 4, word.hasSuffix("y") { addStem(String(word.dropLast())) }
        // "Rolled" lamb isn't a bread roll.
        if word.count > 5, word.hasSuffix("ed"), word != "rolled" { addStem(String(word.dropLast(2))) }
        return forms
    }

    /// True when a food's name says something the check knows: an allergen, or a plain food with
    /// none of the 14 in it, such as carrots or chicken. A made food it can't see into, such as
    /// "curry sauce", or a name it has never met, is false: it is listed as not checked.
    public static func recognises(_ name: String) -> Bool {
        if !found(in: name).isEmpty { return true }
        let words = MealText.folded(name).split(whereSeparator: { !$0.isLetter }).map(String.init)
        // Only the word and its singular, so "mixed herbs" isn't taken for a mix.
        if words.contains(where: { madeFoods.contains($0) || madeFoods.contains(MealText.singular($0)) }) { return false }
        return words.contains { forms(of: $0).contains(where: plainFoods.contains) }
    }

    private struct Phrase {
        let words: [String]
        let contains: [Allergen]
        let often: [Allergen]
        let freeOf: [Allergen]
    }

    private static func phrase(_ text: String, _ contains: [Allergen] = [], often: [Allergen] = [],
                               free: [Allergen] = []) -> Phrase {
        Phrase(words: text.split(separator: " ").map(String.init), contains: contains, often: often, freeOf: free)
    }

    /// Phrases in the singular. One with nothing found clears words that would otherwise mislead.
    private static let phrases: [Phrase] = [
        phrase("peanut butter", [.peanuts]), phrase("coconut milk"), phrase("coconut cream"),
        phrase("oat milk", [.cereals]), phrase("almond milk", [.treeNuts]), phrase("soya milk", [.soya]),
        phrase("soy milk", [.soya]), phrase("rice milk"), phrase("cocoa butter"),
        phrase("butter bean"), phrase("butternut squash"), phrase("water chestnut"),
        phrase("soy sauce", [.soya, .cereals]), phrase("soya sauce", [.soya, .cereals]),
        phrase("fish sauce", [.fish]), phrase("oyster sauce", [.molluscs]), phrase("oyster mushroom"),
        phrase("worcestershire sauce", [.fish]), phrase("worcester sauce", [.fish]), phrase("egg noodle", [.eggs, .cereals]),
        phrase("rice noodle"), phrase("pine nut", [.treeNuts]), phrase("cream cracker", [.cereals]),
        phrase("cream of tartar"), phrase("ice cream", [.milk], often: [.eggs]), phrase("stock cube", often: [.celery]),
        phrase("curry paste", often: [.crustaceans, .fish]), phrase("dried fruit", often: [.sulphites]),
        phrase("mixed nut", [.treeNuts], often: [.peanuts]), phrase("monkey nut", [.peanuts]),
        phrase("arachis oil", [.peanuts]), phrase("ground nut", [.peanuts]), phrase("nut roast", [.treeNuts], often: [.peanuts]),
        phrase("shrimp paste", [.crustaceans]), phrase("prawn cracker", [.crustaceans]),
        phrase("white sauce", [.milk], often: [.cereals]), phrase("cheese sauce", [.milk], often: [.cereals]),
        phrase("black bean sauce", [.soya], often: [.cereals]), phrase("yorkshire pudding", [.cereals, .eggs, .milk]),
        phrase("lemon curd", [.eggs, .milk]), phrase("brown sauce", often: [.cereals, .sulphites]),
        phrase("rice flour"), phrase("corn flour"), phrase("gram flour"), phrase("coconut flour"),
        phrase("buckwheat flour"), phrase("almond flour", [.treeNuts]), phrase("sesame oil", [.sesame]),
        phrase("celery salt", [.celery]), phrase("hot cross bun", [.cereals], often: [.milk, .eggs]),
        phrase("pad thai", often: [.peanuts, .eggs, .fish]), phrase("trail mix", often: [.peanuts, .treeNuts]),
        phrase("tom yum", often: [.crustaceans, .fish]), phrase("tikka masala", often: [.milk]),
        phrase("fresh pasta", [.cereals, .eggs]), phrase("egg pasta", [.cereals, .eggs]), phrase("rice vermicelli"),
        phrase("gluten free", free: [.cereals]), phrase("dairy free", free: [.milk]), phrase("milk free", free: [.milk]),
        phrase("egg free", free: [.eggs]), phrase("nut free", free: [.treeNuts, .peanuts]),
        phrase("soya free", free: [.soya]), phrase("soy free", free: [.soya]), phrase("nutmeg")
    ].sorted { $0.words.count > $1.words.count }

    /// Words that say a food is made without these. It may still have traces.
    private static let freeWords: [String: [Allergen]] = ["vegan": [.milk, .eggs]]

    private static func table(_ groups: [(Allergen, [String])]) -> [String: [Allergen]] {
        var map: [String: [Allergen]] = [:]
        for (allergen, words) in groups { for word in words { map[word, default: []].append(allergen) } }
        return map
    }

    /// Words that are the allergen itself.
    private static let sure: [String: [Allergen]] = table([
        (.cereals, ["wheat", "flour", "bread", "breadcrumb", "pasta", "spaghetti", "penne", "macaroni", "lasagne", "lasagna",
                    "noodle", "couscous", "barley", "rye", "oat", "semolina", "bulgur", "bulgar", "spelt", "cracker", "biscuit",
                    "croissant", "bagel", "pitta", "pita", "naan", "tortilla", "wrap", "crumpet", "baguette", "roll", "bun",
                    "pastry", "loaf", "porridge", "oatmeal", "oatcake", "ciabatta", "focaccia", "sourdough", "chapati", "chapatti",
                    "roti", "paratha", "crouton", "seitan", "panko", "udon", "ramen", "tagliatelle", "fusilli", "linguine",
                    "fettuccine", "ravioli", "tortellini", "farfalle", "rigatoni", "orzo", "pappardelle", "cannelloni",
                    "conchiglie", "orecchiette", "doughnut", "donut", "cookie", "digestive", "shortbread", "flapjack", "teacake",
                    "pretzel", "breadstick", "crispbread", "rusk", "wafer", "filo", "phyllo", "samosa", "gyoza", "wonton",
                    "dumpling", "tabbouleh", "freekeh", "farro", "durum", "bran", "wholemeal", "weetabix", "brioche", "batter",
                    "pancake", "waffle", "crepe", "matzo", "bao", "pastie", "pasty", "sandwich", "toast", "spaghettini",
                    "vermicelli"]),
        (.crustaceans, ["prawn", "shrimp", "crab", "lobster", "langoustine", "crayfish", "crawfish", "scampi", "krill",
                        "crabstick"]),
        (.eggs, ["egg", "mayonnaise", "mayo", "meringue", "omelette", "omelet", "frittata", "aioli", "hollandaise",
                 "bearnaise", "pavlova", "souffle", "eggnog", "quiche"]),
        (.fish, ["fish", "salmon", "cod", "haddock", "tuna", "mackerel", "sardine", "anchovy", "trout", "bass", "plaice",
                 "pollock", "kipper", "herring", "pilchard", "whitebait", "sole", "halibut", "hake", "monkfish", "tilapia",
                 "coley", "swordfish", "bream", "snapper", "carp", "caviar", "roe", "taramasalata", "kedgeree", "gravadlax",
                 "fishcake", "bonito", "dashi", "surimi", "crabstick", "basa", "seabass", "skate", "turbot", "sprat", "dory"]),
        (.peanuts, ["peanut", "groundnut", "arachis"]),
        (.soya, ["soya", "soy", "tofu", "edamame", "miso", "tempeh", "tamari", "natto", "shoyu", "soybean", "soyabean"]),
        (.milk, ["milk", "butter", "cheese", "cheddar", "mozzarella", "parmesan", "feta", "halloumi", "paneer", "cream",
                 "yoghurt", "yogurt", "custard", "ghee", "mascarpone", "ricotta", "brie", "stilton", "fraiche",
                 "buttermilk", "camembert", "gouda", "gruyere", "emmental", "whey", "kefir", "casein", "quark", "fromage",
                 "skyr", "labneh", "lassi", "tzatziki", "bechamel", "parmigiano", "pecorino", "gorgonzola", "manchego",
                 "wensleydale", "leicester", "edam", "provolone", "burrata", "milkshake", "latte", "cappuccino", "gelato",
                 "kulfi", "raita", "lactose", "comte", "roquefort", "taleggio", "dolcelatte", "creme"]),
        (.treeNuts, ["almond", "hazelnut", "walnut", "cashew", "pecan", "pistachio", "macadamia", "brazil", "chestnut", "nut",
                     "marzipan", "praline", "frangipane", "nutella", "gianduja", "amaretti", "baklava"]),
        (.celery, ["celery", "celeriac", "soffritto", "mirepoix"]),
        (.mustard, ["mustard", "dijon"]),
        (.sesame, ["sesame", "tahini", "tahina", "hummus", "houmous", "halva", "halvah", "gomasio"]),
        (.sulphites, ["wine", "cider", "sultana", "raisin", "apricot", "currant", "prune", "sherry", "port", "prosecco",
                      "champagne"]),
        (.lupin, ["lupin", "lupini"]),
        (.molluscs, ["mussel", "oyster", "squid", "calamari", "clam", "scallop", "octopus", "snail", "cockle", "whelk",
                     "cuttlefish", "abalone", "winkle", "periwinkle", "escargot"])
    ])

    /// Made foods that usually have an allergen in them.
    private static let likely: [String: [Allergen]] = table([
        (.cereals, ["sausage", "burger", "meatball", "gravy", "stuffing", "pizza", "cake", "scone", "muffin", "pie",
                    "crumble", "cereal", "granola", "muesli", "beer", "lager", "ale", "stout", "nugget", "finger",
                    "gnocchi", "malt", "brownie", "eclair", "profiterole", "suet", "teriyaki", "hoisin", "fishcake",
                    "baklava", "pakora", "bhaji", "quiche", "kiev", "schnitzel", "goujon",
                    "panettone", "stollen", "trifle", "cheesecake"]),
        (.peanuts, ["satay"]),
        (.eggs, ["cake", "muffin", "pancake", "brioche", "custard", "carbonara", "batter", "waffle", "crepe", "brownie",
                 "eclair", "profiterole", "coleslaw", "tartare", "remoulade", "quorn", "trifle",
                 "cheesecake", "macaron", "marshmallow", "panettone", "tiramisu"]),
        (.milk, ["chocolate", "pesto", "cake", "scone", "pizza", "quiche", "korma", "pancake", "brioche", "naan",
                 "carbonara", "alfredo", "gratin", "dauphinoise", "risotto", "mash", "toffee", "fudge", "caramel",
                 "butterscotch", "lasagne", "lasagna", "batter", "waffle", "crepe", "brownie", "eclair", "biscuit",
                 "quorn", "trifle", "cheesecake", "tiramisu", "makhani", "panettone", "stollen", "bisque", "nutella"]),
        (.treeNuts, ["pesto", "korma", "granola", "muesli", "nougat", "amaretto", "bakewell", "florentine", "dukkah",
                     "romesco", "waldorf", "stollen", "panettone", "macaron"]),
        (.soya, ["sausage", "burger", "teriyaki", "hoisin", "lecithin", "chocolate"]),
        (.sulphites, ["sausage", "burger", "vinegar", "pickle", "balsamic", "gherkin", "cornichon", "sauerkraut",
                      "mincemeat", "beer", "lager", "chutney"]),
        (.celery, ["stock", "gravy", "soup", "bouillon", "bolognese", "ragu", "waldorf"]),
        (.mustard, ["mayonnaise", "mayo", "dressing", "piccalilli", "vinaigrette", "coleslaw", "remoulade"]),
        (.sesame, ["bagel", "falafel", "dukkah", "ganoush", "ghanoush"]),
        (.crustaceans, ["seafood", "paella", "bisque", "thermidor", "surimi", "crabstick", "laksa"]),
        (.molluscs, ["seafood", "paella"]),
        (.fish, ["caesar", "seafood", "paella", "puttanesca", "nicoise"])
    ])

    /// Made foods the check can't see into: with no allergen named, they are not checked.
    private static let madeFoods: Set<String> = [
        "sauce", "paste", "powder", "mix", "seasoning", "spread", "dip", "marinade", "blend", "relish", "glaze",
        "filling", "topping", "coating", "kit", "ready", "meal", "rub", "curry", "plant", "veggie", "vegetarian",
        "vegan", "processed", "takeaway", "jar", "packet", "sachet", "readymade", "substitute", "alternative",
        "flavour", "flavoured", "flavouring", "snack", "bar", "dessert", "pudding"
    ]

    /// Foods with none of the 14 allergens in them, so an ingredient named by one counts as checked.
    private static let plainFoods: Set<String> = [
        // Vegetables and herbs.
        "onion", "garlic", "carrot", "potato", "tomato", "pepper", "chilli", "chili", "courgette", "zucchini", "aubergine",
        "mushroom", "spinach", "broccoli", "cauliflower", "cabbage", "kale", "lettuce", "cucumber", "pea", "bean", "lentil",
        "chickpea", "leek", "parsnip", "swede", "turnip", "beetroot", "sweetcorn", "corn", "squash", "pumpkin", "asparagus",
        "avocado", "rocket", "radish", "shallot", "sprout", "okra", "artichoke", "fennel", "ginger", "herb", "basil",
        "parsley", "coriander", "cilantro", "mint", "thyme", "rosemary", "sage", "oregano", "dill", "chive", "bay", "tarragon",
        "watercress", "beansprout", "pak", "choi", "bok", "spud", "jalapeno", "caper", "olive", "salad", "veg", "vegetable",
        "greens", "puree", "passata", "eggplant", "lemongrass", "scallion", "yam", "plantain", "cassava",
        // Spices and the cupboard.
        "cumin", "paprika", "turmeric", "cinnamon", "nutmeg", "cardamom", "clove", "allspice", "saffron", "vanilla",
        "salt", "sugar", "honey", "syrup", "oil", "water", "ice", "rice", "quinoa", "polenta", "cornflour", "cornstarch",
        "yeast", "bicarbonate", "cocoa", "coffee", "tea", "jam", "marmalade", "gelatine", "agar", "treacle", "molasses",
        "lard", "dripping", "coconut", "tapioca", "buckwheat", "millet", "sorghum", "amaranth",
        // Fruit.
        "apple", "banana", "orange", "lemon", "lime", "grape", "strawberry", "raspberry", "blueberry", "blackberry",
        "cherry", "peach", "nectarine", "pear", "plum", "mango", "pineapple", "melon", "watermelon", "kiwi", "berry",
        "fruit", "grapefruit", "satsuma", "clementine", "tangerine", "pomegranate", "rhubarb", "date", "fig", "papaya",
        "passion", "lychee", "cranberry", "gooseberry", "blackcurrant",
        // Meat.
        "chicken", "beef", "pork", "lamb", "turkey", "duck", "mince", "steak", "bacon", "ham", "gammon", "venison",
        "chop", "thigh", "breast", "drumstick", "wing", "brisket", "oxtail", "liver", "kidney", "rabbit", "pheasant",
        "goose", "mutton", "rib", "joint", "fillet", "loin", "shoulder", "leg", "pancetta", "prosciutto", "lardon"
    ]

    /// The allergens a profile's allergy tag means, such as "nuts" or "dairy". Empty when the tag
    /// is something else, such as "kiwi", which is then matched by its own word.
    public static func named(by tag: String) -> Set<Allergen> {
        let words = Set(MealText.folded(tag).split(whereSeparator: { !$0.isLetter }).flatMap { forms(of: String($0)) })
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
        /// An allergen found, or an allergy outside the 14 found by its own word.
        case allergy
        /// A dish with no recipe, eaten by someone with one of the 14.
        case notChecked
        /// A quiet line inside the dish: an ingredient the check doesn't know, or an allergy
        /// outside the 14 such as kiwi (Michael's decision, 26 Dec 2026). No mark on the plan.
        case notKnown
        case diet, dislike

        public static func < (lhs: Kind, rhs: Kind) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    public var kind: Kind
    public var person: UUID
    /// "Sam: mince contains milk (dairy allergy)." A full sentence, ready to show.
    public var text: String

    public var id: String { "\(kind.rawValue)|\(person.uuidString)|\(text)" }

    /// True for the kinds that put a mark on the plan: an allergy, or a dish with no recipe to
    /// check for one of the 14. What the check doesn't know is a quiet line, not a mark.
    public var isSerious: Bool { kind == .allergy || kind == .notChecked }
}

/// Checks a dish against the profiles of the people eating it.
public enum MealCheck {
    public static let caution = "A help, not a promise. Names can't say what is in a packet, so read the label."

    /// Said for a dish an allergic person is eating when the check found nothing, so silence is
    /// never taken as an all-clear.
    public static let nothingFound = "Nothing was found in the ingredient names, which isn't the same as safe. This check misses some foods, so read the label."

    /// Words in a Food tag that turn it into an allergy: "Gluten free", "No dairy", "Coeliac".
    private static let avoidWords: Set<String> = ["free", "no", "not", "avoid", "avoids", "without", "intolerant",
                                                  "intolerance", "allergy", "allergic", "coeliac", "celiac", "t"]

    /// What a person must not eat, as their profile says it: each allergy, and each Food tag such as
    /// "Gluten free" or "No dairy" that names one of the 14. A Food tag such as "Loves cheese" isn't one.
    public static func allergies(of person: FamilyProfile) -> [String] {
        let typed = person.allergies.map(\.text).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        let fromFood = person.food.map(\.text).filter { tag in
            let words = Set(MealText.folded(tag).split(whereSeparator: { !$0.isLetter }).map(String.init))
            return !words.isDisjoint(with: avoidWords) && !Allergen.named(by: tag).isEmpty
        }
        var seen = Set<String>()
        return (typed + fromFood).filter { seen.insert(MealText.folded($0)).inserted }
    }

    /// Whether someone eating one of these has an allergy on their profile, or a Food tag that means one.
    public static func allergyMatters(for dishes: [Dish], people: [FamilyProfile]) -> Bool {
        people.contains { person in
            !allergies(of: person).isEmpty && dishes.contains { $0.eaters.contains(person.id) }
        }
    }

    /// What each eater will have, with their swap applied. Nil when there is no recipe to read.
    static func ingredients(for person: UUID, at dish: Dish, in book: MealBook) -> [Ingredient]? {
        let swap = dish.swap(for: person)
        if let other = swap?.recipeID { return book.recipe(other)?.ingredients }
        // Leftovers are the dish they came from.
        let recipeID = dish.recipeID ?? dish.leftoverOf.flatMap { book.plan.dish($0)?.recipeID }
        // Leftovers keep what was in them, whatever has happened to the recipe since.
        let kept = dish.leftoverOf.flatMap { book.pantry.leftover(of: $0)?.ingredients }
        guard let recipe = recipeID.flatMap({ book.recipe($0) }) else { return kept }
        let without = Set((swap?.without ?? []).map(GroceryBuilder.key(for:)))
        let own = recipe.ingredients.filter { !without.contains(GroceryBuilder.key(for: $0.name)) } + (swap?.with ?? [])
        guard dish.madeFrom != nil || kept != nil else { return own }
        // Made with what another dish left, it has that dish's allergens too. Not known, it isn't checked.
        guard let carried = book.carried(by: dish) else { return nil }
        return own + carried.filter { more in !own.contains { text(of: $0) == text(of: more) } }
    }

    /// Everything written about an ingredient: its name, and its note and brand, where "(contains
    /// pine nuts)" or "with milk chocolate" may be.
    static func text(of ingredient: Ingredient) -> String {
        [ingredient.name, ingredient.note, ingredient.brand].compactMap { $0 }.joined(separator: ", ")
    }

    private static func verb(_ certainty: Allergen.Certainty) -> String {
        switch certainty {
        case .contains: "contains"
        case .often: "often contains"
        case .traces: "may contain"
        }
    }

    /// Every warning for a dish, allergies first. People with nothing on their profile get none. A dish with
    /// nobody ticked is bought for everyone, so it is checked for everyone.
    public static func warnings(for dish: Dish, in book: MealBook, people: [FamilyProfile]) -> [MealWarning] {
        var warnings: [MealWarning] = []
        for person in people where dish.eaters.isEmpty || dish.eaters.contains(person.id) {
            let allergies = allergies(of: person)
            let diets = Set(person.food.flatMap { Diet.named(by: $0.text) })
            let dislikes = person.dislikes.map(\.text).filter { !$0.isEmpty }
            guard !allergies.isEmpty || !diets.isEmpty || !dislikes.isEmpty else { continue }
            func warn(_ kind: MealWarning.Kind, _ text: String) {
                warnings.append(MealWarning(kind: kind, person: person.id, text: "\(person.name): \(text)"))
            }
            // Allergies outside the 14, such as kiwi, are matched by their own words only.
            let known = allergies.filter { !Allergen.named(by: $0).isEmpty }
            let unknown = allergies.filter { Allergen.named(by: $0).isEmpty }
            for allergy in unknown {
                warn(.notKnown, "Not checked: \(allergy), which isn't one of the 14 allergens. Only foods named \(allergy) are found, so read the labels.")
            }
            let title = dish.title(for: person.id)
            /// Allergens already warned about for this person, so the dish's name doesn't say them again.
            var warned = Set<Allergen>()

            let ingredients = ingredients(for: person.id, at: dish, in: book)
            if ingredients == nil, !allergies.isEmpty {
                // Loud only when one of the 14 goes unchecked; an allergy outside them alone is quiet.
                warn(known.isEmpty ? .notKnown : .notChecked, "\(title) has no recipe, so it isn't checked for \(list(allergies)).")
            }

            var unrecognised: [String] = []
            for ingredient in ingredients ?? [] {
                let full = text(of: ingredient)
                var found = Allergen.found(in: full)
                // A scanned packet standing for this ingredient says more than its name can.
                if let label = book.label(for: ingredient.name) {
                    for allergen in label.traces { found[allergen] = max(found[allergen] ?? .traces, .traces) }
                    for allergen in label.allergens { found[allergen] = .contains }
                }
                let byName = Allergen.found(in: ingredient.name)
                let words = Set(MealText.folded(full).split(whereSeparator: { !$0.isLetter })
                    .flatMap { [String($0), MealText.singular(String($0))] })
                for allergy in unknown {
                    let tagWords = GroceryBuilder.key(for: allergy).split(separator: " ").map(String.init)
                        .filter { !["allergy", "allergic", "to", "intolerance", "intolerant", "free", "no"].contains($0) }
                    if !tagWords.isEmpty, tagWords.allSatisfy(words.contains) {
                        warn(.allergy, "\(ingredient.name) (\(allergy)).")
                    }
                }
                for allergy in known {
                    let named = Allergen.named(by: allergy)
                    for allergen in Allergen.allCases where named.contains(allergen) {
                        guard let certainty = found[allergen] else { continue }
                        // Named with what the note or brand says, when the name alone doesn't show as much.
                        let what = byName[allergen] == certainty ? ingredient.name : full
                        warn(.allergy, "\(what) \(verb(certainty)) \(allergen.label) (\(allergy)).")
                        warned.insert(allergen)
                    }
                }
                // A scanned packet counts as checked: its label was read.
                if !known.isEmpty, !Allergen.recognises(ingredient.name), book.label(for: ingredient.name) == nil {
                    unrecognised.append(ingredient.name)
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
            if !unrecognised.isEmpty {
                let them = unrecognised.count == 1 ? "its label" : "their labels"
                warn(.notKnown, "Not checked: \(unrecognised.joined(separator: ", ")). Read \(them) for \(list(known)).")
            }

            // The dish's own name, as for a takeaway or "Satay at Gran's", for anything the
            // ingredients didn't already show. With a recipe to read, only a name that is the
            // allergen counts, such as "Prawn curry": "Mash with oil" isn't taken to have milk in.
            let fromTitle = Allergen.found(in: title)
            for allergy in known {
                let named = Allergen.named(by: allergy)
                for allergen in Allergen.allCases where named.contains(allergen) && !warned.contains(allergen) {
                    guard let certainty = fromTitle[allergen], ingredients == nil || certainty == .contains else { continue }
                    warn(.allergy, "\(title), by its name, \(verb(certainty)) \(allergen.label) (\(allergy)).")
                }
            }
        }
        var seen = Set<String>()
        return warnings.filter { seen.insert($0.id).inserted }.sorted { $0.kind < $1.kind }
    }

    /// One line for a place that has room for only a line, such as a meal's card from a brain:
    /// the serious warnings, then "read the label". Nil only when no one eating has an allergy,
    /// so it is never an all-clear.
    public static func summary(for dish: Dish, in book: MealBook, people: [FamilyProfile]) -> String? {
        guard allergyMatters(for: [dish], people: people) else { return nil }
        let serious = warnings(for: dish, in: book, people: people).filter(\.isSerious)
        if serious.isEmpty { return nothingFound }
        return "Check for allergies: " + serious.map(\.text).joined(separator: " ") + " Read the label."
    }

    /// The ids of dishes on these days with an allergy warning or no recipe to check, for the mark on the plan.
    public static func seriousDishes(on days: [String], in book: MealBook, people: [FamilyProfile]) -> Set<UUID> {
        guard people.contains(where: { !allergies(of: $0).isEmpty }) else { return [] }
        let chosen = Set(days)
        var marked = Set<UUID>()
        for meal in book.plan.meals where chosen.contains(meal.day) {
            for dish in meal.dishes where isSerious(dish, in: book, people: people) {
                marked.insert(dish.id)
            }
        }
        return marked
    }

    /// True when a dish has an allergy warning, or has no recipe to check for one of the 14: the mark on the plan,
    /// on Today and on the Board.
    public static func isSerious(_ dish: Dish, in book: MealBook, people: [FamilyProfile]) -> Bool {
        allergyMatters(for: [dish], people: people) && warnings(for: dish, in: book, people: people).contains(where: \.isSerious)
    }

    private static func list(_ items: [String]) -> String {
        items.count < 2 ? (items.first ?? "") : items.dropLast().joined(separator: ", ") + " or " + (items.last ?? "")
    }
}
