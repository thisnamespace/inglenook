import Foundation

/// What a question or a spoken line asks of web search (Michael's decisions of 25 Dec 2026). Set
/// phrases are the quick route: "search the web for" starts a search, and the family's own day never
/// does. Apple's on-device model decides the rest, seeing only the question and the last cleaned
/// search (`decide`), and Inglenook asks "Shall I search the web?" only when it is unsure. Without
/// the model, the phrases decide alone. A follow-up reuses only the last cleaned search.
public enum WebSearchIntent: Sendable, Hashable {
    /// Search for this, before the shield.
    case search(String)
    /// It might want the web. Ask "Shall I search the web?" and search for this on yes.
    case maybe(String)
    /// "What about under £20?": the last cleaned search with these words added, before the shield. No
    /// words is the same search again.
    case followUp(String)
    /// "Just do it", straight after a search: there is nothing new to look for, so ask before searching
    /// for the same thing again.
    case sameAgain
    /// It leans on something said before, and there is no search it could be about. Never searched for as
    /// it stands (Michael, 30 Dec 2026): the brain has the conversation, or Inglenook asks `askWhat`.
    case unclear
    /// "What did you send?"
    case whatWasSent
    /// Not for the web: Ask answers it as before.
    case none

    public static let askFirst = "Shall I search the web?"
    public static let askWhat = "What would you like me to look up?"

    /// "Shall I search again for “kids' wellies size 12”?"
    public static func askAgain(for search: String) -> String { "Shall I search again for \u{201C}\(search)\u{201D}?" }

    /// Phrases that start a search whatever else is said.
    static let firm = [
        "search the web for", "search the internet for", "search online for", "search the web", "web search for",
        "look up online", "look online for", "look it up online", "google", "search for"
    ]
    /// Phrases that start a search unless the rest is about the family's own day.
    static let everyday = [
        "look up", "find me", "find us", "any deals on", "any deals for", "deals on", "what's on sale", "what is on sale",
        "whats on sale", "where can i buy", "where can we buy", "where do i buy", "how much is", "how much are",
        "how much does", "how much do", "the price of", "price of", "prices for", "cheapest", "compare prices",
        "any offers on", "is there a sale on", "who sells", "best price for"
    ]
    /// Words that might want the web, said without a phrase above.
    static let shopping: Set<String> = [
        "deal", "deals", "offer", "offers", "sale", "discount", "voucher", "buy", "price", "prices", "shop", "shops",
        "stock", "delivery", "review", "reviews", "cheap", "cheaper", "opening", "recipe", "tickets"
    ]
    /// Words about the family's own day, which Ask answers from the calendar and reminders.
    static let ownDay: Set<String> = [
        "calendar", "diary", "reminder", "reminders", "to-do", "todo", "appointment", "appointments", "schedule",
        "gap", "slot", "busy", "meeting", "meetings", "chores", "check-in", "check-ins", "remind", "remember"
    ]
    static let ownDayPhrases = ["google meet", "zoom call", "teams call", "teams meeting", "facetime", "my call",
                                "free time", "free evening", "free morning", "free afternoon", "free day", "free slot",
                                "a time for", "a time to", "time for us", "when am i", "when are we", "what's on today",
                                "what's on tomorrow", "what's on this week", "on my list", "my list", "shopping list",
                                "meal plan", "my shopping", "check prices"]

    static func isOwnDay(_ lower: String) -> Bool {
        !Set(SearchShield.words(in: lower)).isDisjoint(with: ownDay) || ownDayPhrases.contains { lower.contains($0) }
    }

    /// Words that open an instruction to change the family's own day: "Move my Google Meet",
    /// "cancel swimming", "add milk". Ask does these, and they never search (Michael, 26 Dec 2026).
    static let commands: Set<String> = [
        "move", "reschedule", "postpone", "rearrange", "cancel", "delete", "remove", "rename", "add", "put", "schedule",
        "invite", "remind", "tick", "untick", "mark", "set", "change", "push", "shift", "create", "make", "edit",
        "update", "clear", "snooze", "complete", "accept", "decline", "share", "send", "text", "email", "message",
        "call", "ring", "plan", "note", "log", "start", "stop", "pause", "turn", "switch"
    ]
    /// Google's own apps, so "Google Meet" and "Google Calendar" aren't "google" as in "search for".
    static let googleApps: Set<String> = [
        "meet", "calendar", "calendars", "doc", "docs", "drive", "sheet", "sheets", "slides", "maps", "map", "home",
        "nest", "pixel", "photos", "chat", "classroom", "tasks", "keep", "account", "pay", "wallet", "assistant",
        "family", "fit", "forms", "mail", "gmail", "play", "tv", "lens", "translate"
    ]
    /// The words of a question only about when, such as "And Saturday?" or "what about tomorrow
    /// morning?": a follow-up to the family's own day, never a search (Michael, 26 Dec 2026).
    static let whenWords: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday", "mon", "tue", "tues", "wed",
        "thu", "thur", "thurs", "fri", "sat", "sun", "today", "tonight", "tomorrow", "yesterday", "weekend", "week",
        "fortnight", "month", "year", "next", "this", "last", "the", "on", "at", "in", "for", "by", "from", "until",
        "till", "to", "and", "or", "morning", "afternoon", "evening", "night", "lunchtime", "teatime", "noon", "midday",
        "midnight", "early", "later", "late", "then", "instead", "same", "day", "days", "time", "after", "before",
        "half", "past", "quarter", "o'clock", "am", "pm", "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december", "jan", "feb", "mar", "apr", "jun", "jul",
        "aug", "sep", "sept", "oct", "nov", "dec", "christmas", "easter", "half-term", "term", "holidays", "it", "one"
    ]
    /// What opens a question only about when.
    static let whenOpenings = ["and what about", "and how about", "what about", "how about", "and", "or", "what's on",
                               "whats on", "what is on", "anything on", "is anything on", "are we free", "am i free",
                               "is it", "and is it"]

    /// True for "And Saturday?", "what about tomorrow at 3?", "how about the 14th": a question only
    /// about when, which Ask answers from the calendar, whatever was searched before.
    static func isOnlyAboutWhen(_ bare: String) -> Bool {
        var rest = bare
        for opening in whenOpenings.sorted(by: { $0.count > $1.count }) where rest == opening || rest.hasPrefix(opening + " ") {
            rest = String(rest.dropFirst(opening.count))
            break
        }
        let words = SearchShield.words(in: rest)
        guard !words.isEmpty else { return false }
        return words.allSatisfy { word in
            whenWords.contains(word)
                || word.range(of: #"^\d{1,2}(?:st|nd|rd|th|am|pm)?$|^\d{1,2}[:.]\d{2}(?:am|pm)?$"#, options: .regularExpression) != nil
        }
    }

    /// True when the question opens with an instruction such as "move", "cancel" or "add".
    static func isCommand(_ bare: String) -> Bool {
        guard let first = SearchShield.words(in: bare).first else { return false }
        return commands.contains(first)
    }
    static let followUpStarts = ["what about", "how about", "and what about", "and", "what if", "any cheaper",
                                 "cheaper", "under", "below", "less than", "in size", "in a size", "in red", "in blue"]
    static let sentQuestions = ["what did you send", "what did you search", "what did you look up", "what was sent",
                                "what got sent", "what did you search for", "what did you just send"]

    /// What Apple's on-device model made of a question.
    public enum Need: String, Sendable, Hashable, CaseIterable {
        /// It needs current information from the web: shops, prices, opening times, what's on.
        case web
        /// It builds on the last web search: "what about under £20?".
        case followUp
        /// Inglenook can answer it on the device: the family's own day, lists, meals, or general knowledge.
        case device
        case unsure
    }

    /// Step 1, then the model, for a question in Ask, hands-free or a skill.
    /// - Parameters:
    ///   - lastSearch: the last cleaned search in this conversation. The model sees this and the
    ///     question, and nothing else.
    ///   - justSearched: the turn before this one was that search, so "just do it" is about it.
    ///   - model: Apple's on-device model, or nil when it isn't available and the phrases decide alone.
    public static func decide(_ question: String, lastSearch: String? = nil, justSearched: Bool = true,
                              model: (@Sendable (_ question: String, _ lastSearch: String?) async throws -> Need)?) async -> WebSearchIntent {
        let (quick, settled) = quickRead(question, lastSearch: lastSearch, justSearched: justSearched)
        guard !settled, let model else { return quick }
        let text = strippedOpening(SearchShield.normalised(question).trimmingCharacters(in: .whitespacesAndNewlines))
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard !text.isEmpty else { return .none }
        let need: Need
        do {
            need = try await model(text, lastSearch)
        } catch {
            return quick
        }
        // Words that don't say what they are about go with the last search, or not at all.
        let named = SearchSubject.isNamed(in: text)
        switch need {
        case .web: return named ? .search(text) : lastSearch == nil ? .unclear : .followUp(text)
        case .followUp: return lastSearch != nil ? .followUp(text) : named ? .search(text) : .unclear
        case .device: return .none
        case .unsure: return named ? .maybe(text) : lastSearch == nil ? .none : .followUp(text)
        }
    }

    /// True when the words ask for the web in so many words, such as "search the web for", so
    /// Inglenook says web search is off rather than answering some other way.
    public static func asksForTheWeb(_ question: String) -> Bool {
        let text = strippedOpening(SearchShield.normalised(question).trimmingCharacters(in: .whitespacesAndNewlines))
        let bare = text.lowercased().trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        guard !isOnlyAboutWhen(bare), !isCommand(bare) else { return false }
        return firmQuery(in: text) != nil
    }

    /// The words after a set phrase such as "search the web for", or nil without one. "google"
    /// counts only when it opens the question, and never as "Google Meet" or "Google Calendar".
    static func firmQuery(in text: String) -> String? {
        let lower = text.lowercased()
        for phrase in firm {
            guard let query = after(phrase, in: text) else { continue }
            if phrase == "google" {
                let next = SearchShield.words(in: query.lowercased()).first ?? ""
                guard lower.hasPrefix("google"), !googleApps.contains(next) else { continue }
            }
            return query
        }
        return nil
    }

    /// The phrases alone. Used when Apple's on-device model isn't available.
    /// - Parameter lastSearch: the last cleaned search in this conversation, for follow-ups.
    public static func read(_ question: String, lastSearch: String? = nil, justSearched: Bool = true) -> WebSearchIntent {
        quickRead(question, lastSearch: lastSearch, justSearched: justSearched).intent
    }

    /// The phrases, and whether they settle it. A set phrase or the family's own day settles it;
    /// shopping words, or nothing at all, leave it to the model.
    static func quickRead(_ question: String, lastSearch: String?, justSearched: Bool = true) -> (intent: WebSearchIntent, settled: Bool) {
        let read = phrases(question, lastSearch: lastSearch, justSearched: justSearched)
        // "Google it", "how much is it", "look it up": the phrase says search, and nothing says what for.
        switch read.intent {
        case .search(let words), .maybe(let words):
            guard !SearchSubject.isNamed(in: words) else { return read }
            guard lastSearch != nil else { return (.unclear, true) }
            let only = Set(SearchShield.words(in: words.lowercased()))
            return (.followUp(only.isSubset(of: ["it", "that", "this", "them", "those", "these", "up", "for", "me", "again"]) ? "" : words), true)
        default: return read
        }
    }

    private static func phrases(_ question: String, lastSearch: String?, justSearched: Bool) -> (intent: WebSearchIntent, settled: Bool) {
        var text = SearchShield.normalised(question).trimmingCharacters(in: .whitespacesAndNewlines)
        text = strippedOpening(text)
        let lower = text.lowercased()
        let bare = lower.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        if sentQuestions.contains(where: { bare.hasPrefix($0) }) { return (.whatWasSent, true) }
        if bare.isEmpty { return (.none, true) }
        // "And Saturday?", "Move my Google Meet": the family's own day, settled without the model.
        if isOnlyAboutWhen(bare) || isCommand(bare) { return (.none, true) }
        if lastSearch != nil, followUpStarts.contains(where: { bare == $0 || bare.hasPrefix($0 + " ") }),
           SearchShield.words(in: bare).count <= 8 {
            return (.followUp(text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))), true)
        }
        // "The cheapest one", "I don't mind where you get them from": about the search before, whatever
        // phrase is in it.
        if lastSearch != nil, !isOwnDay(lower), let follow = SearchFollowUp.read(bare) {
            switch follow {
            case .goAhead where justSearched: return (.sameAgain, true)
            case .again where justSearched: return (.followUp(""), true)
            case .anyWillDo(let words) where justSearched: return (.followUp(words), true)
            case .narrows: return (.followUp(text.trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))), true)
            // Said after something else since: the brain has the conversation, and knows what "it" is.
            case .goAhead, .again, .anyWillDo: return (.none, true)
            }
        }
        // "Search the web", and nothing to look for: `quickRead` makes that a question.
        if let query = firmQuery(in: text) { return (.search(query), true) }
        let words = Set(SearchShield.words(in: lower))
        for phrase in everyday {
            guard let rest = after(phrase, in: text) else { continue }
            // "find me a free evening" is the calendar's.
            if isOwnDay(lower) { return (.none, true) }
            // "how much is" keeps its words: the search is the whole question.
            let query = phrase.hasPrefix("how much") || phrase.hasPrefix("what") || phrase.hasPrefix("where")
                || phrase.hasPrefix("who") || phrase.hasPrefix("cheapest") || phrase.hasPrefix("is there")
                ? text : rest
            return (query.isEmpty ? .none : .search(query), true)
        }
        if isOwnDay(lower) { return (.none, true) }
        if !words.isDisjoint(with: shopping) { return (.maybe(text), false) }
        return (.none, false)
    }

    /// A follow-up's search: the last cleaned search and the new words. Both go through the shield again.
    public static func followUpQuery(_ words: String, lastSearch: String) -> String {
        words.isEmpty ? lastSearch : lastSearch + ", " + words
    }

    /// The answer to `askWhat`: what to look up, or nil when it is something else, such as a question about
    /// the family's own day or a change of mind.
    public static func answersWhat(_ said: String) -> String? {
        let text = strippedOpening(SearchShield.normalised(said).trimmingCharacters(in: .whitespacesAndNewlines))
            .trimmingCharacters(in: .punctuationCharacters.union(.whitespaces))
        let bare = text.lowercased()
        guard answer(said) != .no, !isOwnDay(bare), !isCommand(bare), !isOnlyAboutWhen(bare), SearchShield.words(in: bare).count <= 15,
              SearchSubject.isNamed(in: text) else { return nil }
        return firmQuery(in: text) ?? text
    }

    /// The words after a phrase, when the phrase opens the question or follows "can you" and the like.
    static func after(_ phrase: String, in text: String) -> String? {
        let lower = text.lowercased()
        guard let range = lower.range(of: phrase),
              range.lowerBound == lower.startIndex || lower[..<range.lowerBound].hasSuffix(" ") else { return nil }
        // The phrase must be near the start: "find me" in "the shop didn't find me anything" isn't a search.
        let before = SearchShield.words(in: String(lower[..<range.lowerBound]))
        guard before.count <= 3 else { return nil }
        let offset = lower.distance(from: lower.startIndex, to: range.upperBound)
        guard offset <= text.count else { return nil }
        let start = text.index(text.startIndex, offsetBy: offset)
        let rest = text[start...].trimmingCharacters(in: CharacterSet.whitespaces.union(.punctuationCharacters))
        return rest
    }

    /// "Ingle, can you please" and the like, taken off the front.
    static func strippedOpening(_ text: String) -> String {
        var t = text
        let openings = ["hey inglenook", "hey ingle", "ok inglenook", "ok ingle", "inglenook", "ingle", "please", "can you",
                        "could you", "would you", "will you", "i want you to", "i'd like you to", "go and", "quickly"]
        var changed = true
        while changed {
            changed = false
            let lower = t.lowercased()
            for opening in openings where lower.hasPrefix(opening) {
                let rest = t.dropFirst(opening.count)
                guard rest.isEmpty || rest.first.map({ !$0.isLetter }) == true else { continue }
                t = String(rest).trimmingCharacters(in: CharacterSet.whitespaces.union(CharacterSet(charactersIn: ",")))
                changed = true
                break
            }
        }
        return t
    }

    /// A spoken answer to "Shall I search the web?" or "Skip it, or search anyway?".
    public enum Answer: Sendable, Hashable {
        case yes, no
    }

    /// A no anywhere wins, so "No, don't send it" sends nothing (Michael, 26 Dec 2026). Only a plain
    /// yes searches; anything else is no answer at all, and nothing is sent.
    public static func answer(_ said: String) -> Answer? {
        let lower = said.lowercased().replacingOccurrences(of: "\u{2019}", with: "'")
        let words = SearchShield.words(in: lower)
        let text = " " + words.joined(separator: " ") + " "
        let noWords: Set<String> = ["no", "nope", "nah", "not", "don't", "dont", "never", "skip", "cancel", "stop",
                                    "wait", "hold", "shouldn't", "won't", "mustn't", "can't", "cannot", "nothing"]
        let noPhrases = [" do not ", " leave it ", " never mind ", " forget it ", " no thanks ", " not now "]
        if words.contains(where: noWords.contains) || noPhrases.contains(where: text.contains) { return .no }
        if [" search anyway ", " go ahead ", " do it ", " go on ", " yes please ", " send it ", " search it "]
            .contains(where: text.contains) {
            return .yes
        }
        guard let first = words.first else { return nil }
        if ["yes", "yeah", "yep", "sure", "ok", "okay", "please", "search", "anyway"].contains(first) { return .yes }
        return nil
    }
}
