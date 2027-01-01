import Foundation

/// A star for ticking a chore. No title: the chore's id, the day and how many (rule 6).
public struct StarAward: Codable, Sendable, Hashable, Identifiable {
    public var id: String
    public var person: String
    /// The reminder's id.
    public var choreID: String
    /// "yyyy-MM-dd", in the calendar of the device that awarded it.
    public var day: String
    public var stars: Int

    public init(id: String = UUID().uuidString, person: String, choreID: String, day: String, stars: Int) {
        self.id = id
        self.person = person
        self.choreID = choreID
        self.day = day
        self.stars = stars
    }
}

/// The reward a child is saving stars for, as it is named and priced in the list (`StarReward`).
public struct StarGoal: Codable, Sendable, Hashable {
    public static let maxNameLength = 40
    public static let maxTarget = 999

    public var person: String
    public private(set) var name: String
    public private(set) var target: Int

    public init(person: String, name: String, target: Int) {
        self.person = person
        let oneLine = name.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        self.name = String(oneLine.prefix(StarGoal.maxNameLength)).trimmingCharacters(in: .whitespaces)
        self.target = min(max(target, 1), StarGoal.maxTarget)
    }
}

/// Chore stars: off until a parent turns them on, then only for the children chosen. Plain code;
/// no brain sees a total, a reward or what was earned (a brain may suggest a new chore's stars, 1 to 5,
/// through `ChoreBuild`), and Inglenook never suggests a reward or buys one.
///
/// A repeating reminder moves to its next date when ticked, so it never stays done. That's why an
/// award is keyed on the chore and the day, and why Undo removes the day's award.
public struct StarBook: Codable, Sendable, Equatable {
    public static let maxAwards = 2_000
    public static let maxStarsPerChore = 5

    public var on: Bool
    /// Who collects stars.
    public var people: [String]
    /// Chore id to stars for ticking it, 1 to 5. A chore not listed is worth 1.
    public private(set) var values: [String: Int]
    /// Newest last. At most `maxAwards`; older ones are folded into `carried`.
    public private(set) var awards: [StarAward]
    public private(set) var goals: [StarGoal]
    /// Stars from awards that dropped off the list, by person, so a total doesn't shrink.
    public private(set) var carried: [String: Int]
    /// Stars spent on rewards, by person.
    public private(set) var spent: [String: Int]
    /// What stars can be traded for. A child's goal is the one they are saving for.
    public private(set) var rewards: [StarReward]
    /// What was traded, newest last. At most `maxTrades`: an older one drops off the list, and the
    /// stars it took stay spent.
    public private(set) var trades: [StarTrade]
    public static let maxRewards = 50
    public static let maxTrades = 500

    public init(on: Bool = false, people: [String] = []) {
        self.on = on
        self.people = people
        values = [:]
        awards = []
        goals = []
        carried = [:]
        spent = [:]
        rewards = []
        trades = []
    }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        on = try c.decodeIfPresent(Bool.self, forKey: .on) ?? false
        people = try c.decodeIfPresent([String].self, forKey: .people) ?? []
        values = try c.decodeIfPresent([String: Int].self, forKey: .values) ?? [:]
        awards = try c.decodeIfPresent([StarAward].self, forKey: .awards) ?? []
        goals = try c.decodeIfPresent([StarGoal].self, forKey: .goals) ?? []
        carried = try c.decodeIfPresent([String: Int].self, forKey: .carried) ?? [:]
        spent = try c.decodeIfPresent([String: Int].self, forKey: .spent) ?? [:]
        trades = try c.decodeIfPresent([StarTrade].self, forKey: .trades) ?? []
        // Goals set before there was a list of rewards join it, so nothing a child was saving for is lost.
        rewards = try c.decodeIfPresent([StarReward].self, forKey: .rewards)
            ?? goals.map { StarReward(name: $0.name, stars: $0.target, person: $0.person) }
    }

    public static let off = StarBook()

    public func collects(_ person: String?) -> Bool {
        guard on, let person else { return false }
        return people.contains(person)
    }

    /// Someone has another name now, so what they earned, are saving for and traded goes with it.
    mutating func rename(_ old: String, to new: String) {
        func now(_ name: String) -> String { ProfileText.isSame(name, old) ? new : name }
        var named: [String] = []
        for person in people.map(now) where !named.contains(person) { named.append(person) }
        people = named
        for index in awards.indices { awards[index].person = now(awards[index].person) }
        for index in goals.indices { goals[index].person = now(goals[index].person) }
        for index in rewards.indices { rewards[index].person = rewards[index].person.map(now) }
        for index in trades.indices { trades[index].person = now(trades[index].person) }
        carried = Dictionary(carried.map { (now($0.key), $0.value) }, uniquingKeysWith: +)
        spent = Dictionary(spent.map { (now($0.key), $0.value) }, uniquingKeysWith: +)
    }

    // MARK: Values

    public func value(of choreID: String) -> Int { values[choreID] ?? 1 }

    public mutating func setValue(_ stars: Int, for choreID: String) {
        let clamped = min(max(stars, 1), StarBook.maxStarsPerChore)
        values[choreID] = clamped == 1 ? nil : clamped
    }

    // MARK: Awards

    /// Awards stars for ticking a chore on `date`, or nil when stars are off, the person doesn't
    /// collect them, or this chore already earned its stars that day.
    @discardableResult
    public mutating func award(for choreID: String, person: String?, on date: Date, calendar: Calendar) -> StarAward? {
        guard collects(person), let person else { return nil }
        let day = StarBook.stamp(date, calendar: calendar)
        guard !awards.contains(where: { $0.choreID == choreID && $0.day == day }) else { return nil }
        let award = StarAward(person: person, choreID: choreID, day: day, stars: value(of: choreID))
        awards.append(award)
        if awards.count > StarBook.maxAwards {
            for old in awards.prefix(awards.count - StarBook.maxAwards) {
                carried[old.person, default: 0] += old.stars
            }
            awards.removeFirst(awards.count - StarBook.maxAwards)
        }
        return award
    }

    /// Takes in a star another adult's phone shared (`SharedStarAward`). A chore that already earned
    /// its stars that day on this phone earns nothing more, so ticked on both phones it is one star.
    @discardableResult
    public mutating func receive(person: String, choreID: String, day: String, stars: Int) -> StarAward? {
        guard !awards.contains(where: { $0.choreID == choreID && $0.day == day }) else { return nil }
        let award = StarAward(person: person, choreID: choreID, day: day, stars: min(max(stars, 1), StarBook.maxStarsPerChore))
        awards.append(award)
        if awards.count > StarBook.maxAwards {
            for old in awards.prefix(awards.count - StarBook.maxAwards) {
                carried[old.person, default: 0] += old.stars
            }
            awards.removeFirst(awards.count - StarBook.maxAwards)
        }
        return award
    }

    /// Takes back the stars a chore earned on `day`.
    public mutating func undoAward(choreID: String, day: String) {
        awards.removeAll { $0.choreID == choreID && $0.day == day }
    }

    public mutating func delete(_ id: StarAward.ID) {
        awards.removeAll { $0.id == id }
    }

    /// Clears one person's stars and what they traded, or everyone's. Rewards, goals and who
    /// collects stay.
    public mutating func reset(_ person: String? = nil) {
        if let person {
            awards.removeAll { $0.person == person }
            carried[person] = nil
            spent[person] = nil
            trades.removeAll { $0.person == person }
        } else {
            awards = []
            carried = [:]
            spent = [:]
            trades = []
        }
    }

    // MARK: Totals

    /// Stars earned and not yet spent.
    public func total(for person: String) -> Int {
        let earned = awards.filter { $0.person == person }.reduce(0) { $0 + $1.stars } + (carried[person] ?? 0)
        return max(0, earned - (spent[person] ?? 0))
    }

    /// Stars earned in the week `now` falls in.
    public func thisWeek(for person: String, now: Date, calendar: Calendar) -> Int {
        let week = calendar.mondayWeek(of: now)
        return awards.filter { award in
            guard award.person == person, let day = StarBook.day(fromStamp: award.day, calendar: calendar) else { return false }
            return week.contains(day)
        }.reduce(0) { $0 + $1.stars }
    }

    // MARK: Goals

    public func goal(for person: String) -> StarGoal? { goals.first { $0.person == person } }

    public mutating func setGoal(_ goal: StarGoal?, for person: String) {
        goals.removeAll { $0.person == person }
        if let goal, !goal.name.isEmpty { goals.append(goal) }
    }

    /// "12 of 20", or nil with no goal.
    public func progress(for person: String) -> String? {
        guard let goal = goal(for: person) else { return nil }
        return "\(min(total(for: person), goal.target)) of \(goal.target)"
    }

    /// What is left before the goal, said first on a child's screen: "3 more for Cinema trip", or
    /// "Enough for Cinema trip" once there are enough. Nil with no goal.
    public func left(for person: String) -> String? {
        guard let goal = goal(for: person) else { return nil }
        let more = max(0, goal.target - total(for: person))
        return more == 0 ? "Enough for \(goal.name)" : "\(more) more for \(goal.name)"
    }

    /// The page title of a child's own screen: "Percy's stars", "James's stars".
    public static func title(for person: String) -> String {
        "\(Possessive.of(person)) stars"
    }

    // MARK: Rewards

    /// What this person may trade for, the fewest stars first.
    public func rewards(for person: String) -> [StarReward] {
        rewards.filter { $0.person == nil || $0.person == person }
            .sorted { ($0.stars, $0.name) < ($1.stars, $1.name) }
    }

    /// The child's screen's order: what they have enough for first, then the rest, each part the
    /// fewest stars first.
    public func rewardsAffordableFirst(for person: String) -> [StarReward] {
        let all = rewards(for: person)
        return all.filter { needed(for: $0, by: person) == 0 } + all.filter { needed(for: $0, by: person) > 0 }
    }

    /// Adds a reward, or changes the one with its id. A child saving for it goes on saving for it,
    /// at its new name and price. One with no name is not kept.
    public mutating func setReward(_ reward: StarReward) {
        guard !reward.name.isEmpty else { return }
        guard let index = rewards.firstIndex(where: { $0.id == reward.id }) else {
            if rewards.count < StarBook.maxRewards { rewards.append(reward) }
            return
        }
        let old = rewards[index]
        rewards[index] = reward
        for goal in goals where StarBook.matches(goal, old) {
            let stillTheirs = reward.person == nil || reward.person == goal.person
            setGoal(stillTheirs ? StarGoal(person: goal.person, name: reward.name, target: reward.stars) : nil, for: goal.person)
        }
    }

    /// Takes a reward off the list. Nobody is saving for it any more; what was traded stays.
    public mutating func deleteReward(_ id: StarReward.ID) {
        guard let reward = rewards.first(where: { $0.id == id }) else { return }
        rewards.removeAll { $0.id == id }
        goals.removeAll { StarBook.matches($0, reward) }
    }

    /// Whether this is the reward the person is saving for.
    public func isSaving(_ person: String, for reward: StarReward) -> Bool {
        goal(for: person).map { StarBook.matches($0, reward) } ?? false
    }

    /// Saves for a reward, or for nothing in particular.
    public mutating func save(_ person: String, for reward: StarReward?) {
        setGoal(reward.map { StarGoal(person: person, name: $0.name, target: $0.stars) }, for: person)
    }

    private static func matches(_ goal: StarGoal, _ reward: StarReward) -> Bool {
        goal.name == reward.name && goal.target == reward.stars && (reward.person == nil || reward.person == goal.person)
    }

    /// How many more stars this person needs for it: 0 when they have enough.
    public func needed(for reward: StarReward, by person: String) -> Int {
        max(0, reward.stars - total(for: person))
    }

    /// Trades a person's stars for a reward: takes its stars off, keeps the rest and notes what was
    /// traded. Nil when they don't collect stars, it isn't theirs, or they haven't enough yet.
    @discardableResult
    public mutating func trade(_ id: StarReward.ID, for person: String, on date: Date, calendar: Calendar) -> StarTrade? {
        guard collects(person), let reward = rewards(for: person).first(where: { $0.id == id }),
              needed(for: reward, by: person) == 0 else { return nil }
        return note(StarTrade(person: person, name: reward.name, stars: reward.stars, day: StarBook.stamp(date, calendar: calendar)))
    }

    /// Takes a trade's stars off and notes it.
    mutating func note(_ trade: StarTrade) -> StarTrade {
        spent[trade.person, default: 0] += trade.stars
        trades.append(trade)
        if trades.count > StarBook.maxTrades { trades.removeFirst(trades.count - StarBook.maxTrades) }
        return trade
    }

    /// Gives back the stars a trade took, and forgets it.
    public mutating func undoTrade(_ id: StarTrade.ID) {
        guard let trade = trades.first(where: { $0.id == id }) else { return }
        trades.removeAll { $0.id == id }
        let left = max(0, (spent[trade.person] ?? 0) - trade.stars)
        spent[trade.person] = left == 0 ? nil : left
    }

    /// What a person traded, newest first.
    public func trades(for person: String) -> [StarTrade] {
        trades.filter { $0.person == person }.reversed()
    }

    // MARK: Days

    public static func stamp(_ date: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
    }

    static func day(fromStamp stamp: String, calendar: Calendar) -> Date? {
        let parts = stamp.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2], hour: 12))
    }
}

/// A name with its possessive, in British style: "Percy's", "James's". A name ending in s still takes
/// 's, as the design notes ask. Blank stays blank.
public enum Possessive {
    public static func of(_ name: String) -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return trimmed }
        // You, before you have given your name.
        return trimmed == ProfileBook.ownerPlaceholderName ? "My" : trimmed + "'s"
    }
}
