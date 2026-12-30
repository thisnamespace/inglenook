import Foundation

// One change to a sticker chart or a stay, done once however many times it is asked for (30 Dec 2026). Each tap has a
// word of its own. If the answer is lost, the phone asks again with the same word and the home does it once, so a child
// never gets two stickers for one chore. Plain logic: the app does the asking and the waiting.

/// What the home says about one change.
public struct HomeResult: Decodable, Sendable, Equatable {
    public var ok: Bool
    public var why: String?
    /// It had been done already, by an earlier try whose answer was lost.
    public var again: Bool?

    public init(ok: Bool, why: String? = nil, again: Bool? = nil) {
        self.ok = ok
        self.why = why
        self.again = again
    }

    /// Why it wasn't done, in words.
    public var words: String {
        switch why {
        case "no_such_child": "That child's chart isn't at home any more."
        case "not_allowed": "Your home doesn't let this phone do that."
        case "not_approved": "A grown-up has to look at a sticker before it's sent."
        case "too_big", "too_small", "empty", "not_a_picture": "Your home couldn't use that picture."
        case "full": "Your home has as many as it can keep. Take one away first."
        case "doing": "Your home is still doing that. Look again in a moment."
        case "not_clear": "Your home couldn't make sense of that, so nothing was changed."
        default: "That didn't work, so check how it is now."
        }
    }
}

/// One change on its way, asked for again with the same word until the home has said how it went.
public struct HomeOnce: Sendable, Equatable {
    public static let most = 3
    public static let pause: TimeInterval = 2

    public enum Next: Sendable, Equatable {
        /// Ask again, with the same word, after so many seconds.
        case again(after: TimeInterval)
        case done
        /// The home said no.
        case refused(String)
        /// Nothing more to try, and it can't be told: no answer came, or the home was still doing it.
        case unsure
    }

    public let word: String
    private var tries = 0

    public init(word: String) { self.word = word }

    /// The home answered.
    public mutating func heard(_ result: HomeResult?) -> Next {
        tries += 1
        guard let result else { return tries < Self.most ? .again(after: Self.pause) : .unsure }
        if result.ok { return .done }
        if result.why == "doing" { return tries < Self.most ? .again(after: Self.pause) : .unsure }
        return .refused(result.words)
    }

    /// No answer came, or none that could be opened. Asking again is safe, unless it is certain that nothing went or the
    /// home refused the message, when asking again would only be told the same.
    public mutating func lost(_ error: any Error) -> Next {
        tries += 1
        guard HomeLink.mayHaveBeenDone(error), tries < Self.most else { return .unsure }
        return .again(after: Self.pause)
    }
}

extension HomeLink {
    /// Said when the home answers that it has no such message, as one built before it does, or one with linked phones off.
    public static let unknownWords = "Your home can't do this. Inglenook in Home Assistant may need updating, or linked phones may be switched off there."
    public static let stillDoingWords = HomeResult(ok: false, why: "doing").words

    /// Whether a change could have reached the home, so that tapping it again must use the same word.
    public static func mayHaveBeenDone(_ error: any Error) -> Bool {
        !nothingWent(error) && HomeLinkRefusal.read(error) == nil && !HomeStepsCarrier.isUnknown(to: error)
    }
}

/// The words of changes that nothing is known about. The same change tapped again uses the same word, so it can't be done
/// twice. Any answer from the home ends that, since the person then sees how things are. In memory only.
public struct HomeOnceWords: Sendable, Equatable {
    private var unsure: [String: String] = [:]

    public init() {}

    /// The word for a change: its own from last time if that was never answered, or a new one.
    public func word(for change: String) -> String { unsure[change] ?? UUID().uuidString.lowercased() }

    public mutating func keep(_ word: String, for change: String) { unsure[change] = word }

    public mutating func answered() { unsure = [:] }
}
