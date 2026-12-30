import Foundation

/// What is in, typed or said in a sentence: "We've got half a cabbage and some mince", "The spinach needs using up",
/// "We've run out of eggs". Plain code on the device, with no brain and nothing sent (rule 12). In the conversation
/// it is taken only when every word of it is understood, as `MealQuestion` is, and only with Use what we have on.
public enum PantryTyped: Hashable, Sendable {
    case have([PantryItem])
    case gone([String])

    static let maxLength = 200
    public static let most = 20

    private static let haveOpenings = [
        "we have still got", "we have got", "we still have", "we have", "i have still got", "i have got", "i still have", "i have", "there is still", "there is",
        "there are still", "there are", "in the fridge there is", "in the fridge we have got", "in the fridge we have", "in the freezer there is",
        "in the freezer we have got", "in the freezer we have", "we need to use up", "we need to use", "we should use up", "need to use up"
    ]
    private static let goneOpenings = [
        "we have run out of", "i have run out of", "we are out of", "we have used up", "we have used all", "we have finished", "there is no more", "there is no",
        "we have no more", "we have no", "we have got no"
    ]
    /// Said of the food, before or after it: it is in the freezer, or wants using.
    private static let endings: [(words: String, needsUsing: Bool, isFrozen: Bool)] = [
        ("that needs using up", true, false), ("that need using up", true, false), ("that needs using", true, false), ("that need using", true, false),
        ("needs using up", true, false), ("need using up", true, false), ("needs using", true, false), ("need using", true, false),
        ("to use up", true, false), ("in the freezer", false, true), ("in the fridge", false, false), ("in the cupboard", false, false),
        ("in the house", false, false), ("left", false, false), ("in", false, false)
    ]
    private static let someWords = ["some", "a bit of", "a little", "a few", "plenty of", "lots of", "loads of", "the rest of the", "the", "our", "more", "any"]
    /// Words that make it about something other than what is in.
    private static let otherwise: Set<String> = [
        "for", "to", "at", "on", "with", "tonight", "tomorrow", "tea", "dinner", "lunch", "breakfast", "supper", "party", "birthday", "lesson", "appointment",
        "date", "club", "coming", "round", "sale", "school", "football", "trip", "hunt", "van", "if", "but", "not", "is", "are", "was", "were", "like", "allergic", "allergy"
    ]
    /// Cooked already, on a day nobody has said, so it can't be told how long it has.
    private static let cookedWords: Set<String> = ["leftover", "leftovers", "cooked", "reheated"]

    /// The sentence, when every word of it is understood. Nil otherwise, for a brain or a question as before.
    public static func read(_ text: String, now: Date, calendar: Calendar) -> PantryTyped? {
        guard text.count <= maxLength, !text.contains("?") else { return nil }
        let line = plain(text)
        if let opening = opening(of: line, among: goneOpenings) {
            let names = pieces(of: String(line.dropFirst(opening.count))).map(withoutSomeWords)
            return names.isEmpty || !names.allSatisfy(isFood) ? nil : .gone(names)
        }
        // "The spinach needs using up" has no opening to go by, and says as much without one.
        let isAboutUsing = endings.contains { $0.needsUsing && line.hasSuffix(" \($0.words)") }
        let opening = opening(of: line, among: haveOpenings)
        guard opening != nil || isAboutUsing else { return nil }
        guard let found = items(in: String(line.dropFirst(opening?.count ?? 0)), now: now, calendar: calendar), !found.isEmpty else { return nil }
        let wantsUsing = opening.map { $0.hasSuffix("use up") || $0.hasSuffix("to use") } ?? false, isFrozen = opening?.hasPrefix("in the freezer") ?? false
        return .have(found.map { item in
            var item = item
            item.needsUsing = item.needsUsing || wantsUsing
            item.isFrozen = item.isFrozen || isFrozen
            return item
        })
    }

    public enum Reading: Hashable, Sendable {
        case items([PantryItem])
        /// Why nothing was read, ready to show.
        case problem(String)
    }

    /// What is typed into the box on the screen, where it can only be foods: with an opening or none.
    public static func foods(_ text: String, now: Date, calendar: Calendar) -> Reading {
        let line = plain(String(text.prefix(maxLength)))
        if !cookedWords.isDisjoint(with: line.split(separator: " ").map(String.init)) {
            return .problem("Add leftovers from the meal they came from, so Inglenook knows the day.")
        }
        let opening = opening(of: line, among: haveOpenings)
        guard let found = items(in: String(line.dropFirst(opening?.count ?? 0)), now: now, calendar: calendar), !found.isEmpty else {
            return .problem("That didn't read as food. Try a few at a time, such as half a cabbage, some mince.")
        }
        return .items(found)
    }

    // MARK: Reading

    /// Lower case, on one line, with "we've" written out.
    private static func plain(_ text: String) -> String {
        var line = " " + MealText.oneLine(text).lowercased().replacingOccurrences(of: "\u{2019}", with: "'") + " "
        for (short, long) in [("we've", "we have"), ("i've", "i have"), ("there's", "there is"), ("we're", "we are"), ("weve", "we have")] {
            line = line.replacingOccurrences(of: " \(short) ", with: " \(long) ")
        }
        return line.trimmingCharacters(in: CharacterSet(charactersIn: " .!,"))
    }

    /// The longest opening the line starts with, with its space.
    private static func opening(of line: String, among openings: [String]) -> String? {
        openings.filter { line.hasPrefix($0 + " ") }.max { $0.count < $1.count }
    }

    private static func pieces(of text: String) -> [String] {
        text.replacingOccurrences(of: " and ", with: ",").replacingOccurrences(of: ";", with: ",").split(separator: ",")
            .map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .")) }.filter { !$0.isEmpty }
    }

    /// The foods named, or nil when any piece isn't one.
    private static func items(in text: String, now: Date, calendar: Calendar) -> [PantryItem]? {
        var rest = text.trimmingCharacters(in: .whitespaces), needsUsing = false, isFrozen = false
        // Said once at the end, it is about all of them.
        func takeEndings(_ line: inout String) -> (needsUsing: Bool, isFrozen: Bool) {
            var found = (needsUsing: false, isFrozen: false)
            while let ending = endings.first(where: { line.hasSuffix(" \($0.words)") }) {
                line = String(line.dropLast(ending.words.count + 1)).trimmingCharacters(in: .whitespaces)
                found = (found.needsUsing || ending.needsUsing, found.isFrozen || ending.isFrozen)
            }
            return found
        }
        let ending = takeEndings(&rest)
        needsUsing = ending.needsUsing
        isFrozen = ending.isFrozen
        var items: [PantryItem] = []
        for piece in pieces(of: rest) {
            var words = piece
            let own = takeEndings(&words)
            guard let dated = dates(in: words, now: now, calendar: calendar) else { return nil }
            var name = withoutSomeWords(dated.rest)
            // "Half a pack of pasta" is half of one pack.
            for half in ["half a ", "half an ", "half of a ", "half the "] where name.hasPrefix(half) { name = "half " + name.dropFirst(half.count) }
            guard let ingredient = IngredientParser.ingredient(from: name), isFood(ingredient.name) else { return nil }
            var amount = GroceryAmount()
            if let size = ingredient.amount { amount.add(size, ingredient.unit) }
            // "Carrots (sliced)" are cut, which the name alone wouldn't say.
            let food = FreshProduce.saysCut(ingredient.note) ? "chopped \(ingredient.name)" : ingredient.name
            items.append(PantryItem(name: food, amount: amount, seenOn: MealDay.stamp(now, calendar: calendar), boughtOn: dated.bought,
                                    useBy: dated.useBy, bestBefore: dated.bestBefore, isFrozen: isFrozen || own.isFrozen, needsUsing: needsUsing || own.needsUsing))
            if items.count == most { break }
        }
        return items
    }

    private static func withoutSomeWords(_ text: String) -> String {
        var name = text
        while let word = someWords.first(where: { name.hasPrefix($0 + " ") }) { name = String(name.dropFirst(word.count + 1)) }
        return name
    }

    /// A date said of a food, taken out of it: "mince from yesterday", "chicken use by Friday". Nil when a date was
    /// started and can't be read, so a guess is never kept as a use by.
    private static func dates(in text: String, now: Date, calendar: Calendar) -> (rest: String, bought: String?, useBy: String?, bestBefore: String?)? {
        for (words, kind) in [("with a use by of", 1), ("use by", 1), ("best before", 2), ("bought on", 0), ("bought", 0), ("from", 0)] {
            guard let range = text.range(of: " \(words) ") else { continue }
            let rest = String(text[..<range.lowerBound]), said = String(text[range.upperBound...])
            guard let day = dayNamed(said, isPast: kind == 0, now: now, calendar: calendar) else { return nil }
            return (rest, kind == 0 ? day : nil, kind == 1 ? day : nil, kind == 2 ? day : nil)
        }
        return (text, nil, nil, nil)
    }

    /// The day named: the last Monday for something bought, and the next for a use by.
    private static func dayNamed(_ said: String, isPast: Bool, now: Date, calendar: Calendar) -> String? {
        let words = said.trimmingCharacters(in: CharacterSet(charactersIn: " .")), today = calendar.startOfDay(for: now)
        func stamp(_ offset: Int) -> String? { calendar.date(byAdding: .day, value: offset, to: today).map { MealDay.stamp($0, calendar: calendar) } }
        switch words {
        case "today", "this morning": return stamp(0)
        case "yesterday", "last night": return isPast ? stamp(-1) : nil
        case "tomorrow": return isPast ? nil : stamp(1)
        default: break
        }
        let name = words.hasPrefix("last ") ? String(words.dropFirst(5)) : words
        let names = ["sunday", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday"]
        if let wanted = names.firstIndex(of: name) {
            let ahead = (wanted + 1 - calendar.component(.weekday, from: today) + 7) % 7
            return stamp(isPast ? (ahead == 0 ? 0 : ahead - 7) : ahead)
        }
        // Months start with a capital there, so that "may" is a word.
        let written = words.capitalized
        guard let found = CaptureReader.findDay(in: written, now: now, calendar: calendar), written[found.range].count == written.count else { return nil }
        let day = MealDay.stamp(found.date, calendar: calendar)
        return isPast && day > MealDay.stamp(today, calendar: calendar) ? nil : day
    }

    /// Whether plain code knows a name as something to eat, by its last word: apple juice, chicken thighs, but not a cake sale.
    static func isFood(_ name: String) -> Bool {
        let words = MealText.folded(name).split(whereSeparator: { !$0.isLetter && $0 != "'" }).map(String.init)
        guard let last = words.last, words.count <= 4, otherwise.isDisjoint(with: words), cookedWords.isDisjoint(with: words) else { return false }
        let aisle = Aisle.guess(for: last)
        return aisle != .household && Aisle.guess(for: name) != .household && (aisle != .other || Allergen.recognises(last))
    }

    // MARK: What is said back

    /// "Noted: half a cabbage and mince are in.", with what it would help to know.
    /// - Parameter children: the children eating here, whose dinners need its age.
    public static func words(added items: [PantryItem], children: [String]) -> String {
        let said = "Noted: \(Recipients.list(items.map(\.phrase))) \(items.count == 1 && !isSeveral(items[0]) ? "is" : "are") in."
        let unknown = items.filter(\.needsAgeForAChild)
        guard !children.isEmpty, !unknown.isEmpty else { return said }
        return said + " Until you say when \(unknown.count == 1 ? "it was" : "they were") bought, \(unknown.count == 1 ? "it isn't" : "they aren't") planned for \(Recipients.list(children))."
    }

    /// "Eggs are in", "2 tins of tomatoes are in", "mince is in".
    private static func isSeveral(_ item: PantryItem) -> Bool {
        let counted = item.amount.counts.values.max() ?? 0
        return counted > 1 || item.amount.isEmpty && MealText.singular(item.name.lowercased()) != item.name.lowercased()
    }

    public static func words(gone names: [String]) -> String { "Noted: no \(Recipients.list(names)) now." }
}
