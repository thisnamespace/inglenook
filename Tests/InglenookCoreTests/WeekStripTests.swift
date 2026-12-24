import Foundation
import Testing
@testable import InglenookCore

@Suite("Week strip")
struct WeekStripTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func event(_ id: String, _ start: String, _ end: String, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: "Event \(id)", start: date(start), end: date(end), isAllDay: allDay, calendarID: "c")
    }

    /// Thursday 10 December 2026, mid-morning. Invented events only.
    var now: Date { date("2026-12-10T09:35:00Z") }

    @Test func showsTodayAndTheSixDaysAfter() {
        let days = WeekStrip.days(from: now, calendar: utc)
        #expect(days.count == 7)
        #expect(days.first == date("2026-12-10T00:00:00Z"))
        #expect(days.last == date("2026-12-16T00:00:00Z"))
    }

    @Test func aChosenDayHoldsWhileItIsInTheStrip() {
        let saturday = date("2026-12-12T15:00:00Z")
        #expect(WeekStrip.selected(saturday, now: now, calendar: utc) == date("2026-12-12T00:00:00Z"))
        #expect(WeekStrip.selected(nil, now: now, calendar: utc) == date("2026-12-10T00:00:00Z"))
    }

    @Test func aChosenDayGivesWayToTodayOnceItHasPassed() {
        let nextWeek = date("2026-12-14T08:00:00Z")
        #expect(WeekStrip.selected(date("2026-12-12T00:00:00Z"), now: nextWeek, calendar: utc) == date("2026-12-14T00:00:00Z"))
        // And one past the end of the strip.
        #expect(WeekStrip.selected(date("2026-12-17T00:00:00Z"), now: now, calendar: utc) == date("2026-12-10T00:00:00Z"))
    }

    @Test func namesTodayAndTomorrow() {
        #expect(WeekStrip.relative(date("2026-12-10T23:00:00Z"), now: now, calendar: utc) == .today)
        #expect(WeekStrip.relative(date("2026-12-11T00:00:00Z"), now: now, calendar: utc) == .tomorrow)
        #expect(WeekStrip.relative(date("2026-12-12T00:00:00Z"), now: now, calendar: utc) == .later)
    }

    @Test func aDaysEventsAreAllDayFirstThenByStart() {
        let events = [
            event("tea", "2026-12-10T17:30:00Z", "2026-12-10T18:00:00Z"),
            event("swim", "2026-12-10T08:00:00Z", "2026-12-10T09:00:00Z"),
            event("fair", "2026-12-10T00:00:00Z", "2026-12-10T23:59:59Z", allDay: true),
            event("party", "2026-12-11T14:00:00Z", "2026-12-11T16:00:00Z")
        ]
        #expect(WeekStrip.events(events, on: now, calendar: utc).map(\.id) == ["fair", "swim", "tea"])
        #expect(WeekStrip.events(events, on: date("2026-12-11T00:00:00Z"), calendar: utc).map(\.id) == ["party"])
        #expect(WeekStrip.events(events, on: date("2026-12-12T00:00:00Z"), calendar: utc).isEmpty)
    }

    @Test func anEventOverSeveralDaysIsOnEachOfThem() {
        let trip = event("trip", "2026-12-10T00:00:00Z", "2026-12-12T23:59:59Z", allDay: true)
        let sleepover = event("sleepover", "2026-12-10T18:00:00Z", "2026-12-11T10:00:00Z")
        for day in ["2026-12-10T00:00:00Z", "2026-12-11T00:00:00Z", "2026-12-12T00:00:00Z"] {
            #expect(WeekStrip.events([trip], on: date(day), calendar: utc).map(\.id) == ["trip"])
        }
        #expect(WeekStrip.events([trip], on: date("2026-12-13T00:00:00Z"), calendar: utc).isEmpty)
        #expect(WeekStrip.events([sleepover], on: date("2026-12-11T00:00:00Z"), calendar: utc).map(\.id) == ["sleepover"])
        // One that ends at midnight is not on the day after.
        let late = event("late", "2026-12-10T22:00:00Z", "2026-12-11T00:00:00Z")
        #expect(WeekStrip.events([late], on: date("2026-12-11T00:00:00Z"), calendar: utc).isEmpty)
    }

    @Test func anEventWithNoLengthIsOnItsDay() {
        let bell = event("bell", "2026-12-10T00:00:00Z", "2026-12-10T00:00:00Z")
        #expect(WeekStrip.events([bell], on: now, calendar: utc).map(\.id) == ["bell"])
    }

    @Test func remindersDueOnADayLeaveOutDoneAndUndated() {
        let reminders = [
            FamilyReminder(id: "bins", title: "Put the bins out", due: date("2026-12-12T00:00:00Z"), listID: "l"),
            FamilyReminder(id: "kit", title: "Pack swimming kit", due: date("2026-12-12T07:30:00Z"), dueHasTime: true, listID: "l"),
            FamilyReminder(id: "done", title: "Water the plants", due: date("2026-12-12T09:00:00Z"), dueHasTime: true, listID: "l",
                           isDone: true),
            FamilyReminder(id: "undated", title: "Sort the shed", listID: "l"),
            FamilyReminder(id: "other", title: "Post the card", due: date("2026-12-13T00:00:00Z"), listID: "l")
        ]
        #expect(WeekStrip.reminders(reminders, on: date("2026-12-12T00:00:00Z"), calendar: utc).map(\.id) == ["kit", "bins"])
    }

    @Test func countsAreSaidInWords() {
        #expect(WeekStrip.countLine(0) == "nothing on")
        #expect(WeekStrip.countLine(1) == "1 event")
        #expect(WeekStrip.countLine(3) == "3 events")
    }
}
