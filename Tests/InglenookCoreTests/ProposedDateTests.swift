import Foundation
import Testing
@testable import InglenookCore

/// All-day events and reminders due on a day with no time come through as that, and the cards
/// under "Waiting for you" show day, start, end and where each would go, oldest first.
@Suite("Proposed dates")
struct ProposedDateTests {
    let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }()

    @Test func aDateAloneIsAWholeDay() {
        #expect(ProposedDate.isDayOnly("2027-01-05"))
        #expect(!ProposedDate.isDayOnly("2027-01-05T09:00"))
        #expect(!ProposedDate.isDayOnly(nil))
        #expect(ProposedDate.parse("2027-01-05", timeZone: london.timeZone)
                == london.date(from: DateComponents(year: 2027, month: 1, day: 5)))
    }

    @Test func aDayOnlyReminderStaysDayOnly() {
        #expect(!ProposedDate.dueHasTime("2027-01-05", wasDayOnly: false, calendar: london))
        #expect(!ProposedDate.dueHasTime("2027-01-05T00:00:00", wasDayOnly: true, calendar: london))
        #expect(ProposedDate.dueHasTime("2027-01-05T18:00:00", wasDayOnly: true, calendar: london))
        #expect(ProposedDate.dueHasTime("2027-01-05T00:00:00", wasDayOnly: false, calendar: london))
    }

    @Test func theBrainSeesADayOnlyReminderAsADay() {
        #expect(ReminderDue.words(DateComponents(year: 2026, month: 12, day: 26), calendar: london) == "due Sat 26 Dec, any time")
        #expect(ReminderDue.words(DateComponents(year: 2026, month: 12, day: 26, hour: 17, minute: 30), calendar: london)
                == "due Sat 26 Dec 17:30")
        #expect(ReminderDue.words(nil, calendar: london) == nil)
    }

    @Test func cardsShowDayStartEndAndWhere() {
        let timed = ProposedAction(tool: "calendar.create", arguments: [
            "title": "Swimming", "start": "2026-12-27T18:00:00", "end": "2026-12-27T19:30:00", "person": "Sam"])
        #expect(WaitingCard.sentence(for: timed, in: "Family", calendar: london)
                == "Add event: Swimming, Sun 27 Dec, 18:00 to 19:30 for Sam, in Family")
        let noEnd = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2026-12-27T18:00"])
        #expect(WaitingCard.sentence(for: noEnd, in: nil, calendar: london) == "Add event: Swimming, Sun 27 Dec, 18:00 to 19:00")
        let allDay = ProposedAction(tool: "calendar.create", arguments: ["title": "Inset day", "start": "2027-01-04"])
        #expect(WaitingCard.sentence(for: allDay, in: "School", calendar: london) == "Add event: Inset day, Mon 4 Jan, all day, in School")
        let trip = ProposedAction(tool: "calendar.create", arguments: ["title": "Camp", "start": "2027-01-04", "end": "2027-01-06"])
        #expect(WaitingCard.sentence(for: trip, in: nil, calendar: london) == "Add event: Camp, Mon 4 Jan to Wed 6 Jan, all day")
        let reminder = ProposedAction(tool: "reminders.create", arguments: ["title": "Ring Gran", "due": "2027-01-04"])
        #expect(WaitingCard.sentence(for: reminder, in: "Family", calendar: london) == "Add reminder: Ring Gran, due Mon 4 Jan, in Family")
        let timedReminder = ProposedAction(tool: "reminders.create", arguments: ["title": "Ring Gran", "due": "2027-01-04T17:00"])
        #expect(WaitingCard.sentence(for: timedReminder, in: nil, calendar: london) == "Add reminder: Ring Gran, due Mon 4 Jan, 17:00")
        #expect(WaitingCard.sentence(for: ProposedAction(tool: "memory.save", arguments: [:]), in: nil) == nil)
    }

    @Test func cardsGoOldestFirst() {
        let later = ProposedAction(tool: "calendar.create", arguments: ["title": "B", "start": "2027-01-09T10:00"])
        let fact = ProposedAction(tool: "memory.save", arguments: ["text": "Sam drives"])
        let sooner = ProposedAction(tool: "reminders.create", arguments: ["title": "A", "due": "2027-01-02"])
        let meal = ProposedAction(tool: "meals.plan", arguments: ["day": "2027-01-05", "slot": "dinner", "title": "Soup"])
        let sorted = ProposedDate.sorted([later, fact, sooner, meal], timeZone: london.timeZone)
        #expect(sorted.map(\.id) == [sooner.id, meal.id, later.id, fact.id])
    }

    @Test func theBrainIsToldHowToWriteAWholeDay() {
        let create = ToolDescriptor.descriptor("calendar.create")
        #expect(create?.arguments["start"]?.contains("yyyy-MM-dd") == true)
        #expect(ToolDescriptor.descriptor("reminders.create")?.arguments["due"]?.contains("yyyy-MM-dd") == true)
    }
}

extension ProposedDateTests {
    @Test func aNewEventsCardSaysHowItRepeats() {
        let weekly = ProposedAction(tool: "calendar.create", arguments: [
            "title": "Swimming", "start": "2027-01-04T18:00", "repeats": "weekly"])
        let card = WaitingCard.sentence(for: weekly, in: "Family", calendar: london) ?? ""
        #expect(card.hasPrefix("Add event: Swimming, Mon 4 Jan, 18:00 to 19:00, in Family, repeating "))
        let once = ProposedAction(tool: "calendar.create", arguments: ["title": "Swimming", "start": "2027-01-04T18:00"])
        #expect(WaitingCard.sentence(for: once, in: nil, calendar: london)?.contains("repeating") == false)
    }
}
