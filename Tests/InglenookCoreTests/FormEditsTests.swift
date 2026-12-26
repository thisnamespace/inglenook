import Foundation
import Testing
@testable import InglenookCore

/// Saving a form writes only what was changed on it. Invented events and chores (rule 7).
@Suite("What a form changed")
struct FormEditsTests {
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    let swim = EventDraft(title: "Swimming", start: date("2027-01-14T16:00:00Z"), end: date("2027-01-14T17:00:00Z"),
                          location: "Leisure centre")
    let bins = ReminderDraft(title: "Bins out", due: date("2027-01-11T00:00:00Z"), repeats: .weekly)

    @Test func nothingChangedWritesNothing() {
        #expect(EventEdit(swim, from: swim).isEmpty)
        #expect(ReminderEdit(bins, from: bins, calendar: Self.utc).isEmpty)
    }

    @Test func aNewTitleLeavesThePlaceAndTheTimes() {
        var draft = swim
        draft.title = " Swimming club "
        let edit = EventEdit(draft, from: swim)
        #expect(edit.title == "Swimming club")
        #expect(edit.times == nil)
        #expect(edit.location == nil)
    }

    @Test func aNewTimeLeavesTheTitleAndThePlace() {
        var draft = swim
        draft.start = Self.date("2027-01-14T17:00:00Z")
        draft.end = Self.date("2027-01-14T18:00:00Z")
        let edit = EventEdit(draft, from: swim)
        #expect(edit.title == nil)
        #expect(edit.location == nil)
        #expect(edit.times == EventEdit.Times(start: draft.start, end: draft.end, isAllDay: false))
    }

    @Test func aPlaceCanBeChangedOrCleared() {
        var draft = swim
        draft.location = "School pool"
        #expect(EventEdit(draft, from: swim).location == "School pool")
        draft.location = "  "
        #expect(EventEdit(draft, from: swim).location == "")
        draft.location = nil
        #expect(EventEdit(draft, from: swim).location == nil)
        draft.location = "Leisure centre "
        #expect(EventEdit(draft, from: swim).isEmpty)
    }

    /// An event made elsewhere can have a longer title than the form allows.
    @Test func aLongTitleIsNotCutByAnotherChange() {
        var original = swim
        original.title = String(repeating: "a", count: EventDraft.maxTitleLength + 40)
        var draft = original
        draft.location = "Hall"
        let edit = EventEdit(draft, from: original)
        #expect(edit.title == nil)
        #expect(edit.location == "Hall")
    }

    @Test func anEventLastsAtLeastAMinute() {
        let times = EventEdit.Times(start: swim.start, end: swim.start, isAllDay: false)
        #expect(times.end.timeIntervalSince(times.start) == 60)
        #expect(EventEdit.Times(start: swim.start, end: swim.start, isAllDay: true).end == swim.start)
    }

    @Test func aChoresNewTitleLeavesItsRepeats() {
        var draft = bins
        draft.title = "Bins and recycling out"
        let edit = ReminderEdit(draft, from: bins, calendar: Self.utc)
        #expect(edit.title == "Bins and recycling out")
        #expect(edit.repeats == nil)
        #expect(edit.due == nil)
        #expect(!edit.movesDay)
    }

    @Test func aRuleInglenookDoesNotOfferIsKept() {
        var original = bins
        original.repeats = .other
        var draft = original
        draft.title = "Bins"
        #expect(ReminderEdit(draft, from: original, calendar: Self.utc).repeats == nil)
        draft.repeats = .monthly
        #expect(ReminderEdit(draft, from: original, calendar: Self.utc).repeats == .monthly)
        #expect(ReminderEdit(original, from: bins, calendar: Self.utc).repeats == nil)
    }

    @Test func movingTheDayIsToldFromMovingTheTime() {
        var draft = bins
        draft.due = Self.date("2027-01-12T00:00:00Z")
        #expect(ReminderEdit(draft, from: bins, calendar: Self.utc).movesDay)
        draft.due = Self.date("2027-01-11T18:00:00Z")
        draft.dueHasTime = true
        let edit = ReminderEdit(draft, from: bins, calendar: Self.utc)
        #expect(!edit.movesDay)
        #expect(edit.due == ReminderEdit.Due(date: draft.due, hasTime: true))
    }

    @Test func theDueDateCanBeTakenAway() {
        let original = ReminderDraft(title: "Ring school", due: Self.date("2027-01-11T09:00:00Z"), dueHasTime: true)
        let edit = ReminderEdit(ReminderDraft(title: "Ring school"), from: original, calendar: Self.utc)
        #expect(edit.due == ReminderEdit.Due(date: nil, hasTime: false))
        #expect(!edit.movesDay)
    }

    // MARK: Alarms

    let nine = date("2027-01-11T09:00:00Z")
    let ten = date("2027-01-11T10:00:00Z")

    @Test func aTimedReminderGetsAnAlarm() {
        #expect(ReminderAlarms.plan([], from: nil, to: nine) == .init(remove: [], add: nine))
        #expect(ReminderAlarms.plan([], from: nil, to: nil) == .init(remove: [], add: nil))
    }

    @Test func theAlarmMovesWithTheTimeAndAnEarlyOneIsKept() {
        let early = ReminderAlarms.Alarm(date: nine.addingTimeInterval(-3600))
        let plan = ReminderAlarms.plan([early, .init(date: nine)], from: nine, to: ten)
        #expect(plan == .init(remove: [1], add: ten))
    }

    @Test func takingTheTimeAwayTakesTheAlarmAndLeavesAPlace() {
        let place = ReminderAlarms.Alarm()
        #expect(ReminderAlarms.plan([place, .init(date: nine)], from: nine, to: nil) == .init(remove: [1], add: nil))
    }

    @Test func oneAlreadyAtTheTimeIsNotAddedTwice() {
        #expect(ReminderAlarms.plan([.init(offset: 0)], from: nine, to: ten) == .init(remove: [], add: nil))
        #expect(ReminderAlarms.plan([.init(date: ten)], from: nil, to: ten) == .init(remove: [], add: nil))
    }
}
