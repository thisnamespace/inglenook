import Foundation

// What a story could be made of, from what Inglenook already holds: a child's firsts, days out and how each person
// liked them, visits and birthdays. Plain code gathers them into a chapter and offers one at a time, on the story's
// own screen, and nothing is kept until it is tapped. It asks no brain, and it reads nothing from another app.

/// What a story may be gathered from. All of it Inglenook's own, and read as it is now.
public struct StoryHoldings: Sendable {
    public var firsts: FirstsBook
    public var outings: OutingBook
    public var visitors: VisitorBook
    public var gifts: GiftBook
    public var profiles: ProfileBook

    public init(firsts: FirstsBook = .empty, outings: OutingBook = .empty, visitors: VisitorBook = .empty, gifts: GiftBook = .empty,
                profiles: ProfileBook) {
        self.firsts = firsts
        self.outings = outings
        self.visitors = visitors
        self.gifts = gifts
        self.profiles = profiles
    }
}

/// A chapter to keep on a tap: "Learning to swim, 6 moments".
public struct StorySuggestion: Sendable, Hashable, Identifiable {
    public let name: String
    /// A chapter already there that these belong to.
    public let chapterID: StoryChapter.ID?
    public let moments: [StoryMoment]

    public var id: String { name }

    public var line: String {
        let count = moments.count == 1 ? "1 moment" : "\(moments.count) moments"
        return chapterID == nil ? "\(name), \(count)" : "\(name), \(count) more"
    }
}

/// A story to begin with a tap.
public struct StoryIdea: Sendable, Hashable, Identifiable {
    public let title: String
    public let people: [FamilyProfile.ID]
    public let isFamily: Bool
    public let from: String?
    public let until: String?

    public var id: String { title }
}

extension Vault {
    public var storyHoldings: StoryHoldings {
        StoryHoldings(firsts: firsts, outings: outings, visitors: visitors, gifts: gifts, profiles: profiles)
    }
}

extension StoryBook {
    // MARK: A chapter to keep

    /// Chapters a story could have, the fullest of one subject first. Never anything about someone who has died,
    /// anything asked not to be brought up, or anything already in it or passed over.
    public func suggestions(for id: FamilyStory.ID, from held: StoryHoldings, now: Date, calendar: Calendar) -> [StorySuggestion] {
        guard let story = story(id), !story.people.contains(where: hasDied) else { return [] }
        let found = candidates(for: story, from: held, now: now, calendar: calendar)
        guard !found.isEmpty else { return [] }

        var left: [StoryMoment] = [], groups: [(name: String, moments: [StoryMoment])] = []
        func put(_ moment: StoryMoment, in name: String) {
            if let index = groups.firstIndex(where: { $0.name == name }) { groups[index].moments.append(moment) } else { groups.append((name, [moment])) }
        }
        for moment in found {
            switch moment.kind {
            case .birthday: put(moment, in: "Birthdays")
            case .dayOut: put(moment, in: story.from == nil ? "Days out in \(moment.when.prefix(4))" : "Days out")
            case .visit: put(moment, in: "Visits")
            case .first, .said, .other:
                if let theme = StoryTheme.name(for: moment.words) { put(moment, in: theme) } else { left.append(moment) }
            }
        }
        // One by itself isn't a chapter, unless there is already one it belongs to.
        let named = Set(story.chapters.map { ProfileText.folded($0.name) })
        for group in groups where group.moments.count == 1 && !named.contains(ProfileText.folded(group.name)) {
            groups.removeAll { $0.name == group.name }
            left += group.moments
        }
        groups.sort { ($1.moments.count, $0.name) < ($0.moments.count, $1.name) }
        for moment in left.sorted(by: { ($0.when, $0.id.uuidString) < ($1.when, $1.id.uuidString) }) { put(moment, in: String(moment.when.prefix(4))) }
        return groups.map { group in
            let there = story.chapters.first { ProfileText.folded($0.name) == ProfileText.folded(group.name) }
            return StorySuggestion(name: there?.name ?? group.name, chapterID: there?.id,
                                   moments: group.moments.sorted { ($0.when, $0.id.uuidString) < ($1.when, $1.id.uuidString) })
        }
    }

    /// One tap: the chapter, with its moments in it. Returns those added, for Undo.
    @discardableResult
    public mutating func keep(_ suggestion: StorySuggestion, in id: FamilyStory.ID, now: Date) throws -> [StoryMoment.ID] {
        guard moments.count + suggestion.moments.count <= Self.mostMoments else { throw StoryProblem.full }
        let chapter = try addChapter(suggestion.name, to: id, now: now)
        var added: [StoryMoment.ID] = []
        for moment in suggestion.moments where !moments.contains(where: { $0.storyID == id && $0.source == moment.source }) {
            var kept = moment
            kept.storyID = id
            kept.chapterID = chapter.id
            kept.at = AimBook.whole(now)
            moments.append(kept)
            added.append(kept.id)
        }
        return added
    }

    /// Undo of that: the moments go, and so does the chapter if they were all there was. They may be offered again.
    public mutating func undo(kept ids: [StoryMoment.ID], in id: FamilyStory.ID, now: Date) {
        let chapters = Set(moments.filter { ids.contains($0.id) }.compactMap(\.chapterID))
        moments.removeAll { ids.contains($0.id) }
        for chapter in chapters where !moments.contains(where: { $0.storyID == id && $0.chapterID == chapter }) { removeChapter(chapter, from: id, now: now) }
    }

    /// Everything held that this story could have and hasn't.
    func candidates(for story: FamilyStory, from held: StoryHoldings, now: Date, calendar: Calendar) -> [StoryMoment] {
        let today = MealDay.stamp(now, calendar: calendar), at = AimBook.whole(now)
        let here = Set(moments.filter { $0.storyID == story.id }.compactMap(\.source))
        let died = Set(remembered.compactMap(\.profileID))
        var found: [StoryMoment] = []

        func offer(_ source: String, _ kind: StoryKind, on day: String, title: String = "", words: String = "", liked: String = "", justMe: Bool = false) {
            guard day <= today, StoryWhen.isBetween(day, story.from, story.until), !here.contains(source), !isPassed(source, in: story.id),
                  !isHushed(source: source), !namesSomeoneWhoDied([title, words, liked]), !StoryRules.hasHealthFigure(title + " " + words) else { return }
            found.append(StoryMoment(storyID: story.id, when: day, title: title, words: words, liked: liked, kind: kind, source: source, justMe: justMe,
                                     at: at))
        }

        // Firsts, only for a story of that one child: two children's are never set side by side.
        if !story.isFamily, story.people.count == 1, let child = story.people.first {
            for first in held.firsts.firsts(of: child) {
                let words = [first.line, first.words].filter { !$0.isEmpty }.joined(separator: "\n")
                offer("first|\(first.id.uuidString)", .first, on: first.day, words: words, justMe: first.justMe)
            }
        }

        // Days out, with what the people the story is of said at the time.
        for outing in held.outings.outings where died.isDisjoint(with: outing.who) {
            guard story.isFamily || outing.who.contains(where: { story.people.contains($0) }) else { continue }
            let liked = held.profiles.people.compactMap { person -> String? in
                guard outing.who.contains(person.id), story.isFamily || story.people.contains(person.id) else { return nil }
                return outing.rating(for: person.id).map { StoryWords.liked($0, by: person.name) }
            }
            offer("outing|\(outing.id.uuidString)", .dayOut, on: outing.day, title: outing.place.name, liked: liked.joined(separator: " "))
        }

        // Visits that have been. People who visit are kept to this device, so these start as Just me.
        if story.isFamily || story.people.contains(where: { held.profiles.profile($0)?.stage == .child }) {
            for visit in held.visitors.visits where visit.until < today {
                guard let visitor = held.visitors.visitor(visit.visitorID) else { continue }
                offer("visit|\(visit.id.uuidString)", .visit, on: visit.day, title: visit.lastDay == nil ? "\(visitor.name) visited" : "\(visitor.name) stayed",
                      justMe: true)
            }
        }

        // The last birthday of anyone it is of, so there is somewhere to put the picture.
        for person in held.profiles.people where story.people.contains(person.id) {
            guard let birthday = held.gifts.people.first(where: { $0.profileID == person.id })?.birthday, let year = Int(today.prefix(4)) else { continue }
            let days = [year, year - 1].compactMap { birthday.date(in: $0, calendar: calendar) }.map { MealDay.stamp($0, calendar: calendar) }
            guard let last = days.first(where: { $0 <= today }) else { continue }
            offer("birthday|\(person.id.uuidString)|\(last.prefix(4))", .birthday, on: last, title: "\(Possessive.of(person.name)) birthday")
        }
        return found
    }

    // MARK: A story to begin

    /// Stories that could be begun, from who is in the family and what is held. A few, and never one there already.
    public func ideas(from held: StoryHoldings, now: Date, calendar: Calendar, most: Int = 4) -> [StoryIdea] {
        let children = held.profiles.people.filter { $0.stage == .child && !hasDied($0.id) }
        var ideas: [StoryIdea] = children.map { StoryIdea(title: StoryWords.title(for: $0), people: [$0.id], isFamily: false, from: nil, until: nil) }
        ideas.append(StoryIdea(title: StoryWords.ours, people: [], isFamily: true, from: nil, until: nil))

        for child in children {
            guard let year = child.birthYear, let month = child.birthMonth else { continue }
            let from = Self.month(month, year), until = Self.month(month, year + 1)
            let hasSome = held.firsts.firsts(of: child.id).contains { StoryWhen.isBetween($0.day, from, until) }
            if hasSome { ideas.append(StoryIdea(title: "\(Possessive.of(child.name)) first year", people: [child.id], isFamily: false, from: from, until: until)) }
        }

        let today = MealDay.stamp(now, calendar: calendar)
        let months: Set<String> = ["06", "07", "08"]
        let summerDays = held.outings.outings.map(\.day).filter { $0 <= today && months.contains(String($0.dropFirst(5).prefix(2))) }
        let summers = summerDays.map { String($0.prefix(4)) }
        if let latest = summers.max(), summers.filter({ $0 == latest }).count > 1 {
            ideas.append(StoryIdea(title: "Our summer \(latest)", people: [], isFamily: true, from: latest + "-06", until: latest + "-08"))
        }

        if let owner = held.profiles.ownerProfile, !ProfileBook.isUntouchedPlaceholder(owner), StoryRules.mayBeOf(owner, in: held.profiles) {
            ideas.append(StoryIdea(title: StoryWords.title(for: owner), people: [owner.id], isFamily: false, from: nil, until: nil))
        }
        let taken = Set(stories.map { ProfileText.folded($0.title) })
        // One whose title was changed is still that child's story.
        return Array(ideas.filter { idea in
            guard !taken.contains(ProfileText.folded(idea.title)) else { return false }
            return idea.from != nil || !stories.contains { $0.from == nil && $0.isFamily == idea.isFamily && $0.people == idea.people }
        }.prefix(most))
    }

    private static func month(_ month: Int, _ year: Int) -> String { "\(year)-" + (month < 10 ? "0\(month)" : "\(month)") }

    @discardableResult
    public mutating func start(_ idea: StoryIdea, profiles: ProfileBook, now: Date) throws -> FamilyStory {
        try start(idea.title, of: idea.people, isFamily: idea.isFamily, from: idea.from, until: idea.until, profiles: profiles, now: now)
    }
}

/// What a line is about, from its own words, for a chapter's name.
enum StoryTheme {
    private static let themes: [(name: String, words: Set<String>)] = [
        ("Learning to swim", ["swim", "swam", "swims", "swimming", "armbands", "float", "floated"]),
        ("Learning to ride", ["bike", "bicycle", "scooter", "tricycle", "trike", "pedalled", "stabilisers"]),
        ("Learning to walk", ["walk", "walked", "walking", "step", "steps", "crawl", "crawled", "crawling", "stood"]),
        ("Reading and writing", ["read", "reading", "wrote", "letters", "spelled", "spelt"]),
        ("First words", ["word", "words", "talked", "talking", "sentence"]),
        ("Singing and dancing", ["sang", "sing", "singing", "song", "songs", "danced", "dancing", "dance"]),
        ("Drawing and making", ["drew", "drawing", "painted", "painting", "built"]),
        ("Teeth", ["tooth", "teeth", "wobbly"]),
        ("Food", ["ate", "tasted", "spoon", "fork", "cup", "porridge", "banana", "cooked", "baked"]),
        ("Sleep", ["slept", "sleep", "nap", "cot", "bed", "bedtime"])
    ]

    static func name(for words: String) -> String? {
        let said = Set(DistressCheck.normalise(words).split(separator: " ").map(String.init))
        return themes.first { !$0.words.isDisjoint(with: said) }?.name
    }
}

// MARK: A year ago today

/// A moment from about this time in an earlier year.
public struct StoryLookBack: Sendable, Hashable, Identifiable {
    /// 1 is a year ago.
    public let years: Int
    public let moment: StoryMoment

    public var id: UUID { moment.id }
    public var when: String { years == 1 ? "A year ago" : "\(years) years ago" }
}

/// What there is to look back at, from the stories and from a child's firsts, each once.
public struct LookBack: Sendable, Equatable {
    public var stories: [StoryLookBack]
    public var firsts: [FirstsLookBack]

    public init(stories: [StoryLookBack] = [], firsts: [FirstsLookBack] = []) {
        self.stories = stories
        self.firsts = firsts
    }

    public var isEmpty: Bool { stories.isEmpty && firsts.isEmpty }
}

extension StoryBook {
    /// From about this time in earlier years, the nearest year first. Only when someone asks, or inside Inglenook on
    /// a birthday. Never one that is quiet or about someone who has died, and never one known only by its year.
    /// - Parameter child: whose, or nil for all the stories.
    func lookBack(at child: FamilyProfile.ID?, now: Date, calendar: Calendar) -> [StoryLookBack] {
        let asked = child.map { child in stories.filter { $0.people.contains(child) } } ?? stories
        let whose = Set(asked.map(\.id))
        let theirs = moments.filter { whose.contains($0.storyID) && $0.when.count > 4 && mayBringUp($0) }
            .sorted { ($0.when, $0.at, $0.id.uuidString) > ($1.when, $1.at, $1.id.uuidString) }
        let today = calendar.startOfDay(for: now)
        var seen = Set<StoryMoment.ID>(), sources = Set<String>()
        var found: [StoryLookBack] = []
        for years in 1...FirstsBook.furthestBack {
            guard let then = calendar.date(byAdding: .year, value: -years, to: today),
                  let from = calendar.date(byAdding: .day, value: -FirstsBook.lookBackDays, to: then),
                  let to = calendar.date(byAdding: .day, value: FirstsBook.lookBackDays, to: then) else { continue }
            let first = MealDay.stamp(from, calendar: calendar), last = MealDay.stamp(to, calendar: calendar)
            let month = String(MealDay.stamp(then, calendar: calendar).prefix(7))
            for moment in theirs where !seen.contains(moment.id) {
                let fits = moment.when.count == 7 ? moment.when == month : (moment.when >= first && moment.when <= last)
                // One in two stories is said once.
                guard fits, moment.source.map({ sources.insert($0).inserted }) ?? true else { continue }
                seen.insert(moment.id)
                found.append(StoryLookBack(years: years, moment: moment))
            }
        }
        return found
    }
}

extension Vault {
    /// Everything to look back at for a child, or with no child named, in the stories alone: two children's firsts are
    /// never put together.
    public func lookBack(at child: FamilyProfile.ID?, now: Date, calendar: Calendar) -> LookBack {
        let found = stories.lookBack(at: child, now: now, calendar: calendar)
        guard let child, !stories.hasDied(child) else { return LookBack(stories: found, firsts: []) }
        let said = Set(found.compactMap(\.moment.source))
        let left = firsts.lookBack(at: child, now: now, calendar: calendar).filter { look in
            let source = "first|\(look.first.id.uuidString)"
            return !said.contains(source) && !stories.isHushed(source: source) && !stories.namesSomeoneWhoDied([look.first.line, look.first.words])
        }
        return LookBack(stories: found, firsts: left)
    }

    /// A child whose birthday is today, with something to look back at. Never one who has died.
    public func birthdayToLookBack(calendarBirthdays: [CalendarBirthday], now: Date, calendar: Calendar) -> FamilyProfile? {
        let children = profiles.people.filter { $0.stage == .child && !stories.hasDied($0.id) }
        return firsts.birthday(among: children, gifts: gifts, calendarBirthdays: calendarBirthdays, now: now, calendar: calendar) { child in
            !lookBack(at: child.id, now: now, calendar: calendar).isEmpty
        }
    }
}
