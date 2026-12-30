import Foundation

// The house (30 Dec 2026): what one person usually carries in their head. What runs out, what needs replacing,
// where the washing dries, and whose turn a chore is. All of it is typed or said by the family, in the vault, and
// plain code decides what to say. No brain is shown it, and nothing of it shows outside the lock.

/// Why something can't be kept.
public enum HouseProblem: Error, Equatable, Sendable, LocalizedError {
    case noName, already(String), full, noDate, noSize

    public var errorDescription: String? {
        switch self {
        case .noName: "Say what it is first."
        case .already(let name): "\(name) is already here."
        case .full: "Inglenook keeps up to \(HouseBook.most) of these. Delete one first."
        case .noDate: "Choose how often, or a day."
        case .noSize: "Say what size it is first."
        }
    }
}

/// Something bought again and again, such as nappies, and about how often.
public struct RunningLow: Codable, Sendable, Hashable, Identifiable {
    public static let range = 2...180
    /// The fewest gaps between buys that show the usual one is wrong.
    static let fewestGaps = 2
    /// How many buys are kept, to count the gaps from.
    static let mostBuys = 4

    public internal(set) var id: UUID
    public internal(set) var name: String
    public internal(set) var everyDays: Int
    /// The day it may be running low, "yyyy-MM-dd".
    public internal(set) var next: String
    /// The last days it was bought, oldest first.
    public internal(set) var bought: [String]
    /// The gap offered and turned down, so it isn't offered again.
    var declined: Int?

    init(id: UUID = UUID(), name: String, everyDays: Int, next: String, bought: [String] = [], declined: Int? = nil) {
        self.id = id
        self.name = name
        self.everyDays = everyDays
        self.next = next
        self.bought = bought
        self.declined = declined
    }

    enum CodingKeys: String, CodingKey { case id, name, everyDays, next, bought, declined }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        everyDays = min(max(try c.decode(Int.self, forKey: .everyDays), Self.range.lowerBound), Self.range.upperBound)
        next = try c.decode(String.self, forKey: .next)
        bought = try c.decodeIfPresent([String].self, forKey: .bought) ?? []
        declined = try c.decodeIfPresent(Int.self, forKey: .declined)
    }

    var key: String { GroceryBuilder.key(for: name) }
}

/// "You bought nappies about every 7 days, the last 3 times. Go by that?" An offer, and never a change by itself.
public struct GapOffer: Sendable, Hashable, Identifiable {
    public let id: RunningLow.ID
    public let name: String
    public let from: Int
    public let to: Int
    public let buys: Int

    public var sentence: String {
        "\(name): bought about every \(to) days, the last \(buys) times. Tell you every \(to) days, not \(from)?"
    }
}

/// How often something needs doing again.
public struct HouseEvery: Codable, Sendable, Hashable {
    public enum Unit: String, Codable, Sendable, CaseIterable, Hashable {
        case weeks, months, years

        public func label(_ count: Int) -> String {
            switch self {
            case .weeks: count == 1 ? "week" : "weeks"
            case .months: count == 1 ? "month" : "months"
            case .years: count == 1 ? "year" : "years"
            }
        }
    }

    public static let range = 1...24
    public var count: Int
    public var unit: Unit

    public init(_ count: Int, _ unit: Unit) {
        self.count = min(max(count, Self.range.lowerBound), Self.range.upperBound)
        self.unit = unit
    }

    /// "every month", "every 3 months".
    public var words: String { count == 1 ? "every \(unit.label(1))" : "every \(count) \(unit.label(count))" }

    /// The day this long after another.
    func after(_ day: String, calendar: Calendar) -> String? {
        guard let start = MealDay.date(day, calendar: calendar) else { return nil }
        let next: Date? = switch unit {
        case .weeks: calendar.date(byAdding: .day, value: count * 7, to: start)
        case .months: calendar.date(byAdding: .month, value: count, to: start)
        case .years: calendar.date(byAdding: .year, value: count, to: start)
        }
        return next.map { MealDay.stamp($0, calendar: calendar) }
    }
}

/// Something in the house that wears out, or is worth a look now and then. It isn't a reminder in Reminders, as a
/// bill is: it counts from the day it was last done, which no reminder's repeat does.
public struct ReplaceItem: Codable, Sendable, Hashable, Identifiable {
    public static let maxNoteLength = 120

    public internal(set) var id: UUID
    public internal(set) var name: String
    /// Nil for something with one date and no more.
    public internal(set) var every: HouseEvery?
    /// A day it has to be done by, in place of counting. It goes once it is done.
    public internal(set) var by: String?
    public internal(set) var lastDone: String?
    /// Where to buy it, or the size.
    public internal(set) var note: String
    /// The day it was added, to count from until it has been done once.
    var added: String
    /// Not said on home before this day, after "In a week".
    var later: String?

    init(id: UUID = UUID(), name: String, every: HouseEvery?, by: String?, lastDone: String?, note: String, added: String, later: String? = nil) {
        self.id = id
        self.name = name
        self.every = every
        self.by = by
        self.lastDone = lastDone
        self.note = note
        self.added = added
        self.later = later
    }

    enum CodingKeys: String, CodingKey { case id, name, every, by, lastDone, note, added, later }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        every = try c.decodeIfPresent(HouseEvery.self, forKey: .every)
        by = try c.decodeIfPresent(String.self, forKey: .by)
        lastDone = try c.decodeIfPresent(String.self, forKey: .lastDone)
        note = try c.decodeIfPresent(String.self, forKey: .note) ?? ""
        added = try c.decodeIfPresent(String.self, forKey: .added) ?? ""
        later = try c.decodeIfPresent(String.self, forKey: .later)
    }

    /// The day it is due, or nil once a thing with one date is done.
    public func due(calendar: Calendar) -> String? { by ?? every?.after(lastDone ?? added, calendar: calendar) }
}

/// Ready-made ones to start from. None is on until it is picked, and each is only a start.
public enum ReplaceIdea: String, CaseIterable, Sendable, Identifiable {
    case waterFilter, toothbrushes, smokeAlarm, carSeat, shoes

    public var id: String { rawValue }

    public var name: String {
        switch self {
        case .waterFilter: "Water filter"
        case .toothbrushes: "Toothbrush heads"
        case .smokeAlarm: "Smoke alarm batteries"
        case .carSeat: "Check the car seat fits"
        case .shoes: "Check shoe sizes"
        }
    }

    public var every: HouseEvery {
        switch self {
        case .waterFilter: HouseEvery(2, .months)
        case .toothbrushes, .carSeat, .shoes: HouseEvery(3, .months)
        case .smokeAlarm: HouseEvery(1, .years)
        }
    }
}

/// Everything Inglenook keeps about running the house. Empty on a fresh install, and on this device only until
/// Your devices carries it.
public struct HouseBook: Codable, Sendable, Equatable {
    public static let most = 40
    /// How many days before it is due home starts to say so.
    static let leadDays = 3
    /// How long a chore may be missing from Reminders before its turns go.
    static let missingDays = 7

    public internal(set) var running: [RunningLow]
    public internal(set) var replacing: [ReplaceItem]
    public internal(set) var laundry: LaundryPlan
    /// Whose turn each shared chore is, by its reminder's note key (`FamilyReminder.noteKey`), never its title.
    public internal(set) var turns: [String: ChoreTurns]
    /// The children's sizes, what they need and what is put away for later.
    public internal(set) var clothes: ClothesBook
    /// Lines about the washing put away with OK, by a random id and a day, so none is said twice.
    var putAway: [String]

    public init() {
        running = []
        replacing = []
        laundry = LaundryPlan.none
        turns = [:]
        clothes = ClothesBook.empty
        putAway = []
    }

    public static let empty = HouseBook()

    enum CodingKeys: String, CodingKey { case running, replacing, laundry, turns, clothes, putAway }

    /// One this version can't read is left out, and the rest are kept.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        running = ((try? c.decodeIfPresent([Lenient<RunningLow>].self, forKey: .running)) ?? []).compactMap(\.value)
        replacing = ((try? c.decodeIfPresent([Lenient<ReplaceItem>].self, forKey: .replacing)) ?? []).compactMap(\.value)
        laundry = (try? c.decodeIfPresent(LaundryPlan.self, forKey: .laundry)) ?? LaundryPlan.none
        turns = ((try? c.decodeIfPresent([String: Lenient<ChoreTurns>].self, forKey: .turns)) ?? [:]).compactMapValues(\.value)
        clothes = (try? c.decodeIfPresent(ClothesBook.self, forKey: .clothes)) ?? ClothesBook.empty
        putAway = (try? c.decodeIfPresent([String].self, forKey: .putAway)) ?? []
    }

    // MARK: Running low

    public func runningItem(_ id: RunningLow.ID) -> RunningLow? { running.first { $0.id == id } }

    /// The one with this name, however it was typed.
    public func runningItem(named name: String) -> RunningLow? {
        let key = GroceryBuilder.key(for: name)
        return key.isEmpty ? nil : running.first { $0.key == key }
    }

    /// Keeps something to be told about every so many days, or changes how often for one already here.
    @discardableResult
    public mutating func tell(about name: String, everyDays: Int, now: Date, calendar: Calendar) throws -> RunningLow {
        let clean = String(MealText.oneLine(name).prefix(GroceryItem.maxNameLength))
        guard clean.contains(where: { $0.isLetter || $0.isNumber }) else { throw HouseProblem.noName }
        let days = min(max(everyDays, RunningLow.range.lowerBound), RunningLow.range.upperBound)
        let today = MealDay.stamp(now, calendar: calendar)
        if let index = running.firstIndex(where: { $0.key == GroceryBuilder.key(for: clean) }) {
            running[index].everyDays = days
            running[index].declined = nil
            running[index].next = Self.day(days, after: running[index].bought.last ?? today, calendar: calendar)
            return running[index]
        }
        guard running.count < Self.most else { throw HouseProblem.full }
        let item = RunningLow(name: Self.capitalised(clean), everyDays: days, next: Self.day(days, after: today, calendar: calendar))
        running.append(item)
        running.sort { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
        return item
    }

    public mutating func stopTelling(_ id: RunningLow.ID) { running.removeAll { $0.id == id } }

    /// Just bought some, today: the next date counts from now. Twice on one day is once.
    /// - Parameter counting: false with learning from this Off, and then only the last day is kept.
    public mutating func bought(_ id: RunningLow.ID, counting: Bool = true, now: Date, calendar: Calendar) {
        guard let index = running.firstIndex(where: { $0.id == id }) else { return }
        let today = MealDay.stamp(now, calendar: calendar)
        if running[index].bought.last != today { running[index].bought.append(today) }
        running[index].bought = Array(running[index].bought.suffix(counting ? RunningLow.mostBuys : 1))
        running[index].next = Self.day(running[index].everyDays, after: today, calendar: calendar)
    }

    /// Takes in what was ticked, or put back, on the shopping list, so it needn't be said twice.
    public mutating func notice(from old: GroceryList, to new: GroceryList, counting: Bool = true, now: Date, calendar: Calendar) {
        guard old != new else { return }
        let before = Dictionary(old.items.map { ($0.id, $0.ticked) }, uniquingKeysWith: { first, _ in first })
        for item in new.items {
            guard let was = before[item.id], was != item.ticked else { continue }
            if item.ticked { clothes.gotFromList(item.key) }
            guard let index = running.firstIndex(where: { $0.key == item.key }) else { continue }
            if item.ticked {
                bought(running[index].id, counting: counting, now: now, calendar: calendar)
            } else if running[index].bought.last == MealDay.stamp(now, calendar: calendar) {
                // Ticked by mistake: as if it hadn't been.
                running[index].bought.removeLast()
                running[index].next = running[index].bought.last.map { Self.day(running[index].everyDays, after: $0, calendar: calendar) }
                    ?? MealDay.stamp(now, calendar: calendar)
            }
        }
    }

    /// What may be running low today and isn't on the shopping list yet.
    public func lowNow(list: GroceryList, now: Date, calendar: Calendar) -> [RunningLow] {
        let today = MealDay.stamp(now, calendar: calendar)
        let listed = Set(list.items.filter { !$0.ticked }.map(\.key))
        return running.filter { $0.next <= today && !listed.contains($0.key) }.sorted { ($0.next, $0.name) < ($1.next, $1.name) }
    }

    /// Not now: nothing is said of these for a few days.
    public mutating func notNow(_ ids: [RunningLow.ID], now: Date, calendar: Calendar) {
        let today = MealDay.stamp(now, calendar: calendar)
        for index in running.indices where ids.contains(running[index].id) {
            running[index].next = Self.day(Self.leadDays, after: today, calendar: calendar)
        }
    }

    /// A better gap for one, when every one of the last few was longer, or every one shorter, by enough to matter.
    public func gapOffer(for item: RunningLow, learning: LearningSettings, calendar: Calendar) -> GapOffer? {
        guard learning.mode(for: .house) != .off else { return nil }
        let days = item.bought.compactMap { MealDay.date($0, calendar: calendar) }
        let gaps = zip(days, days.dropFirst()).compactMap { calendar.dateComponents([.day], from: $0, to: $1).day }
        guard gaps.count >= RunningLow.fewestGaps, gaps.allSatisfy({ $0 > item.everyDays }) || gaps.allSatisfy({ $0 < item.everyDays }) else { return nil }
        let sum = gaps.reduce(0, +)
        let usual = min(max((sum + gaps.count / 2) / gaps.count, RunningLow.range.lowerBound), RunningLow.range.upperBound)
        func isFar(_ other: Int) -> Bool { abs(usual - other) >= max(2, other / 5) }
        guard isFar(item.everyDays), item.declined.map(isFar) ?? true else { return nil }
        return GapOffer(id: item.id, name: item.name, from: item.everyDays, to: usual, buys: gaps.count + 1)
    }

    public func gapOffers(learning: LearningSettings, calendar: Calendar) -> [GapOffer] {
        running.compactMap { gapOffer(for: $0, learning: learning, calendar: calendar) }
    }

    /// Yes to an offer, by the person's tap.
    public mutating func accept(_ offer: GapOffer, now: Date, calendar: Calendar) {
        guard let index = running.firstIndex(where: { $0.id == offer.id }) else { return }
        running[index].everyDays = offer.to
        running[index].declined = nil
        running[index].next = Self.day(offer.to, after: running[index].bought.last ?? MealDay.stamp(now, calendar: calendar), calendar: calendar)
    }

    public mutating func decline(_ offer: GapOffer) {
        guard let index = running.firstIndex(where: { $0.id == offer.id }) else { return }
        running[index].declined = offer.to
    }

    // MARK: Needs replacing

    public func replaceItem(_ id: ReplaceItem.ID) -> ReplaceItem? { replacing.first { $0.id == id } }

    /// Adds one, or changes the one with `id`.
    @discardableResult
    public mutating func keep(_ id: ReplaceItem.ID? = nil, name: String, every: HouseEvery?, by: String?, lastDone: String?, note: String = "",
                              now: Date, calendar: Calendar) throws -> ReplaceItem {
        let clean = String(MealText.oneLine(name).prefix(GroceryItem.maxNameLength))
        guard clean.contains(where: { $0.isLetter || $0.isNumber }) else { throw HouseProblem.noName }
        guard every != nil || by != nil || lastDone != nil else { throw HouseProblem.noDate }
        if let other = replacing.first(where: { $0.id != id && MealText.folded($0.name) == MealText.folded(clean) }) { throw HouseProblem.already(other.name) }
        let kept = String(MealText.oneLine(note).prefix(ReplaceItem.maxNoteLength))
        if let id, let index = replacing.firstIndex(where: { $0.id == id }) {
            replacing[index].name = clean
            replacing[index].every = every
            replacing[index].by = by
            replacing[index].lastDone = lastDone
            replacing[index].note = kept
            replacing[index].later = nil
            return replacing[index]
        }
        guard replacing.count < Self.most else { throw HouseProblem.full }
        let item = ReplaceItem(name: clean, every: every, by: by, lastDone: lastDone, note: kept, added: MealDay.stamp(now, calendar: calendar))
        replacing.append(item)
        return item
    }

    public mutating func deleteReplacing(_ id: ReplaceItem.ID) { replacing.removeAll { $0.id == id } }

    /// Done today: it counts from now, and a single date is over.
    public mutating func done(_ id: ReplaceItem.ID, now: Date, calendar: Calendar) {
        guard let index = replacing.firstIndex(where: { $0.id == id }) else { return }
        replacing[index].lastDone = MealDay.stamp(now, calendar: calendar)
        replacing[index].by = nil
        replacing[index].later = nil
    }

    /// In a week: home says nothing of it until then. The day it is due doesn't move.
    public mutating func inAWeek(_ id: ReplaceItem.ID, now: Date, calendar: Calendar) {
        guard let index = replacing.firstIndex(where: { $0.id == id }) else { return }
        replacing[index].later = Self.day(7, after: MealDay.stamp(now, calendar: calendar), calendar: calendar)
    }

    /// Everything here, the soonest due first and what is over last.
    public func replacingInOrder(calendar: Calendar) -> [ReplaceItem] {
        replacing.sorted { ($0.due(calendar: calendar) ?? "9999", $0.name) < ($1.due(calendar: calendar) ?? "9999", $1.name) }
    }

    /// What is due now or in the next few days, and wasn't put off.
    public func dueNow(now: Date, calendar: Calendar) -> [ReplaceItem] {
        let today = MealDay.stamp(now, calendar: calendar), last = Self.day(Self.leadDays, after: today, calendar: calendar)
        return replacingInOrder(calendar: calendar).filter { item in
            guard let due = item.due(calendar: calendar) else { return false }
            return due <= last && (item.later ?? "") <= today
        }
    }

    // MARK: The washing

    public mutating func setLaundry(_ plan: LaundryPlan) { laundry = plan }

    /// OK, on a line about the washing.
    public mutating func putAway(_ tip: LaundryTip) {
        guard !putAway.contains(tip.key) else { return }
        // Enough to cover any visit still to come. The oldest go first.
        putAway = Array((putAway + [tip.key]).suffix(Self.most))
    }

    // MARK: Clothes

    public mutating func changeClothes(_ change: (inout ClothesBook) throws -> Void) rethrows { try change(&clothes) }

    // MARK: Taking turns

    /// Someone who takes turns has another name now.
    mutating func rename(_ old: String, to new: String) {
        for key in Array(turns.keys) { turns[key]?.rename(old, to: new) }
    }

    /// Shares a chore out by the week, or stops with nil or fewer than two people.
    public mutating func setTurns(_ turns: ChoreTurns?, for key: String) {
        self.turns[key] = turns.flatMap { $0.isShared ? $0 : nil }
    }

    /// The reminders as they were read, with each shared chore under whoever's turn it is.
    public func sharedOut(_ reminders: [FamilyReminder], now: Date, calendar: Calendar) -> [FamilyReminder] {
        guard !turns.isEmpty else { return reminders }
        return reminders.map { reminder in
            guard reminder.isChore, let shared = turns[reminder.noteKey] ?? turns[reminder.id] else { return reminder }
            var theirs = reminder
            // One left from last week is this week's person's now. Nothing says whose it was.
            theirs.person = shared.who(on: reminder.completed ?? max(reminder.due ?? now, now), calendar: calendar)
            return theirs
        }
    }

    /// Drops the turns of a chore that has been gone from Reminders for a week. Returns whether anything changed.
    /// - Parameter here: the note key of every reminder just read. Empty is Reminders not read, and changes nothing.
    @discardableResult
    public mutating func forgetGoneTurns(here: Set<String>, now: Date, calendar: Calendar) -> Bool {
        guard !here.isEmpty, !turns.isEmpty else { return false }
        let before = turns, today = MealDay.stamp(now, calendar: calendar)
        for key in Array(turns.keys) {
            if here.contains(key) {
                turns[key]?.missing = nil
            } else if let since = turns[key]?.missing {
                if Self.day(Self.missingDays, after: since, calendar: calendar) <= today { turns[key] = nil }
            } else {
                turns[key]?.missing = today
            }
        }
        return turns != before
    }

    // MARK: Now

    /// What home has to say, at most a line for each kind.
    /// - Parameter weather: the days Apple Weather gave, or none with Weather off.
    /// - Parameter profiles: for the children's clothes, which share the card: one line, on a day with no other.
    public func now(list: GroceryList, visitors: VisitorBook, weather: [WeatherDay], learning: LearningSettings, profiles: ProfileBook = .empty,
                    now: Date, calendar: Calendar) -> HouseNow {
        let low = lowNow(list: list, now: now, calendar: calendar), due = dueNow(now: now, calendar: calendar)
        let tip = LaundryAdvice.tip(self, visitors: visitors, weather: weather, now: now, calendar: calendar)
        // Clothes and an offer can wait for a day with nothing else to say.
        let isQuiet = low.isEmpty && due.isEmpty && tip == nil
        let wear = isQuiet ? clothes.line(profiles: profiles, now: now, calendar: calendar) : nil
        return HouseNow(low: low, due: due, tip: tip, clothes: wear, offer: isQuiet && wear == nil ? gapOffers(learning: learning, calendar: calendar).first : nil)
    }

    // MARK: Helpers

    /// The day so many days after another. The same day when it can't be told.
    static func day(_ days: Int, after stamp: String, calendar: Calendar) -> String {
        guard let start = MealDay.date(stamp, calendar: calendar), let then = calendar.date(byAdding: .day, value: days, to: start) else { return stamp }
        return MealDay.stamp(then, calendar: calendar)
    }

    static func capitalised(_ text: String) -> String { text.prefix(1).uppercased() + text.dropFirst() }
}

/// What the house card on home says now. Nothing in it is no card.
public struct HouseNow: Sendable, Equatable {
    /// All in one line, however many there are.
    public let low: [RunningLow]
    /// The soonest is named, and the rest are a number.
    public let due: [ReplaceItem]
    public let tip: LaundryTip?
    public let clothes: ClothesLine?
    public let offer: GapOffer?

    public var isEmpty: Bool { low.isEmpty && due.isEmpty && tip == nil && clothes == nil && offer == nil }
}

extension Vault {
    /// Takes a changed meal book, and notes what was ticked off its shopping list as bought (`HouseBook.notice`).
    public mutating func takeMeals(_ book: MealBook, now: Date, calendar: Calendar) {
        house.notice(from: meals.list, to: book.list, counting: policy.learning.mode(for: .house) != .off, now: now, calendar: calendar)
        meals = book
    }

    /// The names a chore can be shared between: those on calendars and lists, and everyone else in People.
    public var turnNames: [String] {
        var names = people
        for person in profiles.people where !ProfileBook.isUntouchedPlaceholder(person) {
            if !names.contains(where: { $0.caseInsensitiveCompare(person.name) == .orderedSame }) { names.append(person.name) }
        }
        return names
    }
}
