import Foundation

// Stories, said or typed in the conversation (asked for by Michael, 30 Dec 2026), read by plain code on the device
// before any brain is asked: "Add to Ella's story: she sang to the ducks today", "What did Gran say about the
// beach?", "A year ago today". What it reads here goes to no brain, and the turn isn't kept with the conversation or
// told to one later. Anything it doesn't wholly understand goes on as usual.

/// Which story was meant.
public enum StoryTarget: Sendable, Hashable {
    /// One child's, yours, or a pair's.
    case of([FamilyProfile.ID])
    case family
    case titled(FamilyStory.ID)
    /// Another adult in People, whose own yes it needs.
    case anotherAdult
    /// Someone who isn't in People.
    case stranger(String)
}

/// A moment as it was said, before it is kept.
public struct StoryDraft: Sendable, Hashable {
    public var target: StoryTarget
    public var words: String
    public var saidBy: String
    /// Nil when it was some time ago and it isn't clear when.
    public var when: String?

    public init(target: StoryTarget, words: String, saidBy: String = "", when: String?) {
        self.target = target
        self.words = words
        self.saidBy = saidBy
        self.when = when
    }
}

public enum StoriesAsk: Sendable, Hashable {
    case add(StoryDraft)
    /// "What did Gran say about the beach?"
    case said(by: String, about: String)
    /// "A year ago today", for everyone or one child.
    case lookBack(FamilyProfile.ID?)
    /// "Read me Ella's story."
    case open(StoryTarget)
    /// These three are about the moment the last turn was about.
    case quiet
    case takeOut
    case reword(String)

    /// - Parameters:
    ///   - people: everyone in People.
    ///   - owner: whose device this is, for "my story".
    ///   - visitors: the names of people who visit, so that who said something is kept as the family writes it.
    ///   - follows: the turn before was about a moment, so "that" means something.
    public static func read(_ text: String, people: [FamilyProfile], owner: FamilyProfile.ID?, visitors: [String], book: StoryBook, follows: Bool,
                            now: Date, calendar: Calendar) -> StoriesAsk? {
        guard text.count <= 1_200 else { return nil }
        let line = ProfileText.oneLine(text.replacingOccurrences(of: "\u{2019}", with: "'"))
        guard !line.isEmpty else { return nil }
        let who = Who(people: people, owner: owner, visitors: visitors, book: book)
        if follows, let about = aboutThat(line) { return about }
        if let draft = adding(line, who, now: now, calendar: calendar) { return .add(draft) }
        if let target = opening(line, who) { return .open(target) }
        // Without a story there is nothing to find or to look back at here, and the question is about something else.
        guard !book.stories.isEmpty else { return nil }
        return saying(line, book: book) ?? looking(line, who)
    }

    /// The same, with everyone a vault knows.
    public static func read(_ text: String, in vault: Vault, follows: Bool, now: Date, calendar: Calendar) -> StoriesAsk? {
        read(text, people: vault.profiles.people, owner: vault.profiles.owner, visitors: vault.visitors.people.map(\.name), book: vault.stories,
             follows: follows, now: now, calendar: calendar)
    }

    struct Who {
        let people: [FamilyProfile]
        let owner: FamilyProfile.ID?
        let visitors: [String]
        let book: StoryBook

        private static func called(_ person: FamilyProfile) -> [String] {
            let first = person.name.split(separator: " ").first.map(String.init) ?? person.name
            return ([person.name, first] + person.alsoCalled).filter { !$0.isEmpty }
        }

        func person(_ name: String) -> FamilyProfile? {
            let wanted = ProfileText.folded(name)
            let found = people.filter { person in Self.called(person).contains { ProfileText.folded($0) == wanted } }
            return found.count == 1 ? found[0] : nil
        }

        /// Whose "X's story" is: a title already there, the family's, yours, or one or more people's by name.
        func target(_ name: String) -> StoryTarget? {
            let name = name.trimmingCharacters(in: .whitespaces), folded = ProfileText.folded(name)
            let titled = book.stories.first { story in
                let title = ProfileText.folded(story.title)
                return [folded, folded + " story", folded + "'s story"].contains(title)
            }
            if let titled { return .titled(titled.id) }
            if ["our", "the family", "the family's", "family", "our family", "our family's", "everyone's", "everyone"].contains(folded) { return .family }
            if folded == "my" { return owner.map { StoryTarget.of([$0]) } }
            let names = folded.replacingOccurrences(of: ", ", with: " and ").components(separatedBy: " and ")
            let found = names.compactMap { person($0) }
            guard found.count == names.count else {
                let looksLikeAName = names.count == 1 && name.first?.isUppercase == true && name.split(separator: " ").count < 4
                return looksLikeAName ? .stranger(name) : nil
            }
            return found.allSatisfy { $0.stage == .child || $0.id == owner } ? .of(found.map(\.id)) : .anotherAdult
        }

        /// Who a line says said it: "Gran said the sea was colder". Empty when it doesn't.
        func speaker(of words: String, in target: StoryTarget) -> String {
            let pattern = #"(?i)^(.{2,40}?)\s+(?:said|says|told\s+(?:us|me|her|him|them|everyone)|asked|shouted|whispered|called)\b"#
            guard let named = CollectionReading.groups(pattern, words)?.first else { return "" }
            let folded = ProfileText.folded(named)
            if let known = person(named) { return known.name }
            if let visitor = visitors.first(where: { ProfileText.folded($0) == folded || Visitor.shortName(of: $0).map(ProfileText.folded) == folded }) { return visitor }
            if let died = book.remembered.first(where: { ProfileText.folded($0.name) == folded }) { return died.name }
            if ["she", "he", "they"].contains(folded) {
                guard case .of(let ids) = target, ids.count == 1 else { return "" }
                return people.first { $0.id == ids[0] }?.name ?? ""
            }
            let first = folded.split(separator: " ").first.map(String.init) ?? ""
            guard Self.kin.contains(first), folded.split(separator: " ").count < 3 else { return "" }
            return named.prefix(1).uppercased() + named.dropFirst()
        }

        private static let kin: Set<String> = ["gran", "granny", "grandma", "grandad", "granddad", "grandpa", "gramps", "nana", "nan", "nanny", "pops", "mum", "mummy",
                                               "dad", "daddy", "auntie", "aunty", "aunt", "uncle", "cousin"]
    }

    private static func groups(_ pattern: String, _ line: String) -> [String]? { CollectionReading.groups("(?i)" + pattern, line) }
    private static func has(_ pattern: String, _ line: String) -> Bool { line.range(of: "(?i)" + pattern, options: .regularExpression) != nil }

    private static let story = #"(?:story|journey|memories|memory\s+book)"#

    // MARK: Adding

    private static func adding(_ line: String, _ who: Who, now: Date, calendar: Calendar) -> StoryDraft? {
        // "Add to Ella's story: she sang to the ducks today."
        let into: String = #"^(?:please\s+)?(?:can\s+you\s+)?(?:add|put|write|keep)\s+(?:this\s+)?(?:to|in|into)\s+(.{2,60}?)(?:'s?)?\s+"# + story
            + #"\s*[:,.-]*\s*(?:that\s+)?(.{2,})$"#
        if let found = groups(into, line), found.count == 2, let target = who.target(found[0]) { return made(found[1], target, who, now: now, calendar: calendar) }

        // "Put she sang to the ducks in Ella's story."
        let last: String = #"^(?:please\s+)?(?:can\s+you\s+)?(?:add|put|write|keep)\s+(?:that\s+)?(.{3,}?)\s+(?:to|in|into)\s+(\S{2,20}?(?:\s+and\s+\S{2,20}?)?)(?:'s?)?\s+"# + story
            + #"\s*[.!]?$"#
        if let found = groups(last, line), found.count == 2, !has(#"^(?:this|that|it|these|those|a|the)$"#, found[0]), let target = who.target(found[1]) {
            return made(found[0], target, who, now: now, calendar: calendar)
        }

        // "Add to Our summer 2026: we found a crab." Only a title that is there.
        let titled: String = #"^(?:please\s+)?(?:add|put)\s+(?:to|in|into)\s+([^:]{2,60}):\s*(.{2,})$"#
        if let found = groups(titled, line), found.count == 2, case .titled(let id)? = who.target(found[0]) {
            return made(found[1], .titled(id), who, now: now, calendar: calendar)
        }
        return nil
    }

    private static func made(_ words: String, _ target: StoryTarget, _ who: Who, now: Date, calendar: Calendar) -> StoryDraft {
        let read = when(in: words, now: now, calendar: calendar)
        let left = read.left.trimmingCharacters(in: CharacterSet(charactersIn: " ,"))
        let kept = left.contains(where: \.isLetter) ? left : words
        return StoryDraft(target: target, words: kept.prefix(1).uppercased() + kept.dropFirst(), saidBy: who.speaker(of: kept, in: target), when: read.when)
    }

    /// When a line says it was: "in July 2019", "in 2019", "three years ago", or a day as a first is read. Nil for some
    /// time ago with nothing to say when, so that it is asked rather than put down as today.
    static func when(in words: String, now: Date, calendar: Calendar) -> (when: String?, left: String) {
        let today = MealDay.stamp(now, calendar: calendar)
        let year = Int(today.prefix(4)) ?? 0, thisMonth = Int(today.dropFirst(5).prefix(2)) ?? 1
        let months = ["jan", "feb", "mar", "apr", "may", "jun", "jul", "aug", "sep", "oct", "nov", "dec"]
        let month: String = #"(jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|sept?(?:ember)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)"#
        func two(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }
        func number(_ name: String) -> Int? { months.firstIndex(of: String(name.lowercased().prefix(3))).map { $0 + 1 } }
        // At the start or the end only, as a first's day is taken out.
        func without(_ pattern: String) -> String {
            words.replacingOccurrences(of: #"(?i)(?:^"# + pattern + #"[,:]?\s+|[,]?\s+"# + pattern + #"[.!]*$)"#, with: "", options: .regularExpression)
        }

        let dated: String = #"on\s+(?:the\s+)?(\d{1,2})(?:st|nd|rd|th)?\s+(?:of\s+)?"# + month + #",?\s+((?:19|20)\d{2})"#
        if let found = groups(#"\b"# + dated + #"\b"#, words), found.count == 3, let day = Int(found[0]), let named = number(found[1]) {
            let when = found[2] + "-" + two(named) + "-" + two(day)
            if StoryWhen.start(when, calendar: calendar) != nil, when <= today { return (when, without(dated)) }
        }
        let monthly: String = #"(?:back\s+)?in\s+"# + month + #"(?:,?\s+((?:19|20)\d{2}))?"#
        if let found = groups(#"\b"# + monthly + #"\b"#, words), found.count == 2, let named = number(found[0]) {
            let which = Int(found[1]) ?? (named > thisMonth ? year - 1 : year)
            let when = "\(which)-" + two(named)
            if when <= today { return (when, without(monthly)) }
        }
        let yearly: String = #"(?:back\s+)?in\s+((?:19|20)\d{2})"#
        if let found = groups(#"\b"# + yearly + #"\b"#, words), let which = found.first, which <= today { return (which, without(yearly)) }

        let numbers = ["a": 1, "one": 1, "two": 2, "three": 3, "four": 4, "five": 5, "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
        let ago: String = #"(a|one|two|three|four|five|six|seven|eight|nine|ten|\d{1,2})\s+years?\s+ago"#
        if let found = groups(#"\b"# + ago + #"\b"#, words), let said = found.first?.lowercased(), let count = numbers[said] ?? Int(said) {
            return ("\(year - count)", without(ago))
        }
        if has(#"\blast\s+year\b"#, words) { return ("\(year - 1)", without(#"last\s+year"#)) }
        // The season is worth keeping in the words: only the year is put down.
        for (season, ends) in [("spring", 5), ("summer", 8), ("autumn", 11)] where has(#"\blast\s+"# + season + #"\b"#, words) {
            return ("\(ends < thisMonth ? year : year - 1)", words)
        }
        let long: String = #"\b(?:used\s+to|once|years\s+ago|long\s+ago|a\s+long\s+time\s+ago|last\s+(?:winter|christmas|easter)|when\s+(?:\w+\s+){1,3}(?:was|were)|as\s+a\s+(?:baby|child|girl|boy))\b"#
        if has(long, words) { return (nil, words) }
        let read = FirstsAsk.day(in: words, now: now, calendar: calendar)
        return (MealDay.stamp(read.day, calendar: calendar), read.left)
    }

    // MARK: Asking

    private static func saying(_ line: String, book: StoryBook) -> StoriesAsk? {
        let pattern: String = #"^what\s+(?:did|does|has)\s+(.{2,40}?)\s+(?:say|said|tell\s+(?:us|me))(?:\s+about\s+(.{2,}?))?\s*\??$"#
        guard let found = groups(pattern, line), found.count == 2 else { return nil }
        // Only someone who has said something in a story. "What did the school say?" is about something else.
        guard !book.find(saidBy: found[0], about: "").isEmpty else { return nil }
        return .said(by: found[0], about: found[1])
    }

    private static func looking(_ line: String, _ who: Who) -> StoriesAsk? {
        let ago: String = #"(?:(?:a|one)\s+year\s+ago(?:\s+today)?|this\s+time\s+last\s+year|on\s+this\s+day(?:\s+last\s+year)?)\s*[?.]?$"#
        let all: String = #"^(?:(?:what|where)\s+(?:happened|was\s+happening|were\s+we(?:\s+doing)?|did\s+we\s+do)\s+)?"# + ago
        if has(all, line) { return .lookBack(nil) }
        let one: String = #"^what\s+was\s+(.{2,40}?)\s+(?:doing|up\s+to|like)\s+"# + ago
        guard let name = groups(one, line)?.first, let child = who.person(name), child.stage == .child,
              who.book.stories.contains(where: { $0.people.contains(child.id) }) else { return nil }
        return .lookBack(child.id)
    }

    private static func opening(_ line: String, _ who: Who) -> StoryTarget? {
        let pattern: String = #"^(?:please\s+)?(?:can\s+(?:you|we|i)\s+)?(?:read|play|show|open|hear|see|tell)(?:\s+(?:me|us))?\s+(.{2,60}?)(?:'s?)?\s+"# + story + #"\s*[?.!]?$"#
        guard let name = groups(pattern, line)?.first, let target = who.target(name) else { return nil }
        // "Tell us a story" and "Read Goldilocks' story" are about something else.
        switch target {
        case .of, .family, .titled: return target
        case .anotherAdult, .stranger: return nil
        }
    }

    // MARK: That one

    private static func aboutThat(_ line: String) -> StoriesAsk? {
        if has(#"^(?:please\s+)?(?:don't|do\s+not|never)\s+(?:ever\s+)?(?:bring|mention|show|play)\s+(?:(?:me|us)\s+)?(?:that|this|it)(?:\s+one)?(?:\s+up)?(?:\s+to\s+(?:me|us))?\s+again\b"#, line) { return .quiet }
        if has(#"^(?:please\s+)?take\s+(?:that|it|this)(?:\s+one)?\s+(?:back\s+)?out(?:\s+of\s+.{2,60}?story)?\s*[.!]?$"#, line) { return .takeOut }
        let change: String = #"^(?:no,?\s+)?(?:please\s+)?(?:change|make)\s+(?:that|it)\s+(?:to|say)\s*[:,]?\s*(.{2,})$"#
        if let words = groups(change, line)?.first { return .reword(words.prefix(1).uppercased() + words.dropFirst()) }
        return nil
    }
}

extension StoryBook {
    /// The story a target means: the plain one of those people before one for a time of its own.
    public func story(for target: StoryTarget) -> FamilyStory? {
        func best(_ found: [FamilyStory]) -> FamilyStory? { found.first { $0.from == nil } ?? found.last }
        switch target {
        case .titled(let id): return story(id)
        case .family: return best(stories.filter(\.isFamily))
        case .of(let people): return best(stories.filter { !$0.isFamily && Set($0.people) == Set(people) })
        case .anotherAdult, .stranger: return nil
        }
    }

    /// The same, begun if there is none yet, so that adding to one is the only thing to say.
    public mutating func storyToAddTo(_ target: StoryTarget, profiles: ProfileBook, now: Date) throws -> FamilyStory {
        if let story = story(for: target) { return story }
        switch target {
        case .of(let ids):
            let names = ids.compactMap { profiles.profile($0)?.name }
            return try start("\(Possessive.of(VisitWords.list(names))) story", of: ids, profiles: profiles, now: now)
        case .family: return try start(StoryWords.ours, of: [], isFamily: true, profiles: profiles, now: now)
        case .titled: throw StoryProblem.gone
        case .anotherAdult, .stranger: throw StoryProblem.anotherAdult
        }
    }

    /// What someone said, by who they are and what it was about, the latest first. Asked for, so nothing is left out
    /// but what was asked not to be brought up again.
    public func find(saidBy name: String, about: String) -> [StoryMoment] {
        let wanted = ProfileText.folded(name).split(separator: " ").map(String.init), subject = FirstsWords.subject(about)
        guard !wanted.isEmpty else { return [] }
        return moments.filter { moment in
            let speaker = ProfileText.folded(moment.saidBy)
            // "Gran" is Gran Ottilie too, but "Auntie Jo" isn't Auntie Robin.
            let isThem = speaker == wanted.joined(separator: " ") || (wanted.count == 1 && speaker.split(separator: " ").map(String.init).contains(wanted[0]))
            guard !speaker.isEmpty, isThem, !isHushed(moment) else { return false }
            let words = Set(DistressCheck.normalise(moment.title + " " + moment.words).split(separator: " ").map(String.init))
            return subject.allSatisfy { !$0.isDisjoint(with: words) }
        }
        .sorted { ($0.when, $0.id.uuidString) > ($1.when, $1.id.uuidString) }
    }
}
