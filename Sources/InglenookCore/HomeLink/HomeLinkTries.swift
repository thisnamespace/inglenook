import Foundation

// A home may give two addresses: its own at home, and one for its Tailscale that works while out (30 Dec 2026).
// It is one home with one set of keys, and one counter. So a message is sealed once, and if the first address
// doesn't answer, the very same sealed message goes to the second. The home takes a counter once only, so it can
// never act on it twice, even if both copies arrive.

extension HomeLink {
    /// How long the second address goes first, after the first didn't answer and the second did. Without this, each
    /// message sent while out would wait for the first to give up, and a pass for a lock would run out meanwhile.
    public static let awayFirstFor: TimeInterval = 5 * 60

    /// Where a message goes, in order: the home's own address and then the other, unless the first was missed a
    /// moment ago.
    public static func order(_ address: String, away: String?, missedAt: Date?, now: Date) -> [String] {
        guard let away, away != address else { return [address] }
        guard let missedAt, (0..<awayFirstFor).contains(now.timeIntervalSince(missedAt)) else { return [address, away] }
        return [away, address]
    }

    /// True when it is certain the home got nothing: no connection was made, or it was never sent.
    static func nothingWent(_ error: any Error) -> Bool {
        neverLeft(error) || error is NetworkGuardError || error as? HomeLinkError == .notAtHome || error as? HomeLinkError == .tooBig
            || error as? HomeLinkError == .tooMany
    }
}

/// One sealed message on its way, at each address in turn.
public struct HomeLinkTries: Sendable {
    /// Where it goes next. Nil once there is nowhere left.
    public private(set) var next: String?
    private var rest: [String]
    /// What went wrong so far. One that may have reached the home is never forgotten for one that didn't.
    private var trouble: (any Error)?

    public init(_ addresses: [String]) {
        next = addresses.first
        rest = Array(addresses.dropFirst())
    }

    /// Notes that `next` didn't give the home's own answer, and moves on. Throws once there is no more to try, or the
    /// home itself has refused.
    public mutating func failed(_ error: any Error) throws {
        if let refusal = HomeLinkRefusal.read(error) {
            next = nil
            // The home may have this very message already, from the other address, with its answer lost. It mustn't be
            // sealed again under a new number, which would do it twice.
            if refusal.code == .counter, let trouble, !HomeLink.nothingWent(trouble) { throw HomeLinkError.mayHaveArrived }
            throw error
        }
        if trouble.map(HomeLink.nothingWent) ?? true || !HomeLink.nothingWent(error) { trouble = error }
        guard let another = rest.first else {
            next = nil
            throw trouble ?? error
        }
        next = another
        rest.removeFirst()
    }
}

// MARK: Said plainly

/// What was being asked when something went wrong.
public enum HomeErrand: Sendable, Equatable {
    /// Only reading: nothing could have changed.
    case asking
    /// A pass for a lock, a garage door or the alarm, which changes nothing by itself.
    case pass
    /// An everyday change or an automation. One held up on the way could still arrive within 10 minutes.
    case change
    /// A lock, a garage door or the alarm, by name. Its pass runs out in seconds, so it can't happen later.
    case secure(String)
}

extension HomeLink {
    /// What to say when the home's own answer didn't come. Never "done", and "nothing was changed" only when that is
    /// certain.
    public static func words(for error: any Error, during errand: HomeErrand) -> String {
        if let refusal = error as? HomeRefusal { return refusal.message }
        if let refusal = HomeLinkRefusal.read(error) {
            switch refusal.code {
            // Settings says of these that Inglenook tries again by itself. It never repeats a change.
            case .counter, .tooBig, .badMessage, .slowDown: return errand == .asking ? refusal.message : unanswered(errand, "Your home couldn't use that message")
            case .codeEnded, .notLinked, .clock, .version, .outside, .notAllowed: return refusal.message
            }
        }
        if error as? HomeLinkError == .tooMany {
            return "Your home has been asked a lot in the last minute" + (errand == .asking ? "." : ", so nothing was changed.") + " Try again shortly."
        }
        if nothingWent(error) {
            return errand == .asking ? "Your home isn't in reach. Be on your Wi-Fi at home, or connected to your Tailscale."
                : "Your home couldn't be reached, so nothing was changed."
        }
        return unanswered(errand, "Your home didn't answer")
    }

    private static func unanswered(_ errand: HomeErrand, _ what: String) -> String {
        switch errand {
        case .asking: "\(what)."
        case .pass: "\(what), so nothing was changed. Try again."
        case .change: "\(what), so this couldn't be confirmed. It may still happen in the next few minutes. Look before you try again."
        case .secure(let name): "\(what), so this couldn't be confirmed. Check \(name) before you try again."
        }
    }
}
