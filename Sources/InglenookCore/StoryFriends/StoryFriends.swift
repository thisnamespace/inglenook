import Foundation

// Story friends (Michael's decision, 1 Jan 2027): characters a child invents while a grown-up holds the phone.
// Making one is plain code and no AI. The words are kept as they were said, and Inglenook never fills one in or suggests
// one. They are in the vault on this device only, each drawing sealed in a file beside it, and no copy, widget or
// notification is given any of it. An AI is told what a friend is like only to write a story they are in
// (`StoryRequest`), and never sees a drawing. Not to be confused with the family's true stories (`StoryBook`).

/// A character the family made up.
public struct StoryFriend: Codable, Sendable, Hashable, Identifiable {
    /// The fixed questions. `FriendQuestions` holds their words and order.
    public enum Question: String, Codable, Sendable, CaseIterable, Identifiable {
        case name, kind, wears, pocket, scared, bestFriend, says, never

        public var id: String { rawValue }
    }

    public static let maxAnswerLength = 300
    public static let mostNeverChanges = 8
    public static let mostRemembers = 20

    public internal(set) var id: UUID
    /// What was said to each question, spelling and all. The name and what they are are two of them.
    public internal(set) var answers: [Question: String]
    /// Questions answered with "I don't know yet". That is an answer, so it isn't asked again.
    public internal(set) var notYet: Set<Question>
    /// Short lines that are true in every story: "one red welly, left foot".
    public var neverChanges: [String]
    /// What they remember, written by a grown-up.
    public var remembers: [String]
    /// The sealed picture of their drawing (`SealedPicture`), under the same key as collection pictures.
    public var drawing: ItemPicture.ID?
    /// How they look in every story, painted and agreed by a grown-up (`StoryPainting`). Their drawing stays beside it.
    public internal(set) var painted: ItemPicture.ID?
    /// Painted and checked, and waiting for a grown-up's yes.
    public internal(set) var paintedToSee: ItemPicture.ID?
    /// The child in People who made them, or nobody. Shown on their card only, never counted.
    public var madeBy: FamilyProfile.ID?
    /// Someone has said "Yes, that's them".
    public var isSettled: Bool
    /// A brother or sister may put them in a story (`StoryFriends.mayBeIn`). Off to start with.
    public var othersMayUse: Bool
    public internal(set) var made: Date
    public internal(set) var changed: Date

    public init(id: UUID = UUID(), now: Date) {
        self.id = id
        answers = [:]
        notYet = []
        neverChanges = []
        remembers = []
        isSettled = false
        othersMayUse = false
        made = now
        changed = now
    }

    public var pictureIDs: [ItemPicture.ID] { [drawing, painted, paintedToSee].compactMap { $0 } }
    /// What they are called, and no more than that, however much was said (`StoryName`).
    public var name: String? { answers[.name].map(StoryName.from) }
    /// Everything that was said when asked their name, where that was more than one.
    var saidWithName: String? { answers[.name].map(StoryText.oneLine).flatMap { StoryText.plain($0) == StoryText.plain(name ?? "") ? nil : $0 } }
    /// What they would be called after this was said, where that isn't all of it: "Pluto", to say so as it is typed.
    public static func nameFound(in said: String) -> String? {
        let name = StoryName.from(said)
        return name.isEmpty || StoryText.plain(name) == StoryText.plain(said) ? nil : name
    }
    public var kind: String? { answers[.kind] }

    /// What to call them on screen. Never a name of Inglenook's making.
    public var title: String { name ?? "A friend with no name yet" }

    public func isAnswered(_ question: Question) -> Bool { answers[question] != nil || notYet.contains(question) }

    /// Keeps the words as they were said, but for space at either end. Nothing at all leaves it unanswered.
    public mutating func say(_ words: String, to question: Question) {
        notYet.remove(question)
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        answers[question] = words.isEmpty ? nil : words
    }

    public mutating func dontKnowYet(_ question: Question) {
        answers[question] = nil
        notYet.insert(question)
    }

    enum CodingKeys: String, CodingKey { case id, answers, notYet, neverChanges, remembers, drawing, painted, paintedToSee, madeBy, isSettled, othersMayUse, made, changed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        // A question from a newer version is left out, not the friend.
        let said = try c.decodeIfPresent([String: String].self, forKey: .answers) ?? [:]
        answers = Dictionary(uniqueKeysWithValues: said.compactMap { key, value in Question(rawValue: key).map { ($0, value) } })
        notYet = Set((try c.decodeIfPresent([String].self, forKey: .notYet) ?? []).compactMap(Question.init(rawValue:)))
        neverChanges = try c.decodeIfPresent([String].self, forKey: .neverChanges) ?? []
        remembers = try c.decodeIfPresent([String].self, forKey: .remembers) ?? []
        drawing = try c.decodeIfPresent(UUID.self, forKey: .drawing)
        painted = try c.decodeIfPresent(UUID.self, forKey: .painted)
        paintedToSee = try c.decodeIfPresent(UUID.self, forKey: .paintedToSee)
        madeBy = try c.decodeIfPresent(UUID.self, forKey: .madeBy)
        isSettled = try c.decodeIfPresent(Bool.self, forKey: .isSettled) ?? false
        othersMayUse = try c.decodeIfPresent(Bool.self, forKey: .othersMayUse) ?? false
        made = try c.decodeIfPresent(Date.self, forKey: .made) ?? Date(timeIntervalSince1970: 0)
        changed = try c.decodeIfPresent(Date.self, forKey: .changed) ?? made
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(Dictionary(uniqueKeysWithValues: answers.map { ($0.key.rawValue, $0.value) }), forKey: .answers)
        // In the questions' own order, so the same friend is always written the same way.
        try c.encode(Question.allCases.filter(notYet.contains).map(\.rawValue), forKey: .notYet)
        try c.encode(neverChanges, forKey: .neverChanges)
        try c.encode(remembers, forKey: .remembers)
        try c.encodeIfPresent(drawing, forKey: .drawing)
        try c.encodeIfPresent(painted, forKey: .painted)
        try c.encodeIfPresent(paintedToSee, forKey: .paintedToSee)
        try c.encodeIfPresent(madeBy, forKey: .madeBy)
        try c.encode(isSettled, forKey: .isSettled)
        try c.encode(othersMayUse, forKey: .othersMayUse)
        try c.encode(made, forKey: .made)
        try c.encode(changed, forKey: .changed)
    }
}

public enum StoryFriendProblem: LocalizedError, Equatable {
    case nothingSaid, tooLong, tooMany, tooManyNeverChanges, tooManyRemembers, gone, tooManyStories, storyGone, storyEmpty, storyTooLong

    public var errorDescription: String? {
        switch self {
        case .nothingSaid: "Write or say something about them, or add their drawing."
        case .tooLong: "That's more than \(StoryFriend.maxAnswerLength) letters. Make it a bit shorter."
        case .tooMany: "There are \(StoryFriends.most) friends already. Delete one first."
        case .tooManyNeverChanges: "There's room for \(StoryFriend.mostNeverChanges) things that never change."
        case .tooManyRemembers: "There's room for \(StoryFriend.mostRemembers) things they remember."
        case .gone: "They have been deleted."
        case .tooManyStories: "There are \(StoryFriends.mostStories) stories already. Delete one first."
        case .storyGone: "That story has been deleted."
        case .storyEmpty: "A story needs a title and at least one page."
        case .storyTooLong: "That's too long. Use up to \(HomeStory.mostTitleLetters) letters for the title and \(HomeStory.mostPageLetters) for a page."
        }
    }
}

/// Every friend, in the order they were made. No other order: nobody's are counted against anybody's.
public struct StoryFriends: Codable, Sendable, Hashable {
    public static let most = 60
    public static let empty = StoryFriends()

    public internal(set) var friends: [StoryFriend] = []
    /// Stories they are in (`HomeStory`), read by a grown-up or waiting to be.
    public internal(set) var stories: [HomeStory] = []
    /// What a grown-up said to leave out of each child's stories, such as thunderstorms. An AI is told what, and never whose.
    public internal(set) var leaveOut: [FamilyProfile.ID: [String]] = [:]
    /// Whether a favourite from a book or a programme may be painted, in a story that is just for home. A grown-up switches it on.
    public var paintsFavourites = false
    /// The AI companies whose first story words a grown-up has read and sent. After that they go without asking, and can
    /// be read afterwards (agreed 2 Jan 2027).
    public internal(set) var wordsRead: Set<BrainKind> = []

    public init() {}

    public mutating func hasRead(wordsFor kind: BrainKind) { wordsRead.insert(kind) }

    public func friend(_ id: StoryFriend.ID) -> StoryFriend? { friends.first { $0.id == id } }

    public mutating func add(_ friend: StoryFriend) throws {
        guard friends.count < Self.most else { throw StoryFriendProblem.tooMany }
        friends.append(try Self.checked(friend))
    }

    /// Changes one. Nothing changes when what comes of it isn't allowed.
    public mutating func change(_ id: StoryFriend.ID, now: Date, _ change: (inout StoryFriend) -> Void) throws {
        guard let index = friends.firstIndex(where: { $0.id == id }) else { throw StoryFriendProblem.gone }
        var friend = friends[index]
        change(&friend)
        friend = try Self.checked(friend)
        guard friend != friends[index] else { return }
        friend.changed = now
        friends[index] = friend
    }

    public mutating func delete(_ id: StoryFriend.ID) { friends.removeAll { $0.id == id } }

    /// Every friend, story and list of things to leave out.
    public mutating func deleteEverything() { self = .empty }

    /// Someone deleted from People: their friends and stories stay, and no longer say who made them.
    public mutating func forget(_ person: FamilyProfile.ID) {
        for index in friends.indices where friends[index].madeBy == person { friends[index].madeBy = nil }
        for index in stories.indices where stories[index].madeBy == person { stories[index].madeBy = nil }
        for index in stories.indices where stories[index].named?.child == person { stories[index].named = nil }
        leaveOut[person] = nil
    }

    /// Undo for that, with what was theirs in `before`.
    public mutating func giveBack(_ person: FamilyProfile.ID, from before: StoryFriends) {
        for index in friends.indices where before.friend(friends[index].id)?.madeBy == person { friends[index].madeBy = person }
        for index in stories.indices where before.story(stories[index].id)?.madeBy == person { stories[index].madeBy = person }
        for index in stories.indices {
            if let was = before.story(stories[index].id)?.named, was.child == person { stories[index].named = was }
        }
        leaveOut[person] = before.leaveOut[person]
    }

    /// Every drawing and painting still in use. A sealed file that nothing points at is deleted (`Vault.keptPictureIDs`).
    public var pictureIDs: Set<ItemPicture.ID> { Set(friends.flatMap(\.pictureIDs) + stories.flatMap(\.pictureIDs)) }

    private static func checked(_ friend: StoryFriend) throws -> StoryFriend {
        var friend = friend
        friend.neverChanges = lines(friend.neverChanges)
        friend.remembers = lines(friend.remembers)
        let all = Array(friend.answers.values) + friend.neverChanges + friend.remembers
        guard !all.isEmpty || !friend.notYet.isEmpty || friend.drawing != nil else { throw StoryFriendProblem.nothingSaid }
        guard all.allSatisfy({ $0.count <= StoryFriend.maxAnswerLength }) else { throw StoryFriendProblem.tooLong }
        guard friend.neverChanges.count <= StoryFriend.mostNeverChanges else { throw StoryFriendProblem.tooManyNeverChanges }
        guard friend.remembers.count <= StoryFriend.mostRemembers else { throw StoryFriendProblem.tooManyRemembers }
        return friend
    }

    private static func lines(_ lines: [String]) -> [String] {
        lines.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }

    enum CodingKeys: String, CodingKey { case friends, stories, leaveOut, paintsFavourites, wordsRead }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this build can't read is dropped, and no other. The loss is noticed (`VaultLoss`).
        friends = (try c.decodeIfPresent([Lenient<StoryFriend>].self, forKey: .friends) ?? []).compactMap(\.value)
        stories = (try c.decodeIfPresent([Lenient<HomeStory>].self, forKey: .stories) ?? []).compactMap(\.value)
        let left = try c.decodeIfPresent([String: [String]].self, forKey: .leaveOut) ?? [:]
        leaveOut = Dictionary(uniqueKeysWithValues: left.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } })
        paintsFavourites = try c.decodeIfPresent(Bool.self, forKey: .paintsFavourites) ?? false
        wordsRead = Set((try c.decodeIfPresent([String].self, forKey: .wordsRead) ?? []).compactMap(BrainKind.init(rawValue:)))
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(friends, forKey: .friends)
        try c.encode(stories, forKey: .stories)
        try c.encode(Dictionary(uniqueKeysWithValues: leaveOut.map { ($0.key.uuidString, $0.value) }), forKey: .leaveOut)
        if paintsFavourites { try c.encode(true, forKey: .paintsFavourites) }
        if !wordsRead.isEmpty { try c.encode(wordsRead.map(\.rawValue).sorted(), forKey: .wordsRead) }
    }
}

extension Vault {
    /// Every sealed picture something still points at. Each kind of thing with a picture joins here, or its
    /// pictures are deleted as unused.
    public var keptPictureIDs: Set<ItemPicture.ID> {
        deletedThings.items.reduce(into: collections.pictureIDs.union(storyFriends.pictureIDs)) { $0.formUnion($1.pictureIDs) }
    }
}
