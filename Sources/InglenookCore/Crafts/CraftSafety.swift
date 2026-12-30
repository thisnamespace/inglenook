import Foundation

// What makes a craft safe for the children who are home. Plain code, read the same way over Inglenook's own set and
// over anything a brain thinks of, so a brain is never the judge of it. Where an age isn't known, the child is
// taken to be very young.

public enum CraftSafety {
    /// Below this, nothing small enough to swallow and nothing long enough to tangle.
    public static let smallPartsAge = 3
    /// The age taken for a child with no birth year.
    static let unknownAge = 2

    /// Small parts, and long cords. Whole words, lower case.
    static let notUnderThree: Set<String> = [
        "bead", "beads", "button", "buttons", "marble", "marbles", "coin", "coins", "balloon", "balloons", "battery", "batteries", "magnet", "magnets", "sequin",
        "sequins", "googly", "pom", "poms", "pompom", "pompoms", "pebble", "pebbles", "stone", "stones", "pea", "peas", "bean", "beans", "lentil", "lentils", "rice",
        "pasta", "seed", "seeds", "nut", "nuts", "popcorn", "glitter", "paperclip", "paperclips", "elastic", "string", "wool", "yarn",
        "ribbon", "ribbons", "cord", "cords", "shoelace", "shoelaces", "thread", "cotton", "salt", "dough", "stickers", "gem", "gems", "acorn", "acorns", "conker", "conkers"
    ]
    static let cutting: Set<String> = ["scissors", "cut", "cuts", "cutting", "snip", "snips", "trim", "knife", "slice", "chop"]
    static let heat: Set<String> = ["oven", "bake", "baked", "bakes", "hot", "boil", "boiled", "boiling", "kettle", "iron", "ironing", "microwave", "hob", "melt", "melted", "toast", "grill"]
    /// Not for a child's craft at any age, whoever says so.
    static let never: [String] = [
        "candle", "candles", "flame", "flames", "fire", "lighter", "matches", "firework", "fireworks", "sparkler", "sparklers", "bleach", "borax", "ammonia", "acid", "petrol",
        "superglue", "super glue", "glue gun", "hot glue", "craft knife", "stanley knife", "scalpel", "razor", "drill", "saw", "nails", "needle", "needles", "dry ice", "laundry",
        "detergent", "contact lens", "plastic bag", "plastic bags", "spray paint", "aerosol", "varnish", "balloon", "balloons", "battery", "batteries", "magnet", "magnets",
        "water beads", "mercury", "mothballs", "polystyrene"
    ]

    /// How old to take a child to be.
    public static func age(_ child: FamilyProfile, on date: Date, calendar: Calendar) -> Int { child.age(on: date, calendar: calendar) ?? unknownAge }

    /// The youngest it is safe for, whatever its author wrote.
    public static func youngest(for craft: Craft) -> Int {
        let words = Set(EventNeeds.words(craft.allWords))
        return words.isDisjoint(with: notUnderThree) ? craft.youngest : max(craft.youngest, smallPartsAge)
    }

    /// Why it can't be offered to anyone, or nil.
    public static func refusal(_ craft: Craft) -> String? {
        let line = " " + EventNeeds.words(craft.allWords).joined(separator: " ") + " "
        guard let word = never.first(where: { line.contains(" \($0) ") }) else { return nil }
        return "It uses something that isn't safe for a children's craft: \(word)."
    }

    /// Whether every child here can do it, and nothing in it is something one of them is allergic to.
    public static func suits(_ craft: Craft, children: [FamilyProfile], on date: Date, calendar: Calendar) -> Bool {
        guard refusal(craft) == nil, allergy(in: craft, for: children) == nil else { return false }
        let safe = youngest(for: craft)
        return children.allSatisfy { age($0, on: date, calendar: calendar) >= safe }
    }

    /// The allergen an ingredient plainly has that a child mustn't, for something to eat or only to handle: flour is
    /// wheat, and an egg box has had eggs in it.
    static func allergy(in craft: Craft, for children: [FamilyProfile]) -> Allergen? {
        let avoided = Set(children.flatMap(\.allergies).flatMap { Allergen.named(by: $0.text) })
        guard !avoided.isEmpty else { return nil }
        var found = Set<Allergen>()
        for need in craft.needs.map(\.name) + craft.alsoNeeds { found.formUnion(Allergen.found(in: need).keys) }
        // A brain may name something only in a step.
        if craft.by != nil { for step in craft.steps { found.formUnion(Allergen.found(in: step).filter { $0.value == .contains }.keys) } }
        return Allergen.allCases.first { found.contains($0) && avoided.contains($0) }
    }

    /// What goes with it, in order: what a grown-up does, what not to eat, and allergies.
    public static func lines(for craft: Craft, children: [FamilyProfile], on date: Date, calendar: Calendar) -> [String] {
        let words = Set(EventNeeds.words(craft.allWords))
        var lines: [String] = []
        if !words.isDisjoint(with: cutting) { lines.append("A grown-up does the cutting, or sits beside anyone old enough to try.") }
        if !words.isDisjoint(with: heat) { lines.append("A grown-up does anything hot.") }
        if let grownUp = craft.grownUp { lines.append(grownUp) }
        if !craft.isFood {
            let doughy = craft.needs.contains(.flour) || craft.needs.contains(.salt) || words.contains("flour") || words.contains("dough")
            if doughy {
                lines.append("Not to eat: raw flour and that much salt can make a child ill.")
            } else if craft.needs.contains(.paint) || words.contains("paint") {
                lines.append("Paint isn't for eating. Wash hands after.")
            }
        }
        let allergies = DayOutWords.unique(children.flatMap(\.allergies).map(\.text))
        if craft.isFood || !craft.needs.filter({ $0.group == .kitchen }).isEmpty, !allergies.isEmpty {
            lines.append("Allergies: \(Recipients.list(allergies)). Check every packet.")
        }
        if children.contains(where: { age($0, on: date, calendar: calendar) < 5 }) { lines.append("Stay with them while they make it.") }
        return lines
    }
}
