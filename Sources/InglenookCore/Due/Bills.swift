import Foundation

// Bills and renewals (Michael, 26 Dec 2026): what is due, in one list by date, on the due items in
// Due.swift. Plain code: no brain, web search or Mac app sees a price or anything here, and only
// what is due and when may ever show outside the lock, never an amount.

/// The list as the screen shows it.
public struct BillsPage: Sendable, Equatable {
    public struct Section: Sendable, Equatable, Identifiable {
        public enum Kind: String, Sendable { case past, month, later, undated }
        public let kind: Kind
        public let items: [DueItem]
        public var id: String { kind.rawValue }

        public var title: String {
            switch kind {
            case .past: "Date passed"
            case .month: "Next 30 days"
            case .later: "Later"
            case .undated: "No date yet"
            }
        }
    }

    /// The soonest one from today on.
    public let next: DueItem?
    public let sections: [Section]

    public var isEmpty: Bool { sections.isEmpty }

    /// The bills and renewals among these items: loans and what you are waiting for are left out.
    public static func build(_ items: [DueItem], now: Date, calendar: Calendar) -> BillsPage {
        let mine = Bills.only(items)
        var groups: [Section.Kind: [DueItem]] = [:]
        for item in mine {
            guard let due = item.due else { groups[.undated, default: []].append(item); continue }
            let days = DueRules.daysBetween(now, due, calendar)
            groups[days < 0 ? .past : days <= 30 ? .month : .later, default: []].append(item)
        }
        return BillsPage(
            next: ((groups[.month] ?? []) + (groups[.later] ?? [])).first,
            sections: [Section.Kind.past, .month, .later, .undated].compactMap { kind in
                groups[kind].map { Section(kind: kind, items: $0) }
            })
    }
}

public enum Bills {
    /// The bills and renewals among these, soonest first and those with no date last.
    public static func only(_ items: [DueItem]) -> [DueItem] {
        items.filter { $0.kind.list == .renewals }.sorted {
            ($0.due ?? .distantFuture, $0.title.lowercased(), $0.id) < ($1.due ?? .distantFuture, $1.title.lowercased(), $1.id)
        }
    }

    /// "Friday 2 January, in 7 days", "Today", "Tomorrow", or "3 days ago".
    public static func when(_ due: Date, now: Date, calendar: Calendar) -> String {
        let days = DueRules.daysBetween(now, due, calendar)
        switch days {
        case 0: return "Today"
        case 1: return "Tomorrow"
        default:
            let sameYear = calendar.component(.year, from: due) == calendar.component(.year, from: now)
            let day = text(due, sameYear ? "EEEE d MMMM" : "d MMMM yyyy", calendar)
            if days == -1 { return "\(day), yesterday" }
            return days < 0 ? "\(day), \(-days) days ago" : "\(day), in \(days) days"
        }
    }

    /// What everything with a price comes to: "About £212 a month, £2,544 a year, for the 6 with a
    /// price." Free trials don't count until they start. Nil with no price entered.
    public static func total(_ items: [DueItem]) -> String? {
        let priced = only(items).filter { $0.kind != .trial }.compactMap(\.extras.price)
        guard !priced.isEmpty else { return nil }
        let yearly = priced.reduce(0) { $0 + $1.yearlyPence }
        return "About \(money((yearly + 6) / 12)) a month, \(money(yearly)) a year, for the \(priced.count) with a price."
    }

    /// "£2,544", "£9.99": `Price.pounds` with a comma in the thousands.
    static func money(_ pence: Int) -> String {
        let plain = Price.pounds(pence).dropFirst()
        let parts = plain.split(separator: ".", maxSplits: 1)
        var whole = ""
        for (index, digit) in parts[0].reversed().enumerated() {
            if index > 0, index % 3 == 0 { whole.append(",") }
            whole.append(digit)
        }
        return "£" + String(whole.reversed()) + (parts.count > 1 ? ".\(parts[1])" : "")
    }

    /// The price as typed: "9.99", "£1,200" or "12". Nil when it isn't an amount.
    public static func pence(from text: String) -> Int? {
        let plain = text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "£", with: "")
            .trimmingCharacters(in: .whitespaces)
        let parts = plain.split(separator: ".", omittingEmptySubsequences: false)
        guard !plain.isEmpty, parts.count <= 2, let whole = parts.first, whole.count <= 6,
              plain.allSatisfy({ ($0.isASCII && $0.isNumber) || $0 == "." }) else { return nil }
        let rest = parts.count == 2 ? String(parts[1]) : ""
        guard rest.count <= 2, !(whole.isEmpty && rest.isEmpty) else { return nil }
        let pounds = Int(whole) ?? 0
        return pounds * 100 + (Int(rest.padding(toLength: 2, withPad: "0", startingAt: 0)) ?? 0)
    }

    /// "Up from £9.99 a month", when it costs more over a year than it did before the last change.
    public static func rise(_ extras: DueExtras) -> String? {
        guard let price = extras.price, let was = extras.was, price.yearlyPence > was.yearlyPence else { return nil }
        return "Up from \(was.text)"
    }

    /// The extras with a new price, keeping the one before so a rise can be shown.
    public static func priced(_ extras: DueExtras, _ price: Price?) -> DueExtras {
        var extras = extras
        if let old = extras.price, let price, old != price { extras.was = old }
        extras.price = price
        return extras
    }

    /// Whether to say "Compare prices" as it comes round: on for insurance until switched off.
    public static func comparesFirst(_ extras: DueExtras) -> Bool { extras.compareFirst ?? (extras.kind == .insurance) }

    static func text(_ date: Date, _ format: String, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = format
        return formatter.string(from: date)
    }
}

/// A trip in the calendar set against a passport's date. It only points: which countries want how
/// long is on gov.uk, and Inglenook doesn't know which country it is.
public enum PassportCheck {
    /// Several countries, the EU's among them, want 3 months left on the day you leave, and some
    /// want 6, so a trip is mentioned when it ends inside 6 months of the date.
    static let monthsWanted = 6
    private static let travel = "\\b(flights?|fly(?:ing)?|airport|holiday|villa|cruise|eurostar|ferry|trip to|abroad|check[- ]?in)\\b"
    /// School and bank holidays are not trips.
    private static let notTravel = "\\b(school|bank|half[- ]term|inset|public|christmas|easter|summer) holidays?\\b"

    static func isTrip(_ event: FamilyEvent) -> Bool {
        !event.cancelled && !event.declined
            && CaptureReader.match(travel, in: event.title) != nil && CaptureReader.match(notTravel, in: event.title) == nil
    }

    /// "Holiday in Spain ends 4 August, 20 days before this passport runs out. ...", for the first
    /// trip that is too close. Nil when none is.
    public static func warning(runsOut: Date, events: [FamilyEvent], now: Date, calendar: Calendar) -> String? {
        let trips = events.filter { $0.end > now && isTrip($0) }.sorted { $0.start < $1.start }
        let day = calendar.startOfDay(for: runsOut)
        for trip in trips {
            // An all-day event ends at the midnight after its last day.
            let last = calendar.startOfDay(for: trip.end.addingTimeInterval(-1))
            guard let wanted = calendar.date(byAdding: .month, value: monthsWanted, to: last), wanted > day else { continue }
            let left = DueRules.daysBetween(last, day, calendar)
            let name = BriefingBuilder.short(trip.title)
            let ends = "\(name) ends \(Bills.text(last, "d MMMM yyyy", calendar))"
            let gap = left < 0 ? "after this passport runs out"
                : left == 0 ? "the day this passport runs out"
                : "\(left) \(left == 1 ? "day" : "days") before this passport runs out"
            return "\(ends), \(gap). If it's abroad, look up the country on gov.uk: many want 3 or 6 months left."
        }
        return nil
    }
}

// MARK: Outside the lock

/// One thing due, as it may sit outside the vault for the widget. The title only at Titles, times
/// and names. Never an amount, at any level (Michael, 26 Dec 2026).
public struct LockScreenBill: Codable, Sendable, Hashable {
    /// The start of the day it is due.
    public var day: Date
    public var title: String?

    public init(day: Date, title: String? = nil) {
        self.day = day
        self.title = title
    }
}

/// What the bills widget says.
public struct BillsBoard: Sendable, Equatable {
    public struct Line: Sendable, Equatable, Identifiable {
        public let id: Int
        public let title: String
        /// "Today", "Tomorrow", "Friday" within the week, or "2 January".
        public let when: String

        public init(id: Int, title: String, when: String) {
            self.id = id
            self.title = title
            self.when = when
        }
    }

    /// The next few, soonest first. Empty at Counts only.
    public let lines: [Line]
    /// "1 bill due this week", "Nothing due this week".
    public let count: String

    public init(lines: [Line], count: String) {
        self.lines = lines
        self.count = count
    }

    /// How many go outside the vault, so the widget can move on to the next as each day passes.
    public static let most = 10

    /// The bills to keep outside the vault at this level, from today on. Nil with nothing to keep.
    public static func outside(_ items: [DueItem], level: BriefingLevel, now: Date, calendar: Calendar) -> [LockScreenBill]? {
        guard level != .off else { return nil }
        let today = calendar.startOfDay(for: now)
        let bills = Bills.only(items).compactMap { item -> LockScreenBill? in
            guard let due = item.due, due >= today else { return nil }
            return LockScreenBill(day: calendar.startOfDay(for: due), title: level == .details ? BriefingBuilder.short(item.title) : nil)
        }
        return bills.isEmpty ? nil : Array(bills.prefix(most))
    }

    public static func build(_ bills: [LockScreenBill], level: BriefingLevel, now: Date, calendar: Calendar) -> BillsBoard {
        let ahead = bills.filter { DueRules.daysBetween(now, $0.day, calendar) >= 0 }.sorted { $0.day < $1.day }
        let week = ahead.filter { DueRules.daysBetween(now, $0.day, calendar) < 7 }.count
        let count = week == 0 ? "Nothing due this week" : week == 1 ? "1 bill due this week" : "\(week) bills due this week"
        guard level == .details else { return BillsBoard(lines: [], count: count) }
        let lines = ahead.enumerated().compactMap { index, bill in
            bill.title.map { Line(id: index, title: $0, when: when(bill.day, now: now, calendar: calendar)) }
        }
        return BillsBoard(lines: lines, count: count)
    }

    static func when(_ day: Date, now: Date, calendar: Calendar) -> String {
        switch DueRules.daysBetween(now, day, calendar) {
        case 0: "Today"
        case 1: "Tomorrow"
        case 2...6: Bills.text(day, "EEEE", calendar)
        default: Bills.text(day, "d MMMM", calendar)
        }
    }
}

/// The nudge as each bill's or renewal's notice begins: once, at the briefing time, on the day its
/// lead time starts. Worked out afresh from Reminders each time, so ticking one off or moving it
/// takes its nudge with it. Off until its switch is on, and never with an amount in it.
public enum BillNudges {
    /// How far ahead they are handed to iOS, so one comes even if Inglenook isn't opened for weeks.
    static let daysAhead = 60
    static let most = 10

    public static func build(_ items: [DueItem], briefing: BriefingSettings, now: Date, calendar: Calendar) -> [Nudge] {
        guard briefing.level != .off else { return [] }
        // One notification a morning, however many begin that day.
        var byMorning: [Date: [DueItem]] = [:]
        for item in Bills.only(items) {
            guard let due = item.due,
                  let day = calendar.date(byAdding: .day, value: -(item.extras.leadDays ?? item.kind.leadDays), to: calendar.startOfDay(for: due)),
                  let fire = calendar.date(bySettingHour: briefing.hour, minute: briefing.minute, second: 0, of: day),
                  fire > now, DueRules.daysBetween(now, fire, calendar) <= daysAhead else { continue }
            byMorning[fire, default: []].append(item)
        }
        return byMorning.sorted { $0.key < $1.key }.prefix(most).map { fire, items in
            let body: String
            switch briefing.level {
            case .details:
                body = items.prefix(3).map { item in
                    var line = "\(BriefingBuilder.short(item.title)) "
                        + DueRules.phrase(item.kind, days: DueRules.daysBetween(fire, item.due ?? fire, calendar)) + "."
                    if Bills.comparesFirst(item.extras) { line += " Compare prices first." }
                    return line
                }.joined(separator: "\n") + (items.count > 3 ? "\nand \(items.count - 3) more" : "")
            case .summary, .off:
                body = items.count == 1 ? "1 bill or renewal is coming up" : "\(items.count) bills and renewals are coming up"
            }
            return Nudge(key: NudgeBuilder.key("bills", NudgeBuilder.stamp(fire, calendar)), kind: .bills, fire: fire,
                         title: "Coming up", body: body)
        }
    }
}
