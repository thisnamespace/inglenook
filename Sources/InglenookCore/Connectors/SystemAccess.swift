import Foundation

/// Whether iOS or macOS lets Inglenook read a source that is on in Inglenook, as the screens may say it.
///
/// Just after a launch the system can answer no for a moment to something it allows. So a no counts only once it has
/// been the answer for a while, and until then the source is being checked: nothing is said to be off, and nothing is
/// said to be free either. A yes counts at once. The app looks as it unlocks, each time it comes to the front, with
/// every read, and every half second while it is checking (`AppModel.lookAtPermissions`).
public struct SystemAccess: Sendable, Equatable {
    public enum Answer: Sendable, Equatable {
        /// It may be read, or it is off in Inglenook and nobody is asking.
        case readable
        case checking
        case refused
    }

    /// How long the system has to go on saying no before it is taken at its word, in seconds.
    public static let settlesAfter: TimeInterval = 3
    /// How often to look while checking.
    public static let looksEvery: TimeInterval = 0.5

    public private(set) var answer = Answer.readable
    private var since: TimeInterval?

    public init() {}

    /// Takes in what the system says now.
    /// - Parameter now: seconds on a clock that only goes forward.
    /// - Returns: true when it may be read and a moment ago it couldn't be, so it should be read again.
    @discardableResult
    public mutating func look(isOn: Bool, isAllowed: Bool, at now: TimeInterval) -> Bool {
        guard isOn, !isAllowed else {
            let couldNot = answer != .readable
            answer = .readable
            since = nil
            return isOn && couldNot
        }
        // Once settled it stays so until the system says yes, so the notice doesn't come and go.
        guard answer != .refused else { return false }
        let start = since ?? now
        since = start
        answer = now - start >= Self.settlesAfter ? .refused : .checking
        return false
    }

    /// Inglenook locks, or comes back to the front: a check that wasn't finished begins again, since time went by with
    /// nobody looking.
    public mutating func startAgain() {
        if answer == .checking { since = nil }
    }
}
