import Foundation
import Testing
@testable import InglenookCore

/// Find a time for an event that clashes: free times of the same length for its person, in plain
/// code, with no brain. Invented names (rule 7).
@Suite("Find a time for a clash")
struct ClashMovesTests {
    static var london: Calendar { FindATimeTests.london }

    /// Saturday 19 December 2026, in London.
    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { FindATimeTests.at(day, hour, minute) }

    static func event(_ title: String, _ day: Int, _ from: (Int, Int), _ to: (Int, Int), person: String?,
                      allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: at(day, from.0, from.1), end: at(day, to.0, to.1), isAllDay: allDay,
                    calendarID: "C", person: person)
    }

    static let piano = event("Piano", 19, (16, 0), (16, 45), person: "Ella")
    static let vet = event("Vet", 19, (16, 30), (17, 0), person: "Ella")

    @Test func offersTheSameLengthWhenItsPersonIsFreeThatDayThenTheNext() {
        let events = [
            Self.piano, Self.vet,
            // Someone else's event doesn't count; one with no person counts for everyone.
            Self.event("Football", 19, (10, 0), (12, 0), person: "Sam"),
            Self.event("Lunch", 19, (12, 0), (14, 0), person: nil)
        ]
        let moves = FindATime.moves(for: Self.piano, in: events, now: Self.at(19, 10, 7), calendar: Self.london)
        #expect(moves == [
            FreeTime(start: Self.at(19, 10, 15), end: Self.at(19, 11, 0)),
            FreeTime(start: Self.at(19, 14), end: Self.at(19, 14, 45)),
            // Two on its own day at most, so the next days are offered too.
            FreeTime(start: Self.at(20, 8), end: Self.at(20, 8, 45)),
            FreeTime(start: Self.at(21, 8), end: Self.at(21, 8, 45))
        ])
    }

    @Test func itsOwnTimeIsNotBusyAndTheClashIs() {
        // Only the piano and the vet: 16:00 to 16:30 is the piano's own time, but the vet is still there.
        let moves = FindATime.moves(for: Self.piano, in: [Self.piano, Self.vet], now: Self.at(19, 15, 30), perDay: 3,
                                    calendar: Self.london)
        #expect(moves.map(\.start) == [Self.at(19, 15, 30), Self.at(19, 17), Self.at(20, 8), Self.at(21, 8)])
    }

    @Test func theRestOfItsSeriesIsStillBusy() {
        // A weekly lesson: the occurrence a week on shares its id, and keeps 16:00 busy that day.
        var next = Self.piano
        next.start = Self.at(26, 16)
        next.end = Self.at(26, 16, 45)
        let events = [Self.piano, Self.vet, next,
                      Self.event("Day out", 26, (8, 0), (16, 0), person: nil)]
        let moves = FindATime.moves(for: Self.piano, in: events, now: Self.at(26, 7), calendar: Self.london)
        #expect(moves.map(\.start) == [Self.at(26, 16, 45)])
    }

    @Test func startsOnAQuarterHourAndSkipsAStretchThatNoLongerFits() {
        // 10:07 to 10:55 is 48 minutes, but from 10:15 the 45 minutes run past 10:55.
        let events = [Self.piano, Self.vet, Self.event("Coffee", 19, (10, 55), (12, 0), person: nil)]
        let moves = FindATime.moves(for: Self.piano, in: events, now: Self.at(19, 10, 7), limit: 1, calendar: Self.london)
        #expect(moves == [FreeTime(start: Self.at(19, 12), end: Self.at(19, 12, 45))])
    }

    @Test func neverOffersATimeThatHasGone() {
        let moves = FindATime.moves(for: Self.piano, in: [Self.piano, Self.vet], now: Self.at(19, 18, 50), limit: 2,
                                    calendar: Self.london)
        #expect(moves == [
            FreeTime(start: Self.at(19, 19), end: Self.at(19, 19, 45)),
            FreeTime(start: Self.at(20, 8), end: Self.at(20, 8, 45))
        ])
    }

    @Test func wakingHoursWidenToTakeInTheEventsOwnTime() {
        let swim = Self.event("Swimming", 19, (7, 30), (8, 15), person: "Sam")
        let run = Self.event("Park run", 19, (7, 0), (9, 0), person: "Sam")
        let moves = FindATime.moves(for: swim, in: [swim, run], now: Self.at(19, 6), perDay: 1, limit: 2,
                                    calendar: Self.london)
        #expect(moves == [
            FreeTime(start: Self.at(19, 9), end: Self.at(19, 9, 45)),
            FreeTime(start: Self.at(20, 7), end: Self.at(20, 7, 45))
        ])
    }

    @Test func nothingForAnAllDayOrEmptyEvent() {
        let fair = Self.event("Winter fair", 19, (0, 0), (23, 59), person: "Ella", allDay: true)
        let empty = Self.event("Reminder", 19, (9, 0), (9, 0), person: "Ella")
        #expect(FindATime.moves(for: fair, in: [fair], now: Self.at(19, 6), calendar: Self.london).isEmpty)
        #expect(FindATime.moves(for: empty, in: [empty], now: Self.at(19, 6), calendar: Self.london).isEmpty)
    }

    @Test func roundsUpToTheNextQuarterHour() {
        #expect(FindATime.roundedUp(Self.at(19, 10), step: 15, calendar: Self.london) == Self.at(19, 10))
        #expect(FindATime.roundedUp(Self.at(19, 10, 1), step: 15, calendar: Self.london) == Self.at(19, 10, 15))
        #expect(FindATime.roundedUp(Self.at(19, 10, 50), step: 15, calendar: Self.london) == Self.at(19, 11))
    }
}
