import Foundation

/// The order a week is shown in, on the Board's week and in Meals (design pass, 26 Dec 2026). This
/// week starts at today: the days already gone wait in one closed row at the end, "Earlier this
/// week", and with fewer than three days left the start of next week follows under its own heading,
/// so a Saturday doesn't open on five days that are over. Any other week is whole, as it was.
/// Plain code, no brain (rule 12), and nothing is kept (rule 6).
public struct WeekFromToday: Sendable, Equatable {
    /// Today and the days after it this week; the whole week for any other week. Each the start of its day.
    public let ahead: [Date]
    /// This week's days already gone, in order. Empty for any other week.
    public let earlier: [Date]
    /// The start of next week, shown under "Next week" when fewer than `fewestAhead` days are left.
    public let nextWeek: [Date]

    /// Fewer days than this left in the week and next week's start is shown below.
    public static let fewestAhead = 3

    public init(ahead: [Date], earlier: [Date], nextWeek: [Date]) {
        self.ahead = ahead
        self.earlier = earlier
        self.nextWeek = nextWeek
    }

    /// The week `offset` weeks from the one holding `now`, from the calendar's first weekday.
    public static func of(_ now: Date, offset: Int, calendar: Calendar) -> WeekFromToday {
        let days = WeekBoard.week(of: now, offset: offset, calendar: calendar)
        guard offset == 0 else { return WeekFromToday(ahead: days, earlier: [], nextWeek: []) }
        let today = calendar.startOfDay(for: now)
        let ahead = days.filter { $0 >= today }
        let next = ahead.count < fewestAhead
            ? Array(WeekBoard.week(of: now, offset: 1, calendar: calendar).prefix(fewestAhead))
            : []
        return WeekFromToday(ahead: ahead, earlier: days.filter { $0 < today }, nextWeek: next)
    }

    /// Every day shown, earlier ones included: the span to read the calendar for.
    public var allDays: [Date] { (earlier + ahead + nextWeek).sorted() }
}

extension WeekBoard {
    /// The days of a week as cards: a day with something on is a card of its own, and empty days
    /// side by side share one, a line each ("Tuesday  Nothing on"), rather than a card apiece.
    public static func cards(_ days: [Day]) -> [[Day]] {
        var cards: [[Day]] = []
        for day in days {
            if day.isEmpty, let last = cards.last, last.allSatisfy(\.isEmpty) {
                cards[cards.count - 1].append(day)
            } else {
                cards.append([day])
            }
        }
        return cards
    }
}
