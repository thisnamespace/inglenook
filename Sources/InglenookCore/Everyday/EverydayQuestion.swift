import Foundation

// Everyday questions (Michael, 31 Dec 2026). Ask has two lanes in the same box, and plain code chooses. The family's lane
// is what reads the calendar and the lists and can propose a change. The everyday lane is for anything else, such as a
// recipe, homework or a link: it is never given anything of the family's, so it can't read it or change it
// (`EverydayRequest`). When the words are plainly about the family they stay with the family's lane, and where plain
// code gets that wrong the other way, the AI says so and the family's lane answers instead.

public enum EverydayQuestion {
    public enum Lane: String, Sendable, Equatable {
        case family, everyday
    }

<<<<<<< HEAD
    /// Whether words may be looked at for the everyday lane at all. Siri's and a Shortcut's never are. Words pasted into
    /// the conversation's own box may be, and still may when sent again.
    /// - Parameter pastedHere: the same words were pasted into the box and were in the everyday lane.
    public static func mayEnter(handedOver: Bool, from way: ThreadWay, pastedHere: Bool) -> Bool {
        !handedOver || way == .reply || pastedHere
    }
=======
    /// Somewhere to start that has nothing to do with the family, on an empty page where Claude answers.
    public static let starters = [
        "Give me a recipe for flapjacks",
        "How do I get a red wine stain out of a carpet?",
        "Explain how a rainbow forms",
        "Write a short thank-you note for a present",
    ]
>>>>>>> origin/feat/chat-photos

    /// - Parameters:
    ///   - names: everyone in the family and who visits, by every name they go by (`Vault.everydayNames`).
    ///   - previous: the lane of the turn before this one, or nil for the first.
    ///   - before: what that turn said, for `AskedForChange`.
    public static func lane(_ said: String, names: [String], previous: Lane? = nil,
                            before: AskedForChange.Before = AskedForChange.Before()) -> Lane {
        let line = plain(said)
        if names.contains(where: { isNamed($0, in: said) }) { return .family }
        if asksOfTheirOwn(line) { return .family }
        if AskedForChange.read(said, after: before) == .change, !isOnlyWords(line) { return .family }
        if let previous, isFollowUp(line) { return previous }
        return .everyday
    }

    /// Lower case, straight apostrophes, single spaces.
    private static func plain(_ said: String) -> String {
        said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }

    private static func has(_ pattern: String, _ line: String) -> Bool {
        line.range(of: pattern, options: .regularExpression) != nil
    }

    /// Names that are also ordinary words. These count only with a capital, and as the first word only as "Mark's".
    private static let alsoWords: Set<String> = [
        "will", "may", "june", "april", "summer", "hope", "grace", "mark", "rose", "bill", "art", "bob", "sue", "pat",
        "rich", "frank", "penny", "joy", "faith", "holly", "ivy", "lily", "daisy", "robin", "drew", "miles", "max"
    ]

    static func isNamed(_ name: String, in said: String) -> Bool {
        let name = ProfileText.oneLine(name)
        guard name.count >= 2, name.lowercased() != "me" else { return false }
        // "Zoe" is "Zoë" typed without its accent.
        let said = said.folding(options: .diacriticInsensitive, locale: nil)
        let bare = name.folding(options: .diacriticInsensitive, locale: nil)
        let word = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: bare) + #"(?![\p{L}\p{N}])"#
        guard alsoWords.contains(name.lowercased()) else {
            return said.range(of: word, options: [.regularExpression, .caseInsensitive]) != nil
        }
        // "Mark's" or "Miles'" at the start is someone's.
        let owning = "^" + word + #"(?:['\u2019]s(?![\p{L}\p{N}])|(?<=s)['\u2019](?![\p{L}\p{N}]))"#
        var from = said.startIndex
        while let range = said.range(of: word, options: .regularExpression, range: from..<said.endIndex) {
            if range.lowerBound != said.startIndex || has(owning, said) { return true }
            from = range.upperBound
        }
        return false
    }

    private static let when = "(?:today|tonight|tomorrow|this (?:morning|afternoon|evening|week|weekend|month)|next (?:week|weekend|month)|(?:on )?(?:mon|tues|wednes|thurs|fri|satur|sun)day|at the weekend)"

    /// Words about the family's own day, lists, money and home.
    private static let own: [String] = [
        // "My calendar", "our shopping list", "my stamp collection". "My" alone isn't the family's.
        #"\b(?:my|our) (?:\w+ )?(?:day|week|weekend|calendar|diary|reminders?|to[- ]?dos?|tasks?|lists?|meal plan|meals|chores?|bills?|budget|spending|savings|money|bank balance|collections?|holiday|trip|appointments?|events?|schedule|plans?|family)\b"#,
        #"\b(?:shopping|to[- ]?do|packing|wish) list\b"#,
        #"\b(?:on|off) the list\b"#,
        #"\b(?:meal plan|chore chart)\b"#,
        #"\b(?:are|am) (?:we|i) (?:free|busy|doing|going|due|seeing|having)\b"#,
        #"\b(?:have|has) (?:i|we) got\b"#,
        #"\b(?:i've|we've|i have|we have) got on\b"#,
        #"\b(?:do|did|have) (?:i|we) (?:have|need) (?:on|to do|to pay|to buy|anything on)\b"#,
        #"\bdo we have (?:any|enough)\b"#,
        #"\bdid (?:i|we) (?:pay|spend|buy|book)\b"#,
        #"\bhow much (?:have|did) (?:i|we) (?:spent|spend|got left)\b"#,
        #"^(?:and )?(?:what's|what is|whats|anything|is anything|is there anything) (?:\w+ )?on(?: "# + when + #")?[?.!]*$"#,
        #"\b(?:what's|what is|whats) (?:on )?for (?:dinner|tea|lunch|breakfast|supper)\b"#,
        #"\b(?:when|what time|where) (?:is|are) (?:my|our)\b"#,
        #"\bwho(?:'s| is) (?:home|in|picking|collecting|dropping|cooking|doing the)\b"#,
        #"\bis (?:anyone|everyone|somebody|anybody) (?:home|in)\b"#,
        #"\b(?:remind me|what did i ask|did i remember)\b"#,
        #"\b(?:next|my) (?:appointment|event)\b"#,
        #"\b(?:turn|switch) (?:on|off) the (?:\w+ )?(?:light|lights|lamp|heating|tv|fan)\b"#,
        #"\b(?:at home) (?:on|off|right now)\b"#
    ]

    private static let ownExpressions = own.compactMap { try? NSRegularExpression(pattern: $0) }
    private static let wordsOnlyExpressions = wordsOnly.compactMap { try? NSRegularExpression(pattern: $0) }

    private static func found(_ expressions: [NSRegularExpression], in line: String) -> Bool {
        let whole = NSRange(line.startIndex..., in: line)
        return expressions.contains { $0.firstMatch(in: line, range: whole) != nil }
    }

    private static func asksOfTheirOwn(_ line: String) -> Bool {
        found(ownExpressions, in: line)
    }

    /// Wording, lists and sums that read as an instruction but change nothing of the family's: "Write an email to my
    /// landlord", "Give me a list of films", "Turn 20 miles into kilometres".
    private static let wordsOnly: [String] = [
        #"\b(?:write|draft|compose|reword|rewrite|rephrase|phrase|word|proofread|translate|summarise|summarize)\b"#,
        #"\b(?:give|make|write|create|get|suggest|share|tell) (?:me |us )?(?:a|an|some) (?:\w+ )?(?:list of|recipe|joke|story|poem|idea|ideas|example|quiz|riddle)\b"#,
        #"\b(?:fix|check|correct|improve|tidy|shorten|sort|clean)\b.*\b(?:sentence|paragraph|grammar|code|spelling|formula|wording|email|letter|essay|numbers|script)\b"#,
        #"\b(?:turn|change|convert)\b.*\b\d[\d.,]*\b.*\b(?:into|in|to)\b"#,
        #"\bturn\b.*\binto\b"#,
        #"\bplan\b.*\b(?:itinerary|a trip to|days? in|visit to)\b"#,
        #"\bhelp (?:me|us) (?:to )?(?:understand|with|phrase|word|write|reply|decide|choose|learn|revise|fix|sort out)\b"#,
        #"\bsave (?:money|energy|water|time)\b"#,
        // "Remove a red wine stain from a carpet" is a job about the house, which is asked how to do.
        #"\b(?:remove|get rid of|fix|replace|clear|clean|unblock|mend|repair)\b.*\b(?:stain|tap|toilet|drain|sink|radiator|washer|limescale|mould|carpet|chain|fuse|screen|printer|wifi|router)\b"#
    ]

    private static func isOnlyWords(_ line: String) -> Bool {
        // Unless it says it is for one of their own things.
        found(wordsOnlyExpressions, in: line) && !has(#"\b(?:calendar|diary|reminders?|shopping list|to[- ]?do)\b"#, line)
    }

    /// "Which one?", "And in London?", "Yes please": it says nothing on its own, so it stays where the talk was.
    private static func isFollowUp(_ line: String) -> Bool {
        if has(#"^(?:and|or|but|so|then|also|what about|how about|what if|which|why|how so|how come|yes|yeah|yep|no|ok|okay|sure|please|go on|tell me more|more|again|another|can you explain|explain)\b"#, line) {
            return line.split(separator: " ").count <= 10
        }
        // "Is it open?", "Make that shorter".
        return line.split(separator: " ").count <= 6 && has(#"\b(?:it|that|those|these|them|they|one|ones|he|she|there)\b"#, line)
    }

    /// The words are a web link and nothing else, or next to nothing else.
    public static func isLink(_ said: String) -> Bool {
        let words = said.split(whereSeparator: \.isWhitespace)
        return words.count <= 3 && words.contains { $0.hasPrefix("https://") || $0.hasPrefix("http://") }
    }

    /// The question could do with today's web, so with web search off the way to switch it on is offered under the
    /// answer.
    public static func wantsTheWeb(_ said: String) -> Bool {
        let line = plain(said)
        if line.contains("http://") || line.contains("https://") || WebSearchIntent.asksForTheWeb(said) { return true }
        if has(#"\b(?:latest|news|score|scores|result|results|price|prices|how much|cheapest|near me|nearby|opening (?:times|hours)|today|tonight|tomorrow|this week|this weekend|this year|right now|currently)\b"#, line) { return true }
        if case .search = WebSearchIntent.read(said) { return true }
        return false
    }
}

extension Vault {
    /// Every name the everyday lane must not be asked about: the family's and visitors', by each name they go by.
    public var everydayNames: [String] {
        let family = profiles.people.filter { !ProfileBook.isUntouchedPlaceholder($0) }.flatMap { [$0.name] + $0.alsoCalled }
        let visiting = visitors.people.flatMap { [$0.name] + (Visitor.shortName(of: $0.name).map { [$0] } ?? []) }
        let all = family + people + visiting
        // "Sam" of "Sam Okafor".
        return all + all.compactMap { $0.split(separator: " ").count > 1 ? Visitor.shortName(of: $0) : nil }
    }
}
