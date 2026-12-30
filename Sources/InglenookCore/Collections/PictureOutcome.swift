import Foundation

/// What came of looking for one thing's picture, or its price, said plainly in the review (Michael, 30 Dec 2026):
/// a set with half its pictures and no reason why was no use to anyone.
public enum PictureOutcome: Codable, Sendable, Hashable {
    /// Its name has somebody's name or something private in it, so it was never looked up.
    case held
    /// The search didn't run, and why.
    case notSearched(String)
    case noPage
    /// Pages were found, only at sites that weren't agreed to.
    case notAllowed([String])
    /// The site wouldn't answer Inglenook.
    case refused(String)
    /// The site sends on to another one, which has to be agreed to by its own name.
    case moved(from: String, to: String)
    /// The page is there and names no picture.
    case noPicture(String)
    /// The page's picture couldn't be read as one.
    case unreadable(String)
    /// The page didn't clearly say it was about this thing.
    case notAboutIt(String)
    case noAnswer(String)
    /// The page gives no price in pounds.
    case noPrice(String)
    case stopped

    public var words: String {
        switch self {
        case .held: "Its name has a name or something private in it, so it wasn't looked up."
        case .notSearched(let why): why
        case .noPage: "No page about it was found."
        case .notAllowed(let sites): "You haven't allowed \(Self.either(sites))."
        case .refused(let site): "\(site) wouldn't answer Inglenook."
        case .moved(let from, let to): "\(from) sends people to \(to), which you haven't allowed."
        case .noPicture(let site): "The page at \(site) has no picture."
        case .unreadable(let site): "The picture at \(site) couldn't be read."
        case .notAboutIt(let site): "The page at \(site) didn't clearly say it was this."
        case .noAnswer(let site): "\(site) didn't answer."
        case .noPrice(let site): "The page at \(site) gives no price in pounds."
        case .stopped: "It was stopped before this one."
        }
    }

    /// Which of two reasons says more: the one nearer to having a picture.
    var rank: Int {
        switch self {
        case .stopped, .held, .notSearched, .noPage: 0
        case .notAllowed: 1
        case .noAnswer: 2
        case .refused: 3
        case .moved: 4
        case .notAboutIt: 5
        case .noPrice: 6
        case .noPicture: 7
        case .unreadable: 8
        }
    }

    private static func either(_ sites: [String]) -> String {
        guard let last = sites.last else { return "the sites it is at" }
        return sites.count == 1 ? last : sites.dropLast().joined(separator: ", ") + " or " + last
    }
}
