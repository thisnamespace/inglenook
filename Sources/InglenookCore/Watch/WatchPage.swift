import Foundation

// Inglenook on Apple Watch (Michael, 22 Dec 2026): a glance and a voice, not a second app. The design, and why it
// keeps the rules:
//
// - The watch has no vault, no key, no brain and no network code. Its app is built from its own folder, this file and
//   `WatchTalk.swift`, which use Foundation alone, and never from the rest of InglenookCore.
// - Rule 1. Only between the person's own iPhone and their own watch, device to device, by Apple's WatchConnectivity.
//   Off until switched on, a source of its own (`ConnectorID.watch`), and counted in the Sent log a day at a time.
// - Rule 10. A page is made from what the widget reads and nothing else: the small file outside the vault
//   (`LockScreenSettings`) and the calendar. `WatchRules` makes it with the widget's own builder, so it says no more
//   than the briefing's level allows, and nothing in `NeverOutside` has a way in. The watch can't open the vault, so
//   nothing in the vault would do.
// - The one thing more is the shopping list, with a switch of its own, off to start with, only at Titles, times and
//   names, and only while Inglenook is unlocked to read it.
// - It goes when what it belongs to goes. Lowering the level, switching this off or erasing sends an empty page, which
//   takes the last one's place. A page out of the phone's reach runs out by itself at the end of the next day. The
//   watch's file and its complications can't be read while the watch is locked, which is what watchOS does off the
//   wrist when it has a passcode. It gives an app no other sign of that. Unpairing erases the watch.
// - The watch writes down only what was tapped there: a random id and a time, never a word (`WatchMarks`). Done takes
//   the ledger's own route (`CheckInTick`), and a shopping tick is made on the phone once Inglenook is unlocked.
// - Words said to the watch go only while the phone is there to take them, and are never queued or kept on the watch
//   (`WatchAsk.mayWait`).
// - It sends no notification of its own. iOS passes the phone's on to the watch while the phone is locked, with their
//   tap on the wrist, so "time to leave" and a check-in come once.

/// Everything the watch may show, as the phone worked it out.
public struct WatchPage: Codable, Sendable, Equatable {
    /// Goes up when an older watch app couldn't read a page.
    public static let current = 1

    /// Why there is nothing to show.
    public enum Empty: String, Codable, Sendable, CaseIterable {
        case switchedOff, briefingOff, noCalendar

        public var line: String {
            switch self {
            case .switchedOff: "Switch on Apple Watch in Inglenook on your iPhone, in Settings, Screens."
            case .briefingOff: "Nothing may show here yet. On your iPhone, open Inglenook, tap your face, then Notifications."
            case .noCalendar: "Inglenook can't read your calendars. Open it on your iPhone."
            }
        }
    }

    /// One event. Only ever at Titles, times and names.
    public struct Row: Codable, Sendable, Equatable {
        public var time: String
        public var title: String
        public var who: String?
        /// "Leave by 16:35".
        public var leave: String?
        public var clashes: Bool

        public init(time: String, title: String, who: String? = nil, leave: String? = nil, clashes: Bool = false) {
            self.time = time
            self.title = title
            self.who = who
            self.leave = leave
            self.clashes = clashes
        }
    }

    /// The day as it stands from one moment until the next glance's.
    public struct Glance: Codable, Sendable, Equatable {
        public var from: Date
        public var weekday: String
        public var day: String
        /// The rows and counts are tomorrow's, since today's are over.
        public var tomorrow: Bool
        /// "3 events, 1 clash", or "Nothing else today".
        public var line: String
        public var events: Int
        /// "Next at 17:00".
        public var note: String?
        /// Below Titles, times and names, the soonest "Leave by 16:35". Above it, each row has its own.
        public var leave: String?
        /// When the next thing starts, or has to be left for, so the watch can bring it forward in good time.
        public var soon: Date?
        public var rows: [Row]
        public var more: Int

        public init(from: Date, weekday: String, day: String, tomorrow: Bool = false, line: String, events: Int = 0, note: String? = nil,
                    leave: String? = nil, soon: Date? = nil, rows: [Row] = [], more: Int = 0) {
            self.from = from
            self.weekday = weekday
            self.day = day
            self.tomorrow = tomorrow
            self.line = line
            self.events = events
            self.note = note
            self.leave = leave
            self.soon = soon
            self.rows = rows
            self.more = more
        }
    }

    public struct CheckIn: Codable, Sendable, Equatable, Identifiable {
        /// The check-in's random id, as its notification carries it.
        public var checkIn: String
        public var day: String
        public var from: Date
        /// The question, only at Titles, times and names.
        public var title: String?

        public var id: String { checkIn + "-" + day }

        public init(checkIn: String, day: String, from: Date, title: String? = nil) {
            self.checkIn = checkIn
            self.day = day
            self.from = from
            self.title = title
        }
    }

    /// One thing still to buy.
    public struct Item: Codable, Sendable, Equatable, Identifiable {
        public var id: String
        public var name: String

        public init(id: String, name: String) {
            self.id = id
            self.name = name
        }
    }

    public var version: Int
    public var made: Date
    /// Nothing here is shown from this moment on.
    public var expires: Date
    public var empty: Empty?
    /// Oldest first.
    public var glances: [Glance]
    public var checkIns: [CheckIn]
    /// Nil unless the shopping list is switched on for the watch.
    public var shopping: [Item]?
    /// When the shopping list was read, since a page made while Inglenook is locked carries the last one.
    public var shoppingRead: Date?

    public init(made: Date, expires: Date, empty: Empty? = nil, glances: [Glance] = [], checkIns: [CheckIn] = [],
                shopping: [Item]? = nil, shoppingRead: Date? = nil) {
        version = Self.current
        self.made = made
        self.expires = expires
        self.empty = empty
        self.glances = glances
        self.checkIns = checkIns
        self.shopping = shopping
        self.shoppingRead = shoppingRead
    }

    /// True when the watch would show the same, so it needn't be sent again.
    public func says(sameAs other: WatchPage?) -> Bool {
        guard var other else { return false }
        other.made = made
        other.shoppingRead = shoppingRead
        // The first glance starts when the page was made, and is the same glance.
        if !other.glances.isEmpty, let first = glances.first { other.glances[0].from = first.from }
        return self == other
    }
}

/// What was tapped on the watch and the phone hasn't taken in yet: random ids and times, never a word.
public struct WatchMarks: Codable, Sendable, Equatable {
    /// Things ticked off the shopping list.
    public var ticks: [WatchTick] = []
    /// Check-ins done, by `WatchPage.CheckIn.id`.
    public var done: [String: Date] = [:]

    public init() {}

    public var isEmpty: Bool { ticks.isEmpty && done.isEmpty }
}

public struct WatchTick: Codable, Sendable, Equatable {
    public var item: String
    public var at: Date

    public init(item: String, at: Date) {
        self.item = item
        self.at = at
    }
}

/// What the watch holds: the last page and what was tapped since.
public struct WatchShelf: Sendable, Equatable {
    /// A check-in marked done here comes back if the phone still says it is waiting after this long.
    static let doneHolds: TimeInterval = 15 * 60

    public private(set) var page: WatchPage?
    public private(set) var marks: WatchMarks

    public init(page: WatchPage? = nil, marks: WatchMarks = WatchMarks()) {
        self.page = page
        self.marks = marks
    }

    /// Takes in a page from the phone, unless a newer one is here. An empty page leaves nothing behind.
    /// Returns whether it was taken.
    @discardableResult
    public mutating func take(_ new: WatchPage, now: Date) -> Bool {
        if let page, new.made < page.made { return false }
        // watchOS hands over the last page again at each launch. One that has run out is no use, and isn't kept.
        guard new.empty != nil || now < new.expires else { return false }
        guard new.version == WatchPage.current, new.empty == nil else {
            // A page this watch app can't read is as good as none.
            page = new.version == WatchPage.current ? WatchPage(made: new.made, expires: new.expires, empty: new.empty) : nil
            marks = WatchMarks()
            return true
        }
        page = new
        let toBuy = Set((new.shopping ?? []).map(\.id))
        marks.ticks.removeAll { !toBuy.contains($0.item) }
        let waiting = Set(new.checkIns.map(\.id))
        marks.done = marks.done.filter { waiting.contains($0.key) && now.timeIntervalSince($0.value) < Self.doneHolds }
        return true
    }

    /// Nothing is left. The phone's app has gone, or the watch is told to forget.
    public mutating func clear() { self = WatchShelf() }

    /// Drops a page that has run out, and says whether it did.
    @discardableResult
    public mutating func dropIfExpired(now: Date) -> Bool {
        guard let page, page.empty == nil, now >= page.expires else { return false }
        clear()
        return true
    }

    /// The page, while it may still be shown.
    private func showing(_ now: Date) -> WatchPage? {
        guard let page, page.empty == nil, now < page.expires else { return nil }
        return page
    }

    /// Said in place of the day when there is none.
    public func message(now: Date) -> String? {
        if showing(now) != nil { return nil }
        return page?.empty?.line ?? "Open Inglenook on your iPhone to see your day here."
    }

    public func glance(now: Date) -> WatchPage.Glance? {
        guard let page = showing(now) else { return nil }
        return page.glances.last { $0.from <= now } ?? page.glances.first
    }

    /// The check-ins asking now: today's, whose first ask has come, not marked done here.
    public func checkIns(now: Date, calendar: Calendar) -> [WatchPage.CheckIn] {
        guard let page = showing(now) else { return [] }
        return page.checkIns.filter { item in
            let hidden = marks.done[item.id].map { now.timeIntervalSince($0) < Self.doneHolds } ?? false
            return !hidden && item.from <= now && calendar.isDate(item.from, inSameDayAs: now)
        }
    }

    public mutating func finish(_ checkIn: WatchPage.CheckIn, at now: Date) {
        marks.done[checkIn.id] = now
    }

    /// Nil when the shopping list isn't switched on for the watch.
    public func shopping(now: Date) -> [WatchPage.Item]? { showing(now)?.shopping }

    public func isTicked(_ item: WatchPage.Item) -> Bool { marks.ticks.contains { $0.item == item.id } }

    /// Ticks a thing off, or takes the tick back while the phone hasn't taken it in.
    public mutating func toggle(_ item: WatchPage.Item, at now: Date) {
        if isTicked(item) {
            marks.ticks.removeAll { $0.item == item.id }
        } else {
            marks.ticks.append(WatchTick(item: item.id, at: now))
        }
    }

    /// Each moment from now on when what shows changes by itself, for the complications.
    public func changes(from now: Date) -> [Date] {
        guard let page = showing(now) else { return [now] }
        let later = (page.glances.map(\.from) + page.checkIns.map(\.from) + [page.expires]).filter { $0 > now }
        return [now] + Set(later).sorted()
    }

    /// When the next event is close, for the Smart Stack: the hour before each.
    public func eventTimes(from now: Date) -> [DateInterval] {
        let times = Set((showing(now)?.glances ?? []).compactMap(\.soon)).filter { $0 > now }.sorted()
        return times.map { DateInterval(start: $0.addingTimeInterval(-3600), end: $0) }
    }

    /// When a check-in is asking, for the Smart Stack: the two hours from its first ask.
    public func checkInTimes(from now: Date) -> [DateInterval] {
        (showing(now)?.checkIns ?? []).filter { marks.done[$0.id] == nil }
            .map { DateInterval(start: $0.from, duration: 2 * 3600) }
            .filter { $0.end > now }
    }
}
