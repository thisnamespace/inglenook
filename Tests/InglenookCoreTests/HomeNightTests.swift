import Foundation
import Testing
@testable import InglenookCore

// The plan under the night's sentence, once Home has gone quiet. Every event is invented (rule 7).

@Suite("The day that is coming, late at night")
struct HomeNightTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    /// Monday 4 January 2027.
    private func at(_ hour: Double, day: Int = 0) -> Date {
        let first = calendar.date(from: DateComponents(year: 2027, month: 1, day: 4)) ?? .distantPast
        return first.addingTimeInterval((Double(day) * 24 + hour) * 3_600)
    }

    private func event(_ title: String, day: Int, hour: Double = 0, hours: Double = 1, allDay: Bool = false, cancelled: Bool = false) -> FamilyEvent {
        var event = FamilyEvent(id: title, title: title, start: at(hour, day: day), end: at(hour + (allDay ? 24 : hours), day: day),
                                isAllDay: allDay, calendarID: "family")
        event.cancelled = cancelled
        return event
    }

    private func coming(_ events: [FamilyEvent], now: Date) -> HomeNight? { HomeNight(events: events, now: now, calendar: calendar) }

    @Test("All of tomorrow, all day first and then by time")
    func tomorrow() throws {
        let night = try #require(coming([
            event("Choir", day: 1, hour: 19), event("Dentist", day: 1, hour: 9), event("Swimming", day: 1, hour: 16), event("Lunch", day: 1, hour: 12),
            event("Half term", day: 1, allDay: true), event("Called off", day: 1, hour: 10, cancelled: true), event("Football", day: 2, hour: 10),
        ], now: at(22.9)))
        #expect(night.kind == .tomorrow && night.day == at(0, day: 1))
        #expect(night.events.map(\.title) == ["Half term", "Dentist", "Lunch", "Swimming", "Choir"])
    }

    @Test("In the small hours it is the day that is coming, without what is over")
    func smallHours() throws {
        let night = try #require(coming([event("Late film", day: 1, hour: 0.25), event("Dentist", day: 1, hour: 9), event("Football", day: 2, hour: 10)],
                                       now: at(2, day: 1)))
        #expect(night.kind == .today && night.events.map(\.title) == ["Dentist"])
    }

    @Test("What runs past midnight isn't part of tomorrow's plan, and what lasts well into it is")
    func overnight() {
        #expect(coming([event("Party", day: 0, hour: 21, hours: 4)], now: at(23)) == nil)
        #expect(coming([event("Camping", day: 0, hour: 15, hours: 48)], now: at(23))?.events.map(\.title) == ["Camping"])
    }

    @Test("With nothing on tomorrow, the next thing, and with nothing coming, nothing")
    func later() {
        let next = coming([event("Football", day: 3, hour: 10), event("Tea", day: 3, hour: 16)], now: at(23))
        #expect(next?.kind == .comingUp && next?.day == at(0, day: 3))
        #expect(next?.events.map(\.title) == ["Football"])
        #expect(coming([event("School", day: 0, hour: 9)], now: at(23)) == nil)
    }

    @Test("What to take is on its row, for the day it is for")
    func needs() throws {
        let night = try #require(HomeNight(events: [event("School", day: 1, hour: 9)], now: at(23), calendar: calendar) { day, on in
            on.map { EventNeed(id: $0.id, title: $0.title, time: nil, items: day == at(0, day: 1) ? ["kit"] : []) }
        })
        guard case .event(_, let needs, _) = try #require(night.rows.first) else {
            Issue.record("It isn't an event.")
            return
        }
        #expect(needs.map(\.name) == ["Kit"])
    }
}
