import Foundation

/// A story written with an AI about the family's own story friends. Not one of the family's true stories
/// (`FamilyStory`). Nobody but the grown-up who made it sees it before they have said yes to it.
public struct HomeStory: Codable, Sendable, Hashable, Identifiable {
    public enum State: String, Codable, Sendable { case toRead, ready }

    /// Something that happened, for a friend to remember in the next story.
    public struct Remembered: Codable, Sendable, Hashable {
        public var friend: StoryFriend.ID
        public var words: String

        public init(friend: StoryFriend.ID, words: String) {
            self.friend = friend
            self.words = words
        }
    }

    /// Whose book it is, and the friend who has their name in it. Kept as who, never as a name: the name is put in on
    /// this device as the book is read (`HomeStoryReading`), so no AI that writes, checks or paints it is ever told.
    public struct Named: Codable, Sendable, Hashable {
        public var child: FamilyProfile.ID
        /// Nil for a name on the cover and nowhere else.
        public var friend: StoryFriend.ID?

        public init(child: FamilyProfile.ID, friend: StoryFriend.ID? = nil) {
            self.child = child
            self.friend = friend
        }
    }

    /// Where the cover's picture is kept among the pages' (`pictures`).
    public static let cover = -1
    /// Fewer came back than were asked for, so it is asked for again.
    static let fewestPages = 4
    /// More than is ever asked for, since a long page is read as two.
    static let mostPages = 40
    /// The most of a page that is kept.
    static let mostPageLetters = 4_000
    public static let mostTitleLetters = 80
    /// How long one waits to be read by a grown-up before it goes.
    public static let unreadDays = 7

    public let id: UUID
    public internal(set) var title: String
    public internal(set) var pages: [String]
    public internal(set) var friends: [StoryFriend.ID]
    public internal(set) var madeBy: FamilyProfile.ID?
    public internal(set) var named: Named?
    public let age: StoryAge
    public let isBedtime: Bool
    /// Favourites from a book or a programme, named in its words.
    public let visitors: [String]
    /// For good, once anyone else's character is in it: it has no way out of Inglenook.
    public internal(set) var isJustForHome: Bool
    /// Set in a favourite's own world, as a grown-up asked for this one.
    public let isTheirWorld: Bool
    public let isPictureBook: Bool
    /// Only `StoryFriends.approve` makes one ready.
    public internal(set) var state: State
    /// Waiting for the grown-up's tick. Empty once it is ready.
    public internal(set) var toRemember: [Remembered]
    /// What was to be left out, to check changed words against. Empty once it is ready.
    public internal(set) var leftOut: [String]
    /// What the checks weren't sure of, to show a grown-up as they read it. Empty once it is ready.
    public internal(set) var doubts: [StoryDoubt] = []
    /// A painted picture for its cover and some of its pages, by the page, each one agreed by a grown-up.
    public internal(set) var pictures: [Int: ItemPicture.ID] = [:]
    /// Those painted and checked, and waiting for that.
    public internal(set) var picturesToSee: [Int: ItemPicture.ID] = [:]
    public let made: Date
    /// Which AI wrote it, "Claude".
    public let brain: String

    init(id: UUID = UUID(), _ draft: HomeStoryDraft, wish: StoryWish, brain: String, now: Date) {
        self.id = id
        title = draft.title
        pages = draft.pages
        friends = wish.friends
        madeBy = wish.madeBy
        age = wish.age
        isBedtime = wish.isBedtime
        visitors = wish.visitors
        isJustForHome = !wish.visitors.isEmpty
        isTheirWorld = wish.isTheirWorld && !wish.visitors.isEmpty
        isPictureBook = wish.form == .pictureBook
        state = .toRead
        toRemember = draft.toRemember
        leftOut = wish.leaveOut
        doubts = draft.doubts
        made = now
        self.brain = brain
    }

    enum CodingKeys: String, CodingKey {
        case id, title, pages, friends, madeBy, named, age, isBedtime, visitors, isJustForHome, isTheirWorld, isPictureBook, state, toRemember, leftOut, doubts, pictures, picturesToSee, made, brain
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        pages = try c.decode([String].self, forKey: .pages)
        friends = try c.decodeIfPresent([UUID].self, forKey: .friends) ?? []
        madeBy = try c.decodeIfPresent(UUID.self, forKey: .madeBy)
        named = try? c.decodeIfPresent(Named.self, forKey: .named)
        age = (try? c.decode(StoryAge.self, forKey: .age)) ?? .twoToFour
        isBedtime = try c.decodeIfPresent(Bool.self, forKey: .isBedtime) ?? false
        visitors = try c.decodeIfPresent([String].self, forKey: .visitors) ?? []
        // One that doesn't say is kept at home, and one with a visitor always is.
        isJustForHome = (try c.decodeIfPresent(Bool.self, forKey: .isJustForHome) ?? true) || !visitors.isEmpty
        isTheirWorld = (try c.decodeIfPresent(Bool.self, forKey: .isTheirWorld) ?? false) && !visitors.isEmpty
        isPictureBook = try c.decodeIfPresent(Bool.self, forKey: .isPictureBook) ?? false
        // Anything that doesn't say a grown-up said yes waits for one.
        state = (try? c.decode(State.self, forKey: .state)) ?? .toRead
        toRemember = try c.decodeIfPresent([Remembered].self, forKey: .toRemember) ?? []
        leftOut = try c.decodeIfPresent([String].self, forKey: .leftOut) ?? []
        // Marks a later version wrote, that can't be read here, are still a reason to look.
        doubts = (try? c.decodeIfPresent([StoryDoubt].self, forKey: .doubts) ?? []) ?? [StoryDoubt(place: nil, why: .unchecked)]
        pictures = try c.decodeIfPresent([Int: UUID].self, forKey: .pictures) ?? [:]
        picturesToSee = try c.decodeIfPresent([Int: UUID].self, forKey: .picturesToSee) ?? [:]
        made = try c.decode(Date.self, forKey: .made)
        brain = try c.decodeIfPresent(String.self, forKey: .brain) ?? "an AI"
    }

    /// Where its marks are, in words: "the title, page 3 and page 7". Nil where none is on a page.
    public var markedPlaces: String? {
        let places = Set(doubts.compactMap(\.place)).sorted().map { $0 == Self.cover ? "the title" : "page \($0 + 1)" }
        guard let last = places.last else { return nil }
        return places.count == 1 ? last : places.dropLast().joined(separator: ", ") + " and " + last
    }

    public var pictureIDs: [ItemPicture.ID] { Array(pictures.values) + Array(picturesToSee.values) }

    /// The cover first, then each page.
    public var places: [Int] { [Self.cover] + pages.indices }
    /// Those with no picture, agreed or waiting to be looked at.
    public var unpainted: [Int] { places.filter { pictures[$0] == nil && picturesToSee[$0] == nil } }

    public func isStale(now: Date) -> Bool {
        state == .toRead && now.timeIntervalSince(made) >= Double(Self.unreadDays) * 24 * 60 * 60
    }

    /// The story to save or share, and the only way to have one. Nil for one that is just for home, and for one no
    /// grown-up has said yes to.
    /// - Parameter reading: with the child's name in it. Nil is the copy with no child's name in.
    public func paper(madeBy name: String?, as reading: HomeStoryReading? = nil) -> HomeStoryPaper? {
        guard state == .ready, !isJustForHome, visitors.isEmpty else { return nil }
        return HomeStoryPaper(title: reading?.title ?? title, madeBy: name, belongsTo: reading?.belongsTo, pages: reading?.pages ?? pages, pictures: pictures)
    }
}

/// A story as it is read, with a child's first name in it if a grown-up chose that. Made each time and never kept, and
/// nothing that is sent anywhere is made from it.
public struct HomeStoryReading: Sendable, Hashable {
    public let title: String
    public let pages: [String]
    /// The child's first name, for the cover.
    public let belongsTo: String?

    init(_ story: HomeStory, friends: StoryFriends, people: [FamilyProfile]) {
        let child = story.named.flatMap { named in people.first { $0.id == named.child && $0.stage == .child } }
        let name = child.flatMap { ProfileText.oneLine($0.name).split(separator: " ").first.map(String.init) }
        belongsTo = name
        let friend = story.named?.friend.flatMap { story.friends.contains($0) ? friends.friend($0)?.name : nil }.map(StoryText.oneLine) ?? ""
        guard let name, !friend.isEmpty else { (title, pages) = (story.title, story.pages); return }
        // The friend's name as it is written, and whole: a hedgehog called Button leaves every button alone.
        let pattern = #"(?<![\p{L}\p{N}])"# + NSRegularExpression.escapedPattern(for: friend) + #"(?![\p{L}\p{N}])"#
        let instead = NSRegularExpression.escapedTemplate(for: name)
        func putIn(_ text: String) -> String { text.replacingOccurrences(of: pattern, with: instead, options: .regularExpression) }
        title = putIn(story.title)
        pages = story.pages.map(putIn)
    }
}

extension Vault {
    public func reading(_ story: HomeStory) -> HomeStoryReading { HomeStoryReading(story, friends: storyFriends, people: profiles.people) }
}

/// A story that may leave Inglenook, when a person saves or shares it. Made only by `HomeStory.paper`.
public struct HomeStoryPaper: Sendable, Hashable {
    public let title: String
    public let madeBy: String?
    public let belongsTo: String?
    public let pages: [String]
    /// Only those a grown-up said yes to.
    public let pictures: [Int: ItemPicture.ID]
    /// Where the cover's is among them.
    public static let cover = HomeStory.cover

    /// Whether a child's name is anywhere Inglenook put one.
    public var hasAName: Bool { madeBy != nil || belongsTo != nil }

    fileprivate init(title: String, madeBy: String?, belongsTo: String?, pages: [String], pictures: [Int: ItemPicture.ID]) {
        self.title = title
        self.madeBy = madeBy
        self.belongsTo = belongsTo
        self.pages = pages
        self.pictures = pictures
    }
}

extension StoryFriends {
    public static let mostStories = 100

    /// Whether a friend may be in a story this child is making. Another child's is in it only if that is switched on
    /// for the friend.
    public func mayBeIn(_ friend: StoryFriend, storyBy child: FamilyProfile.ID?) -> Bool {
        friend.name != nil && (friend.madeBy == nil || friend.madeBy == child || friend.othersMayUse)
    }

    public func story(_ id: HomeStory.ID) -> HomeStory? { stories.first { $0.id == id } }

    /// The shelf: only what a grown-up has said yes to, newest first.
    public var shelf: [HomeStory] { stories.filter { $0.state == .ready }.sorted { $0.made > $1.made } }
    public var toRead: [HomeStory] { stories.filter { $0.state == .toRead }.sorted { $0.made > $1.made } }

    /// Keeps a story that has been checked, with what is doubtful marked, for a grown-up to read.
    @discardableResult
    public mutating func keep(_ draft: HomeStoryDraft, wish: StoryWish, brain: String, now: Date) throws -> HomeStory.ID {
        guard stories.count < Self.mostStories else { throw StoryFriendProblem.tooManyStories }
        let story = HomeStory(draft, wish: wish, brain: brain, now: now)
        stories.append(story)
        return story.id
    }

    /// The grown-up's yes, on the words as they are on the screen. They are looked over again, whether or not any was
    /// changed. Something doubtful that they haven't been shown is marked first, and the story waits for another yes.
    /// - Returns: what was marked just now. Empty once it is ready.
    public mutating func approve(_ id: HomeStory.ID, title: String, pages: [String], remembering: [HomeStory.Remembered],
                                 safety: StorySafety, now: Date) throws -> [StoryDoubt] {
        guard let index = stories.firstIndex(where: { $0.id == id }) else { throw StoryFriendProblem.storyGone }
        let title = StoryText.oneLine(title), pages = pages.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard !title.isEmpty, pages.contains(where: { !$0.isEmpty }) else { throw StoryFriendProblem.storyEmpty }
        guard title.count <= HomeStory.mostTitleLetters, pages.allSatisfy({ $0.count <= HomeStory.mostPageLetters }) else { throw StoryFriendProblem.storyTooLong }
        let doubts = safety.doubts(in: HomeStoryDraft(title: title, pages: pages))
        let unseen = doubts.filter { !stories[index].doubts.contains($0) }
        guard unseen.isEmpty else {
            stories[index].doubts += unseen
            return unseen
        }
        // Somebody else's character may be in it, if what was marked as one is still there.
        let was = [HomeStory.cover: stories[index].title].merging(stories[index].pages.enumerated().map { ($0.offset, $0.element) }) { $1 }
        let isOn = [HomeStory.cover: title].merging(pages.enumerated().map { ($0.offset, $0.element) }) { $1 }
        let marked = stories[index].doubts.filter { one in one.why == .brands && one.place.map { was[$0] == isOn[$0] } ?? true }
        if doubts.contains(where: { $0.why == .brands }) || !marked.isEmpty { stories[index].isJustForHome = true }
        // Only what was offered, and what a friend has room for.
        let ticked = stories[index].toRemember.filter(remembering.contains)
        stories[index].title = title
        stories[index].pages = pages.filter { !$0.isEmpty }
        stories[index].doubts = []
        stories[index].toRemember = []
        stories[index].leftOut = []
        stories[index].state = .ready
        for one in ticked where (friend(one.friend)?.remembers.count ?? StoryFriend.mostRemembers) < StoryFriend.mostRemembers {
            try change(one.friend, now: now) { $0.remembers.append(one.words) }
        }
        return []
    }

    /// Whose name goes in a story, or nobody's. Only a friend who is in it can have one.
    public mutating func name(_ id: HomeStory.ID, for named: HomeStory.Named?) throws {
        guard let index = stories.firstIndex(where: { $0.id == id }), stories[index].state == .ready else { throw StoryFriendProblem.storyGone }
        var named = named
        if let friend = named?.friend, !stories[index].friends.contains(friend) { named?.friend = nil }
        stories[index].named = named
    }

    public mutating func deleteStory(_ id: HomeStory.ID) { stories.removeAll { $0.id == id } }

    /// Those nobody read in time.
    public mutating func dropUnread(now: Date) { stories.removeAll { $0.isStale(now: now) } }

    public mutating func setLeaveOut(_ typed: [String], for child: FamilyProfile.ID) {
        let lines = StoryWish.lines(typed)
        leaveOut[child] = lines.isEmpty ? nil : lines
    }
}
