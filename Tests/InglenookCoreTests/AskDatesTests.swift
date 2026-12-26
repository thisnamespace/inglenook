import Foundation
import Testing
@testable import InglenookCore

/// The days a question names are read, past or future, and the brain is told today and the days
/// it was shown.
@Suite("Ask dates")
struct AskDatesTests {
    let london: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Saturday 26 December 2026, mid-morning.
    var now: Date { london.date(from: DateComponents(year: 2026, month: 12, day: 26, hour: 10))! }

    func day(_ year: Int, _ month: Int, _ day: Int) -> Date {
        london.date(from: DateComponents(year: year, month: month, day: day))!
    }

    func firstDays(_ question: String) -> [Date] {
        AskDates.ranges(in: question, now: now, calendar: london).map(\.start)
    }

    func lengths(_ question: String) -> [Int] {
        AskDates.ranges(in: question, now: now, calendar: london).map {
            london.dateComponents([.day], from: $0.start, to: $0.end).day ?? 0
        }
    }

    @Test func readsWeekdays() {
        #expect(firstDays("What did we do last Tuesday?") == [day(2026, 12, 22)])
        #expect(firstDays("Is anything on Tuesday?") == [day(2026, 12, 29)])
        #expect(firstDays("Anything next Saturday?") == [day(2027, 1, 2)])
        #expect(firstDays("What's on Saturday?") == [day(2026, 12, 26)])
        #expect(lengths("last Tuesday") == [1])
    }

    @Test func readsTheDayOfTheMonth() {
        // The nearest 14th: 12 days back rather than 19 ahead.
        #expect(firstDays("What was on the 14th?") == [day(2026, 12, 14)])
        #expect(firstDays("And on the 2nd?") == [day(2027, 1, 2)])
        #expect(firstDays("Book it for 14 January") == [day(2027, 1, 14)])
        #expect(firstDays("the 3rd of March 2027") == [day(2027, 3, 3)])
        #expect(firstDays("January 5th") == [day(2027, 1, 5)])
        #expect(firstDays("on 2027-02-10") == [day(2027, 2, 10)])
        #expect(firstDays("on 10/2") == [day(2027, 2, 10)])
    }

    @Test func readsWeeksMonthsAndWeekends() {
        #expect(firstDays("What's on next month?") == [day(2027, 1, 1)])
        #expect(lengths("What's on next month?") == [31])
        #expect(firstDays("How was last month?") == [day(2026, 11, 1)])
        #expect(firstDays("next week") == [day(2026, 12, 28)])
        #expect(lengths("next week") == [7])
        #expect(firstDays("last weekend") == [day(2026, 12, 19)])
        #expect(firstDays("next weekend") == [day(2027, 1, 2)])
        // A month on its own is the nearest: November asked in December is the one just gone.
        #expect(firstDays("What happened in November?") == [day(2026, 11, 1)])
        #expect(firstDays("Anything in February?") == [day(2027, 2, 1)])
        #expect(firstDays("yesterday and the day after tomorrow") == [day(2026, 12, 25), day(2026, 12, 28)])
    }

    @Test func leavesOrdinaryWordsAlone() {
        #expect(firstDays("May I add swimming?").isEmpty)
        #expect(firstDays("Let's march on").isEmpty)
        #expect(firstDays("Who drives?").isEmpty)
        #expect(firstDays("in May") == [day(2027, 5, 1)])
    }

    @Test func readsNoMoreThanItShould() {
        #expect(AskDates.ranges(in: "Monday, Tuesday, Wednesday and Thursday", now: now, calendar: london).count == AskDates.maxRanges)
        #expect(firstDays("Tuesday or Tuesday?").count == 1)
    }

    @Test func tellsTheBrainTodayAndTheDaysItSees() throws {
        let week = DateInterval(start: day(2026, 12, 26), end: day(2027, 1, 2))
        let named = DateInterval(start: day(2026, 12, 14), end: day(2026, 12, 15))
        let zone = try #require(TimeZone(identifier: "Europe/London"))
        let system = PromptBuilder.system(policy: AccessPolicy(), people: [], now: now, timeZone: zone, seen: [week, named])
        #expect(system.contains("Today is Saturday 26 December 2026."))
        #expect(system.contains("The calendar events in the context are for Mon 14 Dec and Sat 26 Dec to Fri 1 Jan 2027."))
        let none = PromptBuilder.system(policy: AccessPolicy(), people: [], now: now, timeZone: zone)
        #expect(none.contains("Today is Saturday 26 December 2026."))
        #expect(!none.contains("The calendar events in the context"))
    }

    @Test func mergesRangesThatMeet() {
        let a = DateInterval(start: day(2026, 12, 26), end: day(2026, 12, 28))
        let b = DateInterval(start: day(2026, 12, 28), end: day(2026, 12, 30))
        #expect(AskDates.merged([b, a]) == [DateInterval(start: day(2026, 12, 26), end: day(2026, 12, 30))])
    }
}
