import Foundation

/// Each kind of thing Inglenook hands iOS to show or play outside its lock (rule 10). What each
/// says follows the level outside the lock: `LockScreenSettings.level`.
public enum LockScreenItem: String, CaseIterable, Sendable {
    /// The morning briefing's notifications (`BriefingBuilder`).
    case briefing
    /// Nudges: a new clash, chores overdue, a birthday, time to leave (`NudgeBuilder`, `LeaveByPlanner`),
    /// and a walk, a stretch and something new in the family's chat, which say the same at every level (`MovementNudges`,
    /// `FamilyChatNotice`).
    case nudge
    /// A check-in's asks (`CheckInPlanner.wording`).
    case checkIn
    /// A check-in's spoken clip, a sound file played as its notification's sound (`CheckInPlanner.clipText`).
    case voiceClip
    /// The alarm a check-in may finish with (`CheckInPlanner.alarmTitle`).
    case checkInAlarm
    /// A task timer's Live Activity and its time's-up notification (`TaskTimer.label`).
    case taskTimer
    /// Sit with me's countdown on the Lock Screen (`TaskTimer.label`).
    case sitWithMe

    /// Every notification identifier starts with one of these, so a delivered one can be told apart.
    public static let briefingPrefix = "briefing-"
    /// The evening's line about tomorrow, which goes and comes with the mornings.
    public static let tomorrowPrefix = briefingPrefix + "tomorrow-"
    public static let nudgePrefix = "nudge-"
    public static let checkInPrefix = "checkin-"
    /// A nudge too, with a prefix of its own so that the other nudges being planned again leaves it alone.
    public static let movementPrefix = "move-"
    /// Something new in the family's chat (`FamilyChatNotice`), with a prefix of its own for the same reason.
    public static let chatPrefix = "chat-"

    /// The kind of a notification, from its identifier. Nil for one Inglenook didn't make.
    public init?(notificationID id: String) {
        if id == TaskTimer.notificationID {
            self = .taskTimer
        } else if id.hasPrefix(Self.briefingPrefix) {
            self = .briefing
        } else if id.hasPrefix(Self.nudgePrefix) || id.hasPrefix(Self.movementPrefix) || id.hasPrefix(Self.chatPrefix) {
            self = .nudge
        } else if id.hasPrefix(Self.checkInPrefix) {
            self = .checkIn
        } else {
            return nil
        }
    }

    /// How much this kind says at a level: 0 is nothing at all, 1 says only that there is
    /// something (a count, "A check-in is waiting", "Timer"), and 2 gives titles, times and names.
    /// Two levels with the same number word this kind the same way: `OutsideLevelChangeTests`
    /// holds each number to the wording it stands for.
    public func detail(at level: BriefingLevel) -> Int {
        switch (self, level) {
        case (_, .details): 2
        case (_, .summary): 1
        // With the briefing off there is no briefing, nudge, clip or alarm. A check-in still asks, and
        // a timer still counts down, saying only that one is waiting or running.
        case (.briefing, .off), (.nudge, .off), (.voiceClip, .off), (.checkInAlarm, .off): 0
        case (.checkIn, .off), (.taskTimer, .off), (.sitWithMe, .off): 1
        }
    }

    /// True for the kinds shown as a Live Activity, which can't be reworded in place: Inglenook
    /// ends it and starts it again.
    public var isLiveActivity: Bool { self == .taskTimer || self == .sitWithMe }
}

/// What to do when the level outside the lock changes: in Settings, Briefing, or because Calendars
/// was switched off. Nothing already scheduled or showing may say more than the new level allows
/// (rule 10). Plain code; the app does what it says.
public struct OutsideLevelChange: Equatable, Sendable {
    public var from: BriefingLevel
    public var to: BriefingLevel

    public init(from: BriefingLevel, to: BriefingLevel) {
        self.from = from
        self.to = to
    }

    /// True when the new level shows less than the old one.
    public var lowered: Bool { LockScreenItem.allCases.contains { $0.detail(at: to) < $0.detail(at: from) } }

    /// Kinds whose delivered notifications, or Live Activities showing now, say more than the new
    /// level allows. They come down: a notification already delivered can't be reworded.
    public var takeDown: Set<LockScreenItem> {
        Set(LockScreenItem.allCases.filter { $0.detail(at: to) < $0.detail(at: from) })
    }

    /// Kinds whose scheduled notifications, sound files and running Live Activities are worded
    /// again at the new level, either way: less after lowering, more after raising.
    public var reword: Set<LockScreenItem> {
        Set(LockScreenItem.allCases.filter { $0.detail(at: to) != $0.detail(at: from) })
    }

    /// True for a delivered notification, by its identifier, that must come down.
    public func takesDown(notificationID id: String) -> Bool {
        guard let item = LockScreenItem(notificationID: id) else { return false }
        return takeDown.contains(item)
    }

    /// The delivered notifications to remove, from the identifiers iOS lists.
    public func delivered(toRemove ids: [String]) -> [String] {
        ids.filter(takesDown(notificationID:))
    }
}
