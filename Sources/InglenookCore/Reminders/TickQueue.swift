import Foundation

/// Ticking a reminder or a chore off, as To do and Today show it. The row shows the tick at once,
/// with a haptic, stays a moment so the tick is seen, then leaves the list with Undo at the foot of
/// the screen. Reminders is written only once Undo has had its time (or at once when Inglenook
/// locks), so Undo never has to unpick what iOS did with a repeating chore. Held in memory only,
/// never written anywhere (rule 6). Plain code, no brain (rule 12).
public struct TickQueue: Sendable, Equatable {
    /// How long a ticked row stays in the list, ticked, before it leaves.
    public static let leaveAfter: TimeInterval = 1
    /// How long Undo is offered, from the tick, before Reminders is written.
    public static let undoFor: TimeInterval = 6

    public struct Tick: Sendable, Equatable, Identifiable {
        public let reminder: FamilyReminder
        public let at: Date
        public var id: String { reminder.id }
    }

    public private(set) var ticks: [Tick] = []
    /// How long this one offers Undo. `undoFor`, but for a UI test on a busy Mac, which can take that long to look.
    public let undoLasts: TimeInterval

    public init(undoLasts: TimeInterval = TickQueue.undoFor) { self.undoLasts = undoLasts }

    /// Ticks one off. Ticking it again while it waits changes nothing.
    public mutating func tick(_ reminder: FamilyReminder, at now: Date) {
        guard !isTicked(reminder.id) else { return }
        ticks.append(Tick(reminder: reminder, at: now))
    }

    /// Undo, or a second tap on the circle before it leaves: it was never written, so nothing changes.
    @discardableResult
    public mutating func undo(_ id: String) -> Bool {
        let before = ticks.count
        ticks.removeAll { $0.id == id }
        return ticks.count != before
    }

    public func isTicked(_ id: String) -> Bool { ticks.contains { $0.id == id } }

    /// True once a ticked row has had its moment and leaves the list.
    public func hasLeft(_ id: String, now: Date) -> Bool {
        ticks.contains { $0.id == id && now.timeIntervalSince($0.at) >= Self.leaveAfter }
    }

    /// The reminders still to list: those ticked a moment ago stay, shown ticked, then go.
    public func listed(_ reminders: [FamilyReminder], now: Date) -> [FamilyReminder] {
        reminders.filter { !hasLeft($0.id, now: now) }
    }

    /// The ticks whose Undo time is over, to be written to Reminders. Each stays here, out of the
    /// list, until `written` says Reminders has been read again with it ticked, so it never flickers back.
    public func due(now: Date) -> [Tick] {
        ticks.filter { now.timeIntervalSince($0.at) >= undoLasts }
    }

    /// Written to Reminders and read back: it leaves the queue.
    public mutating func written(_ id: String) {
        ticks.removeAll { $0.id == id }
    }

    /// Every tick, taken out to be written now: as Inglenook locks, nothing ticked is lost.
    public mutating func all() -> [Tick] {
        defer { ticks = [] }
        return ticks
    }

    /// The newest tick that has left the list, for the line with Undo: "Done: Bins out".
    public func undoable(now: Date) -> Tick? {
        ticks.last { now.timeIntervalSince($0.at) >= Self.leaveAfter }
    }

    public static func line(for tick: Tick) -> String { "Done: \(tick.reminder.title)" }
}
