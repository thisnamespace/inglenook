import Foundation
import Testing
@testable import InglenookCore

/// This week starts at today, with the days gone at the end and next week's start when little is
/// left. January 2027, Monday the 4th to Sunday the 10th. All invented.
@Suite("The week starts with today")
struct WeekFromTodayTests {
    static let calendar = WeekBoardTests.calendar
    static func at(_ day: Int, _ hour: Int = 0) -> Date { WeekBoardTests.at(day, hour) }
    static func days(_ range: ClosedRange<Int>) -> [Date] { range.map { at($0) } }

    @Test func onMondayTheWholeWeekIsAhead() {
        let week = WeekFromToday.of(Self.at(4, 8), offset: 0, calendar: Self.calendar)
        #expect(week.ahead == Self.days(4...10))
        #expect(week.earlier.isEmpty)
        #expect(week.nextWeek.isEmpty)
    }

    @Test func onWednesdayTheDaysGoneAreEarlier() {
        let week = WeekFromToday.of(Self.at(6, 9), offset: 0, calendar: Self.calendar)
        #expect(week.ahead == Self.days(6...10))
        #expect(week.earlier == Self.days(4...5))
        #expect(week.nextWeek.isEmpty)
    }

    @Test func onSaturdayNextWeekStartsBelow() {
        let week = WeekFromToday.of(Self.at(9, 18), offset: 0, calendar: Self.calendar)
        #expect(week.ahead == Self.days(9...10))
        #expect(week.earlier == Self.days(4...8))
        #expect(week.nextWeek == Self.days(11...13))
        #expect(week.allDays == Self.days(4...13))
    }

    @Test func onSundayOneDayIsLeft() {
        let week = WeekFromToday.of(Self.at(10, 23), offset: 0, calendar: Self.calendar)
        #expect(week.ahead == [Self.at(10)])
        #expect(week.earlier == Self.days(4...9))
        #expect(week.nextWeek == Self.days(11...13))
    }

    @Test func aWeekThatStartsOnSunday() {
        var calendar = Self.calendar
        calendar.firstWeekday = 1
        // Saturday is that week's last day.
        let saturday = WeekFromToday.of(Self.at(9, 12), offset: 0, calendar: calendar)
        #expect(saturday.ahead == [Self.at(9)])
        #expect(saturday.earlier == Self.days(3...8))
        #expect(saturday.nextWeek == Self.days(10...12))
        // Sunday starts a new one.
        let sunday = WeekFromToday.of(Self.at(10, 12), offset: 0, calendar: calendar)
        #expect(sunday.ahead == Self.days(10...16))
        #expect(sunday.earlier.isEmpty)
        #expect(sunday.nextWeek.isEmpty)
    }

    @Test func nextWeekIsWhole() {
        let week = WeekFromToday.of(Self.at(9, 18), offset: 1, calendar: Self.calendar)
        #expect(week.ahead == Self.days(11...17))
        #expect(week.earlier.isEmpty)
        #expect(week.nextWeek.isEmpty)
    }

    @Test func lastWeekIsWhole() {
        let week = WeekFromToday.of(Self.at(9, 18), offset: -1, calendar: Self.calendar)
        // Monday 28 December 2026 to Sunday 3 January 2027.
        let monday = Self.calendar.date(from: DateComponents(year: 2026, month: 12, day: 28))!
        #expect(week.ahead == (0..<7).map { Self.calendar.date(byAdding: .day, value: $0, to: monday)! })
        #expect(week.earlier.isEmpty)
        #expect(week.nextWeek.isEmpty)
    }

    @Test func emptyDaysSideBySideShareACard() {
        let board = WeekBoardTests.board()
        // Monday's assembly, Tuesday and Wednesday empty, Thursday busy, Friday's packed lunch
        // (not dinner, so empty on the Board), Saturday's film, Sunday empty.
        let cards = WeekBoard.cards(board.days)
        #expect(cards.map { $0.map(\.date) } == [
            [Self.at(4)], [Self.at(5), Self.at(6)], [Self.at(7)], [Self.at(8)], [Self.at(9)], [Self.at(10)]
        ])
        #expect(WeekBoard.cards([]).isEmpty)
    }
}
