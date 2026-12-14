import Foundation
import Testing
@testable import InglenookCore

/// The next seven days' to-dos beside what is on. Every to-do, event and session is invented.
@Suite("Is this week possible")
struct WeekShapeTests {
    static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()
    /// Monday 15 Mar 2027, 12:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_805_112_000)

    static func at(day: Int, hour: Int = 0) -> Date {
        utc.startOfDay(for: now).addingTimeInterval(Double(day) * 86_400 + Double(hour) * 3600)
    }

    static func todo(_ id: String, _ title: String, day: Int?, done: Bool = false) -> FamilyReminder {
        FamilyReminder(id: id, title: title, due: day.map { at(day: $0) }, listID: "l1", isDone: done,
                       completed: done ? now : nil)
    }

    static func event(_ id: String, day: Int, hour: Int, allDay: Bool = false) -> FamilyEvent {
        let start = at(day: day, hour: hour)
        return FamilyEvent(id: id, title: "Event \(id)", start: start, end: start.addingTimeInterval(3600), isAllDay: allDay, calendarID: "c1")
    }

    /// Six finished sessions of one task, each 15 minutes long.
    static func sessions(_ task: String) -> [SitSession] {
        (0..<6).map { index in
            let started = now.addingTimeInterval(Double(-index - 1) * 86_400)
            return SitSession(task: task, planned: 20, started: started, ended: started.addingTimeInterval(15 * 60), done: true)
        }
    }

    func week(_ reminders: [FamilyReminder], _ events: [FamilyEvent] = [], sessions: [SitSession] = []) -> WeekShape {
        WeekShapeRules.build(reminders: reminders, events: events, sessions: sessions, now: Self.now, calendar: Self.utc)
    }

    @Test func toDosAreAddedUpByTheDayTheyAreDue() {
        let shape = week([
            Self.todo("a", "Post the form", day: 0), Self.todo("b", "Call the plumber", day: 3),
            Self.todo("c", "Book the dentist", day: 3), Self.todo("d", "Buy stamps", day: 7),
            Self.todo("e", "Someday", day: nil), Self.todo("f", "Done already", day: 1, done: true)
        ])
        #expect(shape.days.count == 7)
        #expect(shape.days.map(\.toDos) == [1, 0, 0, 2, 0, 0, 0])
        #expect(shape.toDos == 3)
        #expect(shape.minutes == 90)
        #expect(shape.guessed == 3)
    }

    @Test func whatIsLateCountsOnToday() {
        let shape = week([Self.todo("a", "Call the plumber", day: -4), Self.todo("b", "Post the form", day: 0)])
        #expect(shape.days.first?.toDos == 2)
    }

    @Test func aLearnedLengthIsUsedInPlaceOfTheUsualOne() {
        let shape = week([Self.todo("a", "Washing up", day: 1), Self.todo("b", "Post the form", day: 1)],
                         sessions: Self.sessions("Washing up"))
        #expect(shape.days[1].minutes == 15 + 30)
        #expect(shape.guessed == 1)
    }

    @Test func onlyEventsWithATimeAreCounted() {
        let shape = week([Self.todo("a", "Post the form", day: 2)],
                         [Self.event("1", day: 2, hour: 9), Self.event("2", day: 2, hour: 16), Self.event("3", day: 2, hour: 0, allDay: true)])
        #expect(shape.days[2].events == 2)
    }

    @Test func theHeaviestDayIsNamed() {
        let shape = week([
            Self.todo("a", "One", day: 1), Self.todo("b", "Two", day: 3), Self.todo("c", "Three", day: 3), Self.todo("d", "Four", day: 3)
        ], [Self.event("1", day: 3, hour: 9), Self.event("2", day: 3, hour: 16)])
        #expect(shape.heaviest?.day == Self.at(day: 3))
        let lines = WeekShapeRules.lines(shape, level: .details, calendar: Self.utc)
        #expect(lines == [
            "The next 7 days: 4 to-dos, about 2 hours.",
            "Thursday has the most: 3 to-dos, about 1 hour 30 minutes, on a day with 2 events.",
            "Each is counted at 30 minutes: Inglenook hasn't learned how long any of them takes."
        ])
    }

    @Test func aTieGoesToTheDayWithMoreOnThenTheEarlierDay() {
        let busy = week([Self.todo("a", "One", day: 1), Self.todo("b", "Two", day: 4)], [Self.event("1", day: 4, hour: 9)])
        #expect(busy.heaviest?.day == Self.at(day: 4))
        let level = week([Self.todo("a", "One", day: 1), Self.todo("b", "Two", day: 4)])
        #expect(level.heaviest?.day == Self.at(day: 1))
    }

    @Test func theLinesSayHowMuchIsLearnedAndHowMuchIsCounted() {
        let shape = week([Self.todo("a", "Washing up", day: 0), Self.todo("b", "Post the form", day: 0)],
                         sessions: Self.sessions("Washing up"))
        let lines = WeekShapeRules.lines(shape, level: .summary, calendar: Self.utc)
        #expect(lines == [
            "The next 7 days: 2 to-dos, about 45 minutes.",
            "1 is counted at 30 minutes; the rest are from Sit with me."
        ])
    }

    @Test func nothingIsSaidWithTheBriefingOffOrAnEmptyWeek() {
        let shape = week([Self.todo("a", "Post the form", day: 0)])
        #expect(WeekShapeRules.lines(shape, level: .off, calendar: Self.utc).isEmpty)
        #expect(WeekShapeRules.lines(week([]), level: .details, calendar: Self.utc).isEmpty)
    }

    @Test func noLineEverNamesAToDo() {
        let shape = week([Self.todo("a", "Call the plumber", day: 0), Self.todo("b", "Book the dentist", day: 2)])
        for level in [BriefingLevel.summary, .details] {
            let text = WeekShapeRules.lines(shape, level: level, calendar: Self.utc).joined(separator: " ")
            #expect(!text.contains("plumber") && !text.contains("dentist"))
        }
    }

    @Test func lengthsReadInHoursAndMinutes() {
        #expect(WeekShapeRules.length(45) == "45 minutes")
        #expect(WeekShapeRules.length(60) == "1 hour")
        #expect(WeekShapeRules.length(150) == "2 hours 30 minutes")
        #expect(WeekShapeRules.length(61) == "1 hour 1 minute")
    }
}
