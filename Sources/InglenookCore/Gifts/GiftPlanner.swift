import Foundation

// "What can I get Mum under £30?", answered by plain code from what Inglenook keeps: their ideas
// first, then gaps in their collection, then their likes. No brain sees any of it. A price is
// looked up only through web search's shield, and the search carries the item alone: never the
// budget, since only Apple's on-device model may see an amount (Michael, 27 Dec 2026), and never
// who it is for (`GiftPriceQuery`). What comes back is held against the budget on this device.

/// A question about what to get someone.
public struct GiftQuestion: Sendable, Hashable {
    public var who: String
    public var budgetPence: Int?

    /// Reads "What can I get Mum under £30?", "gift ideas for Sam", "what should we buy Gran for £20".
    public static func read(_ text: String) -> GiftQuestion? {
        let line = ProfileText.oneLine(text.replacingOccurrences(of: "\u{2019}", with: "'"))
            .trimmingCharacters(in: CharacterSet(charactersIn: " ?.!"))
        let budgetPattern = #"(?i)\s*,?\s*(?:under|below|less\s+than|up\s+to|for|around|about|max|maximum|no\s+more\s+than)\s+(?:£\s?\d{1,5}(?:\.\d{2})?|\d{1,5}\s?(?:pounds|quid))\b"#
        var rest = line
        var budget: Int?
        if let range = rest.range(of: budgetPattern, options: .regularExpression) {
            budget = GiftPrice.pence(in: String(rest[range]))
            rest.removeSubrange(range)
        }
        let patterns = [
            #"^(?i:what|which\s+\w+)\s+(?i:can|could|should|shall|do|might)\s+(?i:i|we)\s+(?i:get|buy|give|gift)\s+(.+?)(?:\s+(?i:for)\s+(?i:her|his|their)?\s*(?i:birthday|christmas|xmas))?$"#,
            #"^(?i:any\s+)?(?i:gift|present)\s+(?i:ideas?)\s+(?i:for)\s+(.+)$"#,
            #"^(?i:ideas?)\s+(?i:for)\s+(.+?)(?:'s)?\s+(?i:birthday|present|gift|christmas)$"#,
            #"^(?i:what)\s+(?i:to)\s+(?i:get|buy)\s+(.+)$"#
        ]
        for pattern in patterns {
            guard let who = GiftSentence.groups(pattern, rest)?.first else { continue }
            let name = GiftSentence.cleanWho(who)
            guard !name.isEmpty, !GiftSentence.pronouns.contains(name.lowercased()) else { return nil }
            return GiftQuestion(who: name, budgetPence: budget)
        }
        return nil
    }
}

/// Something in a person's collection they haven't got yet, from Collections.
public struct GiftGap: Sendable, Hashable {
    public var what: String
    public var pricePence: Int?
    /// "Lego Botanical", so the suggestion says which collection.
    public var collection: String

    public init(what: String, pricePence: Int? = nil, collection: String) {
        self.what = what
        self.pricePence = pricePence
        self.collection = collection
    }
}

public struct GiftSuggestion: Sendable, Hashable {
    public enum Kind: Sendable, Hashable {
        case idea(GiftIdea.ID)
        case gap(collection: String)
        case like(String)
    }

    public var kind: Kind
    public var what: String
    /// The price known for it, if any. Nil means it may be checked with web search.
    public var pricePence: Int?

    /// "blue scarf, £24", "Lego Botanical orchid, £30, missing from their Lego Botanical".
    public var line: String {
        let price = pricePence.map { ", " + GiftPrice.text($0) } ?? ""
        switch kind {
        case .idea: return what + price
        case .gap(let collection): return what + price + ", missing from their " + collection
        case .like(let like): return "Something to do with " + like
        }
    }
}

public enum GiftPlanner {
    public static let maxSuggestions = 6

    /// Their ideas first, then gaps in their collection, then their likes. Nothing already given
    /// or bought, nothing known to cost more than the budget, and nothing like a gift already given.
    /// - Parameters:
    ///   - gaps: from Collections, for this person.
    ///   - profileLikes: their likes in Settings, People and invites, when they are linked to a profile.
    public static func suggest(for person: GiftPerson, in book: GiftBook, budgetPence: Int?, gaps: [GiftGap] = [],
                               profileLikes: [String] = []) -> [GiftSuggestion] {
        let theirs = book.ideas(for: person.id)
        let had = theirs.filter { if case .idea = $0.status { false } else { true } }.map { GiftWords.core(of: $0.what) }
        let alreadyHad = { (what: String) in had.contains { GiftWords.same($0, GiftWords.core(of: what)) } }
        let fits = { (price: Int?) -> Bool in
            guard let budgetPence, let price else { return true }
            return price <= budgetPence
        }
        var found: [GiftSuggestion] = []
        // Ideas, newest said first; one with a known price under budget before one without.
        let ideas = theirs.filter { if case .idea = $0.status { true } else { false } }
            .filter { fits($0.pricePence) && !alreadyHad($0.what) }
            .sorted { a, b in
                if (a.pricePence != nil) != (b.pricePence != nil) { return a.pricePence != nil }
                return (a.saidAt ?? a.addedAt) > (b.saidAt ?? b.addedAt)
            }
        found += ideas.map { GiftSuggestion(kind: .idea($0.id), what: $0.described, pricePence: $0.pricePence) }
        let named = Set(found.map { GiftWords.core(of: $0.what) })
        found += gaps.filter { fits($0.pricePence) && !alreadyHad($0.what) && !named.contains(GiftWords.core(of: $0.what)) }
            .map { GiftSuggestion(kind: .gap(collection: $0.collection), what: $0.what, pricePence: $0.pricePence) }
        var seen = Set<String>()
        for like in person.likes + profileLikes {
            let text = ProfileText.oneLine(like)
            guard !text.isEmpty, seen.insert(ProfileText.folded(text)).inserted else { continue }
            found.append(GiftSuggestion(kind: .like(text), what: text, pricePence: nil))
        }
        return Array(found.prefix(maxSuggestions))
    }

    /// The answer as a few lines, said or shown after Face ID only.
    public static func answer(_ suggestions: [GiftSuggestion], for person: GiftPerson, budgetPence: Int?) -> String {
        let budget = budgetPence.map { " under " + GiftPrice.text($0) } ?? ""
        guard !suggestions.isEmpty else {
            return "I haven't any ideas for \(person.name)\(budget) yet. Tell me something they'd like, such as \u{201C}\(person.name) said they'd like a blue scarf\u{201D}."
        }
        return "For \(person.name)\(budget): " + suggestions.map(\.line).joined(separator: "; ") + "."
    }
}

/// What a price check sends, to go through web search's shield: the item, and nothing about who it
/// is for or the budget, which stays on this device.
public struct GiftPriceQuery: Sendable, Hashable {
    public var text: String

    public static func make(_ suggestion: GiftSuggestion, person: GiftPerson, size: String? = nil,
                            otherNames: [String] = []) -> GiftPriceQuery? {
        var item: String
        switch suggestion.kind {
        case .idea, .gap: item = suggestion.what
        case .like(let like): item = like + " gift"
        }
        // Never who it is for: their name, nicknames given, and "for her" and the like go.
        let names = ([person.name] + otherNames).flatMap { ProfileText.oneLine($0).split(separator: " ").map(String.init) }
            .filter { $0.count > 1 }
        for name in names {
            item = item.replacingOccurrences(of: #"(?i)\b"# + NSRegularExpression.escapedPattern(for: name) + #"(?:'s)?\b"#,
                                             with: "", options: .regularExpression)
        }
        item = item.replacingOccurrences(of: #"(?i)\b(?:for|to)\s+(?:her|him|them|my|our)\b(?:\s+\w+)?|\b(?:her|his|their)\s+"#,
                                         with: "", options: .regularExpression)
        item = item.replacingOccurrences(of: #"\s{2,}"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ,.;:-"))
        guard item.contains(where: \.isLetter) else { return nil }
        if let size, !item.lowercased().contains("size") { item += " size " + size }
        return GiftPriceQuery(text: item)
    }
}

// MARK: Suggesting before an occasion

/// A birthday on the calendar, read live and never kept: its title and day.
public struct CalendarBirthday: Sendable, Hashable {
    public var title: String
    public var date: Date

    public init(title: String, date: Date) {
        self.title = title
        self.date = date
    }

    /// "Mum" from "Mum's birthday", "Birthday: Gran", "Priya Shah's Birthday" or "Sam's 40th".
    public var personName: String? {
        let title = ProfileText.oneLine(self.title.replacingOccurrences(of: "\u{2019}", with: "'"))
        let patterns = [
            #"^(?i:birthday)\s*[:-]\s*(.+)$"#,
            #"^(.+?)(?:'s|s')\s+(?:\d{1,3}(?:st|nd|rd|th)\s+)?(?i:birthday|bday|b'day)\b.*$"#,
            #"^(.+?)(?:'s|s')\s+\d{1,3}(?:st|nd|rd|th)$"#,
            #"^(.+?)\s+(?i:birthday|bday)$"#
        ]
        for pattern in patterns {
            if let name = GiftSentence.groups(pattern, title)?.first?.trimmingCharacters(in: .whitespaces), !name.isEmpty {
                return name
            }
        }
        return nil
    }
}

/// A suggestion to think about a gift, shown in Inglenook once it is open, and never on the lock
/// screen, the widget or a notification: a gift is a surprise.
public struct GiftPrompt: Sendable, Hashable, Identifiable {
    public var id: String
    public var personID: GiftPerson.ID
    public var occasion: GiftOccasion
    public var date: Date
    public var text: String
}

public enum GiftPrompts {
    /// How long before a birthday Inglenook suggests what to get.
    public static let birthdayLeadDays = 21
    /// Christmas suggestions start on this day of November.
    public static let christmasFromDay = 15

    /// The next birthday the calendar has for someone, when its name can only mean them.
    public static func onCalendar(_ person: GiftPerson, in book: GiftBook, birthdays: [CalendarBirthday], now: Date = Date(),
                                  calendar: Calendar = .current) -> Date? {
        let today = calendar.startOfDay(for: now)
        return birthdays.filter { birthday in
            guard birthday.date >= today, let name = birthday.personName else { return false }
            return book.people(named: name).map(\.id) == [person.id]
        }.map(\.date).min()
    }

    /// The suggestions due today: three weeks before each birthday, from the calendar or added in
    /// gifts, and from mid-November for Christmas, for everyone with an idea. One you dismissed
    /// doesn't come back that year.
    public static func due(_ book: GiftBook, calendarBirthdays: [CalendarBirthday] = [], now: Date = Date(),
                           calendar: Calendar = .current) -> [GiftPrompt] {
        let today = calendar.startOfDay(for: now)
        var prompts: [GiftPrompt] = []
        var birthdays: [GiftPerson.ID: Date] = [:]
        for person in book.people {
            if let birthday = person.birthday { birthdays[person.id] = birthday.next(after: today, calendar: calendar) }
        }
        for event in calendarBirthdays {
            guard let name = event.personName else { continue }
            let matches = book.people(named: name)
            guard matches.count == 1 else { continue }
            let day = calendar.startOfDay(for: event.date)
            guard day >= today else { continue }
            if let known = birthdays[matches[0].id], known <= day { continue }
            birthdays[matches[0].id] = day
        }
        for (id, day) in birthdays {
            guard let person = book.person(id),
                  let days = calendar.dateComponents([.day], from: today, to: day).day, (0...birthdayLeadDays).contains(days) else { continue }
            let key = "birthday-\(id.uuidString)-\(calendar.component(.year, from: day))"
            guard !book.dismissedPrompts.contains(key) else { continue }
            let when = days == 0 ? "today" : days == 1 ? "tomorrow" : days % 7 == 0 ? "in \(days / 7) week\(days == 7 ? "" : "s")" : "in \(days) days"
            prompts.append(GiftPrompt(id: key, personID: id, occasion: .birthday, date: day,
                                      text: "\(person.name)'s birthday is \(when). \(ideasLine(book, person))"))
        }
        // Christmas, from mid-November until the day.
        let year = calendar.component(.year, from: today)
        if let start = calendar.date(from: DateComponents(year: year, month: 11, day: christmasFromDay)),
           let christmas = calendar.date(from: DateComponents(year: year, month: 12, day: 25)),
           today >= start, today <= christmas {
            for person in book.people {
                let ideas = book.ideas(for: person.id)
                let givenThisYear = ideas.contains { idea in
                    guard idea.status.occasion == .christmas, let date = idea.status.date else { return false }
                    return calendar.component(.year, from: date) == year
                }
                guard !ideas.isEmpty || !person.likes.isEmpty, !givenThisYear else { continue }
                let key = "christmas-\(person.id.uuidString)-\(year)"
                guard !book.dismissedPrompts.contains(key) else { continue }
                prompts.append(GiftPrompt(id: key, personID: person.id, occasion: .christmas, date: christmas,
                                          text: "Christmas for \(person.name). \(ideasLine(book, person))"))
            }
        }
        return prompts.sorted { $0.date == $1.date ? $0.text < $1.text : $0.date < $1.date }
    }

    static func ideasLine(_ book: GiftBook, _ person: GiftPerson) -> String {
        let count = book.ideas(for: person.id).filter { if case .idea = $0.status { true } else { false } }.count
        switch count {
        case 0: return "No ideas yet: see what to get."
        case 1: return "1 idea saved: see what to get."
        default: return "\(count) ideas saved: see what to get."
        }
    }

    public static func dismiss(_ prompt: GiftPrompt, in book: inout GiftBook) {
        book.dismissedPrompts.insert(prompt.id)
    }
}
