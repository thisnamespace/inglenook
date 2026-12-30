import Foundation
import Testing
@testable import InglenookCore

/// An event over several days is on each day it covers, with that day's part of its time.
/// Invented events only.
@Suite("Events over several days")
struct MultiDayEventTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Thursday 10 December at 18:00 to Saturday 12 December at 10:00.
    var camp: FamilyEvent {
        FamilyEvent(id: "camp", title: "Scout camp", start: date("2026-12-10T18:00:00Z"), end: date("2026-12-12T10:00:00Z"),
                    calendarID: "c", person: "Percy")
    }

    /// All day, Thursday 10 to Saturday 12 December, ending as EventKit ends one, a second before midnight.
    var fair: FamilyEvent {
        FamilyEvent(id: "fair", title: "Book fair", start: date("2026-12-10T00:00:00Z"), end: date("2026-12-12T23:59:59Z"),
                    isAllDay: true, calendarID: "c")
    }

    @Test func eachDayShowsItsOwnPart() {
        let time: (Date) -> String = { BriefingBuilder.time($0, utc) }
        #expect(EventDayTime.on(date("2026-12-10T12:00:00Z"), for: camp, calendar: utc).words(time: time) == "From 18:00")
        #expect(EventDayTime.on(date("2026-12-11T12:00:00Z"), for: camp, calendar: utc).words(time: time) == "All day")
        #expect(EventDayTime.on(date("2026-12-12T12:00:00Z"), for: camp, calendar: utc).words(time: time) == "Until 10:00")
        // Never the start on another day: the column of times shows nothing then.
        #expect(EventDayTime.on(date("2026-12-12T12:00:00Z"), for: camp, calendar: utc).start == nil)
        #expect(EventDayTime.on(date("2026-12-12T12:00:00Z"), for: camp, calendar: utc).end == date("2026-12-12T10:00:00Z"))
    }

    @Test func theBoardShowsItTodayAndTomorrow() {
        let day = BoardDay.build(now: date("2026-12-10T19:00:00Z"), events: [camp], reminders: [], people: ["Percy"],
                                 calendar: utc)
        #expect(day.today.map(\.id) == ["camp"])
        #expect(day.tomorrow.map(\.id) == ["camp"])
        #expect(day.onNow.map(\.id) == ["camp"])
    }

    @Test func theBriefingSaysTheDaysPartNotAnotherDaysStart() throws {
        let middle = try #require(BriefingBuilder.build(for: date("2026-12-11T06:00:00Z"), events: [camp], level: .details,
                                                        calendar: utc))
        #expect(middle.lines == ["All day Scout camp (Percy)"])
        let last = try #require(BriefingBuilder.build(for: date("2026-12-12T06:00:00Z"), events: [camp], level: .details,
                                                      calendar: utc))
        #expect(last.lines == ["Until 10:00 Scout camp (Percy)"])
    }

    @Test func aBrainIsToldEveryDayItCovers() {
        #expect(fair.contextItem(calendar: utc).when == "Thu 10 Dec to Sat 12 Dec, all day")
        #expect(camp.contextItem(calendar: utc).when == "Thu 10 Dec 18:00 to Sat 12 Dec 10:00")
        let oneDay = FamilyEvent(id: "bins", title: "Bins", start: date("2026-12-10T00:00:00Z"),
                                 end: date("2026-12-11T00:00:00Z"), isAllDay: true, calendarID: "c")
        #expect(oneDay.contextItem(calendar: utc).when == "Thu 10 Dec, all day")
    }

    @Test func todayListsItOnEachDay() {
        for day in ["2026-12-10", "2026-12-11", "2026-12-12"] {
            #expect(WeekStrip.events([camp, fair], on: date(day + "T12:00:00Z"), calendar: utc).count == 2)
        }
    }
}
