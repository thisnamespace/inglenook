import Foundation
import Testing
@testable import InglenookCore

// The day on the home screen. Every event is invented (rule 7).

@Suite("The day on the home screen")
struct HomeDayTests {
    private let noon = Date(timeIntervalSince1970: 1_798_545_600)

    private func event(_ title: String, _ from: Double, _ to: Double, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: noon.addingTimeInterval(from * 3_600), end: noon.addingTimeInterval(to * 3_600),
                    isAllDay: allDay, calendarID: "family")
    }

    @Test("What is on now comes first, the one that ends soonest")
    func onNow() {
        let day = HomeDay([event("Party", -1, 3), event("Swimming", -0.5, 0.5), event("Dinner", 6, 7), event("School", -4, -1)], now: noon)
        #expect(day.main?.title == "Swimming")
        #expect(day.mainIsOn)
        #expect(day.rest.map(\.title) == ["Party", "Dinner"])
        #expect(day.earlier == 1)
    }

    @Test("With nothing on, the next to start")
    func next() {
        let day = HomeDay([event("Dinner", 6, 7), event("Dentist", 2, 3), event("Half term", -12, 12, allDay: true)], now: noon)
        #expect(day.main?.title == "Dentist")
        #expect(!day.mainIsOn)
        #expect(day.rest.map(\.title) == ["Half term", "Dinner"])
        #expect(day.earlier == 0)
    }

    @Test("A day that is over has nothing to look at, and says how many there were")
    func over() {
        let day = HomeDay([event("School", -4, -1)], now: noon)
        #expect(day.main == nil && day.rest.isEmpty)
        #expect(day.earlier == 1)
    }
}
