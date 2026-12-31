import Foundation

/// Ticking a reminder or a chore off, as To do and Home show it. The row shows the tick at once, struck
/// through, with a haptic, and stays where it is, with Undo at the foot of the screen. Reminders is
/// written only once Undo has had its time (or at once as Inglenook is left or locks), so Undo never has
/// to unpick what iOS did with a repeating chore. Only then does the row move. Held in memory only,
/// never written anywhere (rule 6). Plain code, no brain (rule 12).
public struct TickQueue: Sendable, Equatable {
    /// How long Undo is offered, from the tick, before Reminders is written.
    public static let undoFor: TimeInterval = ResultTime.withUndo

    public struct Tick: Sendable, Equatable, Identifiable {
        public let reminder: FamilyReminder
        public let at: Date
        /// How long this one offers Undo: longer with VoiceOver.
        public let undoLasts: TimeInterval
        public var id: String { reminder.id }
        var isOverAt: Date { at.addingTimeInterval(undoLasts) }
    }

    public private(set) var ticks: [Tick] = []

    public init() {}

    /// Ticks one off. Ticking it again while it waits changes nothing.
    public mutating func tick(_ reminder: FamilyReminder, at now: Date, undoLasts: TimeInterval = TickQueue.undoFor) {
        guard !isTicked(reminder.id) else { return }
        ticks.append(Tick(reminder: reminder, at: now, undoLasts: undoLasts))
    }

    /// Undo, or a second tap on the circle while it waits: it was never written, so nothing changes.
    @discardableResult
    public mutating func undo(_ id: String) -> Bool {
        let before = ticks.count
        ticks.removeAll { $0.id == id }
        return ticks.count != before
    }

    public func isTicked(_ id: String) -> Bool { ticks.contains { $0.id == id } }

    /// What is still to do, without what was just ticked, for a count or a sum. A list shows the row, ticked.
    public func stillToDo(_ reminders: [FamilyReminder]) -> [FamilyReminder] {
        reminders.filter { !isTicked($0.id) }
    }

    /// How long until they are written, or nil with none waiting. They go together, once the newest has had its Undo
    /// time, so a list being ticked down moves once at the end and not under the next tap.
    public func wait(now: Date) -> TimeInterval? {
        ticks.map(\.isOverAt).max().map { max($0.timeIntervalSince(now), 0) }
    }

    /// The ticks to write to Reminders: all of them once the last Undo is over, and none before. Each stays
    /// here, ticked in its place, until `written` says Reminders has been read again with it ticked, so it never
    /// flickers back.
    public func due(now: Date) -> [Tick] { wait(now: now) == 0 ? ticks : [] }

    /// Written to Reminders and read back: it leaves the queue.
    public mutating func written(_ id: String) {
        ticks.removeAll { $0.id == id }
    }

    /// Every tick, taken out to be written now: as Inglenook is left or locks, nothing ticked is lost.
    public mutating func all() -> [Tick] {
        defer { ticks = [] }
        return ticks
    }

    public static func line(for reminder: FamilyReminder) -> String { "Done: \(reminder.title)" }
}
