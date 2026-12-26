import Foundation

// Rewards for chore stars: a list the parents make, each worth a set number of stars, which a child
// trades theirs for (Michael, 26 Dec 2026). Plain code. Inglenook never suggests a reward or buys
// one, no brain sees any of it, and there is no leaderboard, no streak and no taking stars away.

/// Something stars can be traded for: "Choose the film", 20 stars.
public struct StarReward: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public private(set) var name: String
    public private(set) var stars: Int
    /// Whose it is, or nil for anyone who collects stars.
    public var person: String?

    public init(id: String = UUID().uuidString, name: String, stars: Int, person: String? = nil) {
        self.id = id
        // The same tidying as a goal's name and target, so the two never differ.
        let tidy = StarGoal(person: "", name: name, target: stars)
        self.name = tidy.name
        self.stars = tidy.target
        self.person = person
    }
}

/// Stars traded for a reward. It keeps the reward's name and price as they were, so a change to the
/// list later never rewrites what was traded.
public struct StarTrade: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var person: String
    public var name: String
    public var stars: Int
    /// "yyyy-MM-dd", in the calendar of the device it was traded on.
    public var day: String

    public init(id: String = UUID().uuidString, person: String, name: String, stars: Int, day: String) {
        self.id = id
        self.person = person
        self.name = name
        self.stars = stars
        self.day = day
    }
}

/// One child's list: what to do today, what comes later this week, and nothing else.
public struct ChildChores: Sendable, Equatable {
    /// Due today or before, and to-dos with no date. The late ones first.
    public var today: [FamilyReminder]
    /// Due in the six days after today.
    public var later: [FamilyReminder]

    public static let days = 7

    public static func build(_ reminders: [FamilyReminder], person: String, now: Date, calendar: Calendar) -> ChildChores {
        let start = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: start),
              let end = calendar.date(byAdding: .day, value: days, to: start) else { return ChildChores(today: [], later: []) }
        // By day and time; those with no date come after the dated ones, by title.
        let theirs = reminders.filter { $0.person == person && !$0.isDone }.sorted {
            ($0.due ?? .distantFuture, $0.title) < ($1.due ?? .distantFuture, $1.title)
        }
        return ChildChores(
            today: theirs.filter { ($0.due ?? start) < tomorrow },
            later: theirs.filter { reminder in reminder.due.map { $0 >= tomorrow && $0 < end } ?? false })
    }
}
