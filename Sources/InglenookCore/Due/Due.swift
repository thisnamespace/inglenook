import Foundation

/// Things with a date that costs you if you miss it, and things that have left the house and should
/// come back: renewals, subscriptions, library loans, and what is lent or borrowed.
///
/// Each one is a reminder in Apple's Reminders, read live (rule 6). What Inglenook adds to it,
/// `DueExtras`, sits in the vault keyed by the reminder's external identifier, and is listed in What
/// Inglenook knows. The rules here work on plain values, so they are tested without EventKit and the
/// core still builds on Linux.
public enum DueKind: String, Codable, Sendable, CaseIterable, Identifiable {
    /// Something paid on a date: Council tax, energy, rent.
    case bill
    case mot
    case insurance
    case passport
    case renewal
    case subscription
    case trial
    case library
    case lent
    case borrowed
    /// Something asked of someone else that hasn't come back yet: a reply, a quote, a form.
    case waiting

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .bill: "Bill"
        case .mot: "MOT"
        case .insurance: "Insurance"
        case .passport: "Passport"
        case .renewal: "Other renewal"
        case .subscription: "Subscription"
        case .trial: "Free trial"
        case .library: "Library loan"
        case .lent: "Lent to someone"
        case .borrowed: "Borrowed"
        case .waiting: "Waiting on someone"
        }
    }

    /// The Reminders list this kind is kept in.
    public var list: DueList {
        switch self {
        case .bill, .mot, .insurance, .passport, .renewal, .subscription, .trial: .renewals
        case .library: .library
        case .lent, .borrowed: .lending
        case .waiting: .waiting
        }
    }

    /// How many days before its date Inglenook starts saying so. Each can be changed per item.
    /// - MOT: a test up to a month, minus a day, before it runs out keeps the same date (gov.uk).
    /// - Bill: three days, time enough to move money.
    /// - Passport: three months, since some countries want months left on it.
    public var leadDays: Int {
        switch self {
        case .bill: 3
        case .mot: 30
        case .insurance: 28
        case .passport: 90
        case .renewal, .subscription: 14
        case .trial, .library, .borrowed, .lent: 2
        // A date on something you are waiting for is the day you meant to chase it.
        case .waiting: 0
        }
    }

    /// The verb for its date: a passport runs out, a trial ends, a book is due back.
    var verb: (ahead: String, past: String) {
        switch self {
        case .bill: ("is due", "was due")
        case .mot, .insurance, .passport, .renewal: ("runs out", "ran out")
        case .subscription: ("renews", "renewed")
        case .trial: ("ends", "ended")
        case .library, .lent, .borrowed: ("due back", "due back")
        case .waiting: ("chase", "meant to chase")
        }
    }

    /// True for the kinds whose title may be several things, such as "Library books". Their line
    /// reads "Library books: due back tomorrow", which is right for one thing or many.
    var isLoan: Bool { list != .renewals }
}

/// The three lists in Apple's Reminders. They sync through iCloud and can be shared as any list can.
public enum DueList: String, Sendable, CaseIterable, Identifiable {
    case renewals
    case library
    case lending
    case waiting

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .renewals: "Bills and renewals"
        case .library: "Library"
        case .lending: "Lent and borrowed"
        case .waiting: "Waiting on"
        }
    }

    /// The kind an item added straight to this list, by Siri or in Reminders, is taken to be until
    /// the person says otherwise.
    public var assumedKind: DueKind {
        switch self {
        case .renewals: .renewal
        case .library: .library
        case .lending: .lent
        case .waiting: .waiting
        }
    }

    public static func named(_ title: String) -> DueList? {
        allCases.first { $0.title.caseInsensitiveCompare(title.trimmingCharacters(in: .whitespaces)) == .orderedSame }
    }
}

public enum BillingPeriod: String, Codable, Sendable, CaseIterable, Identifiable {
    case weekly
    case monthly
    case quarterly
    case yearly

    public var id: String { rawValue }

    public var label: String {
        switch self {
        case .weekly: "a week"
        case .monthly: "a month"
        case .quarterly: "every 3 months"
        case .yearly: "a year"
        }
    }

    /// How many of these there are in a year.
    var perYear: Int {
        switch self {
        case .weekly: 52
        case .monthly: 12
        case .quarterly: 4
        case .yearly: 1
        }
    }
}

/// What a bill or a subscription costs. Whole pence, so sums are exact.
public struct Price: Codable, Sendable, Hashable {
    public var pence: Int
    public var period: BillingPeriod

    public init(pence: Int, period: BillingPeriod) {
        self.pence = max(0, pence)
        self.period = period
    }

    public var yearlyPence: Int { pence * period.perYear }

    /// "£9.99 a month".
    public var text: String { "\(Price.pounds(pence)) \(period.label)" }

    /// "£9.99", and "£63" when there are no pence.
    public static func pounds(_ pence: Int) -> String {
        let whole = pence / 100, rest = pence % 100
        return rest == 0 ? "£\(whole)" : "£\(whole).\(rest < 10 ? "0" : "")\(rest)"
    }
}

/// Inglenook's own note on one reminder. Never the reminder's title or the name of a person: those
/// stay in Reminders and are read live. Who a subscription is for is kept as profile ids, which say
/// nothing by themselves and are never put to a brain.
public struct DueExtras: Codable, Sendable, Hashable {
    public var kind: DueKind
    /// The person's own lead time, in place of the kind's.
    public var leadDays: Int?
    /// What it costs, or will cost once a trial ends. Never shown outside the lock or to a brain.
    public var price: Price?
    /// What it cost before the price was last changed, so a rise can be shown.
    public var was: Price?
    /// "Compare prices" as it comes round. Nil follows the kind: on for insurance.
    public var compareFirst: Bool?
    /// For a subscription: the service's own name, such as the name on the bill. The reminder's title
    /// may say whose it is; this never does, so it is what a brain may be shown.
    public var service: String?
    /// For a subscription: what it is for, when the person has corrected Inglenook's guess.
    public var group: SubscriptionGroup?
    /// For a library loan or a loan to someone: how many things.
    public var count: Int?
    /// Who it is for, as `FamilyProfile` ids (Michael, 24 Dec 2026). Empty means
    /// the whole household.
    public var people: [UUID]
    /// With the money lock on, where its amounts are in the locked store (`MoneyStore`). A random id.
    public var amountsID: UUID?
    /// The words a statement uses for it, in plain form (`PaymentKey.payee`), once the person has said what a
    /// payment on one is: "apple bill" for their iCloud storage. Never shown to a brain or outside the lock.
    public var onStatement: String?
    /// For a subscription: whether the person says it is used (`SubscriptionUse`). Nil until they say.
    public var use: SubscriptionUse?

    public init(kind: DueKind, leadDays: Int? = nil, price: Price? = nil, service: String? = nil,
                group: SubscriptionGroup? = nil, count: Int? = nil, people: [UUID] = [], was: Price? = nil,
                compareFirst: Bool? = nil, onStatement: String? = nil, use: SubscriptionUse? = nil) {
        self.onStatement = onStatement
        self.use = use
        self.was = was
        self.compareFirst = compareFirst
        self.kind = kind
        self.leadDays = leadDays
        self.price = price
        self.service = service
        self.group = group
        self.count = count
        self.people = people
    }

    enum CodingKeys: String, CodingKey { case kind, leadDays, price, service, group, count, people, was, compareFirst, amountsID, onStatement, use }

    /// A kind from a newer build falls back to a plain renewal, so the item still shows.
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        kind = (try? c.decode(DueKind.self, forKey: .kind)) ?? .renewal
        leadDays = try? c.decodeIfPresent(Int.self, forKey: .leadDays)
        price = try? c.decodeIfPresent(Price.self, forKey: .price)
        service = try? c.decodeIfPresent(String.self, forKey: .service)
        group = try? c.decodeIfPresent(SubscriptionGroup.self, forKey: .group)
        count = try? c.decodeIfPresent(Int.self, forKey: .count)
        people = (try? c.decodeIfPresent([UUID].self, forKey: .people)) ?? []
        was = try? c.decodeIfPresent(Price.self, forKey: .was)
        compareFirst = try? c.decodeIfPresent(Bool.self, forKey: .compareFirst)
        amountsID = try? c.decodeIfPresent(UUID.self, forKey: .amountsID)
        onStatement = try? c.decodeIfPresent(String.self, forKey: .onStatement)
        use = try? c.decodeIfPresent(SubscriptionUse.self, forKey: .use)
    }
}

/// One reminder with its extras, as the app reads it. Held in memory, never stored.
public struct DueItem: Sendable, Hashable, Identifiable {
    public let id: String
    public let title: String
    public let due: Date?
    /// When the reminder was made: for something lent with no date, how long it has been gone.
    public let since: Date?
    public let extras: DueExtras

    public init(id: String, title: String, due: Date?, since: Date? = nil, extras: DueExtras) {
        self.id = id
        self.title = title
        self.due = due
        self.since = since
        self.extras = extras
    }

    public var kind: DueKind { extras.kind }
}

/// One line under "Coming up" on Today.
public struct DueLine: Sendable, Hashable, Identifiable {
    public let id: String
    public let kind: DueKind
    /// "MOT runs out in 23 days".
    public let text: String
    /// A second line of fact, such as the first day an MOT can be booked.
    public let detail: String?
    /// Days until its date, negative once past. Nil for something lent with no date.
    public let days: Int?
}

public enum DueRules {
    /// Something lent with no date is mentioned once it has been gone this long.
    public static let lentWeeks = 4
    /// Something waited for with no date is mentioned once this many days have passed.
    public static let waitingDays = 3

    /// The lines for Today: dated things soonest first, then what you are waiting for, then what
    /// is lent with no date, each longest first.
    /// An item shows from its lead time until it is ticked off. Nothing is counted as late: a date
    /// that has passed is said as a fact.
    public static func comingUp(_ items: [DueItem], now: Date, calendar: Calendar) -> [DueLine] {
        var dated: [DueLine] = []
        var lent: [(weeks: Int, line: DueLine)] = []
        var waiting: [(days: Int, line: DueLine)] = []
        for item in items {
            if let due = item.due {
                let days = daysBetween(now, due, calendar)
                guard days <= (item.extras.leadDays ?? item.kind.leadDays) else { continue }
                let text = item.title + (item.kind.isLoan ? ": " : " ") + phrase(item.kind, days: days)
                dated.append(DueLine(id: item.id, kind: item.kind, text: text,
                                     detail: detail(item, due: due, calendar: calendar), days: days))
            } else if item.kind == .lent || item.kind == .borrowed, let since = item.since {
                let weeks = daysBetween(since, now, calendar) / 7
                guard weeks >= lentWeeks else { continue }
                let words = item.kind == .lent ? "gone for \(weeks) weeks" : "here for \(weeks) weeks"
                lent.append((weeks, DueLine(id: item.id, kind: item.kind, text: "\(item.title): \(words)", detail: nil, days: nil)))
            } else if item.kind == .waiting, let since = item.since {
                let days = daysBetween(since, now, calendar)
                guard days >= waitingDays else { continue }
                waiting.append((days, DueLine(id: item.id, kind: item.kind, text: "\(item.title): waiting \(days) days", detail: nil, days: nil)))
            }
        }
        dated.sort { ($0.days ?? 0, $0.text) < ($1.days ?? 0, $1.text) }
        lent.sort { ($0.weeks, $1.line.text) > ($1.weeks, $0.line.text) }
        waiting.sort { ($0.days, $1.line.text) > ($1.days, $0.line.text) }
        return dated + waiting.map(\.line) + lent.map(\.line)
    }

    /// "runs out in 23 days", "ends tomorrow", "due back 3 days ago".
    static func phrase(_ kind: DueKind, days: Int) -> String {
        switch days {
        case 0: "\(kind.verb.ahead) today"
        case 1: "\(kind.verb.ahead) tomorrow"
        case 2...: "\(kind.verb.ahead) in \(days) days"
        case -1: "\(kind.verb.past) yesterday"
        default: "\(kind.verb.past) \(-days) days ago"
        }
    }

    static func detail(_ item: DueItem, due: Date, calendar: Calendar) -> String? {
        switch item.kind {
        case .mot:
            guard let earliest = motEarliest(runsOut: due, calendar: calendar) else { return nil }
            return "A test from \(dayText(earliest, calendar)) keeps the same date for next year."
        case .trial:
            return item.extras.price.map { "\($0.text) after that." }
        case .subscription, .bill:
            return item.extras.price.map { "\($0.text)." }
        case .insurance, .renewal:
            return Bills.comparesFirst(item.extras) ? "Compare prices before it renews." : nil
        case .library, .lent, .borrowed:
            guard let count = item.extras.count, count > 1 else { return nil }
            return "\(count) things."
        default:
            return nil
        }
    }

    /// The earliest day an MOT can be taken and keep its renewal date: a month, minus a day, before
    /// it runs out. gov.uk's example: runs out on 15 May, earliest 16 April.
    public static func motEarliest(runsOut: Date, calendar: Calendar) -> Date? {
        guard let monthBefore = calendar.date(byAdding: .month, value: -1, to: calendar.startOfDay(for: runsOut)) else { return nil }
        return calendar.date(byAdding: .day, value: 1, to: monthBefore)
    }

    /// The line the morning briefing may add, at its level. Counts only says how many and never
    /// what; nothing is said with the briefing off.
    public static func briefingLine(_ lines: [DueLine], level: BriefingLevel) -> String? {
        let soon = lines.filter { ($0.days ?? 8) <= 7 }
        guard !soon.isEmpty else { return nil }
        switch level {
        case .off:
            return nil
        case .summary:
            return soon.count == 1 ? "1 thing due this week" : "\(soon.count) things due this week"
        case .details:
            let first = soon[0].text
            return soon.count == 1 ? first : "\(first), and \(soon.count - 1) more due this week"
        }
    }

    static func daysBetween(_ from: Date, _ to: Date, _ calendar: Calendar) -> Int {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: from), to: calendar.startOfDay(for: to)).day ?? 0
    }

    static func dayText(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }
}

// MARK: From Reminders, and back

extension DueRules {
    /// The things that are due among these reminders: the open ones in the four lists, each with
    /// what Inglenook has noted about it. One added straight to a list, by Siri or in Reminders,
    /// has no note yet and is taken to be its list's usual kind.
    /// - Parameter created: when each reminder was made, by id, for how long something has been
    ///   lent or waited for.
    public static func items(in reminders: [FamilyReminder], extras: [String: DueExtras],
                             created: [String: Date] = [:]) -> [DueItem] {
        reminders.compactMap { reminder in
            guard !reminder.isDone, let list = DueList.named(reminder.listTitle) else { return nil }
            return DueItem(id: reminder.id, title: reminder.title, due: reminder.due, since: created[reminder.id],
                           extras: extras[reminder.noteKey] ?? extras[reminder.id] ?? DueExtras(kind: list.assumedKind))
        }
    }

    /// How a new item repeats in Reminders, so ticking it off brings it back for next time. An MOT
    /// and insurance come round each year; a subscription as often as it is paid. A passport, a
    /// trial, a loan and a wait happen once.
    public static func repeats(for extras: DueExtras) -> ReminderRepeat {
        switch extras.kind {
        case .mot, .insurance:
            return .yearly
        case .bill, .subscription:
            switch extras.price?.period {
            case .weekly: return .weekly
            case .monthly: return .monthly
            case .quarterly: return .quarterly
            case .yearly: return .yearly
            case nil: return .never
            }
        case .passport, .renewal, .trial, .library, .lent, .borrowed, .waiting:
            return .never
        }
    }

    /// The notes to drop from the vault: those whose reminder no longer exists. Inglenook keeps
    /// nothing about a reminder that has gone.
    /// - Parameter existing: the note key of every reminder still in Reminders, ticked off or not.
    public static func stale(_ extras: [String: DueExtras], existing: Set<String>) -> Set<String> {
        Set(extras.keys).subtracting(existing)
    }
}
