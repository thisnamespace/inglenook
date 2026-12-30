import Foundation
import Testing
@testable import InglenookCore

/// "Find a time" across the family's calendars (roadmap 2.12, step 2). Invented names (rule 7).
@Suite("Find a time")
struct FindATimeTests {
    static var london: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    /// Saturday 19 December 2026.
    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        london.date(from: DateComponents(year: 2026, month: 12, day: day, hour: hour, minute: minute))!
    }

    static func event(_ title: String, _ day: Int, _ from: Int, _ to: Int, person: String?, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: at(day, from), end: at(day, to), isAllDay: allDay, calendarID: "C", person: person)
    }

    @Test func findsTheGapsWhenEveryoneIsFree() {
        let events = [
            Self.event("Swimming", 19, 9, 10, person: "Percy"),
            Self.event("Football", 19, 13, 15, person: "Robin")
        ]
        let slots = FindATime.slots(in: events, from: Self.at(19, 0), to: Self.at(20, 0), minutes: 120, calendar: Self.london)
        #expect(slots == [
            FreeTime(start: Self.at(19, 10), end: Self.at(19, 13)),
            FreeTime(start: Self.at(19, 15), end: Self.at(19, 20))
        ])
    }

    @Test func onlyThePeopleAskedAboutCount() {
        let events = [Self.event("Football", 19, 10, 18, person: "Robin")]
        let slots = FindATime.slots(in: events, people: ["Percy"], from: Self.at(19, 0), to: Self.at(20, 0), minutes: 60,
                                    calendar: Self.london)
        #expect(slots == [FreeTime(start: Self.at(19, 8), end: Self.at(19, 20))])
    }

    @Test func anUntaggedEventCountsForEveryoneAndAllDayEventsDont() {
        let shared = Self.event("Family lunch", 19, 12, 14, person: nil)
        let birthday = Self.event("Gran's birthday", 19, 0, 0, person: "Percy", allDay: true)
        #expect(FindATime.blocks(shared, people: ["Percy"]))
        #expect(!FindATime.blocks(birthday, people: ["Percy"]))
        let slots = FindATime.slots(in: [shared, birthday], people: ["Percy"], from: Self.at(19, 0), to: Self.at(20, 0),
                                    minutes: 60, calendar: Self.london)
        #expect(slots.map(\.start) == [Self.at(19, 8), Self.at(19, 14)])
    }

    @Test func overlappingEventsMergeAndShortGapsAreSkipped() {
        let events = [
            Self.event("A", 19, 9, 11, person: "Percy"),
            Self.event("B", 19, 10, 12, person: "Robin"),
            FamilyEvent(id: "C", title: "C", start: Self.at(19, 12, 30), end: Self.at(19, 19), calendarID: "C", person: "Percy")
        ]
        let slots = FindATime.slots(in: events, from: Self.at(19, 0), to: Self.at(20, 0), minutes: 60, calendar: Self.london)
        // 8:00 to 9:00 fits; 12:00 to 12:30 is too short.
        #expect(slots.map(\.start) == [Self.at(19, 8), Self.at(19, 19)])
    }

    @Test func weekendsOnlyAndTheLimit() {
        // Thursday 17 to Tuesday 22 December: Saturday and Sunday only.
        let slots = FindATime.slots(in: [], from: Self.at(17, 0), to: Self.at(22, 0), minutes: 60, weekendsOnly: true,
                                    calendar: Self.london)
        #expect(slots.map(\.start) == [Self.at(19, 8), Self.at(20, 8)])
        let one = FindATime.slots(in: [], from: Self.at(17, 0), to: Self.at(22, 0), minutes: 60, calendar: Self.london, limit: 1)
        #expect(one.count == 1)
    }

    @Test func startsFromNowNotTheStartOfTheDay() {
        let slots = FindATime.slots(in: [], from: Self.at(19, 15, 30), to: Self.at(20, 0), minutes: 60, calendar: Self.london)
        #expect(slots == [FreeTime(start: Self.at(19, 15, 30), end: Self.at(19, 20))])
    }

    @Test func readsAsADayAndTimes() {
        let slot = FreeTime(start: Self.at(19, 10), end: Self.at(19, 15))
        #expect(FindATime.describe(slot, calendar: Self.london) == "Sat 19 Dec, 10:00 to 15:00")
        #expect(FindATime.lengthLabel(minutes: 300) == "Half a day")
        #expect(FindATime.lengthLabel(minutes: 120) == "2 hours")
    }
}
