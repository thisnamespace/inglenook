import Foundation

// Family aims (health plan, H5, agreed by Michael 28 Dec 2026): something to do together, such as "Family
// walks, 5 times this month". Plain code, and it works with no AI. There is one total for the whole family:
// a day counts once, whoever ticked it and on whichever device, as a chore's star does. Nothing here says who
// did it, who didn't, or how anyone compares. What an aim may be about is `AimSafety`'s to say.
//
// An aim holds no figure from Apple Health and nowhere to put one. A workout there may offer the tick
// (`AimOffer`), and the tick that follows is the same as one made by hand.

/// One aim, with the days it was done.
public struct FamilyAim: Codable, Sendable, Hashable, Identifiable {
    public static let maxTitleLength = 60
    public static let timesRange = 1...100
    /// The furthest off an aim may end, in days.
    public static let furthestAhead = 366

    public internal(set) var id: UUID
    public internal(set) var title: String
    /// Who is taking part, by profile. Shown as names together, never beside a figure.
    public internal(set) var people: [FamilyProfile.ID]
    /// How many times, for everyone together.
    public internal(set) var times: Int
    /// The first and the last day, "yyyy-MM-dd".
    public internal(set) var starts: String
    public internal(set) var ends: String
    /// The day it was ended by hand, before its last day.
    public internal(set) var endedOn: String?
    /// Whether a child taking part may be given a chore star for it, by a person's tap each time.
    public internal(set) var givesStars: Bool
    /// When the details above last changed, in whole seconds, so the later change wins between two phones.
    public internal(set) var at: Date
    /// The days it was done. The day and nothing else.
    public internal(set) var days: Set<String>

    init(id: UUID = UUID(), title: String, people: [FamilyProfile.ID], times: Int, starts: String, ends: String,
         endedOn: String? = nil, givesStars: Bool = false, at: Date, days: Set<String> = []) {
        self.id = id
        self.title = title
        self.people = people
        self.times = times
        self.starts = starts
        self.ends = ends
        self.endedOn = endedOn
        self.givesStars = givesStars
        self.at = at
        self.days = days
    }

    enum CodingKeys: String, CodingKey { case id, title, people, times, starts, ends, endedOn, givesStars, at, days }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        title = try c.decode(String.self, forKey: .title)
        people = try c.decodeIfPresent([UUID].self, forKey: .people) ?? []
        times = try c.decode(Int.self, forKey: .times)
        starts = try c.decode(String.self, forKey: .starts)
        ends = try c.decode(String.self, forKey: .ends)
        endedOn = try c.decodeIfPresent(String.self, forKey: .endedOn)
        givesStars = try c.decodeIfPresent(Bool.self, forKey: .givesStars) ?? false
        at = try c.decodeIfPresent(Date.self, forKey: .at) ?? Date(timeIntervalSince1970: 0)
        days = Set((try c.decodeIfPresent([String: Bool].self, forKey: .days) ?? [:]).filter(\.value).keys)
    }

    /// Each day is a key of its own, so days ticked on two of one person's devices are both kept, and the
    /// same day on both is one (`OwnDeviceCombine`).
    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(title, forKey: .title)
        try c.encode(people, forKey: .people)
        try c.encode(times, forKey: .times)
        try c.encode(starts, forKey: .starts)
        try c.encode(ends, forKey: .ends)
        try c.encodeIfPresent(endedOn, forKey: .endedOn)
        try c.encode(givesStars, forKey: .givesStars)
        try c.encode(at, forKey: .at)
        try c.encode(Dictionary(uniqueKeysWithValues: days.map { ($0, true) }), forKey: .days)
    }

    // MARK: How it is going

    public enum State: Sendable, Equatable { case running, reached, finished }

    /// The family's total. Never more than was hoped for, when two phones each ticked the last one.
    public var total: Int { min(days.count, times) }
    public var isReached: Bool { days.count >= times }
    /// The last day it can be done on.
    public var lastDay: String { endedOn.map { min($0, ends) } ?? ends }

    /// - Parameter today: "yyyy-MM-dd", as `MealDay.stamp` writes it.
    public func state(today: String) -> State {
        if isReached { return .reached }
        return endedOn != nil || today > ends ? .finished : .running
    }

    /// Whether this day may still be ticked: not one to come, nor outside the aim.
    public func mayCount(_ day: String, today: String) -> Bool {
        !days.contains(day) && !isReached && day >= starts && day <= min(today, lastDay)
    }
}

/// Why an aim can't be made or changed.
public enum AimProblem: Error, Equatable, Sendable, LocalizedError {
    case noTitle, titleTooLong, noOne, badTimes, dayGone, tooFar, full, gone
    case refused(AimSafety.Refusal)

    public var errorDescription: String? {
        switch self {
        case .noTitle: "Say what you'd like to do together."
        case .titleTooLong: "Keep it to \(FamilyAim.maxTitleLength) letters."
        case .noOne: "Choose who is taking part."
        case .badTimes: "Choose from 1 to \(FamilyAim.timesRange.upperBound) times."
        case .dayGone: "Choose a last day that is still to come."
        case .tooFar: "Choose a last day within a year."
        case .full: "Inglenook keeps up to \(AimBook.most) aims. Delete one first."
        case .gone: "That aim has been deleted."
        case .refused(let why): why.message
        }
    }
}

/// The family's aims, in the vault. None on a fresh install, off the Board until you say, and with nothing
/// offered from Apple Health until you say. No brain is shown any of it.
public struct AimBook: Codable, Sendable, Equatable {
    public static let most = 20
    /// How many days back a workout may offer a tick.
    public static let offeredDays = 7
    /// How long an aim the family finished stays on home and the Board.
    static let celebratedDays = 2

    public internal(set) var aims: [FamilyAim]
    /// Shows a line on this device's Board.
    public var onBoard: Bool
    /// Offers a tick for your own workout in Apple Health, on this device.
    public var offersWorkouts: Bool
    /// The offers answered No, by the aim and the day, so none is made twice. Kept for `offeredDays`.
    private(set) var passed: Set<String>

    public init() {
        aims = []
        onBoard = false
        offersWorkouts = false
        passed = []
    }

    public static let empty = AimBook()

    enum CodingKeys: String, CodingKey { case aims, onBoard, offersWorkouts, passed }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        // One this version can't read is dropped, and the rest are kept.
        aims = ((try? c.decodeIfPresent([Lenient<FamilyAim>].self, forKey: .aims)) ?? []).compactMap(\.value)
        onBoard = (try? c.decodeIfPresent(Bool.self, forKey: .onBoard)) ?? false
        offersWorkouts = (try? c.decodeIfPresent(Bool.self, forKey: .offersWorkouts)) ?? false
        passed = (try? c.decodeIfPresent(Set<String>.self, forKey: .passed)) ?? []
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(aims, forKey: .aims)
        try c.encode(onBoard, forKey: .onBoard)
        try c.encode(offersWorkouts, forKey: .offersWorkouts)
        try c.encode(passed.sorted(), forKey: .passed)
    }

    // MARK: Reading

    public func aim(_ id: FamilyAim.ID) -> FamilyAim? { aims.first { $0.id == id } }

    /// Those under way, the one that ends soonest first.
    public func running(today: String) -> [FamilyAim] {
        aims.filter { $0.state(today: today) == .running }.sorted { ($0.ends, $0.title, $0.id.uuidString) < ($1.ends, $1.title, $1.id.uuidString) }
    }

    /// Those done or over, the latest first.
    public func past(today: String) -> [FamilyAim] {
        aims.filter { $0.state(today: today) != .running }.sorted { ($0.lastDay, $0.title, $0.id.uuidString) > ($1.lastDay, $1.title, $1.id.uuidString) }
    }

    /// What home and the Board show: those under way, and one the family finished for a day or two after.
    public func showing(now: Date, calendar: Calendar) -> [FamilyAim] {
        let today = MealDay.stamp(now, calendar: calendar)
        let since = calendar.date(byAdding: .day, value: -Self.celebratedDays, to: now).map { MealDay.stamp($0, calendar: calendar) } ?? today
        let done = past(today: today).filter { $0.isReached && ($0.days.max() ?? "") >= since }
        return running(today: today) + done
    }

    // MARK: Making and changing

    @discardableResult
    public mutating func add(title: String, people: [FamilyProfile.ID], times: Int, ends: String, givesStars: Bool = false,
                             now: Date, calendar: Calendar) throws -> FamilyAim {
        guard aims.count < Self.most else { throw AimProblem.full }
        let title = try Self.checked(title: title, people: people, times: times, ends: ends, now: now, calendar: calendar)
        let aim = FamilyAim(title: title, people: Self.unique(people), times: times, starts: MealDay.stamp(now, calendar: calendar), ends: ends,
                            givesStars: givesStars, at: Self.whole(now))
        aims.append(aim)
        return aim
    }

    /// Changes its details and keeps its days. One that was ended carries on to its new last day.
    public mutating func change(_ id: FamilyAim.ID, title: String, people: [FamilyProfile.ID], times: Int, ends: String, givesStars: Bool,
                                now: Date, calendar: Calendar) throws {
        guard let index = aims.firstIndex(where: { $0.id == id }) else { throw AimProblem.gone }
        let title = try Self.checked(title: title, people: people, times: times, ends: ends, now: now, calendar: calendar)
        var aim = aims[index]
        aim.title = title
        aim.people = Self.unique(people)
        aim.times = times
        aim.ends = ends
        aim.endedOn = nil
        aim.givesStars = givesStars
        guard aim != aims[index] else { return }
        aim.at = Self.after(aims[index].at, now)
        aims[index] = aim
    }

    /// Ends it today. What was done stays.
    public mutating func end(_ id: FamilyAim.ID, now: Date, calendar: Calendar) {
        let today = MealDay.stamp(now, calendar: calendar)
        guard let index = aims.firstIndex(where: { $0.id == id }), aims[index].state(today: today) == .running else { return }
        aims[index].endedOn = today
        aims[index].at = Self.after(aims[index].at, now)
    }

    public mutating func delete(_ id: FamilyAim.ID) {
        aims.removeAll { $0.id == id }
        passed = passed.filter { !$0.hasPrefix(id.uuidString) }
    }

    /// Someone whose profile was deleted comes off every aim. What the family did together stays.
    public mutating func forget(person: FamilyProfile.ID) {
        for index in aims.indices { aims[index].people.removeAll { $0 == person } }
    }

    // MARK: Ticking

    /// Counts a day. A day counts once, so a second tick for it, by hand, from another device or on the offer
    /// for a workout, adds nothing. Returns whether it counted.
    @discardableResult
    public mutating func tick(_ id: FamilyAim.ID, on day: String, now: Date, calendar: Calendar) -> Bool {
        guard let index = aims.firstIndex(where: { $0.id == id }), MealDay.date(day, calendar: calendar) != nil,
              aims[index].mayCount(day, today: MealDay.stamp(now, calendar: calendar)) else { return false }
        aims[index].days.insert(day)
        return true
    }

    public mutating func untick(_ id: FamilyAim.ID, on day: String) {
        guard let index = aims.firstIndex(where: { $0.id == id }) else { return }
        aims[index].days.remove(day)
    }

    // MARK: Offers answered No

    static func offerKey(_ id: FamilyAim.ID, _ day: String) -> String { "\(id.uuidString)|\(day)" }

    func hasPassed(_ id: FamilyAim.ID, on day: String) -> Bool { passed.contains(Self.offerKey(id, day)) }

    /// Not this one. It isn't offered again.
    public mutating func pass(_ id: FamilyAim.ID, on day: String, now: Date, calendar: Calendar) {
        let oldest = MealDay.stamp(Self.offersFrom(now: now, calendar: calendar), calendar: calendar)
        passed = passed.filter { String($0.suffix(10)) >= oldest }
        passed.insert(Self.offerKey(id, day))
    }

    /// How many offers were answered No, for What Inglenook knows.
    public var passedCount: Int { passed.count }

    /// The first moment a workout may offer a tick from.
    public static func offersFrom(now: Date, calendar: Calendar) -> Date {
        let today = calendar.startOfDay(for: now)
        return calendar.date(byAdding: .day, value: -(offeredDays - 1), to: today) ?? today
    }

    // MARK: Another device

    /// The aims travel. What shows on a Board and what is offered from Apple Health are each device's own.
    var forAnotherDevice: AimBook {
        var copy = AimBook.empty
        copy.aims = aims
        return copy
    }

    /// These aims, with this device's own choices.
    func keepingChoices(of here: AimBook) -> AimBook {
        var copy = here
        copy.aims = aims
        return copy
    }

    // MARK: Checks

    private static func checked(title: String, people: [FamilyProfile.ID], times: Int, ends: String, now: Date, calendar: Calendar) throws -> String {
        let line = ProfileText.oneLine(title)
        guard line.contains(where: { $0.isLetter || $0.isNumber }) else { throw AimProblem.noTitle }
        guard line.count <= FamilyAim.maxTitleLength else { throw AimProblem.titleTooLong }
        if let why = AimSafety.refusal(of: line) { throw AimProblem.refused(why) }
        guard !people.isEmpty else { throw AimProblem.noOne }
        guard FamilyAim.timesRange.contains(times) else { throw AimProblem.badTimes }
        guard MealDay.date(ends, calendar: calendar) != nil, ends >= MealDay.stamp(now, calendar: calendar) else { throw AimProblem.dayGone }
        guard let furthest = calendar.date(byAdding: .day, value: FamilyAim.furthestAhead, to: now),
              ends <= MealDay.stamp(furthest, calendar: calendar) else { throw AimProblem.tooFar }
        return line
    }

    private static func unique(_ people: [FamilyProfile.ID]) -> [FamilyProfile.ID] {
        var seen = Set<FamilyProfile.ID>()
        return people.filter { seen.insert($0).inserted }
    }

    /// Whole seconds read back as the same moment they were written, so one change is never taken for two.
    static func whole(_ date: Date) -> Date { Date(timeIntervalSince1970: date.timeIntervalSince1970.rounded(.down)) }

    /// Now, and always later than the change before it.
    static func after(_ before: Date, _ now: Date) -> Date { max(whole(now), before.addingTimeInterval(1)) }
}

// MARK: Ideas to start from

/// The short built-in list. Each is only a start: everything is chosen on the form.
public enum AimIdea: String, CaseIterable, Sendable, Identifiable {
    case walks, vegetable, cooking, table, reading, games, bikes, swimming, outdoors

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .walks: "Family walks"
        case .vegetable: "Try a new vegetable"
        case .cooking: "Cook something together"
        case .table: "Dinner at the table together"
        case .reading: "Read a story together"
        case .games: "Board games together"
        case .bikes: "Bike rides together"
        case .swimming: "Swim together"
        case .outdoors: "Play outside together"
        }
    }

    public var times: Int {
        switch self {
        case .walks: 5
        case .vegetable, .cooking, .games, .bikes, .swimming: 4
        case .table, .outdoors: 8
        case .reading: 10
        }
    }

    /// One each week for four weeks, or by the end of the month.
    var isWeekly: Bool { self == .vegetable }

    /// "5 times by Sunday 31 January", "Once a week for 4 weeks".
    public func words(now: Date, calendar: Calendar) -> String {
        isWeekly ? "Once a week for \(times) weeks" : "\(times) times by \(AimWords.day(ends(now: now, calendar: calendar), calendar: calendar))"
    }

    public func ends(now: Date, calendar: Calendar) -> String {
        guard isWeekly, let last = calendar.date(byAdding: .day, value: times * 7 - 1, to: calendar.startOfDay(for: now)) else {
            return Self.endOfMonth(now: now, calendar: calendar)
        }
        return MealDay.stamp(last, calendar: calendar)
    }

    /// The last day of this month, or of the next when this one has under two weeks left.
    public static func endOfMonth(now: Date, calendar: Calendar) -> String {
        let today = calendar.startOfDay(for: now)
        func last(after date: Date) -> Date? {
            calendar.dateInterval(of: .month, for: date).flatMap { calendar.date(byAdding: .day, value: -1, to: $0.end) }
        }
        guard let end = last(after: today) else { return MealDay.stamp(today, calendar: calendar) }
        let left = calendar.dateComponents([.day], from: today, to: end).day ?? 0
        guard left < 13, let next = calendar.date(byAdding: .day, value: 1, to: end), let later = last(after: next) else {
            return MealDay.stamp(end, calendar: calendar)
        }
        return MealDay.stamp(later, calendar: calendar)
    }
}

// MARK: Words

/// What the screens say of an aim. The family's total only: no name beside a number, nothing about who hasn't
/// done it, and nothing that scolds.
public enum AimWords {
    /// "3 of 5".
    public static func total(_ aim: FamilyAim) -> String { "\(aim.total) of \(aim.times)" }

    /// "3 of 5, until Sunday 31 January", "All 5, together", or "Finished, 3 times together".
    public static func line(_ aim: FamilyAim, today: String, calendar: Calendar) -> String {
        switch aim.state(today: today) {
        case .running: "\(total(aim)), until \(day(aim.ends, calendar: calendar))"
        case .reached: reached(aim)
        case .finished: aim.total == 0 ? "Finished" : "Finished, \(count(aim.total)) together"
        }
    }

    /// Said once the family gets there.
    public static let celebration = "You did it together."

    static func reached(_ aim: FamilyAim) -> String { aim.times == 1 ? "Done, together" : "All \(aim.times), together" }

    static func count(_ times: Int) -> String { times == 1 ? "once" : times == 2 ? "twice" : "\(times) times" }

    /// The Board's one small line: "Family walks: 3 of 5. Try a new vegetable: 1 of 4." Nil with nothing to say.
    public static func board(_ aims: [FamilyAim], most: Int = 2) -> String? {
        let parts = aims.prefix(most).map { "\($0.title): \($0.isReached ? reached($0).lowercasedFirst : total($0))" }
        return parts.isEmpty ? nil : parts.joined(separator: ". ")
    }

    /// "Sam, Ella and Percy", in the order they were chosen. Anyone whose profile has gone is left out.
    public static func people(_ aim: FamilyAim, in book: ProfileBook) -> String? {
        let names = aim.people.compactMap { book.profile($0)?.name }
        return names.isEmpty ? nil : Recipients.list(names)
    }

    /// "Sunday 31 January".
    public static func day(_ stamp: String, calendar: Calendar) -> String {
        guard let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return formatter.string(from: date)
    }
}

private extension String {
    var lowercasedFirst: String { prefix(1).lowercased() + dropFirst() }
}

// MARK: A child's star

extension AimBook {
    /// What a child's star for an aim is kept under in `StarBook`, where a chore's has the reminder's id.
    public static func starKey(_ aim: FamilyAim.ID, child: FamilyProfile.ID) -> String { "aim|\(aim.uuidString)|\(child.uuidString)" }

    /// The aim a star was for, for the list of stars. Nil for a chore's.
    public func starTitle(_ key: String) -> String? {
        let parts = key.split(separator: "|")
        guard parts.count == 3, parts[0] == "aim" else { return nil }
        return UUID(uuidString: String(parts[1])).flatMap { aim($0) }?.title ?? "A family aim"
    }

    /// The children who may still be given a star for a day that counted: taking part, collecting stars, and
    /// not given one for it yet. Only a person's tap gives one.
    public func childrenForStars(_ id: FamilyAim.ID, on day: String, profiles: ProfileBook, stars: StarBook) -> [FamilyProfile] {
        guard let aim = aim(id), aim.givesStars, aim.days.contains(day) else { return [] }
        return aim.people.compactMap(profiles.profile).filter { child in
            child.stage == .child && stars.collects(child.name)
                && !stars.awards.contains { $0.choreID == Self.starKey(id, child: child.id) && $0.day == day }
        }
    }
}
