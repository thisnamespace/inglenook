import Foundation

// What a form changed. Saving writes these fields and leaves the rest of the event or the reminder
// as the calendar has it now. Writing the whole form back put one copy's place on every copy of an
// event, undid what someone else on a shared calendar had changed meanwhile, and rewrote a chore's
// repeat rule, dropping its end date, when only its title was edited (26 Dec 2026).

/// The fields of an event the form changed. Nil leaves that field alone.
public struct EventEdit: Sendable, Equatable {
    /// The start, the end and all day go together: an end means nothing without its start.
    public struct Times: Sendable, Equatable {
        public var start: Date
        public var end: Date
        public var isAllDay: Bool

        public init(start: Date, end: Date, isAllDay: Bool) {
            self.start = start
            // A timed event lasts at least a minute, and none ends before it starts.
            self.end = isAllDay ? max(end, start) : max(end, start.addingTimeInterval(60))
            self.isAllDay = isAllDay
        }
    }

    public var title: String?
    public var times: Times?
    /// Empty clears the place.
    public var location: String?
    /// A new repeat, `.never` to stop it repeating. Never `.other`: a rule Inglenook doesn't offer
    /// can be kept, but not picked. On a repeating event it can only be saved for this and later
    /// ones (`EventSpan`).
    public var repeats: EventRepeat?
    /// The alerts it should have now. Only alerts set from the start are changed (`EventAlert.plan`).
    public var alerts: [EventAlert]?
    /// Empty clears the notes.
    public var notes: String?

    /// - Parameter original: the event as the form opened on it.
    public init(_ draft: EventDraft, from original: EventDraft) {
        // The title as typed, not as tidied: one that is long or has two lines isn't cut short by
        // a change to something else.
        title = draft.title == original.title ? nil : draft.cleanTitle
        let sameTimes = draft.start == original.start && draft.end == original.end && draft.isAllDay == original.isAllDay
        times = sameTimes ? nil : Times(start: draft.start, end: draft.end, isAllDay: draft.isAllDay)
        let place = draft.location.map(Self.trimmed)
        location = place == Self.trimmed(original.location ?? "") ? nil : place
        // A repeat, alerts or notes the form didn't know (nil) are left as the calendar has them.
        if let wanted = draft.repeats, wanted.kind != .other, wanted != original.repeats {
            repeats = wanted
        } else {
            repeats = nil
        }
        // Alerts are compared as a set: the same two in the other order are no change.
        alerts = draft.alerts.map(Set.init) == original.alerts.map(Set.init) ? nil : draft.alerts
        let words = draft.notes.map(Self.trimmed)
        notes = words == nil || words == Self.trimmed(original.notes ?? "") ? nil : words
    }

    public var isEmpty: Bool {
        title == nil && times == nil && location == nil && repeats == nil && alerts == nil && notes == nil
    }

    private static func trimmed(_ text: String) -> String { text.trimmingCharacters(in: .whitespacesAndNewlines) }
}

/// The fields of a reminder or chore the form changed. Nil leaves that field alone.
public struct ReminderEdit: Sendable, Equatable {
    public struct Due: Sendable, Equatable {
        /// Nil takes the due date away.
        public var date: Date?
        public var hasTime: Bool

        public init(date: Date?, hasTime: Bool) {
            self.date = date
            self.hasTime = date != nil && hasTime
        }
    }

    public var title: String?
    public var due: Due?
    /// Never `.other`: a rule Inglenook doesn't offer can be kept, but not picked.
    public var repeats: ReminderRepeat?
    /// Whether the due date went to another day. A plain "every week" on a Monday then follows it.
    public var movesDay: Bool

    /// - Parameter original: the reminder as the form opened on it.
    public init(_ draft: ReminderDraft, from original: ReminderDraft, calendar: Calendar = .current) {
        title = draft.title == original.title ? nil : draft.cleanTitle
        let now = Due(date: draft.due, hasTime: draft.dueHasTime)
        due = now == Due(date: original.due, hasTime: original.dueHasTime) ? nil : now
        repeats = draft.repeats == original.repeats || draft.repeats == .other ? nil : draft.repeats
        if due != nil, let to = draft.due, let from = original.due {
            movesDay = !calendar.isDate(to, inSameDayAs: from)
        } else {
            movesDay = false
        }
    }

    public var isEmpty: Bool { title == nil && due == nil && repeats == nil }
}

extension ReminderDraft {
    /// The form's starting point for a reminder already in Reminders.
    public init(of reminder: FamilyReminder) {
        self.init(title: reminder.title, due: reminder.due, dueHasTime: reminder.dueHasTime, repeats: reminder.repeats)
    }
}

/// Which of a reminder's alarms belong to its due time, and whether it needs one.
///
/// Apple's Reminders notifies for an alarm. A due time on its own only says when something is due,
/// so a timed reminder Inglenook makes needs an alarm at that time to ring.
public enum ReminderAlarms {
    /// An alarm as EventKit holds it: at a set time, or some seconds from the due time. One for a
    /// place has neither here, and is never touched.
    public struct Alarm: Sendable, Equatable {
        public var date: Date?
        public var offset: TimeInterval?

        public init(date: Date? = nil, offset: TimeInterval? = nil) {
            self.date = date
            self.offset = offset
        }
    }

    public struct Plan: Sendable, Equatable {
        /// The positions, in the alarms given, of those to take away.
        public var remove: [Int]
        /// When to set a new one, or nil for none.
        public var add: Date?
    }

    /// - Parameters:
    ///   - old: the due time it had, or nil when it had none.
    ///   - new: the due time it has now, or nil when it has none.
    public static func plan(_ alarms: [Alarm], from old: Date?, to new: Date?) -> Plan {
        // Only the alarm at the old due time is Inglenook's to move. An early one the person set is kept.
        let remove = alarms.indices.filter { index in
            guard let old, let date = alarms[index].date else { return false }
            return abs(date.timeIntervalSince(old)) < 60
        }
        guard let new else { return Plan(remove: Array(remove), add: nil) }
        let kept = alarms.indices.filter { !remove.contains($0) }.map { alarms[$0] }
        let already = kept.contains { alarm in
            alarm.offset == 0 || (alarm.date.map { abs($0.timeIntervalSince(new)) < 60 } ?? false)
        }
        return Plan(remove: Array(remove), add: already ? nil : new)
    }
}
