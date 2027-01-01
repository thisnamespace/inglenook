import Foundation

/// Calendar's week (Michael, 26 Dec 2026): everyone's events by day, Monday to Sunday (31 Dec 2026), with the
/// evening's meal, what is due and what to pack. Worked out each time from what was read live;
/// nothing is kept (rule 6). Plain code, no brain (rule 12).
public struct WeekBoard: Sendable, Equatable {
    public struct Day: Sendable, Equatable, Identifiable {
        /// The start of the day.
        public let date: Date
        public let events: [FamilyEvent]
        /// What is planned for dinner: "Cottage pie", or "Cottage pie and Fish fingers".
        public let dinner: String?
        /// Bills and renewals due that day. Titles only: the Board is on show to the room.
        public let due: [String]
        public let needs: [EventNeed]
        public let isToday: Bool
        public var id: Date { date }

        public var isEmpty: Bool { events.isEmpty && dinner == nil && due.isEmpty && needs.isEmpty }
    }

    public let days: [Day]
    /// The week in a few short sentences, for the top.
    public let summary: [String]

    /// - Parameter days: the week's days, each its start (`WeekBoard.mondayWeek`).
    public static func build(days: [Date], now: Date, events: [FamilyEvent], clashes: [Clash], meals: MealPlan = MealPlan(),
                             due: [DueItem] = [], facts: [MemoryItem] = [], people: [String] = [], calendar: Calendar) -> WeekBoard {
        let bills = Bills.only(due)
        let built = days.map { day -> Day in
            let dishes = meals.meal(on: MealDay.stamp(day, calendar: calendar), at: .dinner)?.dishes.map(\.title) ?? []
            return Day(date: day, events: WeekStrip.events(events, on: day, calendar: calendar),
                       dinner: dishes.isEmpty ? nil : Recipients.list(dishes),
                       due: bills.filter { $0.due.map { calendar.isDate($0, inSameDayAs: day) } ?? false }.map(\.title),
                       needs: EventNeeds.needs(on: day, events: events, facts: facts, people: people, calendar: calendar),
                       isToday: calendar.isDate(day, inSameDayAs: now))
        }
        return WeekBoard(days: built, summary: sentences(built, now: now, clashes: clashes, calendar: calendar))
    }

    /// The day shown in full under the seven columns: the one tapped, else today, else the first with something on.
    public func day(chosen: Date?) -> Day? {
        if let chosen, let day = days.first(where: { $0.date == chosen }) { return day }
        return days.first(where: \.isToday) ?? days.first(where: { !$0.isEmpty }) ?? days.first
    }

    /// Whether seven equal columns fit in a width, each at least `least` wide so that a whole word goes on a line.
    /// Where they don't, the week is a day under a day.
    public static func hasColumns(width: Double, least: Double, gap: Double) -> Bool {
        width >= 7 * least + 6 * gap
    }

    /// From the start of the Monday to the start of the Monday after, around a date, in the calendar's
    /// time zone. A Sunday ends the week that began six days before. The calendar's first weekday makes
    /// no difference.
    public static func mondayToSunday(of date: Date, calendar: Calendar) -> DateInterval {
        let day = calendar.startOfDay(for: date)
        // The weekday is 1 for Sunday and 2 for Monday.
        let sinceMonday = (calendar.component(.weekday, from: day) + 5) % 7
        // Whole days by the calendar, then the start of each, so a week the clocks change in still
        // begins and ends at the start of a day.
        let monday = calendar.startOfDay(for: calendar.date(byAdding: .day, value: -sinceMonday, to: day) ?? day)
        let after = calendar.startOfDay(for: calendar.date(byAdding: .day, value: 7, to: monday) ?? monday)
        return DateInterval(start: monday, end: after)
    }

    /// The start of each day from that Monday to that Sunday: the days Calendar's Week shows.
    public static func mondayWeek(of date: Date, calendar: Calendar) -> [Date] {
        let monday = mondayToSunday(of: date, calendar: calendar).start
        return (0..<7).compactMap { day in
            calendar.date(byAdding: .day, value: day, to: monday).map { calendar.startOfDay(for: $0) }
        }
    }

    /// "8 events still to come, 1 clash. Thursday is the busiest, with 4. Council tax is due on Tuesday."
    /// This week counts from today on: what has gone needs nothing from anyone.
    static func sentences(_ days: [Day], now: Date, clashes: [Clash], calendar: Calendar) -> [String] {
        let today = calendar.startOfDay(for: now)
        let ahead = days.filter { $0.date >= today }
        guard !ahead.isEmpty else { return [] }
        let midWeek = ahead.count < days.count
        var sentences: [String] = []

        // An event over several days is one event.
        let ids = Set(ahead.flatMap(\.events).map(\.id))
        if ids.isEmpty {
            sentences.append(midWeek ? "Nothing else on this week." : "Nothing on.")
        } else {
            var line = ids.count == 1 ? "1 event" : "\(ids.count) events"
            if midWeek { line += " still to come" }
            let clashing = clashes.filter { ids.contains($0.first.id) && ids.contains($0.second.id) }.count
            if clashing > 0 { line += clashing == 1 ? ", 1 clash" : ", \(clashing) clashes" }
            sentences.append(line + ".")
        }

        // Only a day that stands out: two level days say nothing. What takes all day doesn't make it busy, and is counted in the
        // number, which is then the one the day itself shows.
        let counts = ahead.map { (day: $0, count: $0.events.filter { !$0.isAllDay }.count) }.sorted { $0.count > $1.count }
        if counts.count > 1, counts[0].count >= 3, counts[0].count > counts[1].count {
            sentences.append("\(weekday(counts[0].day.date, calendar)) is the busiest, with \(counts[0].day.events.count).")
        }

        let due = ahead.flatMap { day in day.due.map { (title: $0, day: day.date) } }
        if due.count == 1 {
            sentences.append("\(due[0].title): \(weekday(due[0].day, calendar)).")
        } else if due.count > 1 {
            sentences.append("\(due.count) bills and renewals, the first \(due[0].title) on \(weekday(due[0].day, calendar)).")
        }
        return sentences
    }

    private static func weekday(_ date: Date, _ calendar: Calendar) -> String { WeekShapeRules.weekday(date, calendar) }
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

extension Calendar {
    /// The Monday to Sunday that holds a date. Every week in Inglenook is one of these, whatever day iOS is set to start a
    /// week on (Pip's decision, 1 Jan 2027).
    public func mondayWeek(of date: Date) -> DateInterval { WeekBoard.mondayToSunday(of: date, calendar: self) }

    /// The person's own calendar with its weeks starting on Monday, for iOS's date pickers.
    public static var mondayFirst: Calendar {
        var calendar = Calendar.autoupdatingCurrent
        calendar.firstWeekday = 2
        return calendar
    }
}
