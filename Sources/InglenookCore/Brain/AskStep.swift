import Foundation

/// What Inglenook is doing about a question, said on screen and in a hands-free conversation, so a
/// wait isn't silence (Michael, 27 Dec 2026). Never the question, a name or what was found.
public enum AskStep: Sendable, Hashable {
    case thinking
    case weather
    /// The BBC's list of top stories.
    case headlines
    /// The shield is taking personal details out before anything goes.
    case checkingWords
    /// "Claude", "ChatGPT" or "Gemini".
    case searching(String)
    /// The words Claude is searching the web for (`EverydayStream`).
    case searchingFor(String)
    /// The site of a page Claude is reading.
    case reading(String)
    /// The brain's own name.
    case asking(String)

    /// Beside the spinner.
    public var words: String {
        switch self {
        case .thinking: "Thinking\u{2026}"
        case .weather: "Checking Apple Weather\u{2026}"
        case .headlines: "Getting the headlines\u{2026}"
        case .checkingWords: "Taking out personal details\u{2026}"
        case .searching(let name): "\(name) is searching the web\u{2026}"
        case .searchingFor(let words): "Searching for \(words)\u{2026}"
        case .reading(let site): "Reading \(site)\u{2026}"
        case .asking(let name): "Asking \(name)\u{2026}"
        }
    }

    /// Said once when an answer to something you said is slow to come.
    public var spoken: String {
        switch self {
        case .thinking, .checkingWords, .asking: "Let me think."
        case .weather: "Checking the weather."
        case .headlines: "Getting the headlines."
        case .searching, .searchingFor, .reading: "I'm searching the web. It can take a few seconds."
        }
    }

    /// How long a wait is before it is worth saying something.
    public static let quietFor = Duration.milliseconds(1_800)

    /// How long an answer takes before the wait is put into words beside the spinner.
    public static let slowAfter = Duration.seconds(8)
    public static let slow = "This is taking a while. Inglenook is still working on it."
}
