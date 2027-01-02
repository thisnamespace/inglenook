import Foundation

// What Home could say, and what each thing is worth just now (30 Dec 2026). Home is the moment, the day and a few
// cards, so everything else on it is a card that says why it is there, what kind of thing it is and when it stops
// mattering, and `HomeJudge` chooses between them. Plain code, with no brain (rule 12).
//
// How a new card joins:
// 1. Something a person may want on Home whenever they like is a case of `HomePart`. Anything else is a case of
//    `HomeAside`. Each says which of the things a person may want a hand with it belongs to (`areas`).
// 2. `HomeCardView` draws it.
// 3. `AppModel.homeCards` says what it is worth now: `HomeCard(.aside(.mine), .worthKnowing, reason: "New today.")`.
// A `HomePart` that skips the third step isn't on Home until someone asks for it.

/// Something Home shows only when there is something in it: a question, an offer or a line for today. In the order
/// they are in under "more".
public enum HomeAside: String, CaseIterable, Sendable, Hashable {
    case timer, sitter, goodMorning, packing
    /// What finished or stopped while the person was away (`KeptAway`).
    case away
    /// Choosing what to have a hand with: offered once, or left part-way.
    case whatIUse
    case covers, clashes, visitTomorrow, occasions
    case skills, mailDates
    case dinnerTonight, afterDinner
    case outing, craft, gifts, questions, lookBack, nextWeek, statement
    case hiddenCalendars, extraSupport
    /// One new thing, when it would be of use (`NextThing`).
    case nextThing

    /// What it is, for What Home shows and for what Inglenook says it learned.
    public var title: String {
        switch self {
        case .timer: "A timer"
        case .sitter: "The sitter's sheet"
        case .goodMorning: "Hear the day"
        case .packing: "What to take"
        case .away: "Done while you were away"
        case .whatIUse: "What you want a hand with"
        case .covers: "What the family sees"
        case .clashes: "Clashes"
        case .visitTomorrow: "Something booked tomorrow"
        case .occasions: "Days to get ready for"
        case .skills: "From your skills"
        case .mailDates: "Things from your emails"
        case .dinnerTonight: "What shall we eat?"
        case .afterDinner: "After dinner"
        case .outing: "How a day out was"
        case .craft: "How something you made was"
        case .gifts: "Presents to think about"
        case .questions: "Questions for an appointment"
        case .lookBack: "A birthday look back"
        case .nextWeek: "One question a week"
        case .statement: "Time to share a statement"
        case .hiddenCalendars: "Hidden calendars"
        case .extraSupport: "Extra support"
        case .nextThing: "New things to try"
        }
    }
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

    /// The part it is, or nil.
    public var homePart: HomePart? {
        if case .part(let part) = self { return part }
        return nil
    }

    public var title: String {
        switch self {
        case .part(let part): part.title
        case .aside(let aside): aside.title
        }
    }

    /// The name it is kept under. A part's is its own, as it was when only parts could be chosen.
    var kept: String {
        switch self {
        case .part(let part): part.rawValue
        case .aside: id
        }
    }

    init?(kept: String) {
        if let part = HomePart(rawValue: kept) {
            self = .part(part)
        } else if kept.hasPrefix("aside-"), let aside = HomeAside(rawValue: String(kept.dropFirst(6))) {
            self = .aside(aside)
        } else {
            return nil
        }
    }
}

/// One thing Home could say now.
public struct HomeCard: Sendable, Equatable, Identifiable {
    public enum Kind: Int, Sendable, CaseIterable, Comparable {
        /// There is something to do about it soon.
        case due
        /// It waits for a yes, a no or a choice.
        case decision
        /// Only any use now.
        case now
        case worthKnowing
        /// Not put in front of anyone unless they ask for it. It waits under "more".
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
    /// Why it is worth a place, in one sentence. Holding the card says it (`HomeJudge.why`).
    public var reason: String
    /// When it has to be done by. Once past it counts for nothing, so something late never climbs.
    public var by: Date?
    /// How long it has been waiting. After two days it goes behind anything newer.
    public var since: Date?
    /// When it stops mattering, and goes.
    public var until: Date?
    /// It shows whatever else there is, whatever the hour and whatever was chosen for it. Never learned away.
    public var mustShow: Bool
    /// What it is about, such as "event:7" or "reminder:3", so that two cards never say one thing.
    public var says: Set<String>
    /// The first of the cards that are chosen between, since it waits for an answer to something the person started.
    public var leads: Bool

    public init(_ id: HomeCardID, _ kind: Kind, when: When = .anytime, reason: String, by: Date? = nil, since: Date? = nil,
                until: Date? = nil, mustShow: Bool = false, says: Set<String> = [], leads: Bool = false) {
        self.id = id
        self.kind = kind
        self.when = when
        self.reason = reason
        self.by = by
        self.since = since
        self.until = until
        self.mustShow = mustShow
        self.says = says
        self.leads = leads
    }

    /// Only what must be seen, is for today and is still ahead goes over the day itself. The rest is under it.
    public func goesOverTheDay(now: Date) -> Bool {
        mustShow && when <= .today && (by.map { $0 > now } ?? true)
    }

    /// A part with nothing to say now, there because it was asked for.
    public static func asked(for part: HomePart) -> HomeCard { HomeCard(.part(part), .canWait, reason: "You asked for \(part.title) on Home.") }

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
            return HomeCard(.part(.toDos), .due, when: .today, reason: onToday.count == 1 ? "It is due today." : "\(onToday.count) things are due today.", by: next, says: says)
        }
        let yesterday = calendar.date(byAdding: .day, value: -1, to: today) ?? today
        if due.contains(where: { $0 >= yesterday }) {
            return HomeCard(.part(.toDos), .due, when: .today, reason: "It was left from yesterday.", since: yesterday, says: says)
        }
        return HomeCard(.part(.toDos), .canWait, reason: open.isEmpty ? "It is all ticked off." : "It has waited a few days.", since: due.max(), says: says)
    }

    /// Check-ins: one asking now comes first, and so does a medicine nobody marked. One still to come today is worth
    /// knowing, and answered ones can wait.
    public static func checkIns(asking: Int, open: Int, missedMedicine: Int = 0) -> HomeCard {
        if missedMedicine > 0 {
            return HomeCard(.part(.checkIns), .due, when: .beforeLeaving, reason: "A medicine check-in wasn't marked today.", mustShow: true)
        }
        if asking > 0 { return HomeCard(.part(.checkIns), .due, when: .today, reason: "A check-in is asking now.", mustShow: true) }
        if open > 0 { return HomeCard(.part(.checkIns), .worthKnowing, when: .today, reason: "It is still to do today.") }
        return HomeCard(.part(.checkIns), .canWait, reason: "They are all answered today.")
    }

    /// Two things at once for one person. One still to come today always comes first.
    public static func clash(at start: Date, now: Date, calendar: Calendar) -> HomeCard {
        switch When.on(start, now: now, calendar: calendar) {
        case .today, .beforeLeaving:
            HomeCard(.aside(.clashes), .decision, when: .today, reason: "Two things clash today.", by: start, mustShow: true)
        case .tomorrow: HomeCard(.aside(.clashes), .decision, when: .tomorrow, reason: "Two things clash tomorrow.")
        case .anytime: HomeCard(.aside(.clashes), .decision, reason: "Two things clash this week.")
        }
    }

    /// The buttons for a hard day. While Sit with me is going its button says how long is left, so it always shows, as a
    /// timer does.
    public static func support(isSitting: Bool) -> HomeCard {
        isSitting ? HomeCard(.part(.support), .due, when: .today, reason: "You have Sit with me going.", mustShow: true)
            : HomeCard(.part(.support), .canWait, reason: "You have Extra support on.")
    }

    /// The shopping list, while there is something on it to buy.
    public static func shopping(toBuy: Int) -> HomeCard? {
        toBuy == 0 ? nil : HomeCard(.part(.shopping), .canWait, reason: toBuy == 1 ? "There is 1 thing to buy." : "There are \(toBuy) things to buy.")
    }

    /// What the family sees in place of an event of yours. A question about one waits for a tap, so it always shows, under
    /// the day.
    public static func covers(asking: Int) -> HomeCard {
        HomeCard(.aside(.covers), asking > 0 ? .decision : .worthKnowing, when: asking > 0 ? .anytime : .today, reason: "What the family sees in place of an event of yours has changed.", mustShow: asking > 0)
    }

    /// Bills and renewals, by the soonest from today on. Never an amount. Nil with nothing due within a fortnight: the
    /// list is in Family.
    public static func bills(next: Date?, reminderID: String?, now: Date, calendar: Calendar) -> HomeCard? {
        let says = Set(reminderID.map { [reminder($0)] } ?? [])
        guard let next, let away = calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: next)).day,
              away <= 14 else { return nil }
        switch When.on(next, now: now, calendar: calendar) {
        case .today, .beforeLeaving: return HomeCard(.part(.bills), .due, when: .today, reason: "A bill or renewal is due today.", says: says)
        case .tomorrow: return HomeCard(.part(.bills), .due, when: .tomorrow, reason: "A bill or renewal is due tomorrow.", says: says)
        case .anytime: return HomeCard(.part(.bills), .canWait, reason: "A bill or renewal is due in \(away) days.", says: says)
        }
    }

    /// Someone coming, by the day they arrive.
    public static func visit(on day: Date, isReady: Bool, now: Date, calendar: Calendar) -> HomeCard {
        switch When.on(day, now: now, calendar: calendar) {
        case .today, .beforeLeaving: HomeCard(.part(.visitors), isReady ? .now : .due, when: .today, reason: "They come today.")
        case .tomorrow: HomeCard(.part(.visitors), isReady ? .worthKnowing : .due, when: .tomorrow, reason: "They come tomorrow.")
        case .anytime: HomeCard(.part(.visitors), .worthKnowing, reason: "They come in a few days.")
        }
    }

    /// Someone coming, or here, who can't have something: said whatever was chosen for visitors. For today it is still
    /// ahead until they arrive, and all day when a dish planned for today is one of the things they can't have.
    public static func allergy(_ plan: VisitPlan, now: Date, calendar: Calendar) -> HomeCard {
        let isServedToday = plan.serious.contains { $0.day == MealDay.stamp(now, calendar: calendar) }
        let day = MealDay.date(plan.visit.day, calendar: calendar)
        let when: When = isServedToday ? .today : day.map { When.on($0, now: now, calendar: calendar) } ?? .anytime
        var arrival: Date?
        if !isServedToday, when == .today, let day, let arrives = plan.visit.arrives {
            arrival = calendar.date(bySettingHour: arrives / 60, minute: arrives % 60, second: 0, of: day)
        }
        return HomeCard(.part(.visitors), .due, when: when, reason: "There is an allergy to know about.", by: arrival, mustShow: true)
    }

    /// The house: only what can be acted on comes forward.
    public static func house(low: Int, due: Int, washingToday: Bool) -> HomeCard {
        if low > 0 { return HomeCard(.part(.house), .worthKnowing, reason: low == 1 ? "Something is running low." : "Some things are running low.") }
        if washingToday { return HomeCard(.part(.house), .worthKnowing, when: .today, reason: "There is washing to think about.") }
        if due > 0 { return HomeCard(.part(.house), .worthKnowing, reason: "Something in the house is due.") }
        return HomeCard(.part(.house), .canWait, reason: "Nothing in the house is due.")
    }

    /// Tonight with no dinner planned, which needs thinking about from the afternoon. One that is planned is in the day.
    public static func noDinner(now: Date, calendar: Calendar) -> HomeCard {
        calendar.component(.hour, from: now) >= 15
            ? HomeCard(.aside(.dinnerTonight), .decision, when: .today, reason: "No dinner is planned for tonight.")
            : HomeCard(.aside(.dinnerTonight), .worthKnowing, reason: "No dinner is planned for tonight.")
    }

    /// What to take on a day out: before leaving on the day, or the evening before.
    public static func packing(day: Date, leaveAt: Int?, isDone: Bool, now: Date, calendar: Calendar) -> HomeCard {
        let when = When.on(day, now: now, calendar: calendar)
        let leave = leaveAt.flatMap { calendar.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: calendar.startOfDay(for: day)) }
        if when == .today {
            return HomeCard(.aside(.packing), isDone ? .now : .due, when: .beforeLeaving, reason: "It is what to take before you go.",
                            by: leave, until: leave)
        }
        return HomeCard(.aside(.packing), isDone ? .worthKnowing : .due, when: when, reason: "It is what to take tomorrow.", by: leave)
    }
}
