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

/// What a child is saving stars for, named by the parent.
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
/// no brain sees stars, and Inglenook never suggests a reward or buys one.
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
    /// Stars spent on goals, by person.
    public private(set) var spent: [String: Int]

    public init(on: Bool = false, people: [String] = []) {
        self.on = on
        self.people = people
        values = [:]
        awards = []
        goals = []
        carried = [:]
        spent = [:]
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
    }

    public static let off = StarBook()

    public func collects(_ person: String?) -> Bool {
        guard on, let person else { return false }
        return people.contains(person)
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

    /// Takes back the stars a chore earned on `day`.
    public mutating func undoAward(choreID: String, day: String) {
        awards.removeAll { $0.choreID == choreID && $0.day == day }
    }

    public mutating func delete(_ id: StarAward.ID) {
        awards.removeAll { $0.id == id }
    }

    /// Clears one person's stars, or everyone's. Goals and who collects stay.
    public mutating func reset(_ person: String? = nil) {
        if let person {
            awards.removeAll { $0.person == person }
            carried[person] = nil
            spent[person] = nil
        } else {
            awards = []
            carried = [:]
            spent = [:]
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
        guard let week = calendar.dateInterval(of: .weekOfYear, for: now) else { return 0 }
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

    /// Spends the goal's target and keeps the rest. False when there aren't enough stars yet.
    @discardableResult
    public mutating func claim(goalFor person: String) -> Bool {
        guard let goal = goal(for: person), total(for: person) >= goal.target else { return false }
        spent[person, default: 0] += goal.target
        return true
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
