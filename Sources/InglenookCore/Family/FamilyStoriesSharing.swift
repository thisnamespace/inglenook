import Foundation

// Stories between the two parents' phones (asked for by Michael, 30 Dec 2026). It works as firsts do
// (`FamilyFirstsSharing`): off until each switches it on, behind Family itself, sealed, one record for each story and
// for each moment, and the later change to one wins.
//
// What stays on the phone it was written on: a story or a moment marked Just me, which one about an adult or the whole
// family is until its writer says otherwise; every picture, since a reference means nothing on another phone and
// photos never travel; what was marked quiet, and who has died; and any words the gate reads as a health detail.

/// Whose a story is, as the family names people.
public struct SharedStoryOf: Codable, Sendable, Hashable {
    public var memberIDs: [UUID]
    public var isFamily: Bool
}

/// What travels: a story with its chapters' names, or one moment of it.
public enum SharedStories: Codable, Sendable, Hashable {
    case story(SharedStory)
    case moment(SharedStoryMoment)

    static let prefix = "story."

    // A story's name sorts before a moment's, so it is taken in first.
    static func name(story id: UUID) -> String { prefix + "book." + id.uuidString }
    static func name(moment id: UUID) -> String { prefix + "moment." + id.uuidString }

    var recordName: String {
        switch self {
        case .story(let story): Self.name(story: story.id)
        case .moment(let moment): Self.name(moment: moment.id)
        }
    }

    var at: Date {
        switch self {
        case .story(let story): story.at
        case .moment(let moment): moment.at
        }
    }

    var whose: SharedStoryOf {
        switch self {
        case .story(let story): story.whose
        case .moment(let moment): moment.whose
        }
    }

    /// Every word in it, for the gate.
    var texts: [String] {
        switch self {
        case .story(let story): [story.title] + story.chapters.map(\.name)
        case .moment(let moment): [moment.title, moment.words, moment.saidBy, moment.liked]
        }
    }

    func validate() throws {
        switch self {
        case .story(let story): try story.validate()
        case .moment(let moment): try moment.validate()
        }
    }
}

public struct SharedStory: Codable, Sendable, Hashable {
    public var id: UUID
    public var whose: SharedStoryOf
    public var title: String
    public var from: String?
    public var until: String?
    public var chapters: [StoryChapter]
    public var at: Date

    func validate() throws {
        try FamilyLimits.text(title, max: FamilyStory.maxTitleLength, what: "Title")
        guard chapters.count <= FamilyStory.mostChapters else { throw FamilyModelError.invalid("Too many chapters") }
        for chapter in chapters { try FamilyLimits.text(chapter.name, max: StoryChapter.maxNameLength, what: "Chapter") }
        for bound in [from, until].compactMap({ $0 }) { try SharedStoryMoment.check(bound) }
    }
}

/// A moment as it is shared. It has no field for a picture, or to say one is Just me or quiet.
public struct SharedStoryMoment: Codable, Sendable, Hashable {
    public var id: UUID
    public var storyID: UUID
    public var whose: SharedStoryOf
    public var chapterID: UUID?
    public var when: String
    public var title: String
    public var words: String
    public var saidBy: String
    public var liked: String
    public var kind: StoryKind
    public var order: Int?
    public var at: Date

    func validate() throws {
        try Self.check(when)
        guard title.count <= StoryMoment.maxTitleLength, words.count <= StoryMoment.maxWordsLength, saidBy.count <= StoryMoment.maxNameLength,
              liked.count <= StoryMoment.maxWordsLength else { throw FamilyModelError.invalid("The words in a moment are too long") }
    }

    /// "yyyy-MM-dd", "yyyy-MM" or "yyyy".
    static func check(_ when: String) throws {
        guard [4, 7, 10].contains(when.count) else { throw FamilyModelError.invalid("Not a day, a month or a year") }
        try FamilyLimits.day(when + String("-01-01".suffix(10 - when.count)))
    }
}

extension FamilyAimPeople {
    /// Everything here that may be shared, by record name. A moment that has only a picture stays, with its picture.
    func items(of book: StoryBook) -> [String: SharedStories] {
        var items: [String: SharedStories] = [:]
        for story in book.stories where !story.justMe {
            let linked = story.people.compactMap { members[$0] }
            guard linked.count == story.people.count, story.isFamily || !linked.isEmpty else { continue }
            let whose = SharedStoryOf(memberIDs: linked, isFamily: story.isFamily)
            let shared = SharedStories.story(SharedStory(id: story.id, whose: whose, title: story.title, from: story.from, until: story.until,
                                                         chapters: story.chapters, at: story.at))
            items[shared.recordName] = shared
            for moment in book.moments where moment.storyID == story.id && !moment.justMe && !(moment.title.isEmpty && moment.words.isEmpty) {
                let one = SharedStories.moment(SharedStoryMoment(id: moment.id, storyID: story.id, whose: whose, chapterID: moment.chapterID, when: moment.when,
                                                                 title: moment.title, words: moment.words, saidBy: moment.saidBy, liked: moment.liked,
                                                                 kind: moment.kind, order: moment.order, at: moment.at))
                items[one.recordName] = one
            }
        }
        return items
    }
}

extension FamilyReplica {
    /// What the family has of them, by record name.
    var stories: [String: SharedStories] {
        entries.filter { $0.key.hasPrefix(SharedStories.prefix) }.compactMapValues { entry in
            if case .stories(let shared)? = entry.record.item { return shared }
            return nil
        }
    }

    var storiesTakenBack: Set<String> {
        Set(entries.filter { $0.key.hasPrefix(SharedStories.prefix) && $0.value.record.deleted }.keys)
    }

    /// Another adult's own, which this phone may read and may not change or take back.
    func isAnotherAdults(_ shared: SharedStories) -> Bool {
        let others = Set(members.filter { $0.role == .adult && $0.id != memberID }.map(\.id))
        return shared.whose.memberIDs.contains { others.contains($0) }
    }
}

extension FamilyState {
    /// Before a sync: shares what changed on this phone since the last one. Nothing while it is off. One deleted
    /// here, or marked Just me since it was shared, is taken back from the other phone.
    public mutating func shareStories(_ book: StoryBook, people: FamilyAimPeople, now: Date = Date()) {
        guard sharing.stories, var replica, replica.phase == .member else { return }
        let mine = people.items(of: book), known = storiesKnown ?? [], theirs = replica.stories
        for (name, item) in mine.sorted(by: { $0.key < $1.key }) {
            if let held = theirs[name] {
                guard item.at > held.at else { continue }
            } else if known.contains(name), replica.takenBackByAnother(name) {
                continue
            }
            try? replica.share(.stories(item), choices: sharing, now: now)
        }
        // By what is in the book, and not by what may be shared: a child taken out of People here isn't a reason to
        // take anything from the other parent.
        let stays = book.sharedNames
        for (name, held) in theirs.sorted(by: { $0.key < $1.key }) where known.contains(name) && !stays.contains(name) && !replica.isAnotherAdults(held) {
            try? replica.unshare(.stories(held), now: now)
        }
        self.replica = replica
    }

    /// After a sync: takes in what the other phone changed.
    /// - Parameter snapshot: the book as `shareStories` read it. One deleted here since then isn't put back.
    public mutating func receiveStories(into book: inout StoryBook, sharedFrom snapshot: StoryBook, people: FamilyAimPeople) {
        guard sharing.stories, let replica, replica.phase == .member else { return }
        let before = snapshot.names, here = book.names, known = storiesKnown ?? []
        for name in replica.storiesTakenBack where known.contains(name) && replica.takenBackByAnother(name) { book.drop(recordNamed: name) }
        var next: Set<String> = []
        for (name, held) in replica.stories.sorted(by: { $0.key < $1.key }) {
            let deletedMeanwhile = before.contains(name) && !here.contains(name)
            // About someone who isn't linked here: it waits, and isn't known, so nothing takes it back for being missing.
            guard book.take(held, people: people, mayAdd: !deletedMeanwhile) else { continue }
            next.insert(name)
        }
        storiesKnown = next
    }

    /// Switches it on or off on this phone. Off keeps what the family already has, and shares nothing more.
    public mutating func setSharingStories(_ on: Bool) {
        sharing.stories = on
        storiesKnown = nil
    }
}

extension StoryBook {
    /// Every story and moment here, by record name.
    fileprivate var names: Set<String> {
        Set(stories.map { SharedStories.name(story: $0.id) } + moments.map { SharedStories.name(moment: $0.id) })
    }

    /// The same, without what is kept to this phone.
    fileprivate var sharedNames: Set<String> {
        let shared = stories.filter { !$0.justMe }, ids = Set(shared.map(\.id))
        return Set(shared.map { SharedStories.name(story: $0.id) }
                   + moments.filter { !$0.justMe && ids.contains($0.storyID) }.map { SharedStories.name(moment: $0.id) })
    }

    fileprivate mutating func drop(recordNamed name: String) {
        if let story = stories.first(where: { SharedStories.name(story: $0.id) == name }) {
            guard !story.justMe else { return }
            leaveWithOthers(story)
            moments.removeAll { $0.storyID == story.id && !$0.justMe }
            // With something in it that was kept to this phone, it stays here as this person's alone.
            if let index = stories.firstIndex(where: { $0.id == story.id }), moments.contains(where: { $0.storyID == story.id }) {
                stories[index].justMe = true
                stories[index].fromOther = false
            } else {
                stories.removeAll { $0.id == story.id }
            }
            return
        }
        moments.removeAll { SharedStories.name(moment: $0.id) == name && !$0.justMe }
    }

    /// Takes one in, unless what is here is newer or is Just me. Returns whether this phone now knows of it.
    fileprivate mutating func take(_ shared: SharedStories, people: FamilyAimPeople, mayAdd: Bool) -> Bool {
        switch shared {
        case .story(let theirs):
            let linked = theirs.whose.memberIDs.compactMap { people.profiles[$0] }
            // One put away here stays away.
            guard linked.count == theirs.whose.memberIDs.count, !passed.contains(Self.putAway(theirs.id)) else { return false }
            guard let index = stories.firstIndex(where: { $0.id == theirs.id }) else {
                guard mayAdd else { return true }
                stories.append(FamilyStory(id: theirs.id, title: theirs.title, people: linked, isFamily: theirs.whose.isFamily, from: theirs.from, until: theirs.until,
                                           chapters: theirs.chapters, justMe: false, fromOther: true, at: theirs.at))
                return true
            }
            // Marked Just me here while the sync was out: it goes from the other phone at the next one.
            if stories[index].at > theirs.at || stories[index].justMe { return true }
            stories[index].title = theirs.title
            stories[index].people = linked
            stories[index].isFamily = theirs.whose.isFamily
            stories[index].from = theirs.from
            stories[index].until = theirs.until
            stories[index].chapters = theirs.chapters
            stories[index].at = theirs.at
        case .moment(let theirs):
            guard stories.contains(where: { $0.id == theirs.storyID }) else { return false }
            guard let index = moments.firstIndex(where: { $0.id == theirs.id }) else {
                guard mayAdd else { return true }
                moments.append(StoryMoment(id: theirs.id, storyID: theirs.storyID, chapterID: theirs.chapterID, when: theirs.when, title: theirs.title, words: theirs.words,
                                           saidBy: theirs.saidBy, liked: theirs.liked, kind: theirs.kind, order: theirs.order, fromOther: true, at: theirs.at))
                return true
            }
            if moments[index].at > theirs.at || moments[index].justMe { return true }
            // The picture chosen here, and whether it is brought up here, stay as they are.
            moments[index].chapterID = theirs.chapterID
            moments[index].when = theirs.when
            moments[index].title = theirs.title
            moments[index].words = theirs.words
            moments[index].saidBy = theirs.saidBy
            moments[index].liked = theirs.liked
            moments[index].kind = theirs.kind
            moments[index].order = theirs.order
            moments[index].at = theirs.at
        }
        return true
    }
}
