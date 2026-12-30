import Foundation

/// Choosing what to have a hand with in words, said or typed. Plain code (rule 12) on a small table, and only for what is
/// wholly understood: anything else goes on to be answered as any question is.
public enum HelpWords {
    /// What each is called. A word on its own, or two together.
    private static let names: [HelpArea: [String]] = [
        .days: ["days", "family days", "calendar", "calendars", "diary", "who is where", "clashes", "events", "schedule"],
        .meals: ["meals", "meal", "dinner", "dinners", "food", "shopping", "shopping list", "groceries", "cooking", "recipes"],
        .house: ["house", "housework", "washing", "laundry", "bins", "cleaning"],
        .children: ["children", "kids", "child", "stars", "chores", "stickers", "firsts", "collections", "crafts"],
        .daysOut: ["days out", "day out", "trips", "outings", "places to go", "going out"],
        .money: ["money", "bills", "bill", "renewals", "budget", "budgets", "spending", "subscriptions"],
        .myself: ["myself", "looking after myself", "looking after me", "steps", "rough days", "rough day", "sit with me"],
        .remembering: ["remembering", "remembering things", "reminders", "to dos", "to do", "todos", "check ins", "check in", "birthdays", "presents", "gifts",
                       "gift ideas", "things i forget"]
    ]
    private static let filler: Set<String> = ["the", "my", "our", "and", "a", "with", "please", "also", "too", "all", "of", "family", "things", "thanks", "just", "only", "maybe",
                                              "well", "as", "for", "um", "er", "yes", "about", "some", "hand", "help", "on", "at", "what", "i", "me", "s"]
    private static let everything: [String] = ["everything", "all of it", "all of them", "the lot", "all eight"]

    // MARK: While choosing

    /// What was named, and what was named to leave out: "everything except money", "meals and the house, not days out".
    public static func choices(in text: String) -> (on: Set<HelpArea>, off: Set<HelpArea>) {
        var on = Set<HelpArea>(), off = Set<HelpArea>(), isLeavingOut = false, wasEverything = false
        for part in split(tidied(text), at: ["not", "except", "without", "but"]) {
            // "Everything but money" leaves money out. "Not money, but bills" doesn't leave out bills.
            if let word = part.after { isLeavingOut = word != "but" || wasEverything }
            wasEverything = holds(part.words.joined(separator: " "), any: everything)
            let found = wasEverything ? Set(HelpArea.allCases) : areas(in: part.words).found
            if isLeavingOut { off.formUnion(found) } else { on.formUnion(found) }
        }
        return (on.subtracting(off), off)
    }

    // MARK: In the conversation

    public enum Command: Sendable, Equatable {
        /// Opens the choices.
        case choose
        case add([HelpArea])
        case remove([HelpArea])
    }

    private static let opening = ["change what i use", "what i use", "change what you help with", "change what you help me with", "choose what i use", "what can you help with",
                                  "what can you give me a hand with", "run the set up again", "run set up again", "do the set up again"]
    private static let adding = ["i want a hand with", "i would like a hand with", "i d like a hand with", "id like a hand with", "give me a hand with", "can you give me a hand with",
                                 "start helping me with", "start helping with", "i want help with", "i would like help with", "i d like help with", "id like help with", "add", "put", "show me"]
    private static let removing = ["stop helping me with", "stop helping with", "stop showing me", "stop showing", "i do not use", "i dont use", "i don t use", "i do not want help with",
                                   "i dont want help with", "i don t want help with", "i do not need help with", "i dont need help with", "i don t need help with", "put away", "hide",
                                   "take", "remove"]
    /// Where it goes. The short leads mean this only when it is said: "add bills to home", and never "add milk".
    private static let places = ["to home", "on home", "on my home", "to my home", "to what i use", "off home", "off my home", "from home", "from my home", "from what i use"]
    private static let needsPlace: Set<String> = ["add", "put", "show me", "take", "remove", "hide"]

    /// - Parameter use: what is on show now. Adding what is there already is left to be answered as a question.
    public static func command(_ text: String, using use: WhatIUse) -> Command? {
        guard text.count <= 120 else { return nil }
        var words = tidied(text)
        if words.first == "please" { words.removeFirst() }
        if words.last == "please" { words.removeLast() }
        let line = words.joined(separator: " ")
        if opening.contains(line) { return .choose }
        if let found = named(line, after: removing) {
            let shown = found.filter { use.uses($0) }
            return shown.isEmpty ? nil : .remove(shown)
        }
        if let found = named(line, after: adding) {
            let hidden = found.filter { !use.uses($0) }
            return hidden.isEmpty ? nil : .add(hidden)
        }
        return nil
    }

    /// The things named after one of these, when nothing else was said.
    private static func named(_ line: String, after leads: [String]) -> [HelpArea]? {
        guard let lead = leads.filter({ line.hasPrefix($0 + " ") }).max(by: { $0.count < $1.count }) else { return nil }
        var rest = String(line.dropFirst(lead.count + 1))
        let place = places.first { rest.hasSuffix(" " + $0) }
        if let place { rest = String(rest.dropLast(place.count + 1)) }
        if needsPlace.contains(lead), place == nil { return nil }
        let read = areas(in: rest.split(separator: " ").map(String.init))
        guard !read.found.isEmpty, read.left.isEmpty else { return nil }
        return HelpArea.allCases.filter { read.found.contains($0) }
    }

    // MARK: What a question is about

    /// Words that say a question is about one of these. Fewer than the names above: a question is offered nothing on a
    /// word that could be about anything.
    private static let telling: [HelpArea: Set<String>] = [
        .days: ["calendar", "clash", "clashes"],
        .meals: ["dinner", "dinners", "recipe", "recipes", "groceries", "shopping", "meals"],
        .house: ["washing", "laundry", "bins", "boiler", "housework"],
        .children: ["stars", "stickers", "nursery", "homework", "bedtime"],
        .daysOut: ["outing", "outings"],
        .money: ["bill", "bills", "budget", "spend", "spent", "spending", "subscription", "subscriptions", "renewal", "insurance"],
        .myself: ["steps"],
        .remembering: ["remind", "reminder", "reminders", "forget", "birthday", "birthdays", "presents"]
    ]

    /// The one thing out of sight a question is about, or nil for none or more than one.
    public static func asked(about question: String, using use: WhatIUse) -> HelpArea? {
        let words = tidied(question), line = words.joined(separator: " ")
        var found = HelpArea.allCases.filter { area in !(telling[area] ?? []).isDisjoint(with: words) }
        if holds(line, any: ["day out", "days out"]), !found.contains(.daysOut) { found.append(.daysOut) }
        if holds(line, any: ["shall we eat", "can we eat", "to eat"]), !found.contains(.meals) { found.append(.meals) }
        guard found.count == 1, let area = found.first, !use.uses(area) else { return nil }
        return area
    }

    // MARK: What is said

    /// - Parameter supports: the buttons that went on with them.
    public static func added(_ areas: [HelpArea], switchingOn supports: [ExtraSupportFeature] = []) -> String {
        let words = "\(HelpArea.list(areas)) \(isAre(areas)) on your Home now."
        guard !supports.isEmpty else { return words }
        let one = supports.count == 1
        return words + " \(ExtraSupportFeature.list(supports)) \(one ? "is" : "are") on too. What Home shows, under your face on Home, switches \(one ? "it" : "them") off."
    }

    public static func removed(_ areas: [HelpArea]) -> String {
        "\(HelpArea.list(areas)) \(isAre(areas)) out of sight. Nothing is deleted, and you can still ask."
    }

    /// - Parameter supports: the buttons that would go on with it, said before the question.
    public static func offer(_ area: HelpArea, switchingOn supports: [ExtraSupportFeature] = []) -> String {
        let it = isMany(area) ? "them" : "it"
        let also = supports.isEmpty ? "" : " Adding \(it) switches on \(ExtraSupportFeature.list(supports)) too."
        return "\(HelpArea.list([area])) \(isAre([area]))n't on your Home.\(also) Shall I add \(it)?"
    }

    public static let declined = "OK, left as it is."
    public static let choosing = "You can change that here."

    private static func isMany(_ area: HelpArea) -> Bool {
        switch area {
        case .days, .meals, .children, .daysOut: true
        case .house, .money, .myself, .remembering: false
        }
    }
    private static func isAre(_ areas: [HelpArea]) -> String { areas.count > 1 || (areas.first.map(isMany) ?? false) ? "are" : "is" }

    // MARK: Reading

    /// The areas named, longest names first, and the words that were neither a name nor filler.
    private static func areas(in words: [String]) -> (found: Set<HelpArea>, left: [String]) {
        var found = Set<HelpArea>(), left: [String] = [], place = 0
        while place < words.count {
            var taken = 0
            for length in stride(from: min(3, words.count - place), through: 1, by: -1) {
                let name = words[place..<(place + length)].joined(separator: " ")
                if let area = HelpArea.allCases.first(where: { names[$0]?.contains(name) ?? false }) {
                    found.insert(area)
                    taken = length
                    break
                }
            }
            if taken == 0 {
                if !filler.contains(words[place]) { left.append(words[place]) }
                taken = 1
            }
            place += taken
        }
        return (found, left)
    }

    private static func split(_ words: [String], at marks: Set<String>) -> [(after: String?, words: [String])] {
        var parts: [(after: String?, words: [String])] = [(nil, [])]
        for word in words {
            if marks.contains(word) { parts.append((word, [])) } else { parts[parts.count - 1].words.append(word) }
        }
        return parts
    }

    private static func holds(_ line: String, any phrases: [String]) -> Bool {
        let padded = " " + line + " "
        return phrases.contains { padded.contains(" " + $0 + " ") }
    }

    /// Lower case, with no punctuation or accents.
    private static func tidied(_ text: String) -> [String] {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .split { !$0.isLetter && !$0.isNumber }.map(String.init)
    }
}
