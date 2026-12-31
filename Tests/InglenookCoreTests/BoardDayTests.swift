import Foundation
import Testing
@testable import InglenookCore

@Suite("Board day")
struct BoardDayTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func event(_ id: String, _ start: String, _ end: String, who: String? = nil, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: id, start: date(start), end: date(end), isAllDay: allDay, calendarID: "c", person: who)
    }

    func reminder(_ id: String, who: String? = nil, due: String? = nil, done: Bool = false) -> FamilyReminder {
        FamilyReminder(id: id, title: id, due: due.map(date), listID: "l", person: who, isDone: done)
    }

    /// Thursday 10 December 2026, with Friday and Saturday after it. Invented events only.
    var events: [FamilyEvent] {
        [
            event("early", "2026-12-10T08:00:00Z", "2026-12-10T09:00:00Z", who: "Sam"),
            event("swim", "2026-12-10T16:30:00Z", "2026-12-10T17:30:00Z", who: "Percy"),
            event("dentist", "2026-12-10T18:00:00Z", "2026-12-10T18:30:00Z", who: "Sam"),
            event("choir", "2026-12-10T18:00:00Z", "2026-12-10T19:30:00Z", who: "Ella"),
            event("film", "2026-12-10T20:00:00Z", "2026-12-10T22:00:00Z"),
            event("bins", "2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", allDay: true),
            event("run", "2026-12-11T09:00:00Z", "2026-12-11T10:00:00Z", who: "Ella"),
            event("market", "2026-12-11T00:00:00Z", "2026-12-12T00:00:00Z", allDay: true),
            event("later", "2026-12-12T09:00:00Z", "2026-12-12T10:00:00Z", who: "Sam")
        ]
    }

    let people = ["Ella", "Percy", "Sam"]
    var now: Date { date("2026-12-10T17:00:00Z") }

    func board(_ events: [FamilyEvent]? = nil, reminders: [FamilyReminder] = [], at time: Date? = nil) -> BoardDay {
        BoardDay.build(now: time ?? now, events: events ?? self.events, reminders: reminders, people: people, calendar: utc)
    }

    @Test func whatIsOnNowAndWhatComesNext() {
        let day = board()
        #expect(day.onNow.map(\.id) == ["swim"])
        // Both things that start at six, and nothing later.
        #expect(day.next.map(\.id) == ["choir", "dentist"])
    }

    @Test func todayLeavesOutWhatHasEndedAndPutsAllDayFirst() {
        let day = board()
        #expect(day.today.map(\.id) == ["bins", "swim", "choir", "dentist", "film"])
        #expect(day.tomorrow.map(\.id) == ["market", "run"])
        #expect(day.hasEvents)
    }

    @Test func whatIsOnNowIsSaidOnce() {
        let day = board()
        #expect(day.restOfToday.map(\.id) == ["bins", "choir", "dentist", "film"])
        let only = board([event("swim", "2026-12-10T16:30:00Z", "2026-12-10T17:30:00Z", who: "Percy")])
        #expect(only.onNow.map(\.id) == ["swim"] && only.restOfToday.isEmpty)
    }

    @Test func anAllDayEventIsNeverOnNowOrNext() {
        let day = board([event("bins", "2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", allDay: true)])
        #expect(day.onNow.isEmpty)
        #expect(day.next.isEmpty)
        #expect(day.today.map(\.id) == ["bins"])
    }

    @Test func nextIsOnlyEverToday() {
        let day = board(at: date("2026-12-10T22:30:00Z"))
        #expect(day.next.isEmpty)
        #expect(day.today.map(\.id) == ["bins"])
        #expect(day.tomorrow.map(\.id) == ["market", "run"])
    }

    @Test func nothingOnIsEmpty() {
        let day = board([])
        #expect(!day.hasEvents)
        // The family is still there, with nothing on.
        #expect(day.people.map(\.name) == ["Ella", "Percy", "Sam"])
        #expect(day.people.allSatisfy { $0.next == nil && $0.reminders.isEmpty })
        let nobody = BoardDay.build(now: now, events: [], reminders: [], people: [], calendar: utc)
        #expect(nobody.people.isEmpty)
    }

    @Test func eachPersonHasTheirNextThingThenEveryone() {
        let day = board()
        #expect(day.people.map(\.name) == ["Ella", "Percy", "Sam", nil])
        #expect(day.people.map { $0.next?.id } == ["choir", "swim", "dentist", "film"])
    }

    @Test func everyoneInTheFamilyIsThereWithNothingOnToo() {
        let day = board([event("swim", "2026-12-10T16:30:00Z", "2026-12-10T17:30:00Z", who: "Percy")])
        #expect(day.people.map(\.name) == ["Ella", "Percy", "Sam"])
        #expect(day.people.map { $0.next?.id } == [nil, "swim", nil])
    }

    @Test func someoneNotAmongThePeopleStillShows() {
        let day = board([event("visit", "2026-12-10T18:00:00Z", "2026-12-10T19:00:00Z", who: "Robin")])
        #expect(day.people.map(\.name) == ["Ella", "Percy", "Sam", "Robin"])
    }

    @Test func openRemindersGoToTheirPersonSoonestFirst() {
        let reminders = [
            reminder("undated", who: "Percy"),
            reminder("today", who: "Percy", due: "2026-12-10T00:00:00Z"),
            reminder("overdue", who: "Percy", due: "2026-12-08T00:00:00Z"),
            reminder("done", who: "Percy", due: "2026-12-10T00:00:00Z", done: true),
            reminder("milk")
        ]
        let day = board([], reminders: reminders)
        #expect(day.people.map(\.name) == ["Ella", "Percy", "Sam", nil])
        #expect(day.people[1].reminders.map(\.id) == ["overdue", "today", "undated"])
        #expect(day.people[1].moreReminders == 0)
        #expect(day.people[3].reminders.map(\.id) == ["milk"])
    }

    @Test func aLongListSaysHowManyMore() {
        let reminders = (1...7).map { reminder("chore \($0)", who: "Sam") }
        let strip = board([], reminders: reminders).people[2]
        #expect(strip.reminders.count == BoardDay.remindersShown)
        #expect(strip.moreReminders == 3)
    }

    /// Everyone shows any day: built from its start, the whole of it is there and the day after it.
    @Test func anotherDayIsWholeFromItsStart() {
        let day = board(at: date("2026-12-11T00:00:00Z"))
        #expect(day.today.map(\.id) == ["market", "run"])
        #expect(day.tomorrow.map(\.id) == ["later"])
        #expect(day.people.map { $0.next?.id } == ["run", nil, "later", "market"])
    }

    @Test func nextHeadingCountsDown() {
        let day = board()
        #expect(BoardDay.nextHeading(day.next, now: now, calendar: utc) == "Next, in 1 hour")
        #expect(BoardDay.nextHeading([], now: now, calendar: utc) == "Next")
    }
}
