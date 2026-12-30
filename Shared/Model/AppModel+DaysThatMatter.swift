import Foundation
import InglenookCore

/// The days that matter: what a letter or an email asks for, held against the calendar as it is now
/// (`EventMatcher`). Read live, and nothing of it is kept (rule 6).
extension AppModel {
    /// The event something found is about, or nil with Calendars off or nothing like it in the four weeks either side.
    func eventMatching(_ found: FoundDay) -> EventMatch? {
        guard state == .unlocked, vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars else { return nil }
        let calendar = Calendar.current, day = calendar.startOfDay(for: found.start)
        guard let from = calendar.date(byAdding: .day, value: -EventMatcher.furthestDays, to: day),
              let to = calendar.date(byAdding: .day, value: EventMatcher.furthestDays + 1, to: day) else { return nil }
        return EventMatcher.match(found, in: events(from: from, to: to), people: vault.people,
                                  repeats: { self.eventRepeats(id: $0.id) }, calendar: calendar)
    }

    /// Tomorrow's booked visits, for the line on Home the day before.
    var visitsTomorrow: [FamilyEvent] {
        guard vault.policy.allows(.read, on: .calendar),
              let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date()) else { return [] }
        return BookedVisits.on(tomorrow, in: events, calendar: .current)
    }
}
