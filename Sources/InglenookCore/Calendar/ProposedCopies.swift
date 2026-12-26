import Foundation

// A change or a delete that a brain, a skill, a pasted answer or an AI app proposed, to an event
// that is in several calendars (`SameEvent`). The card under "Waiting for you" offers every copy
// Inglenook may change, as the hand-made change and delete cards do (Michael, 26 Dec 2026). Both
// tools always wait for the person's tap (rule 4), so the copies are only ever reached from that
// tap. Each copy is then its own action, checked by `ActionValidator` again, and found by its own
// identifier and occurrence date (`OccurrenceCopies`): a copy that can't be found is named and left.

public enum ProposedCopies {
    /// The actions whose card may offer every copy.
    public static let tools: Set<String> = ["calendar.update", "calendar.delete"]

    /// The event an action names, among the events read: by its own id or any copy's.
    public static func event(for action: ProposedAction, in events: [FamilyEvent]) -> FamilyEvent? {
        guard tools.contains(action.tool), let id = action.arguments["eventID"], !id.isEmpty else { return nil }
        return events.first { $0.inCalendars.contains { $0.id == id } }
    }

    /// The copies the card offers, the one the action names first. Only copies in calendars
    /// Inglenook may change. Empty unless there are two or more, and when the named copy is not
    /// one Inglenook may change: the card then offers that one only, as before.
    public static func copies(for action: ProposedAction, in events: [FamilyEvent]) -> [CalendarCopy] {
        guard let event = event(for: action, in: events), let id = action.arguments["eventID"] else { return [] }
        let changeable = event.changeableCopies
        guard changeable.count > 1, let named = changeable.first(where: { $0.id == id }) else { return [] }
        return [named] + changeable.filter { $0.id != id }
    }

    /// The same action once for each copy, each naming that copy's own id. Where it came from
    /// (an email, someone else's words) goes with each one, so `ActionValidator` sees the same.
    public static func actions(_ action: ProposedAction, copies: [CalendarCopy]) -> [ProposedAction] {
        copies.map { copy in
            var one = action
            one.id = UUID()
            one.arguments["eventID"] = copy.id
            return one
        }
    }

    /// The card's line under the summary: "In 3 calendars: Ella, Family and School."
    public static func line(_ copies: [CalendarCopy]) -> String? {
        guard copies.count > 1 else { return nil }
        var seen = Set<String>()
        let names = copies.map { $0.calendarTitle.isEmpty ? "a calendar" : $0.calendarTitle }
            .filter { seen.insert($0).inserted }
        return "In \(copies.count) calendars: \(EventRowStyle.list(names))."
    }

    /// The button for every copy: "Change all 3 copies" or "Delete all 3 copies".
    public static func allTitle(_ tool: String, count: Int) -> String {
        "\(tool == "calendar.delete" ? "Delete" : "Change") all \(count) copies"
    }

    /// The button for the named copy alone: "Delete only from Ella" or "Change only in Ella".
    public static func onlyTitle(_ tool: String, copy: CalendarCopy) -> String {
        let name = copy.calendarTitle.isEmpty ? "this calendar" : copy.calendarTitle
        return tool == "calendar.delete" ? "Delete only from \(name)" : "Change only in \(name)"
    }
}

extension EventEdit {
    public init(title: String? = nil, times: Times? = nil, location: String? = nil, repeats: EventRepeat? = nil,
                alerts: [EventAlert]? = nil, notes: String? = nil) {
        self.title = title
        self.times = times
        self.location = location
        self.repeats = repeats
        self.alerts = alerts
        self.notes = notes
    }

    /// What a brain's `calendar.update` changes on one copy, as that copy is now: a new title if it
    /// gave one that differs, and the times if it gave a start or an end, worked out from this
    /// copy's own times (a new start with no end keeps its length). Never the place, which the
    /// brain can't change, so a place that differs on another copy stays.
    public static func proposed(title: String?, start newStart: Date?, end newEnd: Date?,
                                to current: (title: String, start: Date, end: Date, isAllDay: Bool)) -> EventEdit {
        var edit = EventEdit()
        let typed = title?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !typed.isEmpty, typed != current.title { edit.title = typed }
        if newStart != nil || newEnd != nil {
            let times = OccurrenceChange.times(start: current.start, end: current.end, isAllDay: current.isAllDay,
                                               newStart: newStart, newEnd: newEnd)
            if times.start != current.start || times.end != current.end {
                edit.times = Times(start: times.start, end: times.end, isAllDay: current.isAllDay)
            }
        }
        return edit
    }
}
