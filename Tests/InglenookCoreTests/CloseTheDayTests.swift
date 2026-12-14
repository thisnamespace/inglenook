import Foundation
import Testing
@testable import InglenookCore

/// The evening look at the day. Every to-do, event and fact is invented.
@Suite("Close the day")
struct CloseTheDayTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// 15 Mar 2027, 20:00 UTC: the evening.
    static let now = Date(timeIntervalSince1970: 1_805_112_000 + 8 * 3600)

    static func at(day: Int, hour: Int) -> Date {
        utc.startOfDay(for: now).addingTimeInterval(Double(day) * 86_400 + Double(hour) * 3600)
    }

    static func todo(_ id: String, _ title: String, day: Int, hour: Int? = nil, done: Bool = false,
                     repeats: ReminderRepeat = .never) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: at(day: day, hour: hour ?? 0), dueHasTime: hour != nil, listID: "l1",
                       repeats: repeats, isDone: done, completed: done ? now.addingTimeInterval(-3600) : nil)
    }

    static func event(_ id: String, _ title: String, day: Int, hour: Int, allDay: Bool = false) -> FamilyEvent {
        let start = at(day: day, hour: hour)
        return FamilyEvent(id: id, title: title, start: start, end: start.addingTimeInterval(3600), isAllDay: allDay, calendarID: "c1")
    }

    static let reminders = [
        todo("a", "Post the form", day: 0), todo("b", "Call the plumber", day: -2), todo("c", "Buy stamps", day: 0, done: true),
        todo("d", "Book the dentist", day: 3), todo("e", "Bins out", day: 0, hour: 19, repeats: .weekly)
    ]
    static let events = [
        event("e2", "Football", day: 1, hour: 16), event("e1", "Swimming", day: 1, hour: 8),
        event("e0", "Parents' evening", day: 0, hour: 18), event("e3", "Dentist", day: 2, hour: 9)
    ]

    func close(_ reminders: [FamilyReminder] = CloseTheDayTests.reminders, _ events: [FamilyEvent] = CloseTheDayTests.events,
               facts: [String] = ["Swimming needs kit and a towel"]) -> DayClose {
        CloseTheDay.build(reminders: reminders, events: events, facts: facts.map { MemoryItem(text: $0, origin: .user) },
                          now: Self.now, calendar: Self.utc)
    }

    @Test func theDayIsCountedFromWhatIsDueAndDone() {
        let day = close()
        #expect(day.done == 1)
        #expect(Set(day.open.map(\.id)) == ["a", "b", "e"])
        #expect(day.tomorrow.map(\.id) == ["e1", "e2"])
        #expect(day.firstTomorrow?.id == "e1")
        #expect(day.needs.map(\.text) == ["Swimming, 08:00: kit, a towel"])
    }

    @Test func whatIsStillOpenCanMoveToTomorrowButNotWhatRepeats() {
        let moves = CloseTheDay.moves(close(), now: Self.now, calendar: Self.utc)
        #expect(Set(moves.map(\.id)) == ["a", "b"])
        #expect(moves.allSatisfy { Self.utc.isDate($0.to, inSameDayAs: Self.at(day: 1, hour: 0)) })
    }

    @Test func aToDoWithATimeKeepsItsTimeTomorrow() throws {
        let day = close([Self.todo("t", "Ring school", day: 0, hour: 15)], [])
        let move = try #require(CloseTheDay.moves(day, now: Self.now, calendar: Self.utc).first)
        #expect(move.to == Self.at(day: 1, hour: 15))
    }

    @Test func countsOnlyGivesNumbersAndNoTitles() {
        let lines = CloseTheDay.lines(close(), level: .summary, calendar: Self.utc)
        #expect(lines == ["1 done today, 3 still open.", "2 on tomorrow.", "1 to get ready."])
        #expect(CloseTheDay.lines(close(), level: .off, calendar: Self.utc).isEmpty)
    }

    @Test func theFullLinesNameTheDay() {
        let lines = CloseTheDay.lines(close(), level: .details, calendar: Self.utc)
        #expect(lines.first == "1 done today.")
        #expect(lines.contains("Tomorrow starts with Swimming at 08:00, then 1 more."))
        #expect(lines.last == "To get ready tonight. Swimming, 08:00: kit, a towel.")
        #expect(lines.contains { $0.hasPrefix("Still open: ") && $0.contains("Post the form") && $0.contains("Call the plumber") })
    }

    @Test func aLongListIsCutShort() {
        let many = (1...5).map { Self.todo("r\($0)", "Job \($0)", day: 0) }
        let lines = CloseTheDay.lines(close(many, []), level: .details, calendar: Self.utc)
        #expect(lines.contains { $0.hasPrefix("Still open: ") && $0.hasSuffix(", and 2 more.") })
        #expect(lines.contains("Nothing on tomorrow."))
    }

    @Test func anEmptyDaySaysSo() {
        let lines = CloseTheDay.lines(close([], [], facts: []), level: .details, calendar: Self.utc)
        #expect(lines == ["0 done today.", "Nothing on tomorrow."])
    }

    @Test func onlyAllDayEventsTomorrowAreNamedWithoutATime() {
        let lines = CloseTheDay.lines(close([], [Self.event("e", "Non-uniform day", day: 1, hour: 0, allDay: true)], facts: []),
                                      level: .details, calendar: Self.utc)
        #expect(lines.contains("Tomorrow: Non-uniform day."))
    }
}
