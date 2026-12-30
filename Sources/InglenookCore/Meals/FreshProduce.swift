import Foundation

/// Whole fresh vegetables and fruit, the one kind of food that may be planned for a child when nobody has said how
/// old it is (Michael's answer, 30 Dec 2026). A careful list in plain code: a name has to be made up wholly of words
/// known here, so "carrots" is on it, and "carrot soup", "sliced carrots" and a word never heard of are not. Left off
/// on purpose, with everything else of unknown age: meat, fish, dairy, eggs, rice, anything cooked, leaves and salad,
/// which mostly come cut or bagged, and sprouted seeds.
public enum FreshProduce {
    /// In the singular, as `MealText.singular` leaves each word.
    private static let vegetables: Set<String> = [
        "asparagus", "aubergine", "beetroot", "broccoli", "brussel sprout", "butternut squash", "cabbage", "carrot", "cauliflower", "celeriac", "celery",
        "corn on the cob", "courgette", "fennel", "garlic", "ginger", "green bean", "leek", "mangetout", "mushroom", "okra", "onion", "pak choi", "parsnip",
        "pepper", "potato", "pumpkin", "radish", "runner bean", "shallot", "spring onion", "sugar snap pea", "swede", "sweet potato", "turnip"
    ]
    /// Fruit, and what is eaten raw as fruit is, which counts only while it is whole: half a melon has been cut.
    private static let fruit: Set<String> = [
        "apple", "apricot", "avocado", "banana", "blackberry", "blueberry", "cherry", "clementine", "cucumber", "grape", "grapefruit", "kiwi", "kiwi fruit",
        "lemon", "lime", "mango", "melon", "nectarine", "orange", "peach", "pear", "pineapple", "plum", "raspberry", "satsuma", "strawberry", "tangerine",
        "tomato", "watermelon"
    ]
    /// Words that may stand before one of them and don't say it was cut, cooked or packed as salad.
    private static let describing: Set<String> = [
        "fresh", "whole", "loose", "organic", "raw", "ripe", "large", "medium", "small", "red", "green", "yellow", "orange", "white", "brown", "purple", "new",
        "baking", "savoy", "pointed", "chestnut", "portobello", "cherry", "plum", "vine", "seedless", "eating", "cooking"
    ]
    /// Amounts of something that has been cut up: "4 slices of melon".
    private static let cutUnits: Set<String> = ["slice", "piece", "stick", "handful"]
    private static let cutWords: Set<String> = ["cut", "chopped", "sliced", "grated", "diced", "peeled", "prepared", "shredded", "halved", "quartered", "cubed"]

    /// Whether a food is one of these, fresh and not cut. Anything frozen, or in a tin or a jar, isn't.
    static func isWhole(_ item: PantryItem) -> Bool {
        guard [.fruitAndVeg, .other].contains(item.aisle), item.amount.counts.keys.allSatisfy({ !cutUnits.contains($0) }) else { return false }
        // The name as it was written: `food` leaves "chopped" out.
        let words = MealText.folded(item.name).split(whereSeparator: { !$0.isLetter }).map { MealText.singular(String($0)) }
        for start in words.indices where words[..<start].allSatisfy(describing.contains) {
            let name = words[start...].joined(separator: " ")
            if vegetables.contains(name) { return true }
            if fruit.contains(name) {
                let count = item.amount.counts[""] ?? 0
                return count == count.rounded()
            }
        }
        return false
    }

    /// Whether a note beside a food says it was cut: "carrots (sliced)".
    static func saysCut(_ note: String?) -> Bool {
        !cutWords.isDisjoint(with: MealText.folded(note ?? "").split { !$0.isLetter }.map(String.init))
    }
}
