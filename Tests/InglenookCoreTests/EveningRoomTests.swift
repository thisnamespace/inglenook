import Foundation
import Testing
@testable import InglenookCore

/// How busy each evening is, for meal ideas. Every event is invented.
@Suite("Busy evenings and meals")
struct EveningRoomTests {
    static let utc = DueTests.utc
    static let monday = "2027-01-04"

    static func event(_ title: String, _ from: (Int, Int), _ until: (Int, Int), day: Int = 4, allDay: Bool = false) -> FamilyEvent {
        func at(_ time: (Int, Int)) -> Date {
            utc.date(from: DateComponents(year: 2027, month: 1, day: day, hour: time.0, minute: time.1))!
        }
        return FamilyEvent(id: title, title: title, start: at(from), end: at(until), isAllDay: allDay, calendarID: "c", calendarTitle: "Home")
    }

    func room(_ events: [FamilyEvent]) -> EveningRoom? {
        EveningRules.rooms(days: [Self.monday], events: events, calendar: Self.utc)[Self.monday]
    }

    @Test func anEveningIsReadFromWhatIsOn() {
        #expect(room([]) == .free)
        #expect(room([Self.event("Piano", (17, 0), (17, 45))]) == .some)
        #expect(room([Self.event("Training", (17, 0), (18, 30))]) == .busy)
        // Two short things at different times is still two lifts.
        #expect(room([Self.event("Piano", (17, 0), (17, 30)), Self.event("Cubs", (18, 30), (19, 0))]) == .busy)
        // The same time twice is one stretch.
        #expect(room([Self.event("Piano", (17, 0), (17, 45)), Self.event("Dance", (17, 0), (17, 45))]) == .some)
    }

    @Test func whatDoesNotTouchDinnerDoesNotCount() {
        #expect(room([Self.event("Work", (9, 0), (16, 30)), Self.event("Book club", (20, 0), (22, 0)),
                      Self.event("Bin day", (0, 0), (23, 59), allDay: true), Self.event("Tomorrow's match", (17, 0), (19, 0), day: 5)]) == .free)
        var off = Self.event("Training", (17, 0), (19, 0))
        off.cancelled = true
        #expect(room([off]) == .free)
        // Only the part inside the evening counts.
        #expect(room([Self.event("Long day", (8, 0), (17, 0))]) == .some)
    }

    /// The brain is told a word a day, and nothing of what made it so.
    @Test func thePromptCarriesTheWordAndNothingElse() throws {
        let days = [Self.monday, "2027-01-05"]
        let rooms = EveningRules.rooms(days: days, events: [Self.event("Swimming with Robin", (17, 0), (18, 45))], calendar: Self.utc)
        let prompt = try #require(MealIdeas.prompt(days: days, evenings: rooms))
        #expect(prompt.contains("2027-01-04 busy, 2027-01-05 free"))
        for secret in ["Swimming", "Robin", "17:00", "18:45", "Home"] { #expect(!prompt.contains(secret)) }
        let plain = try #require(MealIdeas.prompt(days: days))
        #expect(!plain.contains("evenings"))
    }

    @Test func aWordTheFamilySetIsKeptForTwoWeeks() throws {
        var book = MealBook.empty
        book.evenings = ["2026-12-01": .busy, "2027-01-04": .free]
        let again = try JSONDecoder().decode(MealBook.self, from: JSONEncoder().encode(book))
        #expect(again.evenings == book.evenings)
        let now = try #require(MealDay.date("2027-01-05", calendar: Self.utc))
        #expect(EveningRules.kept(book.evenings, now: now, calendar: Self.utc) == ["2027-01-04": .free])
    }
}
