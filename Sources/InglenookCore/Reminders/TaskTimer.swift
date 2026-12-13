import Foundation

/// A timer on one to-do: "25 minutes on Ring the plumber". One runs at a time. It holds the
/// to-do's id and never its title, which is read live. Plain code, no brain (rule 12).
/// Roadmap 8.7, from docs/plans/extra-support.md.
public struct TaskTimer: Codable, Sendable, Hashable {
    /// The lengths offered, in minutes.
    public static let presets = [5, 10, 15, 25, 45]
    /// The longest a timer runs. iOS ends a Live Activity after 8 hours; a task timer is far shorter.
    public static let longest = 120
    /// Pending notification requests a timer may use: the one that says time is up.
    /// `CheckInPlanner.budget` leaves room for it, so everything together stays within iOS's 64.
    public static let notifications = 1
    /// The identifier of that notification. Fixed and opaque: it names no task.
    public static let notificationID = "task-timer-end"

    public var reminderID: String
    public var started: Date
    public var ends: Date

    public init(reminderID: String, minutes: Int, started: Date) {
        self.reminderID = reminderID
        self.started = started
        self.ends = started.addingTimeInterval(Double(min(max(minutes, 1), TaskTimer.longest)) * 60)
    }

    public func isRunning(at now: Date) -> Bool { now < ends }

    /// Whole minutes left, rounded up, so 30 seconds left says 1 minute. 0 once time is up.
    public func minutesLeft(at now: Date) -> Int {
        max(0, Int((ends.timeIntervalSince(now) / 60).rounded(.up)))
    }

    /// "12 minutes left", "1 minute left", or "Time's up".
    public func leftLabel(at now: Date) -> String {
        let left = minutesLeft(at: now)
        return left == 0 ? "Time's up" : "\(left) minute\(left == 1 ? "" : "s") left"
    }

    /// The whole length, in minutes.
    public var minutes: Int { Int((ends.timeIntervalSince(started) / 60).rounded()) }

    /// What the Lock Screen and the time's-up notification may say. At Titles, times and names:
    /// the to-do's title. Below that: only that a timer is running, as the briefing level allows
    /// outside the lock (rule 10).
    public static func label(title: String?, level: BriefingLevel) -> String {
        guard level == .details, let title = title.map(BriefingBuilder.short), !title.isEmpty else { return "Timer" }
        return title
    }

    /// The notification when time is up, worded at the same level.
    public static func timeUp(title: String?, level: BriefingLevel) -> (title: String, body: String) {
        let label = label(title: title, level: level)
        return label == "Timer" ? ("Time's up", "Your timer has finished.") : ("Time's up", label)
    }
}
