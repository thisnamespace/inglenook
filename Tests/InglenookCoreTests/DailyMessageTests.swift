import Foundation
import Testing
@testable import InglenookCore

/// The one message each morning. Every name is invented.
@Suite("The daily message")
struct DailyMessageTests {
    static var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    static func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// Monday 11 January 2027, 07:00.
    static let morning = date("2027-01-11T07:00:00Z")
    static let evening = date("2027-01-10T20:00:00Z")

    static func event(_ id: String, _ title: String, _ start: String, _ end: String, person: String? = nil, notes: String? = nil) -> FamilyEvent {
        var event = FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: false, calendarID: "c", person: person)
        event.notes = notes
        return event
    }

    static let day = [
        event("a", "Dentist", "2027-01-11T09:05:00Z", "2027-01-11T09:30:00Z"),
        event("b", "Ballet", "2027-01-11T15:30:00Z", "2027-01-11T16:30:00Z", person: "Ella", notes: "Bring: fairy outfit"),
        event("c", "Club", "2027-01-11T17:00:00Z", "2027-01-11T18:00:00Z", person: "Sam"),
        event("d", "Choir", "2027-01-11T19:00:00Z", "2027-01-11T20:00:00Z")
    ]
    static let chores = [
        FamilyReminder(id: "r1", title: "Bins out", due: date("2027-01-11T00:00:00Z"), listID: "l", repeats: .weekly),
        FamilyReminder(id: "r2", title: "Water the plants", due: date("2027-01-09T00:00:00Z"), listID: "l", repeats: .weekly)
    ]
    static let bill = MorningNote(key: "k1", kind: .bills, fire: morning, line: "Council tax is due on Thursday 14 January.")

    static func message(_ level: BriefingLevel = .details, events: [FamilyEvent] = day, chores: [FamilyReminder]? = chores,
                        notes: [MorningNote] = [bill], waiting: Int = 2, leaveBy: [String: Date] = [:], readAt: Date? = nil,
                        readable: Bool = true) -> Briefing? {
        DailyMessage.build(shownAt: morning, events: events, level: level, calendar: utc, leaveBy: leaveBy, calendarsReadable: readable, chores: chores,
                           readAt: readAt, notes: notes, waiting: waiting)
    }

    @Test func itIsFourLinesInOrder() throws {
        let message = try #require(Self.message())
        #expect(message.title == "Monday 11 January")
        #expect(message.lines == [
            "To get ready: Ballet, fairy outfit.",
            "Dentist at 09:05, and 3 more.",
            "Chores due: Water the plants, Bins out. Council tax is due on Thursday 14 January.",
            "2 things need your yes."
        ])
    }

    @Test func countsOnlySaysNoTitleOrName() throws {
        let note = MorningNote(key: "k", kind: .bills, fire: Self.morning, line: "1 bill or renewal is coming up")
        let message = try #require(Self.message(.summary, notes: [note], waiting: 1))
        #expect(message.lines == ["1 thing to get ready.", "4 events, the first at 09:05.", "2 chores due. 1 bill or renewal is coming up.",
                                  "1 thing needs your yes."])
        for secret in ["Dentist", "Ballet", "Ella", "Sam", "Bins", "fairy"] { #expect(!message.body.contains(secret)) }
    }

    @Test func aQuietMorningSaysNothingOn() throws {
        #expect(try #require(Self.message(events: [], chores: nil, notes: [], waiting: 0)).lines == ["Nothing on."])
        #expect(Self.message(.off) == nil)
    }

    @Test func aCalendarItCannotReadIsNeverNothingOn() throws {
        let message = try #require(Self.message(events: [], chores: nil, notes: [], waiting: 0, readable: false))
        #expect(message.lines == [BriefingBuilder.unreadableLine])
    }

    @Test func aClashAndTheTimeToLeaveComeFirst() throws {
        let clash = Self.event("e", "Piano", "2027-01-11T17:30:00Z", "2027-01-11T18:30:00Z", person: "Sam")
        let message = try #require(Self.message(events: Self.day + [clash], leaveBy: ["a": Self.date("2027-01-11T08:40:00Z")]))
        #expect(message.lines[0] == "Sam has Club and Piano at the same time. To get ready: Ballet, fairy outfit. Leave by 08:40 for Dentist.")
        #expect(message.lines.count == 4)
    }

    @Test func aClashForTheDayItselfIsNotSaidTwice() throws {
        let note = MorningNote(key: "k", kind: .newClash, fire: Self.morning, line: "Said already.", about: Self.date("2027-01-11T17:30:00Z"))
        let later = MorningNote(key: "k2", kind: .newClash, fire: Self.morning, line: "Said now.", about: Self.date("2027-01-13T17:30:00Z"))
        let body = try #require(Self.message(chores: nil, notes: [note, later])).body
        #expect(!body.contains("Said already."))
        #expect(body.contains("Said now."))
    }

    @Test func whatIsDueIsKeptShort() throws {
        let many = (1...6).map { MorningNote(key: "\($0)", kind: .birthday, fire: Self.morning, line: "Line \($0).") }
        #expect(try #require(Self.message(chores: nil, notes: many)).lines[2] == "Line 1. Line 2. Line 3. And 3 more.")
    }

    @Test func oneReadLongBeforeSaysSo() throws {
        let message = try #require(Self.message(readAt: Self.date("2027-01-08T20:00:00Z")))
        #expect(message.lines.last?.hasPrefix("From what Inglenook last read") == true)
        let nothing = try #require(Self.message(events: [], chores: nil, notes: [], waiting: 0, readAt: Self.date("2027-01-08T20:00:00Z")))
        #expect(nothing.lines.count == 1 && nothing.lines[0].hasPrefix("Nothing was on when"))
    }

    // MARK: What joins it

    static func nudge(_ kind: NudgeKind, _ fire: String, body: String = "One\nTwo") -> Nudge {
        Nudge(key: kind.rawValue + fire, kind: kind, fire: date(fire), title: "", body: body)
    }

    @Test func morningNudgesJoinAndTheRestComeAlone() {
        let nudges = [
            Self.nudge(.bills, "2027-01-12T07:00:00Z"), Self.nudge(.birthday, "2027-01-11T07:00:00Z"), Self.nudge(.newClash, "2027-01-11T07:00:00Z"),
            // A clash tonight, the time to leave, and a bill past the mornings planned.
            Self.nudge(.newClash, "2027-01-10T20:02:00Z"), Self.nudge(.leaveBy, "2027-01-11T07:00:00Z"), Self.nudge(.bills, "2027-02-20T07:00:00Z")
        ]
        let briefing = BriefingSettings(level: .details, hour: 7, minute: 0)
        let folded = DailyMessage.fold(nudges, briefing: briefing, now: Self.evening, calendar: Self.utc)
        #expect(folded.notes.map(\.kind) == [.bills, .birthday, .newClash])
        #expect(folded.notes.first?.line == "One Two")
        #expect(folded.alone == Array(nudges[3...]))
        #expect(DailyMessage.fold(nudges, briefing: .off, now: Self.evening, calendar: Self.utc).notes.isEmpty)
    }

    @Test func theBackgroundCheckDropsAClashThatIsGone() {
        let clash = MorningNote(key: "gone", kind: .newClash, fire: Self.morning, line: "")
        let here = MorningNote(key: "here", kind: .newClash, fire: Self.morning, line: "")
        let morning = LockScreenMorning(notes: [Self.bill, clash, here], changes: 1)
        #expect(morning.updated(with: [here], clashes: ["here"]).notes == [Self.bill, here])
        #expect(morning.updated(with: [], clashes: nil) == morning)
    }

    @Test func theCopyOutsideTheLockComesBackAsItWas() throws {
        var outside = LockScreenSettings(level: .details)
        outside.morning = LockScreenMorning(notes: [Self.bill], changes: 2)
        #expect(try JSONDecoder().decode(LockScreenSettings.self, from: JSONEncoder().encode(outside)) == outside)
    }
}
