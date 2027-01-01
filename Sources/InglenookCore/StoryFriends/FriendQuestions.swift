import Foundation

/// The questions a friend is made with, asked one at a time. Their words are fixed, and no answer is ever
/// offered: the child does the inventing.
public enum FriendQuestions {
    /// Where to begin. It changes only the order.
    public enum Start: String, Codable, Sendable, CaseIterable, Identifiable {
        case telling, drawing, silly

        public var id: String { rawValue }

        public var words: String {
            switch self {
            case .telling: "Start by telling"
            case .drawing: "Start with a drawing"
            case .silly: "Start with silly questions"
            }
        }
    }

    public static func words(for question: StoryFriend.Question) -> String {
        switch question {
        case .name: "What are they called?"
        case .kind: "What are they? An animal, a person, something else?"
        case .wears: "What do they always wear?"
        case .pocket: "What's always in their pocket?"
        case .scared: "What are they scared of?"
        case .bestFriend: "Who is their best friend?"
        case .says: "What do they say a lot?"
        case .never: "What would they never do?"
        }
    }

    public static func order(_ start: Start) -> [StoryFriend.Question] {
        switch start {
        case .telling, .drawing: [.name, .kind, .wears, .pocket, .scared, .bestFriend, .says, .never]
        case .silly: [.pocket, .says, .never, .wears, .scared, .bestFriend, .kind, .name]
        }
    }

    /// The first question with no answer yet, "I don't know yet" counting as one. Nil when all have one.
    public static func next(for friend: StoryFriend, start: Start = .telling) -> StoryFriend.Question? {
        order(start).first { !friend.isAnswered($0) }
    }
}
