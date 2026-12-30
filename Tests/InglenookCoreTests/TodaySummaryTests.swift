import Foundation
import Testing
@testable import InglenookCore

@Suite("Today's summary line")
struct TodaySummaryTests {
    var utc: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }

    func date(_ text: String) -> Date { ISO8601DateFormatter().date(from: text)! }

    /// "16:30", fixed, so the tests don't depend on the machine's 12 or 24 hour setting.
    func time(_ date: Date) -> String {
        let parts = utc.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", parts.hour ?? 0, parts.minute ?? 0)
    }

    /// Friday 11 December 2026, mid-morning. Invented events and names only.
    var now: Date { date("2026-12-11T09:35:00Z") }
    var today: Date { date("2026-12-11T00:00:00Z") }

    func event(_ id: String, _ title: String, _ start: String, _ end: String, who: String? = nil,
               allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: id, title: title, start: date(start), end: date(end), isAllDay: allDay,
                    calendarID: "c", person: who)
    }

    func reminder(_ id: String, due: String?) -> FamilyReminder {
        FamilyReminder(id: id, title: "Reminder \(id)", due: due.map(date), listID: "l")
    }

    var events: [FamilyEvent] {
        [event("fair", "School winter fair", "2026-12-11T00:00:00Z", "2026-12-11T23:59:00Z", allDay: true),
         event("piano", "Piano lesson", "2026-12-11T16:00:00Z", "2026-12-11T16:45:00Z", who: "Ella"),
         event("vet", "Vet, Percy's rabbit has her yearly check", "2026-12-11T16:30:00Z", "2026-12-11T17:00:00Z", who: "Ella"),
         event("club", "Film club", "2026-12-12T18:00:00Z", "2026-12-12T20:00:00Z", who: "Percy")]
    }

    func parts(day: Date? = nil, events: [FamilyEvent]? = nil, reminders: [FamilyReminder] = []) -> [TodaySummary.Part] {
        let list = events ?? self.events
        return TodaySummary.parts(day: day ?? today, now: now, events: list, clashes: ClashDetector.clashes(in: list),
                                  reminders: reminders, calendar: utc, time: time)
    }

    @Test func todaySaysWhatIsOnTheClashAndWhatIsOverdue() {
        let reminders = [reminder("a", due: "2026-12-09T00:00:00Z"), reminder("b", due: "2026-12-10T00:00:00Z"),
                         reminder("c", due: "2026-12-11T00:00:00Z"), reminder("d", due: nil)]
        let result = parts(reminders: reminders)
        #expect(result.map(\.text) == ["3 things on", "Piano lesson and Vet clash at 16:30", "2 to-dos overdue"])
        #expect(result.map(\.target) == [.events, .event(id: "piano"), .overdue])
        #expect(result.map(\.needsYou) == [false, true, true])
        #expect(TodaySummary.sentence(result) == "3 things on. Piano lesson and Vet clash at 16:30. 2 to-dos overdue.")
    }

    @Test func nothingToSayIsNoLine() {
        #expect(parts(events: []).isEmpty)
        // Due today, and nothing overdue: To do says it below, and the line has nothing to add.
        #expect(parts(events: [], reminders: [reminder("c", due: "2026-12-11T00:00:00Z")]).isEmpty)
    }

    @Test func oneOfEachIsSingular() {
        let result = parts(events: [events[1]], reminders: [reminder("a", due: "2026-12-01T00:00:00Z")])
        #expect(result.map(\.text) == ["1 thing on", "1 to-do overdue"])
    }

    @Test func anotherDaySaysItsOwnNumbersAndWhatIsDueThen() {
        let saturday = date("2026-12-12T00:00:00Z")
        let reminders = [reminder("a", due: "2026-12-09T00:00:00Z"), reminder("e", due: "2026-12-12T00:00:00Z"),
                         reminder("f", due: "2026-12-12T00:00:00Z")]
        let result = parts(day: saturday, reminders: reminders)
        // Not today's clash or overdue to-dos: the day on show's.
        #expect(result.map(\.text) == ["1 thing on", "2 to-dos due"])
        #expect(result.map(\.target) == [.events, .due])
    }

    @Test func aDayThatHasPassedSaysNothing() {
        let yesterday = date("2026-12-10T00:00:00Z")
        let earlier = [event("old", "Swimming", "2026-12-10T07:30:00Z", "2026-12-10T08:15:00Z", who: "Sam")]
        #expect(parts(day: yesterday, events: earlier).isEmpty)
        #expect(parts(day: date("2026-12-01T00:00:00Z"), events: earlier).isEmpty)
    }

    @Test func aLongTitleIsSaidAsWhoseClashItIs() {
        let list = [event("a", "Parents' evening with the head of year", "2026-12-11T18:00:00Z", "2026-12-11T19:00:00Z", who: "Sam"),
                    event("b", "Football", "2026-12-11T18:30:00Z", "2026-12-11T19:30:00Z", who: "Sam")]
        #expect(parts(events: list).map(\.text) == ["2 things on", "Sam has a clash at 18:30"])
    }

    @Test func severalClashesSayHowManyAndTheFirst() {
        let list = [event("a", "Swimming", "2026-12-11T17:00:00Z", "2026-12-11T18:00:00Z", who: "Sam"),
                    event("b", "Tea at Gran's", "2026-12-11T17:30:00Z", "2026-12-11T18:30:00Z", who: "Sam"),
                    event("c", "Piano lesson", "2026-12-11T12:00:00Z", "2026-12-11T13:00:00Z", who: "Ella"),
                    event("d", "Dentist", "2026-12-11T12:15:00Z", "2026-12-11T12:45:00Z", who: "Ella")]
        let result = parts(events: list)
        #expect(result.map(\.text) == ["4 things on", "2 clashes, the first at 12:15"])
        #expect(result.last?.target == .event(id: "c"))
    }

    @Test func aClashWithAnEventOnAnotherDayIsNotThisDays() {
        // Late on Friday into Saturday: only Saturday's line has both events.
        let list = [event("a", "Sleepover", "2026-12-11T20:00:00Z", "2026-12-12T09:00:00Z", who: "Percy"),
                    event("b", "Swimming", "2026-12-12T08:00:00Z", "2026-12-12T09:00:00Z", who: "Percy")]
        #expect(parts(events: list).map(\.text) == ["1 thing on"])
        #expect(parts(day: date("2026-12-12T00:00:00Z"), events: list).map(\.text)
                == ["2 things on", "Sleepover and Swimming clash at 08:00"])
    }

    @Test func aShortTitleStopsAtItsFirstComma() {
        #expect(TodaySummary.shortTitle("Vet, Percy's rabbit") == "Vet")
        #expect(TodaySummary.shortTitle("Swimming: lengths") == "Swimming")
        #expect(TodaySummary.shortTitle("A title that is far too long to say") == nil)
        #expect(TodaySummary.shortTitle("  ") == nil)
    }

    /// The strip over the conversation on an iPhone: numbers and no titles.
    @Test func theStripSaysADayInAFewWords() {
        let events = [event("1", "Swimming", "2026-12-11T07:30:00Z", "2026-12-11T08:15:00Z", who: "Sam"),
                      event("2", "Piano", "2026-12-11T16:00:00Z", "2026-12-11T16:45:00Z", who: "Ella"),
                      event("3", "Vet", "2026-12-11T16:30:00Z", "2026-12-11T17:00:00Z", who: "Ella")]
        func words(_ day: String, _ events: [FamilyEvent]) -> String {
            StageStrip.words(day: date(day), now: now, events: events, clashes: ClashDetector.clashes(in: events), reminders: [], calendar: utc)
        }
        #expect(words("2026-12-11T00:00:00Z", events) == "3 things on, 1 clash")
        #expect(words("2026-12-11T00:00:00Z", [events[0]]) == "1 thing on")
        #expect(words("2026-12-12T00:00:00Z", events) == "Nothing on")
    }
}
