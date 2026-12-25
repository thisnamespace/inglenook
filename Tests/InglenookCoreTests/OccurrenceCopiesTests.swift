import Foundation
import Testing
@testable import InglenookCore

/// The same weekly event in three calendars, shown once, and the all-copies cards: each copy is
/// found by its own id and occurrence date. Invented calendars and events (rule 7).
@Suite("Every copy of one day of a repeating event")
struct OccurrenceCopiesTests {
    static let utc = EventOccurrenceTests.utc
    static let titles = ["family": "Family", "ella": "Ella", "school": "School"]
    static let ids = ["swim", "swim-ella", "swim-school"]
    static let thisWeek = EventOccurrenceTests.thisWeek

    static func at(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0) -> Date {
        EventOccurrenceTests.at(year, month, day, hour)
    }

    /// Today's view of the week: each occurrence with its id and day, then shown once.
    static func week(_ fake: FakeOccurrenceCalendar) -> [FamilyEvent] {
        let read = fake.occurrences(from: at(2027, 1, 11), to: at(2027, 1, 18), calendarID: nil).map { facts in
            FamilyEvent(id: EventOccurrenceRef(identifier: facts.identifier, occurrence: facts.occurrenceDate,
                                               isAllDay: facts.isAllDay, calendar: utc).token,
                        title: facts.title, start: facts.start, end: facts.end, isAllDay: facts.isAllDay,
                        calendarID: facts.calendarID, calendarTitle: titles[facts.calendarID] ?? "")
        }
        return SameEvent.merge(read, calendar: utc)
    }

    static func thursday(_ fake: FakeOccurrenceCalendar) throws -> FamilyEvent {
        try #require(week(fake).first { $0.start == thisWeek })
    }

    @Test func eachCopyCarriesItsOwnIdAndDay() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let event = try Self.thursday(fake)
        #expect(event.hasCopies)
        #expect(Set(event.inCalendars.map(\.id)) == Set(Self.ids.map { "\($0)#2027-01-14T16:00:00Z" }))
        for copy in event.inCalendars {
            #expect(EventOccurrenceRef(token: copy.id).day == .instant(Self.thisWeek))
        }
    }

    @Test func deleteAllCopiesTakesThatDayFromEachCalendarAndNothingElse() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }
        let event = try Self.thursday(fake)

        let outcome = OccurrenceCopies.each(event.changeableCopies, title: event.title, in: fake, calendar: Self.utc) { _, item in
            fake.remove(item)
        }
        #expect(outcome.done.count == 3)
        #expect(outcome.refused.isEmpty)
        #expect(outcome.sentence("Deleted", title: "Swimming") == "Deleted Swimming in 3 calendars.")
        #expect(fake.everything() == untouched)
        #expect(Self.week(fake).allSatisfy { $0.start != Self.thisWeek })
    }

    @Test func changeAllCopiesMovesThatDayInEachCalendarAndNothingElse() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }
        let event = try Self.thursday(fake)

        let outcome = OccurrenceCopies.each(event.changeableCopies, title: event.title, in: fake, calendar: Self.utc) { _, item in
            fake.save(item, start: Self.at(2027, 1, 14, 17), end: Self.at(2027, 1, 14, 18), title: "Swimming")
        }
        #expect(outcome.done.count == 3)
        #expect(fake.everything().filter { $0.occurrenceDate != Self.thisWeek } == untouched)
        let moved = fake.everything().filter { $0.occurrenceDate == Self.thisWeek }
        #expect(moved.count == 3)
        #expect(moved.allSatisfy { $0.start == Self.at(2027, 1, 14, 17) })
        // Still one event on Thursday, in three calendars.
        let shown = Self.week(fake).filter { $0.start == Self.at(2027, 1, 14, 17) }
        #expect(shown.count == 1)
        #expect(shown.first?.inCalendars.count == 3)
    }

    @Test func aCopyWhoseDayIsGoneIsRefusedAndNamedAndTheOthersChange() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let event = try Self.thursday(fake)
        // Someone deleted Thursday from Ella's calendar in Calendar after Today was read.
        fake.remove(try EventOccurrenceTests.resolve(EventOccurrenceTests.ref("swim-ella", Self.thisWeek), in: fake))
        let untouched = fake.everything().filter { $0.occurrenceDate != Self.thisWeek }

        let outcome = OccurrenceCopies.each(event.changeableCopies, title: event.title, in: fake, calendar: Self.utc) { _, item in
            fake.save(item, start: Self.at(2027, 1, 14, 17), end: Self.at(2027, 1, 14, 18), title: "Swimming")
        }
        #expect(outcome.done.map(\.calendarID).sorted() == ["family", "school"])
        #expect(outcome.refused.map(\.copy.calendarID) == ["ella"])
        #expect(outcome.sentence("Saved", title: "Swimming") ==
            "Saved Swimming in 2 calendars. Not changed in Ella: This occurrence of Swimming on Thursday 14 January at 16:00 is no longer in the calendar, so nothing was changed.")
        // Ella's series is untouched: never redirected to its first day in September.
        #expect(fake.everything().filter { $0.occurrenceDate != Self.thisWeek } == untouched)
        #expect(fake.firstOccurrence(withIdentifier: "swim-ella")?.start == EventOccurrenceTests.firstSwim)
    }

    @Test func aFailedChangeToOneCopyIsNamedAndTheOthersStillChange() throws {
        struct Refused: LocalizedError { var errorDescription: String? { "That event is in a calendar that can't be changed." } }
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"])
        let event = try Self.thursday(fake)
        let outcome = OccurrenceCopies.each(event.changeableCopies, title: event.title, in: fake, calendar: Self.utc) { copy, item in
            if copy.calendarID == "school" { throw Refused() }
            fake.remove(item)
        }
        #expect(outcome.done.count == 2)
        #expect(outcome.refused.first?.message == "That event is in a calendar that can't be changed.")
        #expect(outcome.sentence("Deleted", title: "Swimming").hasSuffix("Not changed in School: That event is in a calendar that can't be changed."))
    }

    @Test func allDayCopiesInThreeCalendarsLoseOnlyThatDay() throws {
        let fake = EventOccurrenceTests.swimming(in: ["family", "ella", "school"], allDay: true)
        let day = Self.at(2027, 1, 14)
        let untouched = fake.everything().filter { $0.occurrenceDate != day }
        let event = try #require(Self.week(fake).first { $0.start == day })
        #expect(event.inCalendars.count == 3)
        let outcome = OccurrenceCopies.each(event.changeableCopies, title: event.title, in: fake, calendar: Self.utc) { _, item in
            fake.remove(item)
        }
        #expect(outcome.done.count == 3)
        #expect(fake.everything() == untouched)
    }
}
