import Foundation
import InglenookCore

/// "What could we do on Saturday?" (`FreeTimeQuestion`): plain code, from the calendar, the profiles and the
/// weather Inglenook already holds. Nothing is looked up or sent.
extension AppModel {
    func freeTimeWords(_ question: FreeTimeQuestion, now: Date, calendar: Calendar) -> String {
        let people = vault.profiles.people
        // Off, or refused by iOS: said so, since not read is not free.
        let seesCalendar = vault.policy.allows(.read, on: .calendar) && !systemRefusesCalendars
        let free = seesCalendar
            ? OutingScorer.free(people, events: events(from: question.start, to: question.end), from: question.start, to: question.end) : nil
        return FreeTimeAnswer.words(question, people: people, free: free, weather: weather(on: question.start), now: now, calendar: calendar)
    }
}
