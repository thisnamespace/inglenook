import Foundation

// How Home gets better with time (Michael's decision, 30 Dec 2026). Inglenook counts which kind of card was in front
// and whether it was opened, by the day of the week and the part of the day, and from that a card can come forward, or
// wait under "more", at one time of the week. Counts only: never a title, a name or what a card held. A count has its
// weekday, its part of the day and which week it was, which together say what day it was, and goes after eight weeks.
// Kept in the vault for this device only, and listed in What Inglenook knows (rule 6). Plain code, with no brain
// (rule 12). It never touches the date, the weather, the day or anything that must be seen (`HomeJudge`), and what the
// person chose for a card always wins.

/// One time of the week: "Saturday mornings".
public struct HomeTime: Codable, Sendable, Hashable {
    public enum Part: String, Codable, Sendable, CaseIterable, Hashable {
        case morning, afternoon, evening
    }

    /// 1 is Sunday, 7 is Saturday.
    public var weekday: Int
    public var part: Part

    public init(weekday: Int, part: Part) {
        self.weekday = weekday
        self.part = part
    }

    /// Nil once it is quiet: nothing is counted at night.
    public init?(_ now: Date, moment: HomeMoment, calendar: Calendar) {
        guard moment != .quiet else { return nil }
        weekday = calendar.component(.weekday, from: now)
        part = moment == .evening ? .evening : calendar.component(.hour, from: now) < 12 ? .morning : .afternoon
    }

    private static let days = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]

    /// "Saturday mornings".
    public var words: String { "\(Self.days[min(max(weekday, 1), 7) - 1]) \(part.rawValue)s" }
}

extension HomeCardID {
    /// Whether Home may count it. Never anything about health, money or how someone is coping, nor a question that is
    /// asked once.
    public var isCounted: Bool {
        switch self {
        case .part(let part):
            switch part {
            case .toDos, .visitors, .house, .aims, .meals, .shopping, .chores, .daysOut, .collections, .gifts: true
            case .checkIns, .movement, .bills, .money, .support: false
            }
        case .aside(let aside):
            switch aside {
            case .goodMorning, .packing, .clashes, .visitTomorrow, .occasions, .skills, .mailDates, .dinnerTonight, .afterDinner, .outing, .craft,
                 .gifts, .lookBack: true
            default: false
            }
        }
    }

    /// Whether passing it over says anything. Most cards are of use just by being read, so those are never moved back
    /// for not being opened.
    var isForOpening: Bool {
        switch self {
        case .part(.shopping), .part(.chores), .part(.daysOut), .part(.collections), .part(.gifts),
             .aside(.skills), .aside(.mailDates), .aside(.dinnerTonight), .aside(.outing), .aside(.craft), .aside(.gifts): true
        default: false
        }
    }
}

/// Something Home learned: which way one card leans at one time of the week.
public struct HomeLearned: Codable, Sendable, Hashable, Identifiable {
    /// The card's kind.
    public let card: String
    public let time: HomeTime
    public let lean: HomeLean
    /// How many weeks it was opened, or passed over.
    public let times: Int

    public var id: String { "\(card)/\(time.weekday)/\(time.part.rawValue)" }
    public var cardID: HomeCardID? { HomeCardID(kept: card) }

    private var count: String { times == 1 ? "once" : times == 2 ? "twice" : "\(times) times" }

    /// "Shopping list comes forward on Saturday mornings, since you opened it then 4 times."
    public var words: String {
        let title = cardID?.title ?? "A card"
        return lean == .forward
            ? "\(title) comes forward on \(time.words), since you opened it then \(count)."
            : "\(title) waits under more on \(time.words), since it was there \(count) and you didn't open it."
    }

    /// "Put Shopping list in front on Saturday mornings? You opened it then 4 times."
    public var question: String {
        let title = cardID?.title ?? "A card"
        return lean == .forward
            ? "Put \(title) in front on \(time.words)? You opened it then \(count)."
            : "Leave \(title) under more on \(time.words)? It was there \(count) and you didn't open it."
    }

    /// Why a card is there, after what it is about.
    public var why: String { "You opened it on \(time.words) \(count), so it comes forward then." }
}

public struct HomeHabits: Codable, Sendable, Equatable {
    /// One kind of card at one time of one week: it was in front, and it was opened or it wasn't.
    struct Tally: Codable, Sendable, Hashable {
        var card: String
        var time: HomeTime
        /// Which week, counted from one Monday long ago, so that old counts can be dropped.
        var week: Int
        var isOpened: Bool
    }

    /// The weeks a count lasts.
    static let weeks = 8
    /// Fewer than this says nothing.
    static let fewest = 3
    /// Weeks in front with no opening before a card moves back.
    static let passedOver = 5
    /// At most one change in this many days.
    static let daysApart = 7
    /// How long the line about a change stays on Home, if nobody puts it away.
    static let newsFor = 2

    private(set) var tallies: [Tally]
    public private(set) var learned: [HomeLearned]
    /// What was undone or turned down, which isn't learned again.
    private var refused: Set<String>
    /// The day of the last change, counted as the weeks are.
    private var changedOn: Int?
    /// The change still to be told about on Home.
    private var untold: String?

    public static let empty = HomeHabits()

    public init() {
        tallies = []
        learned = []
        refused = []
        changedOn = nil
        untold = nil
    }

    enum CodingKeys: String, CodingKey { case tallies, learned, refused, changedOn, untold }

    /// Anything that can't be read starts again, since it is only counts.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init()
        tallies = ((try? c.decodeIfPresent([Tally].self, forKey: .tallies)) ?? nil) ?? []
        learned = ((try? c.decodeIfPresent([HomeLearned].self, forKey: .learned)) ?? nil) ?? []
        refused = ((try? c.decodeIfPresent(Set<String>.self, forKey: .refused)) ?? nil) ?? []
        changedOn = (try? c.decodeIfPresent(Int.self, forKey: .changedOn)) ?? nil
        untold = (try? c.decodeIfPresent(String.self, forKey: .untold)) ?? nil
    }

    public func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(tallies, forKey: .tallies)
        try c.encode(learned, forKey: .learned)
        try c.encode(refused.sorted(), forKey: .refused)
        try c.encodeIfPresent(changedOn, forKey: .changedOn)
        try c.encodeIfPresent(untold, forKey: .untold)
    }

    public var isEmpty: Bool { tallies.isEmpty && learned.isEmpty && refused.isEmpty }

    // MARK: Counting

    /// Days since Monday 1 January 2001, whatever the time zone.
    private static func dayNumber(_ now: Date, _ calendar: Calendar) -> Int {
        var fixed = Calendar(identifier: .gregorian)
        fixed.timeZone = TimeZone(secondsFromGMT: 0) ?? calendar.timeZone
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        let day = fixed.date(from: DateComponents(year: parts.year, month: parts.month, day: parts.day)) ?? now
        return Int((day.timeIntervalSinceReferenceDate / 86_400).rounded(.down))
    }

    private static func week(_ day: Int) -> Int { Int((Double(day) / 7).rounded(.down)) }

    /// These cards were in front. Once for each time of the week, however often Home is opened.
    /// - Parameter shown: without what must be seen, which is there whatever anyone does.
    public mutating func saw(_ shown: [HomeCardID], at time: HomeTime, now: Date, calendar: Calendar) {
        note(shown, opened: false, at: time, now: now, calendar: calendar)
    }

    /// This one was opened or acted on, in front or from under "more".
    public mutating func opened(_ card: HomeCardID, at time: HomeTime, now: Date, calendar: Calendar) {
        note([card], opened: true, at: time, now: now, calendar: calendar)
    }

    private mutating func note(_ cards: [HomeCardID], opened: Bool, at time: HomeTime, now: Date, calendar: Calendar) {
        let week = Self.week(Self.dayNumber(now, calendar))
        tallies.removeAll { $0.week <= week - Self.weeks || $0.week > week }
        for card in cards where card.isCounted {
            if let index = tallies.firstIndex(where: { $0.card == card.kept && $0.time == time && $0.week == week }) {
                if opened { tallies[index].isOpened = true }
            } else {
                tallies.append(Tally(card: card.kept, time: time, week: week, isOpened: opened))
            }
        }
    }

    // MARK: Learning

    /// What the counts say now, the surest first, without what is learned or was turned down.
    private func found(choices: HomeLayout, week: Int) -> [HomeLearned] {
        let live = tallies.filter { $0.week > week - Self.weeks && $0.week <= week }
        let groups = Dictionary(grouping: live) { HomeLearned(card: $0.card, time: $0.time, lean: .forward, times: 0).id }
        return groups.values.compactMap { group -> HomeLearned? in
            guard let one = group.first, let card = HomeCardID(kept: one.card), card.isCounted, choices.choice(for: card) == nil else { return nil }
            let opened = group.count { $0.isOpened }
            if opened >= Self.fewest, Double(opened) >= Double(group.count) * 0.6 {
                return HomeLearned(card: one.card, time: one.time, lean: .forward, times: opened)
            }
            if opened == 0, group.count >= Self.passedOver, card.isForOpening {
                return HomeLearned(card: one.card, time: one.time, lean: .back, times: group.count)
            }
            return nil
        }
        .filter { new in !refused.contains(new.id) && !learned.contains { $0.id == new.id } }
        .sorted { ($1.times, $0.id) < ($0.times, $1.id) }
    }

    private func mayChange(_ day: Int) -> Bool { changedOn.map { day - $0 >= Self.daysApart || day < $0 } ?? true }

    /// The change to ask about, with the switch at Ask me. Nil with none, or with one made this week.
    public func offer(choices: HomeLayout, now: Date, calendar: Calendar) -> HomeLearned? {
        let day = Self.dayNumber(now, calendar)
        return mayChange(day) ? found(choices: choices, week: Self.week(day)).first : nil
    }

    /// Takes in what the counts say, as Home opens and never while it is on screen: one change at most, and none within
    /// a week of the last. Something learned that has stopped being so goes first, and that is the week's change.
    /// - Parameter mode: Off changes nothing. Ask me only lets go of what has faded; `offer` has the question.
    public mutating func settle(_ mode: LearningMode, choices: HomeLayout, now: Date, calendar: Calendar) {
        let day = Self.dayNumber(now, calendar), week = Self.week(day)
        if let told = changedOn, day - told >= Self.newsFor { untold = nil }
        guard mode != .off, mayChange(day) else { return }
        if let faded = learned.firstIndex(where: { hasFaded($0, week: week) }) {
            learned.remove(at: faded)
            changedOn = day
            return
        }
        guard mode == .learnAndShow, let new = found(choices: choices, week: week).first else { return }
        take(new, on: day)
        untold = new.id
    }

    /// A yes to `offer`.
    public mutating func accept(_ offer: HomeLearned, now: Date, calendar: Calendar) { take(offer, on: Self.dayNumber(now, calendar)) }

    private mutating func take(_ new: HomeLearned, on day: Int) {
        learned.removeAll { $0.id == new.id }
        learned.append(new)
        changedOn = day
    }

    /// Too few openings are left in the last weeks, or it was moved back so long ago that it gets another go.
    private func hasFaded(_ one: HomeLearned, week: Int) -> Bool {
        let live = tallies.filter { $0.card == one.card && $0.time == one.time && $0.week > week - Self.weeks }
        switch one.lean {
        case .forward: return live.count { $0.isOpened } < Self.fewest - 1
        case .back: return live.isEmpty || live.contains { $0.isOpened }
        }
    }

    /// Undo, No thanks, or Delete in What Inglenook knows. It isn't learned again.
    public mutating func refuse(_ one: HomeLearned, now: Date, calendar: Calendar) {
        learned.removeAll { $0.id == one.id }
        refused.insert(one.id)
        changedOn = Self.dayNumber(now, calendar)
        if untold == one.id { untold = nil }
    }

    /// The change to say on Home, in one line with Undo. It goes when it is put away, or after two days.
    public func news(now: Date, calendar: Calendar) -> HomeLearned? {
        guard let untold, let changedOn, (0..<Self.newsFor).contains(Self.dayNumber(now, calendar) - changedOn) else { return nil }
        return learned.first { $0.id == untold }
    }

    public mutating func putNewsAway() { untold = nil }

    // MARK: Using it

    /// Which way each card leans at this time of the week. None with the switch off.
    public func leans(at time: HomeTime?, mode: LearningMode) -> [HomeCardID: HomeLean] {
        guard let time, mode != .off else { return [:] }
        return Dictionary(learned.filter { $0.time == time }.compactMap { one in one.cardID.map { ($0, one.lean) } }, uniquingKeysWith: { first, _ in first })
    }

    /// Why a card came forward now, where that was learned.
    public func why(_ card: HomeCardID, at time: HomeTime?, mode: LearningMode) -> String? {
        guard let time, mode != .off else { return nil }
        return learned.first { $0.cardID == card && $0.time == time && $0.lean == .forward }?.why
    }

    // MARK: Listed

    /// Every count, for What Inglenook knows: "Shopping list, Saturday mornings: opened 4 of 5 times."
    public var listings: [String] {
        let groups = Dictionary(grouping: tallies) { HomeLearned(card: $0.card, time: $0.time, lean: .forward, times: 0).id }
        return groups.values.compactMap { group -> String? in
            guard let one = group.first, let card = HomeCardID(kept: one.card) else { return nil }
            return "\(card.title), \(one.time.words): opened \(group.count { $0.isOpened }) of \(group.count) \(group.count == 1 ? "time" : "times")"
        }
        .sorted()
    }
}
