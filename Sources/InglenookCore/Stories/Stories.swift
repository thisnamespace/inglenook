import Foundation

// Stories (asked for by Michael, 30 Dec 2026): one gentle timeline for a child, for you or for the family, made of
// moments in chapters. It grows from Firsts, and keeps the same promises: plain code, no AI needed, and nothing
// worked out about anyone. No count beside a name, no comparison, and nothing about what should have happened.
//
// The words are the family's own. Where nobody said anything, a moment is its day and its picture and no more. A
// picture is only ever named, never copied: it is read live from where it is kept, and if it has gone the words stay.
//
// In the vault and nowhere else. No brain off the device is shown one, and it is never on the Board, a widget, a
// notification, the home or an AI app on the Mac. Nothing is learned from it.

/// When a moment was: a day, or only a month or a year where that is all anyone knows. "2026-07-14", "2026-07" or "2026".
public enum StoryWhen {
    public enum Exactness: String, Sendable, CaseIterable, Identifiable {
        case day, month, year

        public var id: String { rawValue }

        public var label: String {
            switch self {
            case .day: "The day"
            case .month: "Only the month"
            case .year: "Only the year"
            }
        }
    }

    public static func exactness(_ when: String) -> Exactness { when.count == 4 ? .year : when.count == 7 ? .month : .day }

    public static func of(_ date: Date, _ exactness: Exactness, calendar: Calendar) -> String {
        let day = MealDay.stamp(date, calendar: calendar)
        switch exactness {
        case .day: return day
        case .month: return String(day.prefix(7))
        case .year: return String(day.prefix(4))
        }
    }

    /// The first day of it, or nil when it isn't a day, a month or a year.
    public static func start(_ when: String, calendar: Calendar) -> Date? {
        guard [4, 7, 10].contains(when.count) else { return nil }
        return MealDay.date(when + String("-01-01".suffix(10 - when.count)), calendar: calendar)
    }

    static func isToCome(_ when: String, now: Date, calendar: Calendar) -> Bool {
        when > String(MealDay.stamp(now, calendar: calendar).prefix(when.count))
    }

    /// Whether it falls between two others, each as exactly as it is known.
    static func isBetween(_ when: String, _ from: String?, _ until: String?) -> Bool {
        func compare(_ other: String, _ fits: (String, String) -> Bool) -> Bool {
            let length = min(when.count, other.count)
            return fits(String(when.prefix(length)), String(other.prefix(length)))
        }
        let afterStart = from.map { compare($0, >=) } ?? true, beforeEnd = until.map { compare($0, <=) } ?? true
        return afterStart && beforeEnd
    }
}

/// What a moment is, only so that it can be shown and gathered with others like it.
public enum StoryKind: String, Codable, Sendable, CaseIterable {
    case first, birthday, dayOut, visit, said, other

    /// One kept by a newer version, of a kind this one doesn't have, is something else.
    public init(from decoder: Decoder) throws {
        self = StoryKind(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .other
    }
}

/// Which picture goes with a moment, by where it is kept. Never the picture.
public struct StoryPicture: Codable, Sendable, Hashable {
    public enum Place: String, Codable, Sendable {
        /// This person's own Photos library, by Photos' own identifier.
        case photos
        /// The home this phone is linked to.
        case home
    }

    public let place: Place
    public let id: String

    public init(_ place: Place, id: String) {
        self.place = place
        self.id = id
    }

    /// Whether it may be drawn again into something printed or saved. A photo from the home belongs to both adults, and
    /// is never written down.
    public var mayLeave: Bool { place == .photos }
}

/// One moment: when it was, the words, who said them, and a picture if one was chosen.
public struct StoryMoment: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 80
    public static let maxWordsLength = 800
    public static let maxNameLength = 40

    public internal(set) var id: UUID
    public internal(set) var storyID: FamilyStory.ID
    /// Nil until it is put in a chapter.
    public internal(set) var chapterID: StoryChapter.ID?
    /// See `StoryWhen`.
    public internal(set) var when: String
    /// What it was, from what the family entered: a place, "Gran visited", "Ella's birthday". Often empty.
    public internal(set) var title: String
    /// The family's own words. Empty where nobody said anything.
    public internal(set) var words: String
    /// Who said them, by name. Empty when it wasn't said.
    public internal(set) var saidBy: String
    /// How each person liked a day out, as they said at the time.
    public internal(set) var liked: String
    public internal(set) var kind: StoryKind
    public internal(set) var picture: StoryPicture?
    /// What of Inglenook's own it came from, as an identifier, so that it is offered once. Nil when it was typed or said.
    public internal(set) var source: String?
    /// Its place in its chapter, once someone has put them in an order of their own. Nil goes by its day.
    public internal(set) var order: Int?
    /// "Don't bring this up again": it stays in its story, and is never played, printed or looked back at.
    public internal(set) var isQuiet: Bool
    /// Kept to the person who added it: never shared, and left out of what is printed or saved.
    public internal(set) var justMe: Bool
    /// It came from the other parent's phone.
    public internal(set) var fromOther: Bool
    /// When it was last changed, in whole seconds, so the later change wins between two phones.
    public internal(set) var at: Date

    init(id: UUID = UUID(), storyID: FamilyStory.ID, chapterID: StoryChapter.ID? = nil, when: String, title: String = "", words: String = "",
         saidBy: String = "", liked: String = "", kind: StoryKind = .other, picture: StoryPicture? = nil, source: String? = nil, order: Int? = nil,
         isQuiet: Bool = false, justMe: Bool = false, fromOther: Bool = false, at: Date) {
        self.id = id
        self.storyID = storyID
        self.chapterID = chapterID
        self.when = when
        self.title = title
        self.words = words
        self.saidBy = saidBy
        self.liked = liked
        self.kind = kind
        self.picture = picture
        self.source = source
        self.order = order
        self.isQuiet = isQuiet
        self.justMe = justMe
        self.fromOther = fromOther
        self.at = at
    }

    enum CodingKeys: String, CodingKey {
        case id, storyID, chapterID, when, title, words, saidBy, liked, kind, picture, source, order, isQuiet, justMe, fromOther, at
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        storyID = try c.decode(UUID.self, forKey: .storyID)
        when = try c.decode(String.self, forKey: .when)
        chapterID = try c.decodeIfPresent(UUID.self, forKey: .chapterID)
        title = try c.decodeIfPresent(String.self, forKey: .title) ?? ""
        words = try c.decodeIfPresent(String.self, forKey: .words) ?? ""
        saidBy = try c.decodeIfPresent(String.self, forKey: .saidBy) ?? ""
        liked = try c.decodeIfPresent(String.self, forKey: .liked) ?? ""
        kind = try c.decodeIfPresent(StoryKind.self, forKey: .kind) ?? .other
        // A picture kept somewhere this version doesn't know leaves the words.
        picture = (try? c.decodeIfPresent(StoryPicture.self, forKey: .picture)) ?? nil
        source = try c.decodeIfPresent(String.self, forKey: .source)
        order = try c.decodeIfPresent(Int.self, forKey: .order)
        isQuiet = try c.decodeIfPresent(Bool.self, forKey: .isQuiet) ?? false
        justMe = try c.decodeIfPresent(Bool.self, forKey: .justMe) ?? false
        fromOther = try c.decodeIfPresent(Bool.self, forKey: .fromOther) ?? false
        at = try c.decodeIfPresent(Date.self, forKey: .at) ?? Date(timeIntervalSince1970: 0)
    }

    /// What a person fills in for one, on the form or by saying it.
    public struct Draft: Sendable, Hashable {
        public var when: String
        public var title: String
        public var words: String
        public var saidBy: String
        public var picture: StoryPicture?
        public var chapterID: StoryChapter.ID?
        public var isQuiet: Bool
        public var justMe: Bool

        public init(when: String, title: String = "", words: String = "", saidBy: String = "", picture: StoryPicture? = nil,
                    chapterID: StoryChapter.ID? = nil, isQuiet: Bool = false, justMe: Bool = false) {
            self.when = when
            self.title = title
            self.words = words
            self.saidBy = saidBy
            self.picture = picture
            self.chapterID = chapterID
            self.isQuiet = isQuiet
            self.justMe = justMe
        }
    }

    public var draft: Draft {
        Draft(when: when, title: title, words: words, saidBy: saidBy, picture: picture, chapterID: chapterID, isQuiet: isQuiet, justMe: justMe)
    }
}

public struct StoryChapter: Codable, Sendable, Hashable, Identifiable {
    public static let maxNameLength = 60

    public let id: UUID
    public internal(set) var name: String

    init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

/// A story: whose it is, its title and its chapters. Its moments are beside it in the book.
public struct FamilyStory: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 60
    public static let mostChapters = 60

    public internal(set) var id: UUID
    public internal(set) var title: String
    /// Children in People, and you. Never another adult (`StoryRules`). Empty for the family's.
    public internal(set) var people: [FamilyProfile.ID]
    /// The whole family's, and about nobody in particular.
    public internal(set) var isFamily: Bool
    /// The time it covers, for one such as "Our summer 2026": what is gathered for it comes from then.
    public internal(set) var from: String?
    public internal(set) var until: String?
    public internal(set) var chapters: [StoryChapter]
    /// Yours alone, and never shared. A child's starts shared between the parents, once Family's own switch is on.
    public internal(set) var justMe: Bool
    public internal(set) var fromOther: Bool
    /// Someone it is of was deleted from People, and the answer was to keep it.
    public internal(set) var isKept: Bool
    public internal(set) var at: Date

    init(id: UUID = UUID(), title: String, people: [FamilyProfile.ID], isFamily: Bool = false, from: String? = nil, until: String? = nil,
         chapters: [StoryChapter] = [], justMe: Bool = false, fromOther: Bool = false, isKept: Bool = false, at: Date) {
        self.id = id
        self.title = title
        self.people = people
        self.isFamily = isFamily
        self.from = from
        self.until = until
        self.chapters = chapters
        self.justMe = justMe
        self.fromOther = fromOther
        self.isKept = isKept
        self.at = at
    }

    enum CodingKeys: String, CodingKey { case id, title, people, isFamily, from, until, chapters, justMe, fromOther, isKept, at }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        people = try c.decodeIfPresent([UUID].self, forKey: .people) ?? []
        isFamily = try c.decodeIfPresent(Bool.self, forKey: .isFamily) ?? false
        from = try c.decodeIfPresent(String.self, forKey: .from)
        until = try c.decodeIfPresent(String.self, forKey: .until)
        chapters = try c.decodeIfPresent([StoryChapter].self, forKey: .chapters) ?? []
        // Without a word on it, it stays here.
        justMe = try c.decodeIfPresent(Bool.self, forKey: .justMe) ?? true
        fromOther = try c.decodeIfPresent(Bool.self, forKey: .fromOther) ?? false
        isKept = try c.decodeIfPresent(Bool.self, forKey: .isKept) ?? false
        at = try c.decodeIfPresent(Date.self, forKey: .at) ?? Date(timeIntervalSince1970: 0)
    }
}

/// Someone who has died, marked so by the person whose device this is. Nothing that names them is brought up unasked.
public struct RememberedPerson: Codable, Sendable, Hashable, Identifiable {
    public let id: UUID
    public let name: String
    /// Their profile, when they have one in People.
    public let profileID: FamilyProfile.ID?

    init(id: UUID = UUID(), name: String, profileID: FamilyProfile.ID? = nil) {
        self.id = id
        self.name = name
        self.profileID = profileID
    }
}

/// Why something can't be kept in a story.
public enum StoryProblem: Error, Equatable, Sendable, LocalizedError {
    case noTitle, titleTooLong, noOne, anotherAdult, tooManyStories, badWhen, stillToCome, nothingInIt, wordsTooLong, nameTooLong
    case healthFigure, full, gone, noChapterName, chapterNameTooLong, tooManyChapters, theirs

    public var errorDescription: String? {
        switch self {
        case .noTitle: "Give it a title first."
        case .titleTooLong: "Keep the title to \(FamilyStory.maxTitleLength) letters."
        case .noOne: "Choose who it's about."
        case .anotherAdult: StoryWords.anotherAdult
        case .tooManyStories: "Inglenook keeps up to \(StoryBook.mostStories) stories. Delete one first."
        case .badWhen: "Choose when it was."
        case .stillToCome: "That's still to come."
        case .nothingInIt: "Add a few words or a picture."
        case .wordsTooLong: "Keep the words to \(StoryMoment.maxWordsLength) letters."
        case .nameTooLong: "Keep that to a few words."
        case .healthFigure: "Stories leave out weights, heights and other health figures."
        case .full: "Inglenook keeps up to \(StoryBook.mostMoments) moments. Take one out first."
        case .gone: "That has been taken out."
        case .noChapterName: "Give the chapter a name."
        case .chapterNameTooLong: "Keep the chapter's name to \(StoryChapter.maxNameLength) letters."
        case .tooManyChapters: "That's as many chapters as one story holds."
        case .theirs: "The other parent shared this one, so only they can change it."
        }
    }
}

/// Whose a story may be.
public enum StoryRules {
    /// Children in People, and the adult whose device this is. Another adult's needs their own yes, on their own
    /// device, so until families can join it isn't offered at all. A visitor has no profile, so never has one.
    public static func mayBeOf(_ person: FamilyProfile, in profiles: ProfileBook) -> Bool {
        person.stage == .child || person.id == profiles.owner
    }

    public static func whoItMayBeOf(_ profiles: ProfileBook) -> [FamilyProfile] { profiles.people.filter { mayBeOf($0, in: profiles) } }

    /// One the other adult shared about themselves is theirs: it can be read here, or put away, and not changed.
    public static func mayChange(_ story: FamilyStory, profiles: ProfileBook) -> Bool {
        guard story.fromOther else { return true }
        return !story.people.contains { id in profiles.profile(id).map { !mayBeOf($0, in: profiles) } ?? false }
    }

    /// A child's is both parents'. Anyone else's is theirs alone until they say otherwise.
    static func startsJustMe(_ people: [FamilyProfile.ID], isFamily: Bool, profiles: ProfileBook) -> Bool {
        isFamily || people.contains { profiles.profile($0)?.stage != .child }
    }

    /// A weight, a height or another figure about someone's body, which has no place in a story.
    static func hasHealthFigure(_ text: String) -> Bool {
        let measured: String = #"\b(?:weigh(?:s|ed|t|ing)?|height|tall|temperature|calories|heart\s+rate|bmi|blood\s+pressure|(?:per)?centile)\b"#
        let unit: String = #"\d\s?(?:kg|kgs|kilos?|kcal|bpm|calories|stone|mmhg|(?:st|nd|rd|th)\s+(?:per)?centile)\b"#
        func has(_ pattern: String) -> Bool { text.range(of: "(?i)" + pattern, options: .regularExpression) != nil }
        let hasDigit = text.contains { $0.isNumber }
        return hasDigit && (has(measured) || has(unit))
    }
}

/// Every story, in the vault. Empty on a fresh install.
public struct StoryBook: Codable, Sendable, Equatable {
    public static let mostStories = 100
    public static let mostMoments = 4_000
    static let mostPassed = 4_000

    public internal(set) var stories: [FamilyStory]
    public internal(set) var moments: [StoryMoment]
    /// People marked as having died.
    public internal(set) var remembered: [RememberedPerson]
    /// What was taken out of a story or not wanted in it, by the story's identifier and what it came from, so that
    /// it is offered once. Never a word of it.
    var passed: Set<String>
    /// What someone else marked Just me, kept for them and shown to nobody else (`JustMeAside.swift`).
    var others: [StoriesAside]

    public init() {
        stories = []
        moments = []
        remembered = []
        passed = []
        others = []
    }

    public static let empty = StoryBook()

    enum CodingKeys: String, CodingKey { case stories, moments, remembered, passed, others }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this version can't read is dropped, and the rest are kept (`VaultLoss` keeps the file).
        stories = ((try? c.decodeIfPresent([Lenient<FamilyStory>].self, forKey: .stories)) ?? []).compactMap(\.value)
        moments = ((try? c.decodeIfPresent([Lenient<StoryMoment>].self, forKey: .moments)) ?? []).compactMap(\.value)
        remembered = ((try? c.decodeIfPresent([Lenient<RememberedPerson>].self, forKey: .remembered)) ?? []).compactMap(\.value)
        passed = (try? c.decodeIfPresent(Set<String>.self, forKey: .passed)) ?? []
        others = ((try? c.decodeIfPresent([Lenient<StoriesAside>].self, forKey: .others)) ?? []).compactMap(\.value)
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(stories, forKey: .stories)
        try c.encode(moments, forKey: .moments)
        try c.encode(remembered, forKey: .remembered)
        try c.encode(passed.sorted(), forKey: .passed)
        if !others.isEmpty { try c.encode(others, forKey: .others) }
    }

    public var isEmpty: Bool { stories.isEmpty && remembered.isEmpty }

    // MARK: Reading

    public func story(_ id: FamilyStory.ID) -> FamilyStory? { stories.first { $0.id == id } }
    public func moment(_ id: StoryMoment.ID) -> StoryMoment? { moments.first { $0.id == id } }

    /// One chapter's moments in order, or those not in a chapter yet. By their day, unless someone has put them in an
    /// order of their own: then one added since goes before the first that is later than it.
    public func moments(in chapter: StoryChapter.ID?, of story: FamilyStory.ID) -> [StoryMoment] {
        let theirs = moments.filter { $0.storyID == story && $0.chapterID == chapter }
        func byDay(_ a: StoryMoment, _ b: StoryMoment) -> Bool { (a.when, a.at, a.id.uuidString) < (b.when, b.at, b.id.uuidString) }
        var list = theirs.filter { $0.order != nil }.sorted { ($0.order ?? 0, $0.when, $0.id.uuidString) < ($1.order ?? 0, $1.when, $1.id.uuidString) }
        for moment in theirs.filter({ $0.order == nil }).sorted(by: byDay) {
            list.insert(moment, at: list.firstIndex { $0.when > moment.when } ?? list.endIndex)
        }
        return list
    }

    /// A chapter as it is read, or the moments in none.
    public struct Part: Sendable, Hashable, Identifiable {
        public let chapter: StoryChapter?
        public let moments: [StoryMoment]
        public var id: String { chapter?.id.uuidString ?? "loose" }
        public var name: String { chapter?.name ?? "" }

        public init(chapter: StoryChapter?, moments: [StoryMoment]) {
            self.chapter = chapter
            self.moments = moments
        }
    }

    /// The whole of a story, chapter by chapter, with what isn't in one last.
    public func parts(of id: FamilyStory.ID) -> [Part] {
        guard let story = story(id) else { return [] }
        let known = Set(story.chapters.map(\.id))
        var parts = story.chapters.map { Part(chapter: $0, moments: moments(in: $0.id, of: id)) }
        // A chapter taken away on the other parent's phone leaves its moments.
        let strays = moments.filter { moment in moment.storyID == id && (moment.chapterID.map { !known.contains($0) } ?? false) }
            .sorted { ($0.when, $0.id.uuidString) < ($1.when, $1.id.uuidString) }
        let loose = moments(in: nil, of: id) + strays
        if !loose.isEmpty { parts.append(Part(chapter: nil, moments: loose)) }
        return parts
    }

    /// The same to be played: without a moment someone asked not to have brought up again.
    public func partsToPlay(of id: FamilyStory.ID) -> [Part] {
        parts(of: id).map { part in Part(chapter: part.chapter, moments: part.moments.filter { !isHushed($0) }) }.filter { !$0.moments.isEmpty }
    }

    /// The same for paper or a file, which also leaves out anything kept to one person.
    public func partsToLeave(of id: FamilyStory.ID) -> [Part] {
        partsToPlay(of: id).map { part in Part(chapter: part.chapter, moments: part.moments.filter { !$0.justMe }) }.filter { !$0.moments.isEmpty }
    }

    /// Stories of someone who isn't in People now, that nobody has said what to do with.
    public func leftBehind(profiles: ProfileBook) -> [FamilyStory] {
        stories.filter { story in !story.isFamily && !story.isKept && story.people.contains { profiles.profile($0) == nil } }
    }

    // MARK: Stories

    @discardableResult
    public mutating func start(_ title: String, of people: [FamilyProfile.ID], isFamily: Bool = false, from: String? = nil, until: String? = nil,
                               profiles: ProfileBook, now: Date) throws -> FamilyStory {
        let title = try Self.checked(title: title)
        try Self.check(people, isFamily: isFamily, profiles: profiles)
        if let same = stories.first(where: { ProfileText.folded($0.title) == ProfileText.folded(title) && $0.isFamily == isFamily && Set($0.people) == Set(people) }) {
            return same
        }
        guard stories.count < Self.mostStories else { throw StoryProblem.tooManyStories }
        let story = FamilyStory(title: title, people: isFamily ? [] : people, isFamily: isFamily, from: from, until: until,
                                justMe: StoryRules.startsJustMe(people, isFamily: isFamily, profiles: profiles), at: AimBook.whole(now))
        stories.append(story)
        return story
    }

    public mutating func change(_ id: FamilyStory.ID, title: String, justMe: Bool, now: Date) throws {
        let title = try Self.checked(title: title)
        try edit(id, now: now) { story in
            story.title = title
            // Only the person who began it may keep it to themselves: the other already has it.
            story.justMe = story.fromOther ? false : justMe
        }
    }

    /// Its moments go with it, and what was passed over for it. What it was gathered from stays where it is.
    public mutating func delete(_ id: FamilyStory.ID) {
        if let story = story(id) {
            if story.fromOther { passed.insert(Self.putAway(id)) }
            leaveWithOthers(story)
        }
        stories.removeAll { $0.id == id }
        for moment in moments where moment.storyID == id && moment.isQuiet { hush(moment.source) }
        moments.removeAll { $0.storyID == id }
        passed = passed.filter { !$0.hasPrefix(id.uuidString + "|") }
    }

    static func putAway(_ id: FamilyStory.ID) -> String { "away|" + id.uuidString }

    /// The answers for a story of someone deleted from People: it stays as it is, or becomes the family's.
    public mutating func keep(_ id: FamilyStory.ID, asTheFamilys: Bool = false, now: Date) {
        try? edit(id, now: now) { story in
            story.isKept = true
            if asTheFamilys {
                story.isFamily = true
                story.people = []
            }
        }
    }

    // MARK: Chapters

    @discardableResult
    public mutating func addChapter(_ name: String, to id: FamilyStory.ID, now: Date) throws -> StoryChapter {
        let name = try Self.checked(chapter: name)
        guard let story = story(id) else { throw StoryProblem.gone }
        if let same = story.chapters.first(where: { ProfileText.folded($0.name) == ProfileText.folded(name) }) { return same }
        guard story.chapters.count < FamilyStory.mostChapters else { throw StoryProblem.tooManyChapters }
        let chapter = StoryChapter(name: name)
        try edit(id, now: now) { $0.chapters.append(chapter) }
        return chapter
    }

    public mutating func rename(_ chapter: StoryChapter.ID, in id: FamilyStory.ID, to name: String, now: Date) throws {
        let name = try Self.checked(chapter: name)
        try edit(id, now: now) { story in
            guard let index = story.chapters.firstIndex(where: { $0.id == chapter }) else { return }
            story.chapters[index].name = name
        }
    }

    /// The chapter goes, and its moments stay in the story.
    public mutating func removeChapter(_ chapter: StoryChapter.ID, from id: FamilyStory.ID, now: Date) {
        try? edit(id, now: now) { $0.chapters.removeAll { $0.id == chapter } }
        for moment in moments where moment.storyID == id && moment.chapterID == chapter {
            try? edit(moment: moment.id, now: now) { found in
                found.chapterID = nil
                found.order = nil
            }
        }
    }

    /// One place up or down.
    public mutating func moveChapter(_ chapter: StoryChapter.ID, in id: FamilyStory.ID, by step: Int, now: Date) {
        try? edit(id, now: now) { story in
            guard let index = story.chapters.firstIndex(where: { $0.id == chapter }), story.chapters.indices.contains(index + step) else { return }
            story.chapters.swapAt(index, index + step)
        }
    }

    // MARK: Moments

    /// Keeps one. The same words for the same time in the same story are the ones already here.
    @discardableResult
    public mutating func add(_ draft: StoryMoment.Draft, to id: FamilyStory.ID, kind: StoryKind? = nil, liked: String = "", source: String? = nil,
                             now: Date, calendar: Calendar) throws -> StoryMoment {
        guard let story = story(id) else { throw StoryProblem.gone }
        var draft = try Self.checked(draft, now: now, calendar: calendar)
        if let source, let same = moments.first(where: { $0.storyID == id && $0.source == source }) { return same }
        if !draft.words.isEmpty,
           let same = moments.first(where: { $0.storyID == id && $0.when == draft.when && ProfileText.folded($0.words) == ProfileText.folded(draft.words) }) { return same }
        guard moments.count < Self.mostMoments else { throw StoryProblem.full }
        if let chapter = draft.chapterID, !story.chapters.contains(where: { $0.id == chapter }) { draft.chapterID = nil }
        let moment = StoryMoment(storyID: id, chapterID: draft.chapterID, when: draft.when, title: draft.title, words: draft.words, saidBy: draft.saidBy,
                                 liked: liked, kind: kind ?? (draft.saidBy.isEmpty ? .other : .said), picture: draft.picture, source: source,
                                 isQuiet: draft.isQuiet, justMe: draft.justMe, at: AimBook.whole(now))
        moments.append(moment)
        return moment
    }

    public mutating func change(_ id: StoryMoment.ID, to draft: StoryMoment.Draft, now: Date, calendar: Calendar) throws {
        let draft = try Self.checked(draft, now: now, calendar: calendar)
        try edit(moment: id, now: now) { moment in
            if moment.chapterID != draft.chapterID || moment.when != draft.when { moment.order = nil }
            moment.when = draft.when
            moment.title = draft.title
            moment.words = draft.words
            moment.saidBy = draft.saidBy
            moment.picture = draft.picture
            moment.chapterID = draft.chapterID
            moment.isQuiet = draft.isQuiet
            moment.justMe = moment.fromOther ? false : draft.justMe
        }
    }

    /// "Change that to: she sang to the swans."
    public mutating func reword(_ id: StoryMoment.ID, _ words: String, now: Date, calendar: Calendar) throws {
        guard var draft = moment(id)?.draft else { throw StoryProblem.gone }
        draft.words = words
        try change(id, to: draft, now: now, calendar: calendar)
    }

    /// Takes one out. What it came from stays where it is, and isn't offered for this story again.
    public mutating func takeOut(_ id: StoryMoment.ID) {
        guard let moment = moment(id) else { return }
        moments.removeAll { $0.id == id }
        guard let source = moment.source else { return }
        pass(source, in: moment.storyID)
        if moment.isQuiet { hush(source) }
    }

    public mutating func setQuiet(_ id: StoryMoment.ID, _ isQuiet: Bool, now: Date) {
        try? edit(moment: id, now: now) { $0.isQuiet = isQuiet }
        // Asked for again, wherever it came from may be too.
        if !isQuiet, let source = moment(id)?.source { passed.remove(Self.hushed(source)) }
    }

    /// One place up or down in its chapter. All of them then keep the order they are in.
    public mutating func move(_ id: StoryMoment.ID, by step: Int, now: Date) {
        guard let moment = moment(id) else { return }
        var list = moments(in: moment.chapterID, of: moment.storyID).map(\.id)
        guard let index = list.firstIndex(of: id), list.indices.contains(index + step) else { return }
        list.swapAt(index, index + step)
        for (place, each) in list.enumerated() { try? edit(moment: each, now: now) { $0.order = place } }
    }

    // MARK: Not brought up

    private mutating func pass(_ source: String, in story: FamilyStory.ID) {
        guard passed.count < Self.mostPassed else { return }
        passed.insert(story.uuidString + "|" + source)
    }

    private static func hushed(_ source: String) -> String { "quiet|" + source }
    private mutating func hush(_ source: String?) { if let source { passed.insert(Self.hushed(source)) } }

    func isPassed(_ source: String, in story: FamilyStory.ID) -> Bool { passed.contains(story.uuidString + "|" + source) }

    /// Someone said not to bring this up again, here or in another story it is in.
    func isHushed(source: String) -> Bool {
        passed.contains(Self.hushed(source)) || moments.contains { $0.isQuiet && $0.source == source }
    }

    func isHushed(_ moment: StoryMoment) -> Bool { moment.isQuiet || (moment.source.map { isHushed(source: $0) } ?? false) }

    /// What a suggestion held is not wanted in this story.
    public mutating func pass(_ suggestion: StorySuggestion, in story: FamilyStory.ID) {
        for moment in suggestion.moments { if let source = moment.source { pass(source, in: story) } }
    }

    // MARK: Someone who has died

    /// Marks someone as having died. The same person marked twice is one.
    public mutating func remember(_ name: String, profileID: FamilyProfile.ID? = nil) throws {
        let name = ProfileText.oneLine(name)
        guard name.contains(where: \.isLetter) else { throw StoryProblem.noOne }
        guard name.count <= StoryMoment.maxNameLength else { throw StoryProblem.nameTooLong }
        guard !remembered.contains(where: { ProfileText.folded($0.name) == ProfileText.folded(name) && $0.profileID == profileID }) else { return }
        remembered.append(RememberedPerson(name: name, profileID: profileID))
    }

    public mutating func unmark(_ id: RememberedPerson.ID) { remembered.removeAll { $0.id == id } }

    public func hasDied(_ profile: FamilyProfile.ID) -> Bool { remembered.contains { $0.profileID == profile } }

    /// Whether any of these words name someone who has died.
    func namesSomeoneWhoDied(_ texts: [String]) -> Bool {
        let words = " " + DistressCheck.normalise(texts.joined(separator: " ")) + " "
        return remembered.contains { person in
            let name = DistressCheck.normalise(person.name)
            return !name.isEmpty && (words.contains(" " + name + " ") || words.contains(" " + name + "s "))
        }
    }

    /// Whether Inglenook may bring a moment up when nobody asked for that one: never one that is quiet, nor one about
    /// someone who has died. Both are still in their story, and still found when asked for.
    public func mayBringUp(_ moment: StoryMoment) -> Bool {
        if isHushed(moment) || namesSomeoneWhoDied([moment.title, moment.words, moment.saidBy, moment.liked]) { return false }
        return !(story(moment.storyID)?.people.contains(where: hasDied) ?? false)
    }

    // MARK: Checks

    mutating func edit(_ id: FamilyStory.ID, now: Date, _ change: (inout FamilyStory) -> Void) throws {
        guard let index = stories.firstIndex(where: { $0.id == id }) else { throw StoryProblem.gone }
        var story = stories[index]
        change(&story)
        guard story != stories[index] else { return }
        story.at = AimBook.after(stories[index].at, now)
        stories[index] = story
    }

    mutating func edit(moment id: StoryMoment.ID, now: Date, _ change: (inout StoryMoment) -> Void) throws {
        guard let index = moments.firstIndex(where: { $0.id == id }) else { throw StoryProblem.gone }
        var moment = moments[index]
        change(&moment)
        guard moment != moments[index] else { return }
        moment.at = AimBook.after(moments[index].at, now)
        moments[index] = moment
    }

    private static func checked(title: String) throws -> String {
        let title = ProfileText.oneLine(title)
        guard title.contains(where: { $0.isLetter || $0.isNumber }) else { throw StoryProblem.noTitle }
        guard title.count <= FamilyStory.maxTitleLength else { throw StoryProblem.titleTooLong }
        return title
    }

    private static func checked(chapter name: String) throws -> String {
        let name = ProfileText.oneLine(name)
        guard name.contains(where: { $0.isLetter || $0.isNumber }) else { throw StoryProblem.noChapterName }
        guard name.count <= StoryChapter.maxNameLength else { throw StoryProblem.chapterNameTooLong }
        return name
    }

    private static func check(_ people: [FamilyProfile.ID], isFamily: Bool, profiles: ProfileBook) throws {
        if isFamily { return }
        guard !people.isEmpty else { throw StoryProblem.noOne }
        for id in people {
            guard let person = profiles.profile(id) else { throw StoryProblem.noOne }
            guard StoryRules.mayBeOf(person, in: profiles) else { throw StoryProblem.anotherAdult }
        }
    }

    private static func checked(_ draft: StoryMoment.Draft, now: Date, calendar: Calendar) throws -> StoryMoment.Draft {
        var draft = draft
        draft.title = ProfileText.oneLine(draft.title)
        draft.words = draft.words.trimmingCharacters(in: .whitespacesAndNewlines)
        draft.saidBy = ProfileText.oneLine(draft.saidBy)
        guard StoryWhen.start(draft.when, calendar: calendar) != nil else { throw StoryProblem.badWhen }
        guard !StoryWhen.isToCome(draft.when, now: now, calendar: calendar) else { throw StoryProblem.stillToCome }
        guard !draft.title.isEmpty || !draft.words.isEmpty || draft.picture != nil else { throw StoryProblem.nothingInIt }
        guard draft.words.count <= StoryMoment.maxWordsLength else { throw StoryProblem.wordsTooLong }
        guard draft.title.count <= StoryMoment.maxTitleLength, draft.saidBy.count <= StoryMoment.maxNameLength else { throw StoryProblem.nameTooLong }
        guard !StoryRules.hasHealthFigure(draft.title + " " + draft.words) else { throw StoryProblem.healthFigure }
        return draft
    }
}
