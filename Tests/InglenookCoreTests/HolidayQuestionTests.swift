import Foundation
@testable import InglenookCore
import Testing

/// "When is the next bank holiday?" and "What can you do?", by plain code. The dates are those of a made-up calendar.
@Suite("Bank holidays, and what it can do") struct HolidayQuestionTests {
    static let calendar = SpokenYesTests.calendar
    /// Thursday 31 December 2026, 10:00.
    static let now = SaidDetailsTests.now

    static func day(_ year: Int, _ month: Int, _ day: Int) -> Date { calendar.date(from: DateComponents(year: year, month: month, day: day))! }

    static func holiday(_ title: String, _ start: Date, allDay: Bool = true, in calendarID: String = "uk") -> FamilyEvent {
        FamilyEvent(id: calendarID + title, title: title, start: start, end: start.addingTimeInterval(24 * 3600), isAllDay: allDay, calendarID: calendarID)
    }

    static let events = [
        holiday("New Year's Eve", day(2026, 12, 31)), holiday("New Year\u{2019}s Day", day(2027, 1, 1)), holiday("New Year's Day", day(2027, 1, 1), in: "other"),
        holiday("2 January Bank Holiday (Scotland)", day(2027, 1, 4)), holiday("Valentine's Day", day(2027, 2, 14)), holiday("Good Friday", day(2027, 3, 26)),
        holiday("Christmas Day at Gran's", day(2027, 1, 3)), holiday("Bank holiday lunch", day(2027, 1, 2), allDay: false)
    ]

    static func answer(_ said: String, _ events: [FamilyEvent] = events) -> String? {
        guard let question = HolidayQuestion.read(said, now: now, calendar: calendar) else { return nil }
        return HolidayAnswer.answer(question, holidays: HolidayAnswer.holidays(in: events, calendar: calendar), now: now, calendar: calendar)?.words
    }

    @Test(arguments: ["When is the next bank holiday?", "when's the next bank holiday", "Next bank holiday?", "What is the next public holiday?", "When\u{2019}s the next bank holiday, please?"])
    func theNextOneIsSaidWithItsDay(said: String) {
        #expect(Self.answer(said) == "The next bank holiday is tomorrow, Friday 1 January: New Year's Day.", "\(said)")
    }

    @Test func aDayOrAWhileIsLookedAt() {
        #expect(Self.answer("Is tomorrow a bank holiday?") == "Yes, tomorrow is a bank holiday: New Year's Day.")
        #expect(Self.answer("Is Saturday a bank holiday?")?.hasPrefix("Saturday isn't a bank holiday in your calendars. The next is tomorrow") == true)
        #expect(Self.answer("Is there a bank holiday on Monday?") == "Yes, Monday is a bank holiday: 2 January Bank Holiday (Scotland).")
        #expect(Self.answer("Any bank holidays in March?") == "One: Good Friday, on Friday 26 March 2027.")
        #expect(Self.answer("Are there any bank holidays in February?")?.hasPrefix("No bank holidays then in your calendars.") == true)
    }

    @Test func onOneItSaysTheNextAsWell() {
        let question = HolidayAnswer.answer(.next, holidays: HolidayAnswer.holidays(in: Self.events, calendar: Self.calendar), now: Self.day(2027, 1, 1).addingTimeInterval(3600),
                                            calendar: Self.calendar)
        #expect(question?.words == "Today is a bank holiday: New Year's Day. The next is on Monday 4 January: 2 January Bank Holiday (Scotland).")
        #expect(question?.events.count == 2)
    }

    /// Each day once, only whole days, and not the days a holiday calendar lists that nobody has off.
    @Test func onlyBankHolidaysCount() {
        #expect(HolidayAnswer.holidays(in: Self.events, calendar: Self.calendar).map(\.start) == [Self.day(2027, 1, 1), Self.day(2027, 1, 4), Self.day(2027, 3, 26)])
    }

    /// With no holidays in any calendar it doesn't say that there are none, and a question about more goes to the brain.
    @Test func whatItCannotAnswerIsLeft() {
        #expect(Self.answer("When is the next bank holiday?", [Self.holiday("Valentine's Day", Self.day(2027, 2, 14))]) == nil)
        for said in ["What shall we do on the bank holiday?", "Add the bank holiday", "Is the pool open on the bank holiday?", "Are the shops shut on Monday's bank holiday?",
                     "When is swimming?", "Was yesterday a bank holiday?"] {
            #expect(HolidayQuestion.read(said, now: Self.now, calendar: Self.calendar) == nil, "\(said)")
        }
    }

    // MARK: What can you do?

    @Test func whatItCanDoIsAsked() {
        for said in ["What can you do?", "what can you do for me", "What else can you do?", "Hey Inglenook, what can you do?", "How can you help me?", "What can I ask you?", "Help"] {
            #expect(WhatICanDo.isAsked(said), "\(said)")
        }
        for said in ["What can you do about the clash on Friday?", "What can we do on Saturday?", "What do you do with my data?", "Help me with the boiler", "What can you help with"] {
            #expect(!WhatICanDo.isAsked(said), "\(said)")
        }
    }

    @Test func itSaysOnlyWhatIsSwitchedOn() {
        let none = WhatICanDo.words(policy: AccessPolicy())
        #expect(none.contains("shopping list") && none.contains("Calendars and Reminders are off") && !none.contains("tell you what's on") && !none.contains("dentist"))
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .calendar)
        policy.set(Grant(access: .read), for: .reminders)
        let some = WhatICanDo.words(policy: policy)
        #expect(some.hasPrefix("I can tell you what's on, say what's left to do, add events,") && some.contains("What's on tomorrow?") && !some.contains("off"))
        #expect(!some.contains("search the web") && !some.contains("weather"))
    }
}
