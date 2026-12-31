import Foundation

/// A visit with a time of its own to keep to: a museum slot, a table, a performance. The day before, one line says
/// when it is, when to be there and where that time came from, so a family never turns up believing the wrong one.
/// Plain code (rule 12), from the event as the calendar has it now.
public enum BookedVisits {
    private static let telling: Set<String> = ["booking", "booked", "tickets", "ticket", "reservation", "reserved", "slot", "appointment", "visit",
                                               "tour", "matinee", "performance", "museum", "theatre", "panto", "pantomime", "table"]

    /// A timed event whose notes say where its time came from or when to be there, or whose title says it is booked.
    /// One that comes round each week isn't a visit, and neither is one called off.
    public static func isBooked(_ event: FamilyEvent, calendar: Calendar) -> Bool {
        guard !event.isAllDay, event.takesTime else { return false }
        if EventLines.source(in: event.notes) != nil || event.beThereBy(calendar: calendar) != nil { return true }
        return !telling.isDisjoint(with: EventNeeds.words(event.title))
    }

    public static func on(_ day: Date, in events: [FamilyEvent], calendar: Calendar) -> [FamilyEvent] {
        events.filter { calendar.isDate($0.start, inSameDayAs: day) && isBooked($0, calendar: calendar) }
            .sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// Inside Inglenook: "Science Museum is tomorrow at 10:00. Be there by 09:45. The time is from an email from
    /// bookings@museum.example.com, 3 December." With no source on it, the calendar it is in.
    /// - Parameter time: how a time is written, so the device's 12 or 24 hour setting decides.
    public static func line(_ event: FamilyEvent, calendar: Calendar, time: (Date) -> String) -> String {
        var line = "\(event.title) is tomorrow at \(time(event.start))."
        if let by = event.beThereBy(calendar: calendar) { line += " Be there by \(time(by))." }
        if let source = EventLines.source(in: event.notes) { return line + " The time is from \(source)." }
        return line + " The time is from your \(EventMatcher.calendarName(event).map { $0 + " " } ?? "")calendar."
    }

    /// Outside the lock, for the morning of the day before: which kind of thing the time came from and never an
    /// address. At Counts only, the number and the first time.
    public static func outside(_ events: [FamilyEvent], tomorrow: Date, level: BriefingLevel, calendar: Calendar) -> String? {
        let visits = on(tomorrow, in: events, calendar: calendar)
        guard let first = visits.first else { return nil }
        let at = BriefingBuilder.time(first.start, calendar)
        switch level {
        case .off:
            return nil
        case .summary:
            return visits.count == 1 ? "1 booked visit tomorrow, at \(at)" : "\(visits.count) booked visits tomorrow, the first at \(at)"
        case .details:
            var line = "Tomorrow: \(BriefingBuilder.short(first.title)) at \(at)"
            if let by = first.beThereBy(calendar: calendar) { line += ", be there by \(BriefingBuilder.time(by, calendar))" }
            line += EventLines.source(in: first.notes).map { ". The time is from \(TimeSource.kindOnly($0))" } ?? ". The time is from the calendar"
            return visits.count > 1 ? line + ". And \(visits.count - 1) more" : line
        }
    }
}
