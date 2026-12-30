import Foundation

/// Tell the family: something found in one person's inbox goes in the calendar the family already shares, so it isn't
/// known to one parent only. The calendar is chosen once. iOS doesn't say who a calendar is shared with, so the words
/// say which calendar it is and where to look, and never name anyone on a guess.
public enum TellTheFamily {
    /// "Goes in Home. Anyone you share Home with in Apple's Calendar sees it."
    public static func line(calendar title: String?) -> String {
        guard let title = title?.trimmingCharacters(in: .whitespaces), !title.isEmpty else {
            return "Puts it in the calendar your family shares. You choose which, once."
        }
        return "Goes in \(title). Anyone you share \(title) with in Apple's Calendar sees it."
    }

    /// Whether to offer it: not for something that is on an event in that calendar already.
    public static func isOffered(match: EventMatch?, familyCalendar: String?) -> Bool {
        guard let match else { return true }
        guard let familyCalendar else { return match.event.isKnownToOne }
        return !match.event.inCalendars.contains { $0.calendarID == familyCalendar }
    }
}

extension FamilyEvent {
    /// In one calendar, so maybe with one person.
    var isKnownToOne: Bool { inCalendars.count == 1 }
}
