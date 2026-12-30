import Foundation

/// What someone says about the house, read by plain code: "We're low on nappies", "Just bought nappies", "Tell me
/// about nappies every 10 days", "We changed the water filter", "When should I do the washing?", and "Add milk to the
/// shopping list". Like `MealQuestion`, it takes a sentence only when every word of it is understood. Anything else
/// goes on as it always did.
public enum HouseWords: Hashable, Sendable {
    /// For the shopping list. `isOut` when it has all gone.
    case low([String], isOut: Bool)
    case tell(String, everyDays: Int)
    case bought([String])
    /// Something in Needs replacing, by its id.
    case done(ReplaceItem.ID)
    case whenDue(ReplaceItem.ID)
    case washing

    static let maxLength = 160
    static let mostNames = 6

    private static let lowOpenings = [
        "we are low on", "we are running low on", "we are getting low on", "we are nearly out of", "we are almost out of", "we are running out of",
        "i am low on", "i am running low on", "i am nearly out of", "i am running out of", "running low on", "getting low on", "low on", "nearly out of",
        "almost out of", "running out of"
    ]
    private static let outOpenings = ["we have run out of", "i have run out of", "we are out of", "i am out of", "run out of"]
    private static let boughtOpenings = [
        "i just bought", "we just bought", "just bought", "i have just bought", "we have just bought", "i have bought", "we have bought", "i bought",
        "we bought", "bought", "just got"
    ]
    private static let buyOpenings = ["we buy", "i buy", "we get through", "i get through", "we need more", "we need"]
    private static let tellOpenings = ["tell me about", "let me know about", "ask me about", "remind me about"]
    /// Before a name, and no part of it.
    private static let small: Set<String> = ["some", "the", "our", "my", "more", "any", "a", "an", "new", "few", "bit", "of", "those", "these"]
    /// Words that make it about something that isn't bought at a shop.
    private static let notThings: Set<String> = [
        "time", "patience", "ideas", "money", "cash", "energy", "sleep", "petrol", "diesel", "fuel", "charge", "battery", "space", "storage", "data",
        "options", "steam", "luck", "room", "it", "them", "that", "this", "everything", "anything", "nothing", "stuff", "things", "help", "office", "house",
        "to", "for", "with", "at", "on", "in", "from", "by", "before", "after", "until", "when", "if", "but", "because", "so", "is", "are", "was", "not",
        "today", "tomorrow", "tonight", "yesterday", "next", "last", "we", "i", "you", "he", "she", "they"
    ]
    private static let washingQuestions: Set<String> = {
        var all: Set<String> = ["is tomorrow a good day for washing", "is tomorrow good for washing", "is it a good day for washing", "when is the next wash day"]
        for who in ["i", "we"] {
            for ask in ["when should \(who) do", "when shall \(who) do", "when can \(who) do", "when is it best to do", "what day should \(who) do",
                        "which day should \(who) do", "when is a good day to do", "when is a good time to do", "when should \(who) wash"] {
                for what in ["the washing", "the laundry", "a wash", "some washing", "the bedding"] { all.insert("\(ask) \(what)") }
            }
        }
        return all
    }()

    /// - Parameters:
    ///   - book: what is kept, to know a name by.
    ///   - list: the shopping list, so something bought may be on it and nowhere else.
    public static func read(_ text: String, book: HouseBook, list: GroceryList) -> HouseWords? {
        guard text.count <= maxLength else { return nil }
        let line = plain(text)
        if washingQuestions.contains(line) { return .washing }
        if let id = asked(line, book: book) { return .whenDue(id) }
        // "Can you add milk to the shopping list?" is no question.
        if let named = shopping(text, book: book) { return .low(named, isOut: false) }
        // A question changes nothing.
        guard !text.contains("?") else { return nil }
        if let rest = after(outOpenings, in: line) {
            guard let gone = names(in: rest) else { return nil }
            // "We're out of touch" is no shopping, so with only "out of" it has to be something plain code knows.
            guard line.contains("run out of") || gone.allSatisfy({ Aisle.guess(for: $0) != .other || book.runningItem(named: $0) != nil }) else { return nil }
            return .low(gone, isOut: true)
        }
        if let rest = after(lowOpenings, in: line) { return names(in: rest).map { .low($0, isOut: false) } }
        if let said = howOften(line, book: book, list: list) { return said }
        if let rest = after(boughtOpenings, in: withoutToday(line)), let bought = names(in: rest) {
            // Only what is known here. "I bought a car" is nothing to do with this.
            let waiting = Set(list.items.filter { !$0.ticked }.map(\.key))
            return bought.allSatisfy { book.runningItem(named: $0) != nil || waiting.contains(GroceryBuilder.key(for: $0)) } ? .bought(bought) : nil
        }
        return changed(line, book: book).map { .done($0) }
    }

    // MARK: Asked for by name

    /// The ways it is asked for, each with the things in its one group.
    private static let namedList: [String] = {
        let opening: String = "^(?:(?:can|could|will|would) you |i would like (?:you )?to |i'd like (?:you )?to |lets |let us |let's )?(?:just |also )?"
        let list: String = "(?:the |my |our )?(?:family )?(?:shopping|grocery|groceries|food) list"
        let verb: String = "(?:add|put|stick|pop|get|write|chuck) "
        return [
            "\(opening)\(verb)(.+?) (?:down )?(?:to|on|onto|on to|in|into) \(list)$",
            "\(opening)\(verb)(.+?) (?:to|on|onto|on to|in|into) (?:the |my |our )?(?:shopping|groceries|food shop)$",
            "\(opening)(?:add|put) (?:to|on|onto) \(list) (.+)$"
        ]
    }()
    /// "Add milk to the list", which could be any list.
    private static let bareList = "^(?:(?:can|could|will|would) you )?(?:just |also )?(?:add|put|stick|pop|get) (.+?) (?:to|on|onto|on to) (?:the|my|our) list$"
    /// Words that point at something else, or say when or why, so the sentence is more than a list of things.
    private static let notForTheList: Set<String> = [
        "it", "them", "that", "this", "those", "these", "everything", "anything", "something", "nothing", "stuff", "things", "bits", "bobs", "ingredients", "usual",
        "usuals", "same", "recipe", "meal", "dinner", "lunch", "event", "reminder", "what", "whatever", "list", "to", "for", "with", "at", "on", "in", "from", "by",
        "before", "after", "until", "when", "if", "because", "so", "is", "are", "was", "not", "we", "i", "you", "he", "she", "they", "today", "tomorrow", "tonight"
    ]
    private static let mostToShop = 12

    /// "Add milk and eggs to the shopping list": the things, in the person's own words, or nil for anything else. To
    /// "the list" and nothing more, only what plain code knows is bought in a shop.
    public static func shopping(_ text: String, book: HouseBook) -> [String]? {
        guard text.count <= maxLength else { return nil }
        let line = plain(text)
        for pattern in namedList {
            if let found = CaptureReader.match(pattern, in: line)?.string(1) { return things(in: found) }
        }
        guard let found = CaptureReader.match(bareList, in: line)?.string(1), let named = things(in: found) else { return nil }
        return named.allSatisfy { Aisle.guess(for: $0) != .other || book.runningItem(named: $0) != nil } ? named : nil
    }

    private static func things(in text: String) -> [String]? {
        let pieces = text.replacingOccurrences(of: " and ", with: ",").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let found = pieces.compactMap { piece -> String? in
            let words = piece.split(separator: " ").map(String.init).drop { small.contains($0) }
            guard (1...6).contains(words.count), notForTheList.isDisjoint(with: words), !GroceryBuilder.key(for: words.joined(separator: " ")).isEmpty else { return nil }
            return words.joined(separator: " ")
        }
        return found.isEmpty || found.count != pieces.count || found.count > mostToShop ? nil : found
    }

    // MARK: Reading

    static func plain(_ text: String) -> String {
        var line = " " + MealText.folded(text).replacingOccurrences(of: "\u{2019}", with: "'")
            .replacingOccurrences(of: ",", with: " , ").replacingOccurrences(of: "\\.(?![0-9])", with: "", options: .regularExpression)
            .filter { !"!?;:".contains($0) } + " "
        for (short, long) in [("we're", "we are"), ("i'm", "i am"), ("we've", "we have"), ("i've", "i have"), ("what's", "what is"), ("when's", "when is"),
                              ("please", ""), ("just now", "today"), ("this morning", "today")] {
            line = line.replacingOccurrences(of: " \(short) ", with: long.isEmpty ? " " : " \(long) ")
        }
        return line.split(separator: " ").joined(separator: " ")
    }

    /// What follows the longest opening the line starts with.
    private static func after(_ openings: [String], in line: String) -> String? {
        openings.filter { line.hasPrefix($0 + " ") }.max { $0.count < $1.count }.map { String(line.dropFirst($0.count + 1)) }
    }

    private static func withoutToday(_ line: String) -> String { line.hasSuffix(" today") ? String(line.dropLast(6)) : line }

    /// The things named, or nil when any of them can't be one.
    private static func names(in text: String) -> [String]? {
        let pieces = text.replacingOccurrences(of: " and ", with: ",").split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let found = pieces.compactMap(name)
        return found.isEmpty || found.count != pieces.count || found.count > mostNames ? nil : found
    }

    private static func name(_ piece: String) -> String? {
        let words = piece.split(separator: " ").map(String.init).drop { small.contains($0) }
        guard (1...4).contains(words.count), notThings.isDisjoint(with: words), !GroceryBuilder.key(for: words.joined(separator: " ")).isEmpty else { return nil }
        return words.joined(separator: " ")
    }

    /// "Tell me about nappies every 10 days", "We buy nappies every fortnight".
    private static func howOften(_ line: String, book: HouseBook, list: GroceryList) -> HouseWords? {
        guard let split = line.range(of: " every ", options: .backwards), let every = days(String(line[split.upperBound...])) else { return nil }
        let start = String(line[..<split.lowerBound])
        if let rest = after(buyOpenings, in: start), let named = name(rest) { return .tell(named, everyDays: every) }
        guard let rest = after(tellOpenings, in: start), let named = name(rest) else { return nil }
        // "Tell me about football every week" isn't shopping, so it has to be something known to be bought.
        let isBought = book.runningItem(named: named) != nil || Aisle.guess(for: named) != .other || list.items.contains { $0.key == GroceryBuilder.key(for: named) }
        return isBought ? .tell(named, everyDays: every) : nil
    }

    private static let numbers = ["two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11,
                                  "twelve": 12, "fourteen": 14, "couple of": 2, "few": 3, "other": 2]

    /// "10 days", "2 weeks", "week", "fortnight", "month". Nil under two days, which would be every day.
    private static func days(_ text: String) -> Int? {
        var words = text, count = 1
        if let number = text.split(separator: " ").first.flatMap({ Int($0) }) {
            count = number
            words = text.split(separator: " ").dropFirst().joined(separator: " ")
        } else if let written = numbers.first(where: { text.hasPrefix($0.key + " ") }) {
            count = written.value
            words = String(text.dropFirst(written.key.count + 1))
        }
        let each: Int
        switch words {
        case "day", "days": each = 1
        case "week", "weeks": each = 7
        case "fortnight", "fortnights": each = 14
        case "month", "months": each = 30
        default: return nil
        }
        guard (1...180).contains(count), RunningLow.range.contains(count * each) else { return nil }
        return count * each
    }

    // MARK: Needs replacing

    private static let changes = ["changed", "replaced", "swapped", "checked", "renewed", "did", "done"]

    /// "We changed the water filter", "Replaced the toothbrush heads today".
    private static func changed(_ line: String, book: HouseBook) -> ReplaceItem.ID? {
        var words = withoutToday(line).split(separator: " ").map(String.init)
        for lead in ["we", "i", "have", "just"] where words.first == lead { words.removeFirst() }
        guard let verb = words.first, changes.contains(verb) else { return nil }
        return item(named: words.dropFirst().joined(separator: " "), in: book)
    }

    /// "When did we last change the water filter?", "When is the water filter due?"
    private static func asked(_ line: String, book: HouseBook) -> ReplaceItem.ID? {
        let verbs = ["change", "replace", "check", "do", "swap"]
        for who in ["we", "i"] {
            for verb in verbs {
                for ask in ["when did \(who) last \(verb) ", "when do \(who) need to \(verb) ", "when should \(who) \(verb) "] where line.hasPrefix(ask) {
                    return item(named: String(line.dropFirst(ask.count)), in: book)
                }
            }
        }
        for ask in ["when is ", "when are ", "when was ", "when were ", "when does ", "when do ", "is ", "are "] where line.hasPrefix(ask) {
            let rest = String(line.dropFirst(ask.count))
            for end in [" next due", " due", " last changed", " last replaced", " last checked", " last done", " need changing", " needs changing",
                        " need replacing", " needs replacing", " need checking", " need doing"] where rest.hasSuffix(end) {
                return item(named: String(rest.dropLast(end.count)), in: book)
            }
        }
        return nil
    }

    /// Words in a name that say what is done to it, and not what it is.
    private static let verbs: Set<String> = ["check", "change", "replace", "test", "fit", "still"]

    private static func parts(_ name: String) -> Set<String> {
        Set(GroceryBuilder.key(for: name).split(separator: " ").map(String.init)).subtracting(small).subtracting(verbs)
    }

    /// The one item meant: all the words said are in its name, and in no other's.
    static func item(named said: String, in book: HouseBook) -> ReplaceItem.ID? {
        let wanted = parts(said)
        guard !wanted.isEmpty else { return nil }
        if let exact = book.replacing.first(where: { parts($0.name) == wanted }) { return exact.id }
        let found = book.replacing.filter { wanted.isSubset(of: parts($0.name)) }
        return found.count == 1 ? found[0].id : nil
    }
}

/// What the screens and the conversation say about the house. Short, and nothing that scolds.
public enum HouseSays {
    /// "Nappies may be running low." One line for all of them together, or nil.
    public static func low(_ items: [RunningLow]) -> String? {
        guard !items.isEmpty else { return nil }
        let names = items.map(\.name)
        var shown = names
        if names.count > 3 { shown = [names[0], names[1], "\(names.count - 2) more"] }
        return "\(Recipients.list(shown)) may be running low."
    }

    /// "Water filter: due now", with "and 2 more" when there are.
    public static func due(_ items: [ReplaceItem], now: Date, calendar: Calendar) -> String? {
        guard let first = items.first else { return nil }
        let more = items.count == 1 ? "" : ", and \(items.count - 1) more"
        return "\(first.name): \(when(first, now: now, calendar: calendar))\(more)"
    }

    /// "due now", "due Friday", "due Friday 12 March", or "done" for one that is over.
    public static func when(_ item: ReplaceItem, now: Date, calendar: Calendar) -> String {
        guard let due = item.due(calendar: calendar), let date = MealDay.date(due, calendar: calendar) else { return "done" }
        // A day that has passed is said as today is: it needs doing, and that is all.
        return due <= MealDay.stamp(now, calendar: calendar) ? "due now" : "due \(DiaryAnswer.dayName(date, now: now, calendar: calendar))"
    }

    /// "Last done 3 January", or nil when it hasn't been said.
    public static func last(_ item: ReplaceItem, calendar: Calendar) -> String? {
        item.lastDone.flatMap { MealDay.date($0, calendar: calendar) }.map { "Last done \(DueRules.dayText($0, calendar))" }
    }

    /// "About every 10 days. Next around 12 January"
    public static func about(_ item: RunningLow, calendar: Calendar) -> String {
        let next = MealDay.date(item.next, calendar: calendar).map { ", next around \(DueRules.dayText($0, calendar))" } ?? ""
        return "About every \(item.everyDays) days\(next)"
    }

    // MARK: In the conversation

    public static func added(_ names: [String], already: [String]) -> String {
        var words = names.isEmpty ? "" : "Added \(Recipients.list(names)) to the shopping list."
        if !already.isEmpty { words += (words.isEmpty ? "" : " ") + "\(HouseBook.capitalised(Recipients.list(already))) \(isAre(already)) on it already." }
        return words
    }

    public static func bought(_ items: [RunningLow], names: [String], calendar: Calendar) -> String {
        guard let first = items.first, let next = MealDay.date(first.next, calendar: calendar) else {
            return "Ticked \(Recipients.list(names)) off the shopping list."
        }
        return items.count == 1 ? "Noted. I'll say again around \(DueRules.dayText(next, calendar))." : "Noted. I'll say when each may be running low."
    }

    public static func telling(_ item: RunningLow, calendar: Calendar) -> String {
        let next = MealDay.date(item.next, calendar: calendar).map { DueRules.dayText($0, calendar) } ?? "then"
        return "OK. I'll say on Home when \(LaundryPlan.inSentence(item.name)) may be running low, about every \(item.everyDays) days. The first is around \(next)."
    }

    public static func done(_ item: ReplaceItem, calendar: Calendar) -> String {
        guard let due = item.due(calendar: calendar).flatMap({ MealDay.date($0, calendar: calendar) }) else { return "Noted: \(LaundryPlan.inSentence(item.name)), done today." }
        return "Noted: \(LaundryPlan.inSentence(item.name)), done today. Next around \(DueRules.dayText(due, calendar))."
    }

    public static func answer(_ item: ReplaceItem, now: Date, calendar: Calendar) -> String {
        var words = item.name
        if let done = last(item, calendar: calendar) { words += ": " + LaundryPlan.inSentence(done) }
        words += ", \(when(item, now: now, calendar: calendar))."
        return item.note.isEmpty ? words : "\(words) \(item.note)."
    }

    /// "is" for one thing in the singular, "are" for the rest.
    private static func isAre(_ names: [String]) -> String {
        guard names.count == 1, let last = names[0].split(separator: " ").last.map(String.init) else { return "are" }
        return MealText.singular(last.lowercased()) == last.lowercased() ? "is" : "are"
    }
}

extension HouseBook {
    /// What Settings, Privacy, What Inglenook knows says is kept. Empty when nothing is.
    public func listings(calendar: Calendar) -> [String] {
        var lines: [String] = []
        for item in running {
            lines.append("\(item.name): \(HouseSays.about(item, calendar: calendar))")
            let days = item.bought.compactMap { MealDay.date($0, calendar: calendar) }.map { DueRules.dayText($0, calendar) }
            if !days.isEmpty { lines.append("\(item.name), last bought: \(Recipients.list(days))") }
        }
        for item in replacing {
            var parts = [item.name + (item.every.map { ", \($0.words)" } ?? "")]
            if let last = HouseSays.last(item, calendar: calendar) { parts.append(last) }
            if !item.note.isEmpty { parts.append(item.note) }
            lines.append(parts.joined(separator: ". "))
        }
        if !laundry.weekdays.isEmpty { lines.append("Wash days: \(laundry.daysLine)") }
        lines += laundry.places.map { "Drying: \($0.line)" + ($0.guestsUse ? ", needed when a guest stays" : "") }
        return lines
    }
}
