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

    @Test func aChosenDayHoldsAndNothingChosenIsToday() {
        let saturday = date("2026-12-12T15:00:00Z")
        #expect(WeekStrip.selected(saturday, now: now, calendar: utc) == date("2026-12-12T00:00:00Z"))
        // Day, Week and Everyone keep the one day between them, and today as none.
        #expect(WeekStrip.kept(saturday, now: now, calendar: utc) == date("2026-12-12T00:00:00Z"))
        #expect(WeekStrip.kept(now, now: now, calendar: utc) == nil)
        #expect(WeekStrip.selected(nil, now: now, calendar: utc) == date("2026-12-10T00:00:00Z"))
    }

    @Test func aChosenDayStaysOnceItHasPassedOrIsWeeksAway() {
        let nextWeek = date("2026-12-14T08:00:00Z")
        #expect(WeekStrip.selected(date("2026-12-12T00:00:00Z"), now: nextWeek, calendar: utc) == date("2026-12-12T00:00:00Z"))
        #expect(WeekStrip.selected(date("2027-01-09T10:00:00Z"), now: now, calendar: utc) == date("2027-01-09T00:00:00Z"))
        // With nothing chosen, Today follows the date over midnight.
        #expect(WeekStrip.selected(nil, now: nextWeek, calendar: utc) == date("2026-12-14T00:00:00Z"))
    }

    /// Thursday 10 December is in the week of Monday 7 to Sunday 13.
    @Test func weeksGoFromMondayToSunday() {
        #expect(WeekStrip.page(of: now, now: now, calendar: utc) == 0)
        #expect(WeekStrip.page(of: date("2026-12-07T00:00:00Z"), now: now, calendar: utc) == 0)
        #expect(WeekStrip.page(of: date("2026-12-13T23:00:00Z"), now: now, calendar: utc) == 0)
        #expect(WeekStrip.page(of: date("2026-12-14T00:00:00Z"), now: now, calendar: utc) == 1)
        #expect(WeekStrip.page(of: date("2026-12-31T12:00:00Z"), now: now, calendar: utc) == 3)
        #expect(WeekStrip.page(of: date("2026-12-06T23:00:00Z"), now: now, calendar: utc) == -1)
        #expect(WeekStrip.page(of: date("2026-11-29T23:00:00Z"), now: now, calendar: utc) == -2)
        // Whatever day iOS starts a week on, and on the Sunday that ends one.
        var american = utc
        american.firstWeekday = 1
        let sunday = date("2026-12-13T20:00:00Z")
        for calendar in [utc, american] {
            #expect(WeekStrip.week(0, now: sunday, calendar: calendar).first == date("2026-12-07T00:00:00Z"))
            #expect(WeekStrip.page(of: date("2026-12-14T00:00:00Z"), now: sunday, calendar: calendar) == 1)
            #expect(MealDay.week(of: sunday, calendar: calendar).first == "2026-12-07")
            #expect(MealDay.week(of: sunday, offset: 1, calendar: calendar).first == "2026-12-14")
        }
    }

    /// What is held is still today and the six days after, which isn't the week on show.
    @Test func whatIsHeldStartsToday() {
        #expect(WeekStrip.isHeld(now, now: now, calendar: utc) && WeekStrip.isHeld(date("2026-12-16T23:00:00Z"), now: now, calendar: utc))
        #expect(!WeekStrip.isHeld(date("2026-12-09T12:00:00Z"), now: now, calendar: utc))
        #expect(!WeekStrip.isHeld(date("2026-12-17T00:00:00Z"), now: now, calendar: utc))
        #expect(WeekStrip.daysFromToday(date("2026-12-08T12:00:00Z"), now: now, calendar: utc) == -2)
    }

    @Test func aWeekForwardsOrBackIsItsSevenDays() {
        let next = WeekStrip.week(1, now: now, calendar: utc)
        #expect(next.count == 7)
        #expect(next.first == date("2026-12-14T00:00:00Z"))
        #expect(next.last == date("2026-12-20T00:00:00Z"))
        let last = WeekStrip.week(-1, now: now, calendar: utc)
        #expect(last.first == date("2026-11-30T00:00:00Z"))
        #expect(last.last == date("2026-12-06T00:00:00Z"))
    }

    @Test func goToDateShowsTheWeekThatHoldsTheDay() {
        // Over the new year, four weeks on.
        let week = WeekStrip.week(showing: date("2027-01-09T10:00:00Z"), now: now, calendar: utc)
        #expect(week.first == date("2027-01-04T00:00:00Z"))
        #expect(week.contains(date("2027-01-09T00:00:00Z")))
        // And a day that has passed.
        let before = WeekStrip.week(showing: date("2026-11-30T18:00:00Z"), now: now, calendar: utc)
        #expect(before.first == date("2026-11-30T00:00:00Z"))
        // The day chosen is always one of the seven on show.
        for offset in -30...30 {
            let chosen = WeekStrip.moved(now, weeks: 0, calendar: utc).addingTimeInterval(TimeInterval(offset) * 86_400)
            #expect(WeekStrip.week(showing: chosen, now: now, calendar: utc).contains(chosen))
        }
    }

    @Test func nextAndPreviousWeekKeepTheWeekday() {
        let saturday = date("2026-12-12T15:00:00Z")
        #expect(WeekStrip.moved(saturday, weeks: 1, calendar: utc) == date("2026-12-19T00:00:00Z"))
        #expect(WeekStrip.moved(saturday, weeks: -1, calendar: utc) == date("2026-12-05T00:00:00Z"))
        #expect(WeekStrip.moved(saturday, weeks: -2, calendar: utc) == date("2026-11-28T00:00:00Z"))
        // One week on is always the next page.
        let on = WeekStrip.moved(saturday, weeks: 1, calendar: utc)
        #expect(WeekStrip.page(of: on, now: now, calendar: utc) == WeekStrip.page(of: saturday, now: now, calendar: utc) + 1)
    }

    @Test func aNewEventStartsOnTheDayOnShow() {
        // 09:35 now, so the next full hour is 10:00.
        #expect(WeekStrip.newEventStart(on: now, now: now, calendar: utc) == date("2026-12-10T10:00:00Z"))
        #expect(WeekStrip.newEventStart(on: date("2026-12-12T00:00:00Z"), now: now, calendar: utc) == date("2026-12-12T10:00:00Z"))
        #expect(WeekStrip.newEventStart(on: date("2026-12-05T00:00:00Z"), now: now, calendar: utc) == date("2026-12-05T10:00:00Z"))
        // Late in the evening the next hour is midnight: tomorrow for today, and the day's own start for another day.
        let late = date("2026-12-10T23:20:00Z")
        #expect(WeekStrip.newEventStart(on: late, now: late, calendar: utc) == date("2026-12-11T00:00:00Z"))
        #expect(WeekStrip.newEventStart(on: date("2026-12-12T00:00:00Z"), now: late, calendar: utc) == date("2026-12-12T00:00:00Z"))
    }

    @Test func namesTodayTomorrowAndYesterday() {
        #expect(WeekStrip.relative(date("2026-12-10T23:00:00Z"), now: now, calendar: utc) == .today)
        #expect(WeekStrip.relative(date("2026-12-11T00:00:00Z"), now: now, calendar: utc) == .tomorrow)
        #expect(WeekStrip.relative(date("2026-12-12T00:00:00Z"), now: now, calendar: utc) == .later)
        #expect(WeekStrip.relative(date("2026-12-09T08:00:00Z"), now: now, calendar: utc) == .yesterday)
        #expect(WeekStrip.relative(date("2026-12-08T08:00:00Z"), now: now, calendar: utc) == .earlier)
    }

    @Test func aClashIsSummedUpOnlyWhereItsEventsAreNotOnShow() {
        func timed(_ id: String, _ start: String, _ end: String) -> FamilyEvent {
            FamilyEvent(id: id, title: "Event \(id)", start: date(start), end: date(end), calendarID: "c", person: "Sam")
        }
        let events = [
            timed("football", "2026-12-10T16:00:00Z", "2026-12-10T17:00:00Z"),
            timed("piano", "2026-12-10T16:30:00Z", "2026-12-10T17:15:00Z"),
            timed("party", "2026-12-12T14:00:00Z", "2026-12-12T16:00:00Z"),
            timed("dentist", "2026-12-12T15:00:00Z", "2026-12-12T15:30:00Z")
        ]
        let clashes = ClashDetector.clashes(in: events)
        #expect(clashes.count == 2)
        let today = WeekStrip.events(events, on: now, calendar: utc)
        #expect(WeekStrip.clashesElsewhere(clashes, shown: today).map(\.first.id) == ["party"])
        let saturday = WeekStrip.events(events, on: date("2026-12-12T00:00:00Z"), calendar: utc)
        #expect(WeekStrip.clashesElsewhere(clashes, shown: saturday).map(\.first.id) == ["football"])
        #expect(WeekStrip.clashesElsewhere(clashes, shown: events).isEmpty)
        #expect(WeekStrip.clashesElsewhere(clashes, shown: []).count == 2)
    }

    @Test func aClashThatIsOverIsNotSummedUp() {
        func timed(_ id: String, _ start: String, _ end: String) -> FamilyEvent {
            FamilyEvent(id: id, title: "Event \(id)", start: date(start), end: date(end), calendarID: "c", person: "Sam")
        }
        let events = [
            timed("football", "2026-12-10T12:00:00Z", "2026-12-10T13:00:00Z"),
            timed("piano", "2026-12-10T12:30:00Z", "2026-12-10T13:15:00Z")
        ]
        let clashes = ClashDetector.clashes(in: events)
        #expect(clashes.count == 1)
        // Neither is on show, as on the Board once both have ended.
        #expect(WeekStrip.clashesElsewhere(clashes, shown: [], now: date("2026-12-10T13:15:00Z")).isEmpty)
        #expect(WeekStrip.clashesElsewhere(clashes, shown: [], now: date("2026-12-10T13:00:00Z")).count == 1)
        #expect(WeekStrip.clashesElsewhere(clashes, shown: []).count == 1)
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

    @Test func aHeadingSaysTheYearOnlyFarFromNow() {
        let newYearsEve = date("2026-12-31T09:00:00Z")
        #expect(!WeekStrip.saysYear(date("2027-01-01T00:00:00Z"), now: newYearsEve, calendar: utc))
        #expect(!WeekStrip.saysYear(date("2026-01-02T00:00:00Z"), now: newYearsEve, calendar: utc))
        #expect(WeekStrip.saysYear(date("2027-08-14T00:00:00Z"), now: newYearsEve, calendar: utc))
        #expect(WeekStrip.saysYear(date("2025-12-31T00:00:00Z"), now: newYearsEve, calendar: utc))
    }

    @Test func countsAreSaidInWords() {
        #expect(WeekStrip.countLine(0) == "nothing on")
        #expect(WeekStrip.countLine(1) == "1 event")
        #expect(WeekStrip.countLine(3) == "3 events")
    }
}
