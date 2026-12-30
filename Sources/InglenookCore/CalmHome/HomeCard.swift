import Foundation

// What Home could say, and what each thing is worth just now (30 Dec 2026). Home shows the day and at most two
// other things, so everything else on it is a card that says why it is there, what kind of thing it is and when
// it stops mattering, and `HomeDeck` chooses between them. Plain code, with no brain (rule 12), and nothing kept.
//
// How a new card joins:
// 1. Something with a place in Edit home is a case of `HomePart`. Anything else is a case of `HomeAside`. Each
//    says which of the things a person may want a hand with it belongs to (`areas`).
// 2. `HomeDayView` draws it, in `part` or `aside`.
// 3. `AppModel.homeCards` says what it is worth now: `HomeCard(.aside(.mine), .worthKnowing, reason: "New today")`.
// A `HomePart` that skips the third step still works: it waits under "more". So does a section put in
// `HomeDayView.undeclared`, which needs no case at all.

/// Something Home shows that has no place of its own in Edit home: a question, an offer or a line for today.
/// In the order they are in under "more".
public enum HomeAside: String, CaseIterable, Sendable, Hashable {
    case timer, sitter, goodMorning, packing
    /// Choosing what to have a hand with: offered once, or left part-way.
    case whatIUse
    case covers, clashes, visitTomorrow, occasions
    case skills, mailDates
    case dinnerTonight, afterDinner
    case outing, craft, gifts, questions, lookBack, nextWeek, statement
    case hiddenCalendars, startHere, extraSupport
}

public enum HomeCardID: Hashable, Sendable, Identifiable {
    case part(HomePart)
    case aside(HomeAside)

    public var id: String {
        switch self {
        case .part(let part): "part-\(part.rawValue)"
        case .aside(let aside): "aside-\(aside.rawValue)"
        }
    }

    /// The part in Edit home it is, or nil.
    public var homePart: HomePart? {
        if case .part(let part) = self { return part }
        return nil
    }

    var isTile: Bool { homePart?.isTile ?? false }
}

/// One thing Home could say now.
public struct HomeCard: Sendable, Equatable, Identifiable {
    public enum Kind: Int, Sendable, CaseIterable, Comparable {
        /// There is something to do about it today.
        case needsYouToday
        /// It is on today, with nothing to do.
        case happeningToday
        case worthKnowing
        /// Never put in front of anyone. It waits under "more", or stays where it was pinned.
        case canWait

        public static func < (one: Kind, other: Kind) -> Bool { one.rawValue < other.rawValue }
    }

    /// When it helps to see it.
    public enum When: Int, Sendable, CaseIterable, Comparable {
        case beforeLeaving, today, tomorrow, anytime

        public static func < (one: When, other: When) -> Bool { one.rawValue < other.rawValue }
    }

    public let id: HomeCardID
    public var kind: Kind
    public var when: When
    /// Why it is worth a place, in a few words. Edit home says it.
    public var reason: String
    /// When it has to be done by. Once past it counts for nothing, so something late never climbs.
    public var by: Date?
    /// How long it has been waiting. After two days it goes behind anything newer.
    public var since: Date?
    /// When it stops mattering, and goes.
    public var until: Date?
    /// It shows whatever else there is, whatever the hour and whether or not it was taken off home.
    public var mustShow: Bool
    /// What it is about, such as "event:7" or "reminder:3", so that two cards never say one thing.
    public var says: Set<String>

    public init(_ id: HomeCardID, _ kind: Kind, when: When = .anytime, reason: String, by: Date? = nil, since: Date? = nil,
                until: Date? = nil, mustShow: Bool = false, says: Set<String> = []) {
        self.id = id
        self.kind = kind
        self.when = when
        self.reason = reason
        self.by = by
        self.since = since
        self.until = until
        self.mustShow = mustShow
        self.says = says
    }

    /// A part that hasn't said what it is worth: it waits.
    public static func undeclared(_ part: HomePart) -> HomeCard { HomeCard(.part(part), .canWait, reason: "Waits until you want it") }

    public static func event(_ id: String) -> String { "event:\(id)" }
    public static func reminder(_ id: String) -> String { "reminder:\(id)" }
}

// MARK: What some of them are worth

extension HomeCard.When {
    /// Today, tomorrow or neither.
    public static func on(_ day: Date, now: Date, calendar: Calendar) -> HomeCard.When {
        switch calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: day)).day ?? 2 {
        case 0: .today
        case 1: .tomorrow
        default: .anytime
        }
    }
}

extension HomeCard {
    /// To do: what is due today needs you, and so does what was left yesterday. Later than that it has waited for days,
    /// and one more won't be helped by being in the way.
    public static func toDos(_ rows: [FamilyReminder], now: Date, calendar: Calendar) -> HomeCard? {
        guard !rows.isEmpty else { return nil }
        let says = Set(rows.map { reminder($0.id) })
        let open = rows.filter { !$0.isDone }, today = calendar.startOfDay(for: now)
        let due = open.compactMap(\.due)
        let onToday = due.filter { calendar.isDate($0, inSameDayAs: now) }
        if !onToday.isEmpty {
            let next = open.compactMap { $0.dueHasTime ? $0.due : nil }.filter { $0 > now }.min()
            return HomeCard(.part(.toDos), .needsYouToday, when: .today, reason: "\(onToday.count) due today", by: next, says: says)
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        if due.contains(where: { $0 >= yesterday }) {
            return HomeCard(.part(.toDos), .needsYouToday, when: .today, reason: "Left from yesterday", since: yesterday, says: says)
        }
        return HomeCard(.part(.toDos), .canWait, reason: open.isEmpty ? "All ticked off" : "Has waited a few days", since: due.max(), says: says)
    }

    /// Check-ins: one asking now always shows. One still to come today is worth knowing, and answered ones can wait.
    public static func checkIns(asking: Int, open: Int) -> HomeCard {
        if asking > 0 { return HomeCard(.part(.checkIns), .needsYouToday, when: .today, reason: "Asking now", mustShow: true) }
        if open > 0 { return HomeCard(.part(.checkIns), .worthKnowing, when: .today, reason: "Still to do today") }
        return HomeCard(.part(.checkIns), .canWait, reason: "All answered today")
    }

    /// What the family sees in place of an event of yours. A question about one waits for a tap, so it always shows.
    public static func covers(asking: Int) -> HomeCard {
        HomeCard(.aside(.covers), asking > 0 ? .needsYouToday : .worthKnowing, when: .today, reason: "What the family sees has changed", mustShow: asking > 0)
    }

    /// Bills and renewals, by the soonest from today on. Never an amount.
    public static func bills(next: Date?, reminderID: String?, now: Date, calendar: Calendar) -> HomeCard {
        let says = Set(reminderID.map { [reminder($0)] } ?? [])
        guard let next else { return HomeCard(.part(.bills), .canWait, reason: "Nothing due soon") }
        switch When.on(next, now: now, calendar: calendar) {
        case .today, .beforeLeaving: return HomeCard(.part(.bills), .needsYouToday, when: .today, reason: "One is due today", says: says)
        case .tomorrow: return HomeCard(.part(.bills), .needsYouToday, when: .tomorrow, reason: "One is due tomorrow", says: says)
        case .anytime: return HomeCard(.part(.bills), .canWait, reason: "Nothing due yet", says: says)
        }
    }

    /// Someone coming, by the day they arrive.
    public static func visit(on day: Date, isReady: Bool, now: Date, calendar: Calendar) -> HomeCard {
        switch When.on(day, now: now, calendar: calendar) {
        case .today, .beforeLeaving: HomeCard(.part(.visitors), isReady ? .happeningToday : .needsYouToday, when: .today, reason: "They come today")
        case .tomorrow: HomeCard(.part(.visitors), isReady ? .worthKnowing : .needsYouToday, when: .tomorrow, reason: "They come tomorrow")
        case .anytime: HomeCard(.part(.visitors), .worthKnowing, reason: "They come in a few days")
        }
    }

    /// The house: only what can be acted on comes forward.
    public static func house(low: Int, due: Int, washingToday: Bool) -> HomeCard {
        if low > 0 { return HomeCard(.part(.house), .worthKnowing, reason: low == 1 ? "Something is running low" : "Some things are running low") }
        if washingToday { return HomeCard(.part(.house), .worthKnowing, when: .today, reason: "Washing to think about") }
        if due > 0 { return HomeCard(.part(.house), .worthKnowing, reason: "Something is due") }
        return HomeCard(.part(.house), .canWait, reason: "Nothing is due")
    }

    /// Tonight's dinner: with one planned it is simply on today, and with none it needs thinking about from the afternoon.
    public static func dinner(isPlanned: Bool, now: Date, calendar: Calendar) -> HomeCard {
        let hour = calendar.component(.hour, from: now)
        if isPlanned {
            return HomeCard(.part(.meals), .happeningToday, when: .today, reason: "Tonight's dinner",
                            until: calendar.date(bySettingHour: 21, minute: 0, second: 0, of: now))
        }
        return hour >= 15
            ? HomeCard(.aside(.dinnerTonight), .needsYouToday, when: .today, reason: "No dinner planned tonight")
            : HomeCard(.aside(.dinnerTonight), .worthKnowing, reason: "No dinner planned tonight")
    }

    /// What to take on a day out: before leaving on the day, or the evening before.
    public static func packing(day: Date, leaveAt: Int?, isDone: Bool, now: Date, calendar: Calendar) -> HomeCard {
        let when = When.on(day, now: now, calendar: calendar)
        let leave = leaveAt.flatMap { calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: calendar.startOfDay(for: day)) }
        if when == .today {
            return HomeCard(.aside(.packing), isDone ? .happeningToday : .needsYouToday, when: .beforeLeaving, reason: "To take before you go",
                            by: leave, until: leave)
        }
        return HomeCard(.aside(.packing), isDone ? .worthKnowing : .needsYouToday, when: when, reason: "To take tomorrow", by: leave)
    }
}
