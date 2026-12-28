import Foundation

/// Turns typed or pasted recipe text into ingredients, with plain code and no brain:
/// "400g mince", "2 onions, finely chopped", "1 1/2 tbsp olive oil", "2 x 400g tins chopped tomatoes".
public enum IngredientParser {
    /// Every ingredient in a pasted block. Blank lines, bullets and an "Ingredients" heading are
    /// dropped, and reading stops at a "Method" or "Instructions" heading.
    public static func ingredients(from text: String) -> [Ingredient] {
        var found: [Ingredient] = []
        for raw in text.split(whereSeparator: \.isNewline) {
            let line = stripBullet(MealText.oneLine(String(raw)))
            let heading = MealText.folded(line).trimmingCharacters(in: CharacterSet(charactersIn: ": "))
            if line.isEmpty || ["ingredients", "for the sauce", "to serve"].contains(heading) { continue }
            if ["method", "instructions", "directions", "steps", "preparation"].contains(heading) { break }
            if let ingredient = ingredient(from: line) { found.append(ingredient) }
            if found.count == Recipe.maxIngredients { break }
        }
        return found
    }

    /// One line as an ingredient. Nil when the line has no food in it.
    public static func ingredient(from line: String) -> Ingredient? {
        var rest = Substring(stripBullet(MealText.oneLine(line)))
        var notes: [String] = []

        // "(400 g)" and other asides become the note.
        while let open = rest.firstIndex(of: "("), let close = rest[open...].firstIndex(of: ")") {
            let aside = rest[rest.index(after: open)..<close].trimmingCharacters(in: .whitespaces)
            if !aside.isEmpty { notes.append(aside) }
            rest = rest[..<open] + rest[rest.index(after: close)...]
        }
        rest = Substring(MealText.oneLine(String(rest)))

        var amount = takeNumber(&rest)
        var unit = IngredientUnit.item

        // "2 x 400g tins chopped tomatoes": two tins, each of 400 g.
        if amount != nil, let afterTimes = dropWord(rest, among: ["x", "×"]) {
            var packRest = afterTimes
            if let size = takeNumber(&packRest), let (sizeUnit, afterUnit) = takeUnit(packRest) {
                notes.insert(MealText.amount(size) + " " + sizeUnit.label(for: size), at: 0)
                rest = afterUnit
            } else {
                rest = afterTimes
            }
        }

        if amount != nil, let (found, afterUnit) = takeUnit(rest) {
            unit = found
            rest = afterUnit
            // Imperial amounts are kept in metric, so they add up with the rest.
            if let amountValue = amount, let factor = imperial[found.rawValue] {
                amount = (amountValue * factor.amount * 10).rounded() / 10
                unit = factor.unit
            }
        }
        if let afterOf = dropWord(rest, among: ["of"]) { rest = afterOf }
        // "half a lemon".
        if amount != nil, let afterArticle = dropWord(rest, among: ["a", "an"]) { rest = afterArticle }
        // "2 large onions": the size is a note, so the food is still "onion".
        while let word = rest.split(separator: " ").first, sizes.contains(word.lowercased()),
              let afterSize = dropWord(rest, among: sizes) {
            notes.insert(word.lowercased(), at: 0)
            rest = afterSize
        }

        // "onion, finely chopped": what follows the comma is how to prepare it.
        var name = String(rest)
        if let comma = name.firstIndex(of: ",") {
            let preparation = name[name.index(after: comma)...].trimmingCharacters(in: .whitespaces)
            if !preparation.isEmpty { notes.append(preparation) }
            name = String(name[..<comma])
        }
        name = name.trimmingCharacters(in: CharacterSet(charactersIn: " .;:-"))
        guard !name.isEmpty, name.contains(where: \.isLetter) else { return nil }

        // A counted food is kept in the singular, so "2 onions" and "1 onion" are the same food.
        if amount != nil, unit == .item { name = MealText.singular(name) }
        let note = notes.isEmpty ? nil : notes.joined(separator: ", ")
        return Ingredient(name: String(name.prefix(Ingredient.maxNameLength)), amount: amount, unit: unit,
                          note: note.map { String($0.prefix(Ingredient.maxNoteLength)) })
    }

    // MARK: - Pieces

    private static func stripBullet(_ line: String) -> String {
        var text = Substring(line)
        while let first = text.first, "-•*·–▢☐".contains(first) || first == " " { text = text.dropFirst() }
        return String(text)
    }

    private static let fractions: [Character: Double] = ["½": 0.5, "¼": 0.25, "¾": 0.75, "⅓": 1.0 / 3, "⅔": 2.0 / 3, "⅛": 0.125]
    private static let words: [String: Double] = ["a": 1, "an": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                                                  "six": 6, "half": 0.5]

    /// Reads a leading amount: "400", "1.5", "1/2", "1 1/2", "½", "1½", "2-3" (the larger), "a".
    private static func takeNumber(_ rest: inout Substring) -> Double? {
        var text = rest.drop(while: { $0 == " " })
        func digits(_ from: Substring) -> (Double, Substring)? {
            let run = from.prefix(while: { $0.isASCII && ($0.isNumber || $0 == ".") })
            guard !run.isEmpty, let value = Double(run), value <= Ingredient.maxAmount else { return nil }
            return (value, from.dropFirst(run.count))
        }

        var value: Double?
        if let (whole, after) = digits(text) {
            value = whole
            text = after
            if text.first == "/", let (bottom, afterBottom) = digits(text.dropFirst()), bottom > 0 {
                value = whole / bottom
                text = afterBottom
            } else {
                // "1 1/2" or "1½".
                let spaced = text.drop(while: { $0 == " " })
                if let glyph = spaced.first, let fraction = fractions[glyph] {
                    value = whole + fraction
                    text = spaced.dropFirst()
                } else if let (top, afterTop) = digits(spaced), afterTop.first == "/",
                          let (bottom, afterBottom) = digits(afterTop.dropFirst()), bottom > 0, top < bottom {
                    value = whole + top / bottom
                    text = afterBottom
                } else if let dash = text.first, "-–".contains(dash), let (upper, afterUpper) = digits(text.dropFirst()) {
                    // A range such as "2-3": buy for the larger.
                    value = max(whole, upper)
                    text = afterUpper
                }
            }
        } else if let glyph = text.first, let fraction = fractions[glyph] {
            value = fraction
            text = text.dropFirst()
        } else {
            let word = text.prefix(while: \.isLetter)
            if let known = words[word.lowercased()], text.dropFirst(word.count).first == " " {
                value = known
                text = text.dropFirst(word.count)
            }
        }
        guard let value, value > 0 else { return nil }
        rest = text.drop(while: { $0 == " " })
        return value
    }

    private static let measures: [String: IngredientUnit] = [
        "g": .gram, "gram": .gram, "grams": .gram, "gm": .gram,
        "kg": .kilogram, "kilo": .kilogram, "kilos": .kilogram, "kilogram": .kilogram, "kilograms": .kilogram,
        "ml": .millilitre, "millilitre": .millilitre, "millilitres": .millilitre,
        "l": .litre, "litre": .litre, "litres": .litre, "liter": .litre, "liters": .litre,
        "tsp": .teaspoon, "teaspoon": .teaspoon, "teaspoons": .teaspoon,
        "tbsp": .tablespoon, "tablespoon": .tablespoon, "tablespoons": .tablespoon,
        "oz": IngredientUnit(rawValue: "oz"), "ounce": IngredientUnit(rawValue: "oz"), "ounces": IngredientUnit(rawValue: "oz"),
        "lb": IngredientUnit(rawValue: "lb"), "lbs": IngredientUnit(rawValue: "lb"), "pound": IngredientUnit(rawValue: "lb"),
        "pint": IngredientUnit(rawValue: "pint"), "pints": IngredientUnit(rawValue: "pint")
    ]

    private static let imperial: [String: (amount: Double, unit: IngredientUnit)] = [
        "oz": (28.35, .gram), "lb": (453.6, .gram), "pint": (568, .millilitre)
    ]

    /// Counted things a recipe names: "2 tins", "3 cloves".
    private static let containers: Set<String> = ["tin", "can", "clove", "bunch", "pinch", "slice", "rasher", "pack", "packet",
                                                  "jar", "sprig", "handful", "stick", "knob", "head", "fillet", "bag", "pot",
                                                  "carton", "loaf", "piece", "bottle", "sheet", "cube", "sachet", "tub", "punnet"]

    /// Reads a leading unit word, attached to the number ("400g") or after a space ("400 g").
    private static func takeUnit(_ rest: Substring) -> (IngredientUnit, Substring)? {
        let text = rest.drop(while: { $0 == " " })
        let word = text.prefix(while: \.isLetter)
        guard !word.isEmpty else { return nil }
        let after = text.dropFirst(word.count)
        // The word must end there: "g" in "400 garlic cloves" is not a unit.
        guard after.isEmpty || after.first == " " || after.first == "." || after.first == "," else { return nil }
        let lower = word.lowercased()
        let tail = after.drop(while: { $0 == "." || $0 == " " })
        if let measure = measures[lower] { return (measure, tail) }
        let single = MealText.singular(lower)
        if containers.contains(single) {
            // A can is a tin on this side of the Atlantic.
            return (.named(single == "can" ? "tin" : single), tail)
        }
        return nil
    }

    private static let sizes: Set<String> = ["large", "small", "medium", "big", "fresh", "ripe"]

    private static func dropWord(_ rest: Substring, among words: Set<String>) -> Substring? {
        let text = rest.drop(while: { $0 == " " })
        let word = text.prefix(while: { $0 != " " })
        guard words.contains(word.lowercased()), text.dropFirst(word.count).first == " " else { return nil }
        return text.dropFirst(word.count).drop(while: { $0 == " " })
    }
}
