import Foundation

/// When the privacy cover stays out of the way (Michael's decision, 30 Dec 2026). One of iOS's permission prompts stops
/// Inglenook being the app in front, which would put the cover over the page that says why it is being asked. So between
/// Inglenook's own ask and its answer the cover waits, for a minute at most.
///
/// The wait is for the prompt and nothing else. The prompt takes each window out of front once. A window that goes out of
/// front a second time, or after the answer, does so for something else, such as the app switcher, and the cover goes up.
///
/// It never waits once Inglenook goes to the background. That is when iOS takes the app switcher's picture, and when the
/// person has left, prompt or no prompt.
public struct CoverHold: Sendable, Equatable {
    /// The longest one prompt keeps the cover away, however long it is left unanswered.
    public static let longest: TimeInterval = 60
    /// For Inglenook to come back to the front once the prompt is answered.
    public static let settling: TimeInterval = 1

    /// Until when, on a clock that only goes forward. Nil when nothing is being asked.
    private var until: TimeInterval?
    /// The windows the prompt has taken out of front already.
    private var behind: Set<String> = []
    private var isAnswered = false

    public init() {}

    /// Inglenook has just brought a prompt up. Not for one already answered, which shows nothing.
    public mutating func asked(at now: TimeInterval) {
        until = now + Self.longest
        behind = []
        isAnswered = false
    }

    /// One of Inglenook's windows is going out of front. The first time is the prompt. Any other isn't, so the wait ends.
    public mutating func wentInactive(_ window: String, at now: TimeInterval) {
        guard isHeld(at: now) else { return }
        if isAnswered || !behind.insert(window).inserted { until = nil }
    }

    /// The prompt was answered. Never makes the wait longer than it was.
    public mutating func answered(at now: TimeInterval) {
        guard let until else { return }
        isAnswered = true
        self.until = min(until, now + Self.settling)
    }

    /// The person left. Nothing is held from here, even if the prompt is still up when they come back.
    public mutating func wentToBackground() { until = nil }

    /// Whether there is any wait now.
    public func isHeld(at now: TimeInterval) -> Bool { until.map { now < $0 } ?? false }

    /// How long until the wait ends by itself.
    public func left(at now: TimeInterval) -> TimeInterval? { until.map { max(0, $0 - now) } }

    /// Whether the cover goes up.
    /// - Parameters:
    ///   - isUnlocked: the lock screen shows nothing private, so it needs none.
    ///   - inBackground: always covered, whatever is being asked.
    public func covers(isUnlocked: Bool, isActive: Bool, inBackground: Bool, at now: TimeInterval) -> Bool {
        guard isUnlocked, !isActive || inBackground else { return false }
        return inBackground || !isHeld(at: now)
    }
}
