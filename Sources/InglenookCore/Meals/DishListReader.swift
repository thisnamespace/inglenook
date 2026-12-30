import Foundation

// A list of dinners from a notes app, pasted or shared (30 Dec 2026): one dish a line, with whatever bullets, ticks,
// headings, days and brackets people put in. Read by plain code into a table to look over, and nothing is a favourite
// until the tap at the end.

/// One line of the list, as the table shows it.
public struct DishLine: Sendable, Hashable, Identifiable {
    public enum Kind: Sendable, Hashable {
        /// A dish, and whether there is a saved recipe of that name.
        case dish(hasRecipe: Bool)
        /// A favourite already.
        case known
        /// "Quick ones:", "WEEKEND".
        case heading
        /// Too long for a dish's name, or a link.
        case unclear
    }

    /// Its place in the list.
    public var id: Int
    public var title: String
    /// What stood in brackets, kept beside the favourite.
    public var note: String?
    public var kind: Kind
    public var isTicked: Bool

    /// Under the name in the table. Nil for a plain new dish.
    public var status: String? {
        switch kind {
        case .dish(let hasRecipe): hasRecipe ? "Has a recipe" : nil
        case .known: "A favourite already"
        case .heading: "Looks like a heading"
        case .unclear: "Doesn't look like a dish"
        }
    }

    /// One that is there already can't be added twice.
    public var canBeTicked: Bool { kind != .known }
}

public enum DishListReader {
    public static let maxLines = 200
    /// More words than this is a sentence.
    static let mostWords = 9

    private static let headings: Set<String> = [
        "meals", "meal ideas", "meal plan", "dinners", "dinner ideas", "dinner", "teas", "tea ideas", "tea", "suppers", "favourites", "favourite meals",
        "family favourites", "favourite dinners", "family meals", "ideas", "mains", "sides", "puddings", "desserts", "lunches", "weekend", "weekends",
        "weekday", "weekdays", "weeknights", "quick", "quick ones", "slow cooker", "veggie", "vegetarian", "meat", "fish", "this week", "next week"
    ]
    private static let days: Set<String> = ["mon", "monday", "tue", "tues", "tuesday", "wed", "weds", "wednesday", "thu", "thur", "thurs", "thursday", "fri",
                                            "friday", "sat", "saturday", "sun", "sunday"]

    /// The lines of a list, in its order, each dish once.
    public static func read(_ text: String, in book: MealBook) -> [DishLine] {
        // A line with a security code in it isn't read, as in Capture.
        guard let kept = SecurityCodes.kept(String(text.prefix(CaptureReader.maxCharacters))) else { return [] }
        var raw = kept.split(whereSeparator: \.isNewline).map(String.init).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        // All on one line: "Fish pie, chilli, pasta bake".
        if raw.count == 1, raw[0].filter({ $0 == "," }).count >= 2 { raw = raw[0].split(separator: ",").map(String.init) }
        let recipes = Set(book.recipes.map { DishHistory.key($0.title) })
        var seen = Set<String>(), lines: [DishLine] = []
        for (index, line) in raw.prefix(maxLines).enumerated() {
            guard var one = self.line(line, at: index) else { continue }
            if case .dish = one.kind {
                let key = DishHistory.key(one.title)
                guard seen.insert(key).inserted else { continue }
                if book.favourite(named: one.title) != nil {
                    one.kind = .known
                    one.isTicked = false
                } else {
                    one.kind = .dish(hasRecipe: recipes.contains(key))
                }
            }
            lines.append(one)
        }
        return lines
    }

    /// Whether something shared or pasted reads as a list of dishes: several short lines with no dates among them.
    public static func looksLikeAList(_ text: String) -> Bool {
        let raw = text.split(whereSeparator: \.isNewline).filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        guard (4...maxLines).contains(raw.count) else { return false }
        let dishes = raw.enumerated().filter { index, line in
            guard let one = self.line(String(line), at: index), case .dish = one.kind else { return false }
            return !one.title.contains(where: \.isNumber)
        }
        return dishes.count * 4 >= raw.count * 3
    }

    // MARK: One line

    static func line(_ raw: String, at index: Int) -> DishLine? {
        var text = stripMarks(MealText.oneLine(raw))
        guard text.contains(where: \.isLetter) else { return nil }
        if !CaptureReader.links(in: text).isEmpty { return DishLine(id: index, title: String(text.prefix(Dish.maxTitleLength)), kind: .unclear, isTicked: false) }

        // "Mon: pasta bake", "Friday - fish and chips". A day with nothing after it is a heading.
        let first = text.prefix { $0.isLetter }
        if days.contains(first.lowercased()) {
            let after = text.dropFirst(first.count)
            let rest = after.drop { " :-\u{2013}\u{2014}.=".contains($0) }
            if rest.isEmpty { return heading(text, index) }
            // "Sunday roast" and "Sun-dried tomato pasta" are dishes: only a mark that stands apart makes it a day.
            if after.range(of: "^(\\s*[:.=]|\\s+[-\u{2013}\u{2014}]|[-\u{2013}\u{2014}]\\s)", options: .regularExpression) != nil { text = String(rest) }
        }

        // What is in brackets goes beside the name. "Curry (Sam's)" is still a curry.
        var notes: [String] = []
        while let open = text.firstIndex(of: "("), let close = text[open...].firstIndex(of: ")") {
            notes.append(text[text.index(after: open)..<close].trimmingCharacters(in: .whitespaces))
            text = MealText.oneLine(String(text[..<open]) + " " + String(text[text.index(after: close)...]))
        }
        if text.last == ":" { return heading(text, index) }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " .,;:-\u{2013}\u{2014}*_"))
        guard text.contains(where: \.isLetter) else { return nil }
        if headings.contains(MealText.folded(text)) { return heading(text, index) }

        let note = notes.filter { !$0.isEmpty }.joined(separator: ", ")
        let words = text.split(separator: " ").count
        guard words <= mostWords, text.count <= Dish.maxTitleLength else {
            return DishLine(id: index, title: String(text.prefix(Dish.maxTitleLength)), kind: .unclear, isTicked: false)
        }
        return DishLine(id: index, title: text.prefix(1).uppercased() + text.dropFirst(), note: note.isEmpty ? nil : note,
                        kind: .dish(hasRecipe: false), isTicked: true)
    }

    private static func heading(_ text: String, _ index: Int) -> DishLine {
        DishLine(id: index, title: text.trimmingCharacters(in: CharacterSet(charactersIn: " :")), kind: .heading, isTicked: false)
    }

    /// Bullets, ticks, boxes and numbers off the front: "- [x] Fish pie", "✓ Fish pie", "3. Fish pie". And a tick or a
    /// star off the end.
    private static func stripMarks(_ line: String) -> String {
        var text = Substring(line)
        func isMark(_ character: Character) -> Bool {
            if "-*\u{2022}\u{2023}\u{25E6}\u{00B7}\u{2013}\u{2014}#>~+".contains(character) { return true }
            // Ticks, crosses, boxes, stars and pictures.
            return character.unicodeScalars.contains { (0x2190...0x2BFF).contains($0.value) || (0x1F000...0x1FAFF).contains($0.value) || $0.value == 0xFE0F }
        }
        while let first = text.first {
            if first == " " || isMark(first) {
                text = text.dropFirst()
            } else if first == "[", let close = text.firstIndex(of: "]"), text.distance(from: text.startIndex, to: close) <= 2 {
                text = text[text.index(after: close)...]
            } else {
                break
            }
        }
        // "3. Fish pie" and "3) Fish pie", never "3 bean chilli".
        let digits = text.prefix { $0.isASCII && $0.isNumber }
        if !digits.isEmpty, digits.count <= 3, let mark = text.dropFirst(digits.count).first, mark == "." || mark == ")" {
            text = text.dropFirst(digits.count + 1)
        }
        while let last = text.last, last == " " || isMark(last) { text = text.dropLast() }
        return String(text.drop { $0 == " " })
    }
}

extension MealBook {
    /// Adds the ticked lines as favourites, on a tap, and gives the ones added, to take back with Undo.
    public mutating func addFavourites(_ lines: [DishLine], at now: Date = Date()) -> [FavouriteDish.ID] {
        lines.filter { $0.isTicked && $0.canBeTicked }.compactMap { addFavourite($0.title, note: $0.note, at: now)?.id }
    }
}
