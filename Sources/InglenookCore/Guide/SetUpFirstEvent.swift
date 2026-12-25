import Foundation

/// The walk-through's last screen: the family's own day as Inglenook reads it, so the person sees
/// it working before they leave. Today's first event still to come, or on now, or the next one
/// after today when today's are over, shown as Today's row shows it: whose it is and any clash.
/// Worked out from the events read live a moment ago and held only while the screen shows them:
/// nothing here is kept (rule 6). Plain code, so it shows the same with no brain (rule 12).
public struct SetUpFirstEvent: Sendable, Equatable {
    /// The event to show, or nil when there is nothing today or in the days read.
    public var event: FamilyEvent?
    /// Over the event: "On now", "First today", "Next today", "Tomorrow", or the weekday.
    public var heading: String
    /// Said before the event when it isn't today's: "Nothing on today." or "Nothing more on
    /// today." With no event at all, what the screen says in its place.
    public var lead: String?
    /// Under the event: where it came from, that none of it is kept and, while no calendar has a
    /// name, how to give one.
    public var footer: String

    /// What the screen says when calendars are off, with the way to switch them on.
    public static let calendarsOff =
        "Calendars are off, so Inglenook has no day to show you yet. Switch them on here, or later in Settings, Connections."

    /// Under the event: where it came from, and that none of it is kept.
    public static let readLive = "Read from your calendar just now. Inglenook keeps none of it."

    /// While no calendar has a name, why the event says nothing about whose it is.
    public static let noNames = "Put a name to each calendar in Settings, People, and Inglenook says whose each event is."

    /// - Parameters:
    ///   - events: the events read live, from the start of today on, as Today has them.
    ///   - namesOnCalendars: whether any calendar has a family member's name, so rows say whose.
    public static func pick(events: [FamilyEvent], now: Date, calendar: Calendar, namesOnCalendars: Bool) -> SetUpFirstEvent {
        let startOfToday = calendar.startOfDay(for: now)
        let startOfTomorrow = calendar.date(byAdding: .day, value: 1, to: startOfToday) ?? startOfToday
        let startOfNextDay = calendar.date(byAdding: .day, value: 2, to: startOfToday) ?? startOfTomorrow
        let today = events.filter { $0.start < startOfTomorrow && $0.end > startOfToday }
        let left = today.filter { $0.end > now }

        let chosen: FamilyEvent?
        let heading: String
        var lead: String?
        if let first = first(of: left) {
            chosen = first
            if !first.isAllDay, first.start <= now {
                heading = "On now"
            } else if today.contains(where: { !$0.isAllDay && $0.end <= now }) {
                heading = "Next today"
            } else {
                heading = "First today"
            }
        } else {
            let later = events.filter { $0.start >= startOfTomorrow }
            let firstDay = later.map { calendar.startOfDay(for: $0.start) }.min()
            chosen = firstDay.flatMap { day in first(of: later.filter { calendar.isDate($0.start, inSameDayAs: day) }) }
            if let chosen {
                lead = today.isEmpty ? "Nothing on today." : "Nothing more on today."
                heading = chosen.start < startOfNextDay ? "Tomorrow" : weekday(of: chosen.start, calendar: calendar)
            } else {
                lead = today.isEmpty ? "Nothing on today or in the week ahead." : "Nothing more on today or in the week ahead."
                heading = "Today"
            }
        }
        let footer = chosen == nil || namesOnCalendars ? readLive : readLive + " " + noNames
        return SetUpFirstEvent(event: chosen, heading: heading, lead: lead, footer: footer)
    }

    /// The first of a day's events: a timed one before an all-day one, since a timed event is
    /// something to be at.
    private static func first(of events: [FamilyEvent]) -> FamilyEvent? {
        let order: (FamilyEvent, FamilyEvent) -> Bool = { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
        return events.filter { !$0.isAllDay }.min(by: order) ?? events.filter(\.isAllDay).min(by: order)
    }

    /// "Saturday", in the app's British English, as `FamilyEvent.contextItem` writes days.
    private static func weekday(of date: Date, calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }
}
