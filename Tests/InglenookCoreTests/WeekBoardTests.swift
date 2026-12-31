import Foundation
import Testing
@testable import InglenookCore

/// The Board's week, and what Today's line says of packing, dinner and bills. All invented.
@Suite("The week on the Board")
struct WeekBoardTests {
    static let calendar: Calendar = {
        var calendar = DueTests.utc
        calendar.firstWeekday = 2
        return calendar
    }()
    /// Wednesday 6 January 2027, 09:00.
    static let now = at(6, 9)

    static func at(_ day: Int, _ hour: Int) -> Date {
        calendar.date(from: DateComponents(year: 2027, month: 1, day: day, hour: hour))!
    }

    static func event(_ title: String, day: Int, hour: Int = 10, person: String? = nil, hours: Int = 1) -> FamilyEvent {
        FamilyEvent(id: title, title: title, start: at(day, hour), end: at(day, hour + hours), isAllDay: false, calendarID: person ?? "c",
                    calendarTitle: "Home", person: person)
    }

    static let events = [event("Assembly", day: 4), event("Swimming", day: 7, hour: 17, person: "Percy"), event("Vet", day: 7, hour: 9, person: "Alex"),
                         event("Call", day: 7, hour: 9, person: "Alex"), event("Film", day: 9)]

    static func board(_ events: [FamilyEvent] = events, offset: Int = 0, due: [DueItem] = []) -> WeekBoard {
        var plan = MealPlan()
        plan.set([Dish(title: "Cottage pie", eaters: [])], on: "2027-01-07", at: .dinner)
        plan.set([Dish(title: "Packed lunch", eaters: [])], on: "2027-01-08", at: .lunch)
        return WeekBoard.build(days: WeekBoard.week(of: now, offset: offset, calendar: calendar), now: now, events: events,
                               clashes: ClashDetector.clashes(in: events), meals: plan, due: due,
                               facts: [MemoryItem(text: "Swimming needs kit and a towel", origin: .user)], calendar: calendar)
    }

    /// Under the columns: the day tapped, then today, then the first with something on.
    @Test func oneDayIsShownInFull() {
        let week = Self.board()
        #expect(week.day(chosen: Self.at(9, 0))?.date == Self.at(9, 0))
        #expect(week.day(chosen: nil)?.isToday == true)
        // One tapped in another week isn't in this one.
        #expect(week.day(chosen: Self.at(20, 0))?.isToday == true)
        let next = Self.board([Self.event("Vet", day: 13)], offset: 1)
        #expect(next.day(chosen: nil)?.date == Self.at(13, 0))
        let empty = Self.board([], offset: 2)
        #expect(empty.day(chosen: nil)?.date == Self.at(18, 0))
    }

    /// A 13-inch iPad has them. An iPad mini, and an 11-inch one held upright, have the list an iPhone has.
    @Test func columnsNeedRoomForAWholeWord() {
        #expect(WeekBoard.hasColumns(width: 992, least: 124, gap: 8))
        #expect(WeekBoard.hasColumns(width: 916, least: 124, gap: 8))
        for width in [398.0, 712, 802, 915] { #expect(!WeekBoard.hasColumns(width: width, least: 124, gap: 8)) }
        // Larger text needs more room for the same word.
        #expect(!WeekBoard.hasColumns(width: 992, least: 160, gap: 8))
    }

    @Test func aWeekIsMondayToSundayWithEachDaysThings() throws {
        let week = Self.board(due: [BillsTests.item("Council tax", .bill, Self.at(8, 0), price: Price(pence: 18_250, period: .monthly))])
        #expect(week.days.map(\.date) == (4...10).map { Self.at($0, 0) })
        #expect(week.days.map(\.isToday) == [false, false, true, false, false, false, false])
        let thursday = week.days[3]
        #expect(thursday.events.map(\.id).sorted() == ["Call", "Swimming", "Vet"])
        #expect(thursday.dinner == "Cottage pie")
        #expect(thursday.needs.map(\.items) == [["kit", "a towel"]])
        #expect(week.days[4].dinner == nil)
        #expect(week.days[4].due == ["Council tax"])
        #expect(week.days[1].isEmpty)
    }

    @Test func theSummaryCountsWhatIsStillToCome() {
        // Monday's assembly has gone.
        #expect(Self.board().summary == ["4 events still to come, 1 clash.", "Thursday is the busiest, with 3."])
        // Something all day is in the number, as it is on the day itself.
        let inset = FamilyEvent(id: "inset", title: "Inset day", start: Self.at(7, 0), end: Self.at(8, 0), isAllDay: true, calendarID: "c")
        #expect(Self.board(Self.events + [inset]).summary.last == "Thursday is the busiest, with 4.")
        let tax = BillsTests.item("Council tax", .bill, Self.at(8, 0), price: Price(pence: 18_250, period: .monthly))
        let mot = BillsTests.item("MOT", .mot, Self.at(9, 0))
        #expect(Self.board([], due: [tax]).summary == ["Nothing else on this week.", "Council tax: Friday."])
        #expect(Self.board([], due: [mot, tax]).summary.last == "2 bills and renewals, the first Council tax on Friday.")
        #expect(!Self.board([], due: [tax]).summary.joined().contains("£"))
        // Another week counts all of it, and one that has gone says nothing.
        #expect(Self.board([Self.event("Walk", day: 12)], offset: 1).summary == ["1 event."])
        #expect(Self.board([], offset: 1).summary == ["Nothing on."])
        #expect(Self.board([Self.event("Old", day: 1)], offset: -1).summary.isEmpty)
    }

    /// The number beside the busiest day is the one the strip of days has, all-day events with it.
    @Test func theBusiestDayCountsAllThatIsOnIt() {
        let timed = ["Swimming", "Vet", "Call"].map { Self.event($0, day: 7) }
        let start = Self.at(7, 0), end = Self.at(8, 0)
        let holiday = FamilyEvent(id: "Holiday", title: "Holiday", start: start, end: end, isAllDay: true, calendarID: "c", calendarTitle: "Family")
        #expect(Self.board(timed + [holiday]).summary.last == "Thursday is the busiest, with 4.")
        #expect(WeekStrip.events(timed + [holiday], on: start, calendar: Self.calendar).count == 4)
    }

    @Test func todaysLineSaysWhatToPackDinnerAndWhatIsDue() {
        func parts(day: Int, needs: [EventNeed], dinner: String?, bills: [DueLine]) -> [TodaySummary.Part] {
            TodaySummary.parts(day: Self.at(day, 0), now: Self.now, events: [], clashes: [], reminders: [], needs: needs, dinner: dinner,
                               bills: bills, calendar: Self.calendar, time: { _ in "" })
        }
        let swim = EventNeed(id: "swim", title: "Swimming", time: "17:00", items: ["kit", "a towel"])
        let forest = EventNeed(id: "forest", title: "Forest school", time: nil, items: ["wellies"])
        let bills = DueRules.comingUp([BillsTests.item("Council tax", .bill, Self.at(8, 0))], now: Self.now, calendar: Self.calendar)
        let today = parts(day: 6, needs: [swim], dinner: "Cottage pie", bills: bills)
        #expect(today.map(\.text) == ["Pack kit and a towel for Swimming", "Cottage pie for dinner", "Council tax is due in 2 days"])
        #expect(today.map(\.target) == [.event(id: "swim"), .meals, .bills])
        // Bills are about now, so another day doesn't repeat them.
        #expect(parts(day: 7, needs: [swim, forest], dinner: nil, bills: bills).map(\.text) == ["2 events need packing for"])
        #expect(parts(day: 5, needs: [swim], dinner: "Cottage pie", bills: bills).isEmpty)
    }
}
