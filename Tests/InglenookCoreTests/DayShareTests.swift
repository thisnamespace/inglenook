import Foundation
import Testing
@testable import InglenookCore

/// Share the day: plain text, nothing the person didn't see in the preview. Invented family.
@Suite("Share the day")
struct DayShareTests {
    var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func event(_ id: String, _ title: String, _ start: String, _ end: String, person: String? = nil, allDay: Bool = false,
               location: String? = nil, notes: String? = nil) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: allDay, calendarID: "c",
                    calendarTitle: "Sam's school calendar", location: location, notes: notes, person: person)
    }

    // Tuesday 15 December 2026, in winter, so London is on UTC.
    var day: Date { date("2026-12-15T12:00:00Z") }

    var events: [FamilyEvent] {
        [
            event("1", "Swimming", "2026-12-15T15:30:00Z", "2026-12-15T16:30:00Z", person: "Sam",
                  location: "Leisure Centre, Mill Road\nhttps://example.com/pool"),
            event("2", "School", "2026-12-15T08:50:00Z", "2026-12-15T15:10:00Z", person: "Sam"),
            event("3", "Dentist", "2026-12-15T17:00:00Z", "2026-12-15T17:30:00Z", person: "Sam",
                  notes: "Bring the form https://example.com/form"),
            event("4", "Bin day", "2026-12-15T00:00:00Z", "2026-12-16T00:00:00Z", allDay: true),
            event("5", "Piano", "2026-12-15T16:00:00Z", "2026-12-15T16:45:00Z", person: "Alex"),
            event("6", "Football", "2026-12-16T10:00:00Z", "2026-12-16T11:00:00Z", person: "Sam"),
        ]
    }

    @Test func onePerson() {
        let text = DayShare.text(events: events, options: .init(person: "Sam", day: day), calendar: london)
        #expect(text == "Sam, Tuesday 15 December\n08:50 School\n15:30 Swimming\n17:00 Dentist")
    }

    @Test func everyoneGroupedByPersonWithEveryoneLast() {
        let text = DayShare.text(events: events, options: .init(day: day), calendar: london)
        #expect(text == """
            Tuesday 15 December

            Alex
            16:00 Piano

            Sam
            08:50 School
            15:30 Swimming
            17:00 Dentist

            Everyone
            All day Bin day
            """)
    }

    @Test func allDayEventsComeFirst() {
        let mixed = [event("a", "Swim", "2026-12-15T07:00:00Z", "2026-12-15T08:00:00Z", person: "Sam"),
                     event("b", "Inset day", "2026-12-15T00:00:00Z", "2026-12-16T00:00:00Z", person: "Sam", allDay: true)]
        let text = DayShare.text(events: mixed, options: .init(person: "Sam", day: day), calendar: london)
        #expect(text == "Sam, Tuesday 15 December\nAll day Inset day\n07:00 Swim")
    }

    @Test func anEventCrossingMidnight() {
        let night = [event("n", "Sleepover", "2026-12-14T19:00:00Z", "2026-12-15T09:30:00Z", person: "Sam")]
        let text = DayShare.text(events: night, options: .init(person: "Sam", day: day), calendar: london)
        #expect(text == "Sam, Tuesday 15 December\nUntil 09:30 Sleepover")
        let before = DayShare.text(events: night, options: .init(person: "Sam", day: date("2026-12-14T12:00:00Z")),
                                   calendar: london)
        #expect(before == "Sam, Monday 14 December\n19:00 Sleepover")
    }

    @Test func placesOffAndOn() {
        let off = DayShare.text(events: events, options: .init(person: "Sam", day: day), calendar: london)
        #expect(!off.contains("Leisure"))
        let on = DayShare.text(events: events, options: .init(person: "Sam", day: day, includePlaces: true), calendar: london)
        #expect(on.contains("15:30 Swimming, Leisure Centre, Mill Road"))
    }

    @Test func leaveByOnlyWhenAsked() {
        let times = ["2": date("2026-12-15T08:30:00Z")]
        let off = DayShare.text(events: events, options: .init(person: "Sam", day: day), leaveBy: times, calendar: london)
        #expect(!off.contains("leave by"))
        let on = DayShare.text(events: events, options: .init(person: "Sam", day: day, includeLeaveBy: true),
                               leaveBy: times, calendar: london)
        #expect(on.contains("08:50 School (leave by 08:30)"))
    }

    @Test func anEmptyDay() {
        let text = DayShare.text(events: [], options: .init(person: "Sam", day: day), calendar: london)
        #expect(text == "Nothing on for Sam on Tuesday 15 December.")
        #expect(DayShare.text(events: [], options: .init(day: day), calendar: london)
                == "Nothing on for anyone on Tuesday 15 December.")
    }

    @Test func notesLinksAndCalendarNamesNeverAppear() {
        for places in [false, true] {
            let text = DayShare.text(events: events, options: .init(day: day, includePlaces: places), calendar: london)
            #expect(!text.contains("form"))
            #expect(!text.contains("http"))
            #expect(!text.contains("example.com"))
            #expect(!text.contains("school calendar"))
        }
    }
}
