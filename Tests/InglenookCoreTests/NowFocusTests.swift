import Foundation
import Testing
@testable import InglenookCore

@Suite("Now view")
struct NowFocusTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func event(_ id: String, _ start: String, _ end: String, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: id, start: date(start), end: date(end), isAllDay: allDay, calendarID: "family")
    }

    /// Invented people and tasks only. Thursday 10 December 2026.
    var now: Date { date("2026-12-10T16:20:00Z") }
    var created: Date { date("2026-12-07T00:00:00Z") }

    func checkIn(_ id: String, start: Int, last: Int = 21 * 60) -> CheckIn {
        CheckIn(id: id, subject: .own(question: id), start: start, lastAsk: last, created: created)
    }

    func todo(_ id: String, due: String?, timed: Bool = true, done: Bool = false) -> FamilyReminder {
        FamilyReminder(id: id, title: id, due: due.map(date), dueHasTime: timed, listID: "home", isDone: done)
    }

    @Test func showsWhatIsOnAndWhatIsNextToday() {
        let focus = NowFocus.pick(events: [
            event("School trip", "2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", allDay: true),
            event("Morning club", "2026-12-10T08:00:00Z", "2026-12-10T09:00:00Z"),
            event("Swimming", "2026-12-10T16:00:00Z", "2026-12-10T17:00:00Z"),
            event("Homework club", "2026-12-10T15:30:00Z", "2026-12-10T16:45:00Z"),
            event("Choir", "2026-12-10T19:00:00Z", "2026-12-10T19:45:00Z"),
            event("Tea", "2026-12-10T18:00:00Z", "2026-12-10T18:30:00Z"),
            event("Dentist", "2026-12-11T09:00:00Z", "2026-12-11T09:30:00Z"),
        ], checkIns: [], log: .empty, reminders: [], now: now, calendar: utc)
        // Two are on: the one that ends first.
        #expect(focus.current?.id == "Homework club")
        #expect(focus.next?.id == "Tea")
        #expect(focus.task == nil)
        #expect(DayTimeline.remaining(event("Swimming", "2026-12-10T16:00:00Z", "2026-12-10T17:00:00Z"), now: now) == "40 minutes left")
        #expect(DayTimeline.remaining(event("Tea", "2026-12-10T18:00:00Z", "2026-12-10T18:30:00Z"), now: now) == nil)
    }

    @Test func tomorrowsEventIsNotNext() {
        let focus = NowFocus.pick(events: [event("Dentist", "2026-12-11T09:00:00Z", "2026-12-11T09:30:00Z")],
                                  checkIns: [], log: .empty, reminders: [], now: now, calendar: utc)
        #expect(focus.isEmpty)
    }

    @Test func theOneThingIsTheCheckInAskingLongest() throws {
        let checkIns = [checkIn("Pack your bag", start: 16 * 60), checkIn("Feed the fish", start: 15 * 60),
                        checkIn("Lay out clothes", start: 19 * 60)]
        let reminders = [todo("Return library books", due: "2026-12-09T10:00:00Z")]
        var focus = NowFocus.pick(events: [], checkIns: checkIns, log: .empty, reminders: reminders, now: now, calendar: utc)
        #expect(focus.task == .checkIn(checkIns[1]))

        // Put off until later: the next one asking takes its place.
        var log = CheckInLog.empty
        try log.answer(.later(until: date("2026-12-10T17:00:00Z")), for: checkIns[1], now: now, calendar: utc)
        focus = NowFocus.pick(events: [], checkIns: checkIns, log: log, reminders: reminders, now: now, calendar: utc)
        #expect(focus.task == .checkIn(checkIns[0]))

        // Both answered, and the 19:00 one hasn't asked yet: the to-do.
        try log.answer(.done(at: now), for: checkIns[1], now: now, calendar: utc)
        try log.answer(.done(at: now), for: checkIns[0], now: now, calendar: utc)
        focus = NowFocus.pick(events: [], checkIns: checkIns, log: log, reminders: reminders, now: now, calendar: utc)
        #expect(focus.task == .reminder(reminders[0]))
    }

    @Test func theToDoDueFirstComesFirstAndLaterDaysAreLeftOut() {
        let reminders = [
            todo("Buy stamps", due: "2026-12-10T00:00:00Z", timed: false),
            todo("Ring the plumber", due: "2026-12-10T17:00:00Z"),
            todo("Already done", due: "2026-12-08T09:00:00Z", done: true),
            todo("Book the MOT", due: "2026-12-12T09:00:00Z"),
            todo("Sort the shed", due: nil),
        ]
        var focus = NowFocus.pick(events: [], checkIns: [], log: .empty, reminders: reminders, now: now, calendar: utc)
        #expect(focus.task == .reminder(reminders[1]))
        focus = NowFocus.pick(events: [], checkIns: [], log: .empty, reminders: [reminders[0], reminders[3], reminders[4]],
                              now: now, calendar: utc)
        #expect(focus.task == .reminder(reminders[0]))
        focus = NowFocus.pick(events: [], checkIns: [], log: .empty, reminders: [reminders[2], reminders[3], reminders[4]],
                              now: now, calendar: utc)
        #expect(focus.task == nil)
    }
}
