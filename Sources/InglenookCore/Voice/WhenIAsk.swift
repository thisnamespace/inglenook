import Foundation

// "Add dentist Friday at 9": done there and then, said back, with Undo (agreed 2 Jan 2027, rule 4). Saying yes to
// everything was a chore, so Inglenook asks first only where Undo couldn't take it back, where someone else would see
// it, or where it can't be sure what was meant. Plain code decides, from the person's own words and the change itself.

/// Settings, AI, When I ask.
public enum WhenIAsk: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Done, said back, with Undo.
    case doIt
    /// Said back first, for a yes or a tap.
    case askFirst

    public static let standard = WhenIAsk.doIt

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .doIt: "Do it and tell me"
        case .askFirst: "Ask me first"
        }
    }

    /// What Settings says under the choice.
    /// - Parameter level: what a yes may do, for someone who is asked first.
    public func footer(_ level: SpokenYesLevel) -> String {
        switch self {
        case .doIt: "I do what you ask, say what I did, and you can say undo. Messages, emails and invites open filled in, and you tap Send. I still ask before I delete anything, for money, locks, the garage and the alarm, for anything people outside the family would see, and when I'm not sure what you meant."
        case .askFirst: level.footer
        }
    }
}

extension SpokenYes {
    /// Whether the person's own words ask for exactly this, clearly enough to do it without asking. Where it is false
    /// they are asked, as they always were.
    /// - Parameters:
    ///   - said: what they typed or said, and nothing else.
    ///   - others: what else the event or the reminder could have been, by name: those still to come, without this one.
    public static func isClear(_ change: Change, in said: String, others: [String] = [], now: Date, calendar: Calendar) -> Bool {
        let words = OfferAnswer.tidied(said), a = change.action.arguments
        guard !words.isEmpty, (a[EventRepeat.argument] ?? "").isEmpty || saysHowOften(words) else { return false }
        switch change.action.tool {
        case "calendar.create":
            return isNamed(a["title"], in: words) && saysWhen(a["start"], in: said, words, now: now, calendar: calendar)
        case "reminders.create":
            return isNamed(a["title"], in: words) && ((a["due"] ?? "").isEmpty || saysWhen(a["due"], in: said, words, now: now, calendar: calendar))
        case "calendar.update", "reminders.update":
            guard isTheOne(change.title, in: words, others: others) else { return false }
            if let new = a["title"], !new.isEmpty, !isNamed(new, in: words) { return false }
            guard let new = a["start"] ?? a["due"], !new.isEmpty else { return !(a["title"] ?? "").isEmpty }
            return saysWhen(new, in: said, words, was: change.start, wasAllDay: change.isAllDay, now: now, calendar: calendar)
        case completeTool:
            return isTheOne(change.title, in: words, others: others)
        case MealProposal.planTool:
            return isNamed(a["title"], in: words) && saysWhen(a["day"], in: said, words, now: now, calendar: calendar)
        case MealProposal.recipeTool:
            return isNamed(a["title"], in: words) && !Set(words).isDisjoint(with: ["save", "add", "keep", "put"])
        case MealProposal.shopTool:
            guard let names = try? MealProposal.shopping(from: a) else { return false }
            return names.allSatisfy { isNamed($0, in: words) }
        case BuildTools.chore:
            return isNamed(a["title"], in: words) && saysHowOften(words)
        case MemoryItem.saveTool:
            let fact = a["text"] ?? ""
            return asksToRemember(words) && !isAboutAllergy(fact) && isNamed(fact, in: words, atLeast: 0.6) && numbers(fact).isSubset(of: numbers(said))
        case ProfileBook.addTool:
            // An allergy or how someone eats, got wrong, could do harm, so those are always asked about.
            let field = (a["field"] ?? "").lowercased()
            guard ["likes", "dislikes"].contains(field), !isAboutAllergy(a["text"] ?? "") else { return false }
            let isAdding = words.contains("add") && words.contains { ["likes", "dislikes", "like", "dislike"].contains($0) }
            return (asksToRemember(words) || isAdding) && isNamed(a["text"], in: words) && isNamed(a["person"], in: words)
        // Filled in on iOS's own sheet, where all of it is seen before it goes.
        case let tool: return sends.contains(tool)
        }
    }

    /// Lights, music, heating, blinds or a scene, where an AI worked out which: whether the words told it to change
    /// something, and share a room or a thing with what it picked. "It's dark in here" only suggests it.
    /// - Parameter card: the change with the home's own names, as its card would say it.
    public static func asksAtHome(_ card: String, in said: String) -> Bool {
        let words = OfferAnswer.tidied(said)
        guard !startsWithNever(words), asksForSomething(words, verbs: homeVerbs) else { return false }
        return content(card).subtracting(homeVerbs).contains { named in words.contains { isSame($0, named) } }
    }

    private static let homeVerbs: Set<String> = [
        "turn", "switch", "dim", "brighten", "set", "make", "put", "play", "pause", "stop", "open", "close", "shut", "warm", "heat", "cool", "start", "raise", "lower", "change"
    ]

    // MARK: What it is called

    private static let light: Set<String> = [
        "the", "and", "for", "with", "from", "that", "this", "have", "has", "our", "your", "his", "her", "their", "they", "new", "event", "reminder", "reminders", "appointment", "add",
        "likes", "like", "dislikes", "are", "was", "is", "at", "on", "to", "of", "in", "my", "me", "an", "it", "be", "by", "a", "i", "s"
    ]

    private static func content(_ text: String) -> Set<String> { Set(OfferAnswer.tidied(text)).subtracting(light) }

    /// "Swim" and "swimming", "lesson" and "lessons".
    private static func isSame(_ one: String, _ other: String) -> Bool {
        if one == other { return true }
        let (short, long) = one.count < other.count ? (one, other) : (other, one)
        return short.count >= 4 && long.hasPrefix(short)
    }

    private static func isNamed(_ name: String?, in words: [String], atLeast share: Double = 0.5) -> Bool {
        let wanted = content(name ?? "")
        guard !wanted.isEmpty else { return false }
        let said = wanted.filter { word in words.contains { isSame($0, word) } }
        return Double(said.count) >= Double(wanted.count) * share
    }

    /// The words name it, and nothing else as well as they name it.
    private static func isTheOne(_ title: String?, in words: [String], others: [String]) -> Bool {
        func score(_ name: String) -> Int { content(name).filter { word in words.contains { isSame($0, word) } }.count }
        let own = score(title ?? "")
        return own > 0 && !others.contains { score($0) >= own }
    }

    // MARK: When

    private static let relative: Set<String> = ["hour", "hours", "minute", "minutes", "mins", "later", "earlier"]
    private static let hourWords = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10, "eleven": 11, "twelve": 12,
                                    "noon": 12, "midday": 12, "midnight": 12]

    /// Whether the words give this day and, where it has one, this time. A day or a time an AI filled in by itself is
    /// asked about.
    /// - Parameter was: when it was before, for a change: what the words leave alone has to stay as it was.
    private static func saysWhen(_ stamp: String?, in said: String, _ words: [String], was: Date? = nil, wasAllDay: Bool = false, now: Date, calendar: Calendar) -> Bool {
        guard let date = ProposedDate.parse(stamp, timeZone: calendar.timeZone) else { return false }
        // "In an hour", "half an hour later": worked out, and said back.
        if !relative.isDisjoint(with: words) { return true }
        let sameDay = was.map { calendar.isDate($0, inSameDayAs: date) } ?? false
        guard sameDay || saysDay(date, in: said, words, now: now, calendar: calendar) else { return false }
        if ProposedDate.isDayOnly(stamp) { return true }
        let clock = calendar.dateComponents([.hour, .minute], from: date)
        if let was, !wasAllDay, calendar.dateComponents([.hour, .minute], from: was) == clock { return true }
        let said = Set(words.compactMap { word in hourWords[word] ?? Int(word.prefix { $0.isNumber }) }.filter { (0...24).contains($0) }.map { $0 % 12 })
        let hour = (clock.hour ?? 0) % 12
        // "Quarter to ten" is in the hour before.
        return said.contains(hour) || (words.contains("to") && words.contains("quarter") && said.contains((hour + 1) % 12))
    }

    private static func saysDay(_ date: Date, in said: String, _ words: [String], now: Date, calendar: Calendar) -> Bool {
        // Which Friday "next Friday" is depends on who says it.
        guard !words.contains("next") else { return false }
        let ahead = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day ?? -1
        if ahead == 0, !Set(words).isDisjoint(with: ["today", "tonight", "evening", "afternoon", "morning"]), !words.contains("tomorrow") { return true }
        if ahead == 1, words.contains("tomorrow") { return true }
        let weekday = ProposedDate.format(date, "EEEE", calendar).lowercased()
        if (0...7).contains(ahead), words.contains(where: { $0.count >= 3 && weekday.hasPrefix($0) || $0 == weekday + "s" }) { return true }
        return CaptureReader.findDay(in: said, now: now, calendar: calendar).map { calendar.isDate($0.date, inSameDayAs: date) } ?? false
    }

    private static let weekly: Set<String> = ["mondays", "tuesdays", "wednesdays", "thursdays", "fridays", "saturdays", "sundays", "weekdays", "weekends"]

    private static func saysHowOften(_ words: [String]) -> Bool {
        words.contains { ["every", "each", "daily", "weekly", "fortnightly", "monthly", "yearly", "annually"].contains($0) || weekly.contains($0) }
    }

    // MARK: Remembering

    private static func asksToRemember(_ words: [String]) -> Bool {
        // "Do you remember what Ella likes?" asks to be told.
        guard !isQuestion(words) else { return false }
        return asksForSomething(words, verbs: ["remember", "note", "save", "keep", "record"])
            || words.starts(with: ["do", "not", "forget"]) || words.starts(with: ["make", "a", "note"])
    }

    static func isAboutAllergy(_ text: String) -> Bool {
        text.range(of: #"(?i)allerg|intoleran|coeliac|celiac|anaphyla|epipen"#, options: .regularExpression) != nil
    }

    private static func numbers(_ text: String) -> Set<String> {
        Set(text.split { !$0.isNumber }.map(String.init))
    }
}
