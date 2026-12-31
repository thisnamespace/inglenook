import Foundation
import Testing
@testable import InglenookCore

/// When to be there, as well as when it starts, and what is said when two places give two times. Invented visits.
@Suite("The right time")
struct RightTimeTests {
    static let calendar = MailDatesTests.calendar
    static func date(_ y: Int, _ m: Int, _ d: Int, _ h: Int = 0, _ min: Int = 0) -> Date { MailDatesTests.date(y, m, d, h, min) }
    static let ten = date(2027, 1, 14, 10)

    static func visit(_ start: Date = ten, notes: String? = nil, place: String? = nil, title: String = "Science Museum") -> FamilyEvent {
        DayDetailsTests.event("museum", title, start, hours: 2, place: place, notes: notes)
    }

    // MARK: Be there by

    @Test(arguments: [
        ("Arrive 15 minutes before your slot.", 9, 45),
        ("Please be there half an hour early", 9, 30),
        ("Please arrive ten minutes before the start", 9, 50),
        ("Please arrive by 9.45 for a 10am start", 9, 45),
        ("Arrival: 09:40", 9, 40),
        ("Be there by 9", 9, 0)
    ])
    func whenToBeThereIsRead(line: String, hour: Int, minute: Int) {
        #expect(ArriveBy.time(in: line, start: Self.ten, calendar: Self.calendar) == Self.date(2027, 1, 14, hour, minute))
    }

    @Test(arguments: ["Please come at 10:00", "Doors open at 9:30", "Arrive by 3pm", "Arrive in good time", "Arrive 0 minutes before", "Arrive at 5:15"])
    func anythingElseIsNotATimeToBeThere(line: String) {
        #expect(ArriveBy.time(in: line, start: Self.ten, calendar: Self.calendar) == nil)
    }

    @Test func anEveningTimeIsTheOneJustBeforeTheStart() {
        let seven = Self.date(2027, 1, 14, 19)
        #expect(ArriveBy.time(in: "Arrive by 6.45", start: seven, calendar: Self.calendar) == Self.date(2027, 1, 14, 18, 45))
    }

    /// The mistake that started it: the time to arrive taken for the time it starts.
    @Test func theStartIsNeverTheTimeToArrive() throws {
        let read = CaptureReader.read("Your visit is on Thursday 14 January, please arrive by 9.45 for a 10am start", now: Self.date(2027, 1, 4), calendar: Self.calendar)
        let draft = try #require(read.first)
        #expect(draft.start == Self.ten && draft.details?.beThereBy == Self.date(2027, 1, 14, 9, 45))
        let mail = MailDatesTests.mail(subject: "Museum booking, Friday 5 March", body: "Please arrive by 13:45.\nIt starts at 14:00.")
        let found = try #require(MailDates.suggestion(for: mail, knownSenders: [MailDatesTests.school], now: MailDatesTests.sent, calendar: Self.calendar))
        #expect(found.draft.start == Self.date(2027, 3, 5, 14) && found.details.beThereBy == Self.date(2027, 3, 5, 13, 45))
    }

    @Test func leaveByIsForBeingThere() throws {
        let from = try #require(GeoPoint(latitude: 51.5, longitude: -0.12))
        let now = Self.date(2027, 1, 14, 7)
        func leave(_ event: FamilyEvent) -> Date? {
            let known = TravelEstimate(eventID: event.id, eventStart: event.start, mode: .driving, from: from, seconds: 1_800, lookedUp: now)
            return LeaveByPlanner.times(events: [event], estimates: [event.id: known], mode: .driving, marginMinutes: 5, now: now)[event.id]
        }
        // `beThereBy` reads the notes in the device's own time zone, as the screens do.
        let by = EventLines.text(DayDetails(beThereBy: Self.ten.addingTimeInterval(-900)), calendar: .current)
        let plain = Self.visit(place: "Exhibition Road"), early = Self.visit(notes: by, place: "Exhibition Road")
        let first = try #require(leave(plain)), second = try #require(leave(early))
        #expect(first == Self.date(2027, 1, 14, 9, 25))
        #expect(first.timeIntervalSince(second) == 900)
    }

    // MARK: Two times

    static func found(_ start: Date, allDay: Bool = false, details: DayDetails = .none, title: String = "Science Museum booking", words: String = "") -> FoundDay {
        FoundDay(title: title, start: start, end: start.addingTimeInterval(3600), isAllDay: allDay, details: details,
                 source: "an email from bookings@museum.example.com, 3 December", words: words)
    }

    @Test func aDifferentTimeSaysBothAndWhereEachCameFrom() throws {
        let event = Self.visit(notes: "Be there by 09:45\nTime from an email from info@museum.example.com, 1 November")
        let found = Self.found(Self.date(2027, 1, 14, 10, 30))
        let match = try #require(EventMatcher.match(found, in: [event], calendar: Self.calendar))
        #expect(match.differs == [.time])
        #expect(EventMatcher.differenceLine(match, found: found, calendar: Self.calendar)
            == "Your Family calendar says Thursday 14 January, 10:00, from an email from info@museum.example.com, 1 November. This says 10:30, from an email from bookings@museum.example.com, 3 December.")
        let draft = EventMatcher.draft(of: match, with: found, changing: true, calendar: Self.calendar)
        #expect(draft.start == found.start && draft.end == found.start.addingTimeInterval(7_200))
        // A quarter of an hour before, still, and the new source in the old one's place.
        #expect(draft.notes == "Be there by 10:15\nTime from an email from bookings@museum.example.com, 3 December")
    }

    @Test func aDifferentDayIsFoundForAOneOffAndNeverForAClass() throws {
        let found = Self.found(Self.date(2027, 1, 21, 10))
        let moved = try #require(EventMatcher.match(found, in: [Self.visit()], calendar: Self.calendar))
        #expect(moved.differs == [.day])
        let line = try #require(EventMatcher.differenceLine(moved, found: found, calendar: Self.calendar))
        #expect(line.contains("Thursday 14 January, 10:00") && line.contains("This says Thursday 21 January, 10:00"))
        #expect(EventMatcher.draft(of: moved, with: found, changing: true, calendar: Self.calendar).start == Self.date(2027, 1, 21, 10))
        #expect(EventMatcher.match(found, in: [Self.visit()], repeats: { _ in true }, calendar: Self.calendar) == nil)
        #expect(EventMatcher.match(Self.found(Self.date(2027, 3, 21, 10)), in: [Self.visit()], calendar: Self.calendar) == nil)
    }

    @Test func aDayWithNoTimeSaysNothingAboutTheCalendarsTime() throws {
        let match = try #require(EventMatcher.match(Self.found(Self.date(2027, 1, 14), allDay: true), in: [Self.visit()], calendar: Self.calendar))
        #expect(match.isSettled)
        #expect(EventMatcher.differenceLine(match, found: Self.found(Self.date(2027, 1, 14), allDay: true), calendar: Self.calendar) == nil)
    }

    @Test func aDifferentPlaceIsSaidButNotTheSameOneInFull() throws {
        let event = Self.visit(place: "Town Hall, 12 Mill Lane", title: "Spring concert")
        let same = Self.found(Self.ten, details: DayDetails(place: "Town Hall"), title: "Spring concert")
        let other = Self.found(Self.ten, details: DayDetails(place: "Leisure Centre"), title: "Spring concert")
        let first = try #require(EventMatcher.match(same, in: [event], calendar: Self.calendar))
        let second = try #require(EventMatcher.match(other, in: [event], calendar: Self.calendar))
        #expect(first.differs.isEmpty && second.differs == [.place])
        let line = try #require(EventMatcher.differenceLine(second, found: other, calendar: Self.calendar))
        #expect(line.contains("says Town Hall, 12 Mill Lane.") && line.contains("This says Leisure Centre"))
    }

    @Test(arguments: [("Venue: Town Hall, 12 Mill Lane", "Town Hall, 12 Mill Lane"), ("The concert has moved to the Leisure Centre on Friday", "Leisure Centre"),
                      ("It will be held in the Main Hall at 10:00", "Main Hall")])
    func aPlaceIsReadWhenItIsSaidPlainly(line: String, place: String) {
        #expect(DayDetailsReader.place(in: line) == place)
    }

    @Test(arguments: ["Sports day has moved to Friday 5 March", "Moved to 10:30", "It is now at half past ten", "See you there"])
    func aDayOrATimeIsNotAPlace(line: String) {
        #expect(DayDetailsReader.place(in: line) == nil)
    }

    // MARK: The day before

    @Test func theDayBeforeSaysTheTimeAndWhereItCameFrom() {
        let event = Self.visit(notes: "Be there by 09:45\nTime from an email from bookings@museum.example.com, 3 December")
        let clock: (Date) -> String = { BriefingBuilder.time($0, Self.calendar) }
        #expect(BookedVisits.line(event, calendar: Self.calendar, time: clock)
            == "Science Museum is tomorrow at 10:00. Be there by 09:45. The time is from an email from bookings@museum.example.com, 3 December.")
        #expect(BookedVisits.line(Self.visit(), calendar: Self.calendar, time: clock) == "Science Museum is tomorrow at 10:00. The time is from your Family calendar.")
        #expect(!BookedVisits.isBooked(Self.visit(title: "Swimming"), calendar: Self.calendar))
    }

    @Test func theMorningBeforeSaysItOutsideWithNoAddress() throws {
        let event = Self.visit(notes: "Time from an email from bookings@museum.example.com, 3 December")
        let before = Self.date(2027, 1, 13)
        let details = try #require(BriefingBuilder.build(for: before, events: [event], level: .details, calendar: Self.calendar))
        #expect(details.lines == ["Nothing on.", "Tomorrow: Science Museum at 10:00. The time is from an email"])
        let counts = try #require(BriefingBuilder.build(for: before, events: [event], level: .summary, calendar: Self.calendar))
        #expect(counts.lines == ["Nothing on.", "1 booked visit tomorrow, at 10:00"])
        // On the day it is an event like any other.
        let day = try #require(BriefingBuilder.build(for: Self.date(2027, 1, 14), events: [event], level: .details, calendar: Self.calendar))
        #expect(!day.body.contains("Tomorrow"))
    }
}
