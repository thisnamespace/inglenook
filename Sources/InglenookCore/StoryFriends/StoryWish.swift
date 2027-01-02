import Foundation

// Story books (Michael's decision, 1 Jan 2027): a story about the family's own story friends, in words only. What a
// child chose is here, what is asked for it is in `StoryRequest`, and what may be shown is in `StorySafety`.

/// Who a story is for. It sets how long the pages are, how hard the words are and how exciting it gets.
public enum StoryAge: String, Codable, Sendable, CaseIterable, Identifiable {
    case twoToFour, fiveToSeven, eightToEleven

    public var id: String { rawValue }

    /// The group a child's age falls in, worked out on this device. Only the group is ever told to anyone.
    public init(years: Int) {
        switch years {
        case ...4: self = .twoToFour
        case 5...7: self = .fiveToSeven
        default: self = .eightToEleven
        }
    }

    public var words: String {
        switch self {
        case .twoToFour: "2 to 4"
        case .fiveToSeven: "5 to 7"
        case .eightToEleven: "8 to 11"
        }
    }

    /// The words an AI is asked to keep each page to, a little under the most.
    var wordsAskedFor: Int { mostWordsOnAPage * 3 / 4 }

    /// The most words on a page. A longer one is turned into two as it is read (`StoryReply.story`).
    public var mostWordsOnAPage: Int {
        switch self {
        case .twoToFour: 60
        case .fiveToSeven: 120
        case .eightToEleven: 220
        }
    }
}

/// How long a book is, picked by a grown-up. Apple's AI on the device can write only a short one, whatever is picked.
public enum StoryLength: String, Codable, Sendable, CaseIterable, Identifiable {
    case short, medium, long

    public var id: String { rawValue }

    public var words: String {
        switch self {
        case .short: "Short"
        case .medium: "Medium"
        case .long: "Long"
        }
    }

    /// The pages an AI is asked for.
    public var pages: ClosedRange<Int> {
        switch self {
        case .short: 6...8
        case .medium: 10...14
        case .long: 16...20
        }
    }

    /// The nearest to a story that is already written.
    init(pages count: Int) { self = count < 10 ? .short : count < 16 ? .medium : .long }
}

/// A picture book has a few words on each page and leaves the rest to its picture. A story is mostly words.
public enum StoryBookForm: String, Codable, Sendable, CaseIterable, Identifiable {
    case pictureBook, story

    public var id: String { rawValue }
    public var words: String { self == .pictureBook ? "A picture book" : "A story" }
}

/// How it is written. Each goes to the AI as fixed words of ours.
public enum StoryStyle: String, Codable, Sendable, CaseIterable, Identifiable {
    case asItComes, rhyming, funny, cosy, adventure, fairyTale

    public var id: String { rawValue }

    public var words: String {
        switch self {
        case .asItComes: "As it comes"
        case .rhyming: "Rhyming"
        case .funny: "Funny"
        case .cosy: "Cosy"
        case .adventure: "An adventure"
        case .fairyTale: "Like an old fairy tale"
        }
    }

    var asked: String {
        switch self {
        case .asItComes: ""
        case .rhyming: " Write it in rhyme, with a steady beat that is easy to read aloud, and never force a rhyme."
        case .funny: " Make it funny, with silly surprises and a joke that keeps coming back."
        case .cosy: " Make it cosy and gentle, full of small, comforting details."
        case .adventure: " Make it an adventure, with a journey and puzzles to solve."
        case .fairyTale: " Tell it like an old fairy tale, with things that come in threes, and nothing cruel."
        }
    }
}

/// What a story may gently be about. Only for fun to start with.
public enum StoryLesson: String, Codable, Sendable, CaseIterable, Identifiable {
    case justForFun, sharing, beingBrave, tryingAgain, tellingTheTruth, aNewBaby, aFirstDay

    public var id: String { rawValue }

    public var words: String {
        switch self {
        case .justForFun: "Just for fun"
        case .sharing: "Sharing"
        case .beingBrave: "Being brave"
        case .tryingAgain: "Trying again"
        case .tellingTheTruth: "Telling the truth"
        case .aNewBaby: "A new baby"
        case .aFirstDay: "A first day"
        }
    }
}

/// A favourite from a book or a programme, in a story for home only. Painted too if a grown-up switches that on
/// (`StoryFriends.paintsFavourites`).
public enum StoryVisitors {
    /// On in this private build, and never to share (Michael's decision, 1 Jan 2027). It stays out of any
    /// public version until it has been checked.
    public static let areOffered = true
    public static let most = 2
}

/// What was chosen for a story. Nothing here is sent as it is: `StoryAsk` makes what goes.
public struct StoryWish: Codable, Sendable, Equatable {
    public static let mostFriends = 4
    public static let mostLetters = 300
    public static let mostLeftOut = 12
    public static let mostLeftOutLetters = 40

    /// The child making it. It never goes anywhere.
    public var madeBy: FamilyProfile.ID?
    public var friends: [StoryFriend.ID] = []
    /// Nil is "Surprise us".
    public var place: String?
    public var trouble: String?
    public var age = StoryAge.fiveToSeven
    public var theme = StoryLesson.justForFun
    public var length = StoryLength.medium
    public var form = StoryBookForm.story
    public var style = StoryStyle.asItComes
    /// An author whose rhythm, humour and pace to write in the feel of, and nothing else of theirs (agreed 2 Jan 2027).
    public var author: String?
    /// Set in the favourite's own world, with its characters, for this story alone (agreed 2 Jan 2027). Nothing without a favourite.
    public var isTheirWorld = false
    public var isBedtime = false
    public var leaveOut: [String] = []
    public var visitors: [String] = []

    public init() {}

    enum CodingKeys: String, CodingKey { case madeBy, friends, place, trouble, age, theme, length, form, style, author, isTheirWorld, isBedtime, leaveOut, visitors }

    /// One kept across a lock by an older build has what a new story starts with for anything it doesn't say.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        madeBy = try c.decodeIfPresent(UUID.self, forKey: .madeBy)
        friends = try c.decode([UUID].self, forKey: .friends)
        place = try c.decodeIfPresent(String.self, forKey: .place)
        trouble = try c.decodeIfPresent(String.self, forKey: .trouble)
        age = try c.decode(StoryAge.self, forKey: .age)
        theme = try c.decode(StoryLesson.self, forKey: .theme)
        length = (try? c.decodeIfPresent(StoryLength.self, forKey: .length)) ?? .medium
        form = (try? c.decodeIfPresent(StoryBookForm.self, forKey: .form)) ?? .story
        style = (try? c.decodeIfPresent(StoryStyle.self, forKey: .style)) ?? .asItComes
        author = try c.decodeIfPresent(String.self, forKey: .author)
        isTheirWorld = try c.decodeIfPresent(Bool.self, forKey: .isTheirWorld) ?? false
        isBedtime = try c.decode(Bool.self, forKey: .isBedtime)
        leaveOut = try c.decode([String].self, forKey: .leaveOut)
        visitors = try c.decode([String].self, forKey: .visitors)
    }

    /// The words an AI is asked to keep each page to.
    var wordsAskedFor: Int {
        guard form == .pictureBook else { return age.wordsAskedFor }
        return switch age {
        case .twoToFour: 25
        case .fiveToSeven: 45
        case .eightToEleven: 70
        }
    }

    /// "About 12 pages, and 8 minutes to read aloud."
    public var howLong: String {
        let pages = (length.pages.lowerBound + length.pages.upperBound) / 2
        // Read slowly, at about 130 words a minute, and few pages are as full as they may be.
        let minutes = max(1, Int((Double(pages * wordsAskedFor) * 0.8 / 130).rounded()))
        return "About \(pages) pages, and \(minutes) minutes to read aloud."
    }

    /// The same again, for a story a grown-up said no to. Where it was and what went wrong aren't kept with a story.
    public init(again story: HomeStory) {
        madeBy = story.madeBy
        friends = story.friends
        age = story.age
        length = StoryLength(pages: story.pages.count)
        form = story.isPictureBook ? .pictureBook : .story
        isTheirWorld = story.isTheirWorld
        isBedtime = story.isBedtime
        leaveOut = story.leftOut
        visitors = story.visitors
    }

    /// A list as it is kept: one short line each, none twice.
    public static func lines(_ typed: [String]) -> [String] {
        var seen = Set<String>()
        return typed.map { String(StoryText.oneLine($0).prefix(mostLeftOutLetters)) }
            .filter { !$0.isEmpty && seen.insert(StoryText.plain($0)).inserted }
            .prefix(mostLeftOut).map { $0 }
    }
}

enum StoryText {
    /// Words typed for one line, with nothing in them that could pass for the marks round the ideas.
    static func oneLine(_ text: String) -> String {
        text.replacingOccurrences(of: "<", with: " ").replacingOccurrences(of: ">", with: " ")
            .split { $0.isWhitespace || $0.isNewline }.joined(separator: " ")
    }

    /// For looking words up: small letters, no accents, no apostrophes, and one space between words.
    static func plain(_ text: String) -> String {
        // "He'll" with its apostrophe dropped would be another word.
        let text = text.replacingOccurrences(of: #"(?i)['\u2019]ll\b"#, with: " will", options: .regularExpression)
        return DistressCheck.normalise(text.folding(options: [.diacriticInsensitive, .widthInsensitive], locale: nil))
    }

    static func holds(_ plain: String, _ phrase: String) -> Bool { (" " + plain + " ").contains(" " + phrase + " ") }

    static func holds(_ plain: String, anyOf phrases: [String]) -> Bool {
        let text = " " + plain + " "
        return phrases.contains { text.contains(" " + $0 + " ") }
    }
}

extension Vault {
    /// A new story, with what is known already filled in: an only child is whose it is, with their age group and what to
    /// leave out. Calmer to start with. Each can be changed, and none of it is asked twice.
    public func newStory(now: Date, calendar: Calendar) -> StoryWish {
        var wish = StoryWish()
        wish.isBedtime = true
        let children = profiles.people.filter { $0.stage == .child }
        let groups = Set(children.compactMap { $0.age(on: now, calendar: calendar).map(StoryAge.init(years:)) })
        if groups.count == 1, let group = groups.first { wish.age = group }
        guard children.count == 1, let child = children.first else { return wish }
        wish.madeBy = child.id
        wish.leaveOut = StoryWish.lines(storyFriends.leaveOut[child.id] ?? [])
        return wish
    }
}
