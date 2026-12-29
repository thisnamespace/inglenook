import Foundation
import Testing
@testable import InglenookCore

// What home shows once today has nothing more on, and how its tiles sit. Every event is invented (rule 7).

@Suite("What is coming, on a quiet home screen")
struct HomeAheadTests {
    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }()
    /// Midday, so an hour either side stays on the day.
    private var noon: Date { calendar.startOfDay(for: Date(timeIntervalSince1970: 1_798_545_600)).addingTimeInterval(12 * 3_600) }

    private func event(_ title: String, day: Int, hour: Double, hours: Double = 1, allDay: Bool = false,
                       cancelled: Bool = false, declined: Bool = false) -> FamilyEvent {
        let start = noon.addingTimeInterval((Double(day) * 24 + hour - 12) * 3_600)
        var event = FamilyEvent(id: title, title: title, start: start, end: start.addingTimeInterval(hours * 3_600),
                                isAllDay: allDay, calendarID: "family")
        event.cancelled = cancelled
        event.declined = declined
        return event
    }

    private func coming(_ events: [FamilyEvent]) -> HomeAhead? {
        let today = HomeDay(WeekStrip.events(events, on: noon, calendar: calendar), now: noon)
        return HomeAhead(after: today, events: events, now: noon, calendar: calendar)
    }

    @Test("An empty day shows tomorrow's first three, and how many there are")
    func tomorrow() throws {
        let ahead = try #require(coming([
            event("Choir", day: 1, hour: 19), event("Dentist", day: 1, hour: 9), event("Swimming", day: 1, hour: 16),
            event("Market", day: 1, hour: 0, hours: 24, allDay: true), event("Football", day: 2, hour: 10),
        ]))
        #expect(ahead.kind == .tomorrow)
        #expect(ahead.events.map(\.title) == ["Market", "Dentist", "Swimming"])
        #expect(ahead.total == 4)
        #expect(ahead.day == calendar.startOfDay(for: noon.addingTimeInterval(24 * 3_600)))
    }

    @Test("Once today's events are over, tomorrow shows")
    func afterToday() {
        #expect(coming([event("School", day: 0, hour: 9), event("Dentist", day: 1, hour: 9)])?.events.map(\.title) == ["Dentist"])
    }

    @Test("Something on now, or still to come, is what to look at")
    func notYet() {
        #expect(coming([event("Party", day: 0, hour: 11, hours: 3), event("Dentist", day: 1, hour: 9)]) == nil)
        #expect(coming([event("Dinner", day: 0, hour: 18), event("Dentist", day: 1, hour: 9)]) == nil)
    }

    @Test("An all-day event today doesn't hide what is coming")
    func allDayToday() {
        let events = [event("Half term", day: 0, hour: 0, hours: 24, allDay: true), event("Dentist", day: 1, hour: 9)]
        #expect(coming(events)?.events.map(\.title) == ["Dentist"])
    }

    @Test("With nothing on tomorrow, the next event this week, and only that one")
    func comingUp() throws {
        let ahead = try #require(coming([event("Haircut", day: 4, hour: 15), event("Football", day: 3, hour: 14),
                                        event("Piano", day: 3, hour: 10)]))
        #expect(ahead.kind == .comingUp)
        #expect(ahead.events.map(\.title) == ["Piano"])
        #expect(ahead.day == calendar.startOfDay(for: noon.addingTimeInterval(3 * 24 * 3_600)))
    }

    @Test("Cancelled and declined events aren't coming up")
    func leftOut() {
        let events = [event("Choir", day: 1, hour: 9, cancelled: true), event("Meeting", day: 1, hour: 10, declined: true),
                      event("Football", day: 2, hour: 10)]
        #expect(coming(events)?.kind == .comingUp)
        #expect(coming(events)?.events.map(\.title) == ["Football"])
    }

    @Test("Nothing past the week, and nothing at all, shows nothing")
    func empty() {
        #expect(coming([]) == nil)
        #expect(coming([event("Concert", day: 7, hour: 9)]) == nil)
        #expect(coming([event("Haircut", day: 6, hour: 9)])?.kind == .comingUp)
    }
}

@Suite("Tiles in Around the house")
struct HomeTilesTests {
    @Test("As many to a row as fit, and never none")
    func columns() {
        #expect(HomeTiles.columns(width: 361, minimum: 150, spacing: 12) == 2)
        #expect(HomeTiles.columns(width: 608, minimum: 150, spacing: 12) == 3)
        #expect(HomeTiles.columns(width: 312, minimum: 150, spacing: 12) == 2)
        #expect(HomeTiles.columns(width: 311, minimum: 150, spacing: 12) == 1)
        #expect(HomeTiles.columns(width: 0, minimum: 150, spacing: 12) == 1)
        #expect(HomeTiles.columns(width: .infinity, minimum: 150, spacing: 12) == 1)
    }

    @Test("What is left over goes on a last row")
    func rows() {
        #expect(HomeTiles.rows(0, columns: 2) == [])
        #expect(HomeTiles.rows(1, columns: 2) == [1])
        #expect(HomeTiles.rows(4, columns: 2) == [2, 2])
        #expect(HomeTiles.rows(5, columns: 2) == [2, 2, 1])
        #expect(HomeTiles.rows(5, columns: 3) == [3, 2])
        #expect(HomeTiles.rows(2, columns: 0) == [1, 1])
    }

    @Test("One on a row takes the full width, and the rest keep their column")
    func widths() {
        #expect(HomeTiles.width(inRowOf: 1, columns: 2, total: 361, spacing: 12) == 361)
        #expect(HomeTiles.width(inRowOf: 2, columns: 2, total: 312, spacing: 12) == 150)
        #expect(HomeTiles.width(inRowOf: 2, columns: 3, total: 474, spacing: 12) == 150)
    }
}

@Suite("The way into the conversation")
struct ConversationButtonTests {
    @Test("It says what it opens, and what the number on it counts")
    func words() {
        #expect(ConversationButton.label(started: false, waiting: 0, assistant: "Inglenook") == "Type to Inglenook")
        #expect(ConversationButton.label(started: true, waiting: 0, assistant: "Inglenook") == "Open the conversation")
        #expect(ConversationButton.label(started: true, waiting: 1, assistant: "Inglenook")
                == "Open the conversation. 1 change waiting for you")
        #expect(ConversationButton.label(started: false, waiting: 3, assistant: "Inglenook")
                == "Type to Inglenook. 3 changes waiting for you")
    }
}
