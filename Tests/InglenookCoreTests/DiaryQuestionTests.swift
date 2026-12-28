import Foundation
import Testing
@testable import InglenookCore

struct DiaryQuestionTests {
    private static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Wednesday 6 January 2027, 09:00.
    private static let now = at(6, 9)
    private static let people = ["Sam": [String](), "Ella": ["Ellie"]]

    private static func at(_ day: Int, _ hour: Int, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour, minute: minute))!
    }

    private static func event(_ title: String, _ start: Date, hours: Double = 1, person: String? = nil, allDay: Bool = false) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: start, end: start.addingTimeInterval(hours * 3600), isAllDay: allDay,
                    calendarID: "c", calendarTitle: "Home", person: person)
    }

    private func read(_ text: String, after: DiaryQuestion? = nil) -> DiaryQuestion? {
        DiaryQuestion.read(text, after: after, people: Self.people, now: Self.now, calendar: Self.calendar)
    }

    @Test func theDaysAndThePersonAreRead() {
        #expect(read("What's on today?")?.days.start == Self.at(6, 0))
        #expect(read("What's on on Saturday?")?.days.start == Self.at(9, 0))
        #expect(read("what’s happening tomorrow")?.days.start == Self.at(7, 0))
        #expect(read("What does Ellie have on Friday?")?.person == "Ella")
        #expect(read("What's on this week for Sam?")?.person == "Sam")
        #expect(read("Anything on tomorrow evening?")?.part == .evening)
        #expect(read("What's left to do today?")?.about == .toDo)
        #expect(read("What's on my to-do list?")?.about == .toDo)
    }

    @Test func aFollowOnKeepsWhatWasAsked() {
        let first = read("What's on for Sam on Saturday?")
        #expect(first != nil)
        let sunday = read("And Sunday?", after: first)
        #expect(sunday?.person == "Sam" && sunday?.days.start == Self.at(10, 0))
        let ella = read("What about Ella?", after: first)
        #expect(ella?.person == "Ella" && ella?.days.start == Self.at(9, 0))
        #expect(read("And Sunday?") == nil)
        #expect(read("And the dog?", after: first) == nil)
    }

    @Test func anythingItDoesNotWhollyUnderstandGoesToTheBrain() {
        for text in ["What's on at the cinema on Saturday?", "What's on the shopping list?", "What's on TV tonight?", "What is love?",
                     "Who's free on Saturday morning?", "What did we do yesterday?", "What's on last week?", "What's on for Sam and Ella on Friday?",
                     "What's on Saturday and what should I cook?", "Add swimming on Tuesday", "What's in the fridge?", "What's on Monday and Friday?",
                     "What's the weather on Saturday?", "Is anything wrong?"] {
            #expect(read(text) == nil, "\(text)")
        }
    }

    @Test func aDayIsAnsweredInOneSentence() throws {
        let question = try #require(read("What's on on Saturday?"))
        let all = [Self.event("Football", Self.at(9, 14), person: "Sam"), Self.event("Vet", Self.at(9, 10), person: "Ella"),
                   Self.event("Fair", Self.at(9, 0), hours: 24, allDay: true), Self.event("Dentist", Self.at(8, 10))]
        let found = DiaryAnswer.events(question, in: all, now: Self.now, calendar: Self.calendar)
        #expect(DiaryAnswer.words(question, events: found, now: Self.now, calendar: Self.calendar)
            == "3 things on Saturday: Fair all day, Vet at 10:00 for Ella and Football at 14:00 for Sam.")
        #expect(DiaryAnswer.words(question, events: [], now: Self.now, calendar: Self.calendar) == "Nothing on Saturday.")
    }

    @Test func aWeekIsAnsweredByDayWithItsClashes() throws {
        let question = try #require(read("What's on this week?"))
        let all = [Self.event("Assembly", Self.at(5, 9)), Self.event("Piano", Self.at(7, 16), person: "Ella"),
                   Self.event("Vet", Self.at(7, 16, 30), person: "Ella"), Self.event("Football", Self.at(9, 14), person: "Sam")]
        let found = DiaryAnswer.events(question, in: all, now: Self.now, calendar: Self.calendar)
        #expect(DiaryAnswer.words(question, events: found, now: Self.now, calendar: Self.calendar) == """
        3 things this week.
        Tomorrow: Piano at 16:00 for Ella and Vet at 16:30 for Ella.
        Saturday: Football at 14:00 for Sam.
        Ella is double booked: Piano and Vet overlap at 16:30.
        """)
    }

    @Test func partsOfTheDayAndWhatIsOverAreLeftOut() throws {
        let all = [Self.event("Run", Self.at(6, 7)), Self.event("Lunch", Self.at(6, 12)), Self.event("Choir", Self.at(6, 19))]
        let today = try #require(read("What's on today?"))
        #expect(DiaryAnswer.events(today, in: all, now: Self.now, calendar: Self.calendar).map(\.title) == ["Lunch", "Choir"])
        let evening = try #require(read("What's on tonight?"))
        #expect(DiaryAnswer.events(evening, in: all, now: Self.now, calendar: Self.calendar).map(\.title) == ["Choir"])
        #expect(DiaryAnswer.words(evening, events: [], hidden: 1, now: Self.now, calendar: Self.calendar) == "One more is only yours, so it's on the screen.")
    }

    @Test func whatIsLeftToDoSaysWhatIsOverdueFirst() throws {
        let question = try #require(read("What's left to do today?"))
        let all = [FamilyReminder(id: "1", title: "Feed the cat", due: Self.at(6, 0), listID: "l"),
                   FamilyReminder(id: "2", title: "Book the dentist", due: Self.at(4, 0), listID: "l"),
                   FamilyReminder(id: "3", title: "Post the card", due: Self.at(8, 0), listID: "l"),
                   FamilyReminder(id: "4", title: "Some day", listID: "l")]
        let found = DiaryAnswer.reminders(question, in: all, calendar: Self.calendar)
        #expect(DiaryAnswer.words(question, reminders: found, now: Self.now, calendar: Self.calendar)
            == "1 overdue: Book the dentist. 1 to do today: Feed the cat.")
        #expect(DiaryAnswer.words(question, reminders: [], now: Self.now, calendar: Self.calendar) == "Nothing to do today.")
    }
}
