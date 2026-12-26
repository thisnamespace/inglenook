import Foundation
import Testing
@testable import InglenookCore

/// A cancelled event, or one this device's owner declined, leaves the time free. Invented events only.
@Suite("Cancelled and declined events")
struct NotGoingTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    func event(_ id: String, _ start: String, _ end: String, calendarID: String = "c",
               cancelled: Bool = false, declined: Bool = false) -> FamilyEvent {
        var event = FamilyEvent(id: id, title: id, start: date(start), end: date(end), calendarID: calendarID, person: "Ella")
        event.cancelled = cancelled
        event.declined = declined
        return event
    }

    var piano: FamilyEvent { event("Piano", "2026-12-10T17:00:00Z", "2026-12-10T18:00:00Z") }

    @Test func neitherIsAClash() {
        let swim = event("Swimming", "2026-12-10T17:30:00Z", "2026-12-10T18:30:00Z")
        #expect(ClashDetector.clashes(in: [piano, swim]).count == 1)
        var cancelled = swim
        cancelled.cancelled = true
        #expect(ClashDetector.clashes(in: [piano, cancelled]).isEmpty)
        var declined = swim
        declined.declined = true
        #expect(ClashDetector.clashes(in: [piano, declined]).isEmpty)
    }

    @Test func neitherIsBusyForFindATime() {
        var declined = piano
        declined.declined = true
        #expect(!FindATime.blocks(declined, people: ["Ella"]))
        var cancelled = piano
        cancelled.cancelled = true
        #expect(!FindATime.blocks(cancelled, people: []))
        #expect(FindATime.blocks(piano, people: ["Ella"]))
    }

    @Test func aCopyIsFreeOnlyIfEveryCopyIs() {
        let mine = event("Piano", "2026-12-10T17:00:00Z", "2026-12-10T18:00:00Z", calendarID: "a", declined: true)
        let theirs = event("Piano", "2026-12-10T17:00:00Z", "2026-12-10T18:00:00Z", calendarID: "b")
        let merged = SameEvent.merge([mine, theirs], calendar: utc)
        #expect(merged.count == 1)
        #expect(merged.first?.takesTime == true)
        let both = SameEvent.merge([mine, { var e = theirs; e.declined = true; return e }()], calendar: utc)
        #expect(both.first?.takesTime == false)
    }
}
