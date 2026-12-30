import Foundation

/// A chore shared out by the week: "Sam this week, Robin next". Off for every chore until someone chooses it on the
/// chore's own form. It only decides whose name the chore is under this week. Nothing counts turns, and nothing says
/// whose turn was missed.
public struct ChoreTurns: Codable, Sendable, Hashable {
    public static let fewest = 2

    /// In the order they take it.
    public private(set) var people: [String]
    /// A day in a week that is the first person's.
    private var from: String
    /// The day its chore was first missing from Reminders.
    var missing: String?

    /// - Parameter now: this week is the first person's.
    public init(people: [String], now: Date, calendar: Calendar) {
        self.people = people
        from = MealDay.stamp(now, calendar: calendar)
    }

    enum CodingKeys: String, CodingKey { case people, from, missing }

    mutating func rename(_ old: String, to new: String) {
        people = people.map { ProfileText.isSame($0, old) ? new : $0 }
    }

    /// It takes two to take turns.
    public var isShared: Bool { people.count >= Self.fewest }

    /// Whose week a day is in. Weeks start on the calendar's first day.
    public func who(on date: Date, calendar: Calendar) -> String? {
        guard !people.isEmpty else { return nil }
        guard let anchor = MealDay.date(from, calendar: calendar), let first = WeekCycle.weekStart(of: anchor, calendar: calendar),
              let week = WeekCycle.weekStart(of: date, calendar: calendar),
              let days = calendar.dateComponents([.day], from: first, to: week).day else { return people[0] }
        // Whole weeks, but for a day an hour short.
        let weeks = Int((Double(days) / 7).rounded())
        return people[((weeks % people.count) + people.count) % people.count]
    }

    /// The same people, with this week this person's.
    public func starting(with person: String, now: Date, calendar: Calendar) -> ChoreTurns {
        guard let place = people.firstIndex(of: person),
              let then = calendar.date(byAdding: .day, value: -7 * place, to: now) else { return self }
        var copy = self
        copy.from = MealDay.stamp(then, calendar: calendar)
        return copy
    }

    /// Different people. Whoever has this week keeps it, if they are still one of them.
    public func with(_ people: [String], now: Date, calendar: Calendar) -> ChoreTurns {
        let current = who(on: now, calendar: calendar)
        var copy = ChoreTurns(people: people, now: now, calendar: calendar)
        copy.missing = missing
        return current.map { copy.starting(with: $0, now: now, calendar: calendar) } ?? copy
    }

    /// "Sam this week, Robin next", or "Sam this week, then Robin, then Ella".
    public func words(now: Date, calendar: Calendar) -> String {
        guard isShared, let current = who(on: now, calendar: calendar), let place = people.firstIndex(of: current) else { return "Not shared" }
        let rest = (1..<people.count).map { people[(place + $0) % people.count] }
        return "\(current) this week, " + (rest.count == 1 ? "\(rest[0]) next" : rest.map { "then \($0)" }.joined(separator: ", "))
    }
}
