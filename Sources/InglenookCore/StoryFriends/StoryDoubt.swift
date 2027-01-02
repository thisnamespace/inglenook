import Foundation

// What a check wasn't sure of in a story (agreed 2 Jan 2027: a story is never thrown away for what a check finds). A
// doubtful page is asked for again, once. What is still doubtful is marked for the grown-up, who reads it before a child.

/// One thing a check wasn't sure of, and where.
public struct StoryDoubt: Codable, Sendable, Hashable {
    /// The page it is on, counted from nought, or `HomeStory.cover` for the title. Nil for the story as a whole.
    public let place: Int?
    public let why: StoryRefusal

    public init(place: Int?, why: StoryRefusal) {
        self.place = place
        self.why = why
    }

    /// What the grown-up is told beside it. It never repeats the words.
    public var words: String {
        switch why {
        case .adult: "This may be too grown-up for a child."
        case .romance: "There may be romance here."
        case .swearing: "There may be a rude word here."
        case .cruelty: "Someone may be badly hurt here."
        case .weapons: "There may be a weapon here."
        case .drinkAndDrugs: "There may be alcohol, smoking or drugs here."
        case .gambling: "There may be betting here."
        case .brands: "This may name a brand, or a character from a book or a programme. Left in, the story stays at home and can't be saved or shared."
        case .dangerous: "A child could copy something here and be hurt."
        case .secret: "Someone here may be asked to keep a secret from a grown-up."
        case .laughedAt: "This may be unkind to someone."
        case .realPerson: "This may name a real person."
        case .contact: "This reads like an address, a school, a number or a link."
        case .leftOut: "This may have something in it that you said to leave out."
        case .ending: "The story may not end calm and settled."
        case .worry: "Someone here may be hurt by, or frightened of, a person who looks after them."
        case .unreadable: "Some of this may not have come out right."
        case .secondLook: "The second check wasn't sure about this."
        case .unchecked: "The second check couldn't run, so only Inglenook's own has looked at this story. Read it with a little more care."
        }
    }
}

/// Ways a story could go, for a child to pick from.
public struct StoryWays: Sendable, Equatable {
    public var words: [String]
    /// The second check couldn't run, so only Inglenook's own has looked at them.
    public var isUnchecked = false

    /// Said above them, for the grown-up.
    public static let unchecked = "The second check couldn't run, so read these yourself before you read them out."
}

/// A story in numbered parts, as the second look and a page asked for again go by them: the title, each page, then what
/// would be remembered.
struct StoryParts {
    let words: [String]
    /// Where each is in the story. Nil for something to be remembered.
    let places: [Int?]
    private let pageCount: Int

    init(_ draft: HomeStoryDraft) {
        words = [draft.title] + draft.pages + draft.toRemember.map(\.words)
        places = [HomeStory.cover] + draft.pages.indices.map { $0 } + draft.toRemember.map { _ in nil }
        pageCount = draft.pages.count
    }

    /// Those to go, each under its number.
    func listed(_ parts: [Int]? = nil) -> [String] {
        (parts ?? Array(words.indices)).filter(words.indices.contains).map { "Part \($0 + 1) (\(name($0))): \(words[$0])" }
    }

    func name(_ part: Int) -> String {
        part == 0 ? "the title" : part == pageCount ? "the last page" : part < pageCount ? "page \(part)" : "something remembered"
    }

    func part(at place: Int) -> Int { place == HomeStory.cover ? 0 : place + 1 }
}
