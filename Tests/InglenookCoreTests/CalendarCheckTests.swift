import Foundation
@testable import InglenookCore
import Testing

/// "Can you fix my calendar?" answered by plain code (Michael, 30 Dec 2026). Every name and event is invented.
@Suite("Looking through the calendar") struct CalendarCheckTests {
    static let calendar = ThreadStartTests.calendar
    static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date { ThreadStartTests.at(day, hour, minute) }
    /// Monday 1 March 2027, first thing.
    static let now = at(1, 7)
    static let people = ["Ella": ["Els"], "Sam": []]

    static func read(_ text: String) -> CalendarCheckQuestion? {
        CalendarCheckQuestion.read(text, people: people, now: now, calendar: calendar)
    }

    // MARK: The question

    @Test(arguments: [
        "Can you fix my calendar? There's lots of clashes and duplicate calendars. What do I need to do??",
        "tidy my calendar", "Please can you tidy up our calendar", "why is everything in twice?", "Why is everything in my calendar twice",
        "My calendar is a mess", "what\u{2019}s wrong with my calendar?", "Remove the duplicate events", "Why are the same events in two calendars?",
        "sort out my calendars please"
    ])
    func aMuddledCalendarIsRead(text: String) {
        #expect(Self.read(text) == CalendarCheckQuestion(), "\(text)")
    }

    @Test func clashesAloneAreReadWithTheirDaysAndPerson() throws {
        #expect(Self.read("Any clashes?") == CalendarCheckQuestion(onlyClashes: true))
        #expect(Self.read("Am I double booked?") == CalendarCheckQuestion(onlyClashes: true))
        #expect(Self.read("Are there any clashes for Els") == CalendarCheckQuestion(onlyClashes: true, person: "Ella"))
        let tomorrow = try #require(Self.read("any clashes tomorrow?"))
        #expect(tomorrow.span(now: Self.now, calendar: Self.calendar) == DateInterval(start: Self.at(2, 0), end: Self.at(3, 0)))
        let usual = CalendarCheckQuestion().span(now: Self.now, calendar: Self.calendar)
        #expect(Self.calendar.dateComponents([.month], from: usual.start, to: usual.end).month == 3)
    }

    /// Anything it doesn't wholly understand is for the brain, or another part of Inglenook.
    @Test(arguments: [
        "What's on my calendar this week?", "Fix the dentist in my calendar", "Does swimming clash with football?", "Tidy my photos",
        "Delete everything in my calendar", "Move the clash on Tuesday to 5pm", "Any clashes yesterday?", "Can you fix the boiler?", "Clean up my email",
        "Any clashes for Ella or Sam?", "How many events do we have?", ""
    ])
    func theRestIsLeftAlone(text: String) {
        #expect(Self.read(text) == nil, "\(text)")
    }

    // MARK: What it finds

    static func event(_ title: String, _ day: Int, _ hour: Int, in calendars: [(id: String, title: String)], person: String? = nil, id: String? = nil) -> FamilyEvent {
        let all = calendars.map { place in
            FamilyEvent(id: (id ?? "\(title)-\(day)") + "@" + place.id, title: title, start: at(day, hour), end: at(day, hour + 1),
                        calendarID: place.id, calendarTitle: place.title, person: person)
        }
        return SameEvent.merge(all, calendar: calendar)[0]
    }

    static let family = (id: "a", title: "Family"), copy = (id: "b", title: "Family"), work = (id: "c", title: "Work")
    static let calendars = [
        TidyCalendar(id: "a", title: "Family", accountID: "1", accountTitle: "iCloud"),
        TidyCalendar(id: "b", title: "Family", accountID: "2", accountTitle: "Google"),
        TidyCalendar(id: "c", title: "Work", accountID: "1", accountTitle: "iCloud")
    ]

    static func look(_ events: [FamilyEvent], _ question: CalendarCheckQuestion = CalendarCheckQuestion(), findings: TidyFindings = TidyFindings(),
                     tags: [String: String] = [:], usual: String? = "a") -> CalendarCheck {
        CalendarCheck.look(question, events: events, calendars: calendars, findings: findings, personTags: tags, defaultCalendarID: usual,
                           now: now, calendar: calendar)
    }

    static func words(_ check: CalendarCheck, _ question: CalendarCheckQuestion = CalendarCheckQuestion(), aloud: Bool = false) -> String {
        CalendarCheckAnswer.words(question, check, aloud: aloud, now: now, calendar: calendar)
    }

    @Test func twoCalendarsWithTheSameEventsAreNamedApartAndOneIsOffered() throws {
        let events = [Self.event("Bins", 2, 8, in: [Self.family, Self.copy]), Self.event("Choir", 3, 18, in: [Self.family, Self.copy]),
                      Self.event("Vet", 4, 9, in: [Self.family]), Self.event("Rota", 4, 12, in: [Self.work])]
        let check = Self.look(events, tags: ["a": "Sam"])
        let pair = try #require(check.doubled.first)
        #expect(check.doubled.count == 1 && pair.shared == 2)
        // The one new events go in is kept, and the account tells them apart.
        #expect(pair.hide.id == "b" && pair.keep.id == "a")
        let said = Self.words(check)
        #expect(said.hasPrefix("Two calendars hold the same 2 events: Family (iCloud) and Family (Google). Hide one?"))
        #expect(Self.words(check, aloud: true).hasSuffix("Shall I hide one?"))
        #expect(CalendarCheckAnswer.hidden(["Family (Google)"]) == "Done. Family (Google) is hidden in Inglenook. The Calendar app still shows it.")
    }

    @Test func theSamePartyInTwoPeoplesCalendarsIsEachTheirOwn() {
        let events = [Self.event("Party", 2, 8, in: [Self.family, Self.copy]), Self.event("Fair", 3, 18, in: [Self.family, Self.copy])]
        #expect(Self.look(events, tags: ["a": "Ella", "b": "Sam"]).doubled.isEmpty)
        // One event in common out of many isn't the same calendar.
        let mostly = [Self.event("Party", 2, 8, in: [Self.family, Self.copy])]
            + (3...6).flatMap { [Self.event("Rota", $0, 9, in: [Self.family]), Self.event("Class", $0, 11, in: [Self.copy])] }
        #expect(Self.look(mostly).doubled.isEmpty)
    }

    @Test func clashesAreCountedOnceHoweverOftenTheyRepeat() {
        var events: [FamilyEvent] = []
        for day in [2, 9, 16] {
            events.append(Self.event("Swimming", day, 17, in: [Self.family], person: "Ella"))
            events.append(Self.event("Football", day, 17, in: [Self.work], person: "Ella"))
        }
        let one = Self.look(events)
        #expect(one.overlaps.map(\.times) == [3])
        #expect(Self.words(one) == "One clash, tomorrow: Football and Swimming for Ella, and 2 more times after that."
            || Self.words(one) == "One clash, tomorrow: Swimming and Football for Ella, and 2 more times after that.")
        events += [Self.event("Vet", 5, 9, in: [Self.family], person: "Sam"), Self.event("Dentist", 5, 9, in: [Self.work], person: "Sam")]
        #expect(Self.words(Self.look(events)).hasPrefix("2 clashes, the first tomorrow: "))
        let sams = CalendarCheckQuestion(onlyClashes: true, person: "Sam")
        #expect(Self.words(Self.look(events, sams), sams).hasPrefix("One clash, on Friday: "))
        // What is over doesn't clash any more.
        let over = CalendarCheck.look(CalendarCheckQuestion(), events: events, calendars: Self.calendars, findings: TidyFindings(), personTags: [:],
                                      now: Self.at(20, 9), calendar: Self.calendar)
        #expect(over.overlaps.isEmpty)
    }

    @Test func spareCopiesAndUnusedCalendarsGoToTidy() {
        func tidy(_ id: String, _ place: String) -> TidyEvent {
            TidyEvent(id: id, title: "Bins", start: Self.at(2, 8), end: Self.at(2, 9), calendarID: place)
        }
        let events = [Self.event("Bins", 2, 8, in: [Self.family, Self.copy]), Self.event("Choir", 3, 18, in: [Self.family, Self.copy])]
        // One spare in the calendar to be hidden, which is said already, and one twice in the same calendar.
        let findings = TidyFindings(duplicates: [DuplicateEventSet(kept: tidy("1", "a"), extras: [tidy("2", "b"), tidy("3", "a")])],
                                    staleCalendars: [Self.calendars[2]])
        let check = Self.look(events, findings: findings)
        #expect(check.extras == 1 && check.unused == 1)
        let said = Self.words(check)
        #expect(said.contains("1 other event is in twice. Tidy can delete the spare copies"))
        #expect(said.contains("1 calendar has had nothing in it for a year. Tidy can remove it."))
    }

    @Test func nothingWrongSaysWhatWasLookedAt() {
        let events = [Self.event("Vet", 4, 9, in: [Self.family], person: "Sam"), Self.event("Rota", 4, 12, in: [Self.work], person: "Ella")]
        #expect(Self.words(Self.look(events)) == "Nothing overlaps and nothing is in twice. I looked at 2 events in 2 calendars, from today to Monday 31 May.")
        let clashes = CalendarCheckQuestion(onlyClashes: true)
        #expect(Self.words(Self.look(events, clashes), clashes) == "Nothing overlaps. I looked at 2 events in 2 calendars, from today to Monday 31 May.")
    }

    /// With no calendar given to anyone it can't tell a clash, and never says there are none.
    @Test func withNobodySetItSaysWhy() {
        let events = [Self.event("Vet", 4, 9, in: [Self.family]), Self.event("Rota", 4, 9, in: [Self.work])]
        let check = Self.look(events)
        #expect(check.nobodySet && check.overlaps.isEmpty)
        #expect(!Self.words(check).contains("Nothing overlaps"))
        #expect(Self.words(check).contains("none has a person yet"))
        let clashes = CalendarCheckQuestion(onlyClashes: true)
        #expect(Self.words(Self.look(events, clashes), clashes) == "I can only tell a clash once I know whose each calendar is, and none has a person yet.")
    }

    // MARK: Hiding one

    @Test func hidingOneIsYourOwnChoiceAndCanBeShownAgain() {
        var hidden = HiddenCalendars(hidden: ["d": "b"], shownAgain: ["b"], toTell: ["b"])
        let hid = hidden.hide("b", keeping: "a")
        #expect(hid && hidden.hidden == ["b": "a", "d": "a"] && hidden.shownAgain.isEmpty && hidden.toTell.isEmpty)
        // Never itself, nor in place of one that is hidden.
        let itself = hidden.hide("a", keeping: "a"), behind = hidden.hide("a", keeping: "b")
        #expect(!itself && !behind)
        // Its copies go, and what only it holds still shows.
        let both = [FamilyEvent(id: "1", title: "Bins", start: Self.at(2, 8), end: Self.at(2, 9), calendarID: "a"),
                    FamilyEvent(id: "2", title: "Bins", start: Self.at(2, 8), end: Self.at(2, 9), calendarID: "b"),
                    FamilyEvent(id: "3", title: "Choir", start: Self.at(3, 8), end: Self.at(3, 9), calendarID: "b")]
        let shown = SameEvent.merge(both, hidden: hidden.hidden, calendar: Self.calendar)
        #expect(shown.map(\.title) == ["Bins", "Choir"] && shown.allSatisfy { !$0.hasCopies })
        hidden.showAgain("b")
        #expect(hidden.hidden["b"] == nil)
    }

    /// It is asked before any brain, and its words are Inglenook's own.
    @Test func theAppAsksItBeforeABrain() throws {
        let model = try OutsideClearingSourceTests.source("Shared/Model/AppModel.swift")
        let say = try #require(OutsideClearingSourceTests.body(of: "    func say(_ question: String", in: model))
        let check = try #require(say.range(of: "await answerCalendarCheck(asked"))
        let brain = try #require(say.range(of: "try await ask(asked"))
        #expect(check.lowerBound < brain.lowerBound)
    }
}
