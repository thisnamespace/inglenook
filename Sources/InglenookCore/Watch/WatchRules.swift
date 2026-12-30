import Foundation

// The phone's side of Inglenook on Apple Watch: what may be sent there, and what the phone does with what comes back.
// Plain code, no AI. The design is at the top of `WatchPage.swift`.

/// The person's choices for the watch, kept in the vault. Whether it is on at all is the source's own switch
/// (`ConnectorID.watch`).
public struct WatchChoices: Codable, Sendable, Equatable {
    /// The shopping list shows on the watch, at Titles, times and names.
    public var shopping: Bool
    /// An answer is said aloud as well as shown.
    public var speaks: Bool
    /// Apple Watch has been on, and no empty page is known to have gone since. Once it is off, or after Erase, one is
    /// sent at each unlock until it goes. Set by the app, and not a choice.
    public var mayHoldPage = false

    public init(shopping: Bool = false, speaks: Bool = false) {
        self.shopping = shopping
        self.speaks = speaks
    }

    public static let standard = WatchChoices()

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        shopping = (try? c.decodeIfPresent(Bool.self, forKey: .shopping)) ?? false
        speaks = (try? c.decodeIfPresent(Bool.self, forKey: .speaks)) ?? false
        mayHoldPage = (try? c.decodeIfPresent(Bool.self, forKey: .mayHoldPage)) ?? false
    }

    /// Whether something that was on is off now, so it goes to the watch at once.
    public func isLess(than before: WatchChoices) -> Bool { (before.shopping && !shopping) || (before.speaks && !speaks) }
}

/// In the small file outside the vault only while Apple Watch is on, so the phone can keep the watch up to date while
/// Inglenook is locked: the two choices, and how many pages went, for the Sent log. No words of the family's.
public struct LockScreenWatch: Codable, Sendable, Equatable {
    /// The most days counted before Inglenook is next unlocked. Older ones share a line.
    static let mostDays = 14

    public var shopping: Bool
    public var speaks: Bool
    /// What went while Inglenook was locked, a day at a time, until the next unlock puts it in the Sent log.
    public var sends: [SendTally]

    public init(_ choices: WatchChoices, sends: [SendTally] = []) {
        shopping = choices.shopping
        speaks = choices.speaks
        self.sends = sends
    }

    public mutating func noteSend(at now: Date, calendar: Calendar) {
        if let last = sends.indices.last, calendar.isDate(sends[last].first, inSameDayAs: now) {
            sends[last].count += 1
            sends[last].last = max(sends[last].last, now)
            return
        }
        sends.append(SendTally(id: UUID(), first: now, last: now, count: 1))
        if sends.count > Self.mostDays {
            let oldest = sends.removeFirst()
            sends[0].first = oldest.first
            sends[0].count += oldest.count
        }
    }
}

extension Vault {
    public var watchOn: Bool { policy.allows(.read, on: .watch) }

    /// The shopping list as the watch may have it: without anything on it marked Only me.
    public var shoppingForWatch: GroceryList {
        GroceryList(items: meals.list.items.filter { !onlyMe.isMarked(.listItem, $0.id.uuidString) })
    }

    /// What the small file outside the vault holds for the watch. Nil while it is off.
    public var lockScreenWatch: LockScreenWatch? { watchOn ? LockScreenWatch(app.watch) : nil }

    /// What went to the watch, on one line of the Sent log for each day (rule 1). A tally handed over twice takes its
    /// own place, so nothing is counted twice.
    public mutating func recordWatchSends(_ sends: [SendTally], calendar: Calendar) {
        let sources: [ConnectorID] = app.watch.shopping ? [.calendar, .checkIns, .meals] : [.calendar, .checkIns]
        for tally in sends {
            if ledger.contains(where: { line in line.host == WatchRules.destination && (line.tallies ?? []).contains { $0.id == tally.id } }) { continue }
            if let index = ledger.firstIndex(where: {
                $0.tallies != nil && $0.host == WatchRules.destination && calendar.isDate($0.date, inSameDayAs: tally.first)
            }) {
                ledger[index].tallies?.append(tally)
                ledger[index].date = max(ledger[index].date, tally.last)
                for source in sources where !ledger[index].sources.contains(source) { ledger[index].sources.append(source) }
            } else {
                var line = EgressRecord(date: tally.last, host: WatchRules.destination, purpose: "What your watch shows, straight to it",
                                        sources: sources, bytesSent: 0)
                line.tallies = [tally]
                record(line)
            }
        }
    }

    /// One send while Inglenook is unlocked, counted into the day's line.
    public mutating func recordWatchSend(at now: Date, calendar: Calendar) {
        if let index = ledger.firstIndex(where: {
            $0.tallies != nil && $0.host == WatchRules.destination && calendar.isDate($0.date, inSameDayAs: now)
        }), let last = ledger[index].tallies?.indices.last {
            ledger[index].tallies?[last].count += 1
            ledger[index].tallies?[last].last = now
            ledger[index].date = max(ledger[index].date, now)
        } else {
            recordWatchSends([SendTally(id: UUID(), first: now, last: now, count: 1)], calendar: calendar)
        }
    }
}

public enum WatchRules {
    /// Where a page goes, as the Sent log names it.
    public static let destination = "Your Apple Watch"

    static let mostRows = 5
    static let mostGlances = 32
    static let mostItems = 60
    static let mostAnswerCharacters = 600
    /// A shopping list last read this long ago isn't carried on to the watch any more.
    static let shoppingLasts: TimeInterval = 2 * 24 * 60 * 60

    // MARK: The page

    /// What the watch may show, from what the widget reads: the small file outside the vault and the calendar.
    /// - Parameters:
    ///   - on: Apple Watch is switched on in Inglenook.
    ///   - events: today's and tomorrow's, read as the widget reads them. Nil when iOS won't let them be read.
    ///   - shopping: the list, while Inglenook is unlocked. Nil while it is locked.
    ///   - last: the page the watch has, whose shopping list is carried on while Inglenook is locked.
    public static func page(on: Bool, settings: LockScreenSettings, events: [FamilyEvent]?, ledger: [CheckInLedger.Line] = [],
                            shopping: GroceryList? = nil, last: WatchPage? = nil, now: Date, calendar: Calendar) -> WatchPage {
        let today = calendar.startOfDay(for: now)
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: today),
              let end = calendar.date(byAdding: .day, value: 2, to: today) else { return WatchPage(made: now, expires: now, empty: .switchedOff) }
        guard on else { return WatchPage(made: now, expires: end, empty: .switchedOff) }
        guard settings.level != .off else { return WatchPage(made: now, expires: end, empty: .briefingOff) }
        guard let events else { return WatchPage(made: now, expires: end, empty: .noCalendar) }

        // Read outside the lock, so an Only me calendar isn't among them. Left out here too, in case one is.
        let shown = events.filter { !settings.onlyMe.contains($0.calendarID) }
        let leaveBy = LeaveByPlanner.times(fromLockScreen: settings.leaveBy, events: shown)
        var moments = changes(events: shown, leaveBy: leaveBy, midnight: tomorrow, from: now, until: end)
        var expires = end
        // Too many to send: the page runs out where they do, and never shows an old one.
        if moments.count > mostGlances {
            expires = moments[mostGlances]
            moments = Array(moments.prefix(mostGlances))
        }
        let glances = moments.compactMap { glance(at: $0, events: shown, leaveBy: leaveBy, settings: settings, calendar: calendar) }

        let list = shoppingItems(settings: settings, shopping: shopping, last: last, now: now)
        return WatchPage(made: now, expires: expires, glances: glances,
                         checkIns: checkIns(settings: settings, ledger: ledger, days: [today, tomorrow], calendar: calendar),
                         shopping: list?.items, shoppingRead: list?.read)
    }

    /// Now, and each later moment something starts, ends or can no longer be left for in time, with midnight.
    private static func changes(events: [FamilyEvent], leaveBy: [String: Date], midnight: Date, from now: Date, until end: Date) -> [Date] {
        var moments: Set<Date> = [midnight]
        for event in events where !event.isAllDay {
            moments.insert(event.start)
            moments.insert(event.end)
        }
        for leave in leaveBy.values { moments.insert(leave.addingTimeInterval(60)) }
        return [now] + moments.filter { $0 > now && $0 < end }.sorted()
    }

    /// The widget's own board at one moment, cut to what a watch has room for.
    private static func glance(at date: Date, events: [FamilyEvent], leaveBy: [String: Date], settings: LockScreenSettings,
                               calendar: Calendar) -> WatchPage.Glance? {
        guard let board = WidgetBoardBuilder.build(now: date, events: events, level: settings.level, calendar: calendar,
                                                   weekCycle: settings.weekCycle) else { return nil }
        let start = calendar.startOfDay(for: date)
        let dayStart = board.showsTomorrow ? (calendar.date(byAdding: .day, value: 1, to: start) ?? start) : start
        let dayEnd = calendar.date(byAdding: .day, value: 1, to: dayStart) ?? dayStart
        let ahead = events.filter { !$0.isAllDay && $0.start > date && $0.start >= dayStart && $0.start < dayEnd }
        let leaving = ahead.compactMap { leaveBy[$0.id] }.filter { $0 >= date }.min()

        var line = board.emptyNote ?? (board.eventCount == 1 ? "1 event" : "\(board.eventCount) events")
        if board.emptyNote == nil, board.clashCount > 0 { line += board.clashCount == 1 ? ", 1 clash" : ", \(board.clashCount) clashes" }
        // `listed` is empty at Counts only, so a title can't reach here by mistake.
        let rows = board.listed.prefix(mostRows).map { item in
            WatchPage.Row(time: item.time, title: item.title, who: item.person,
                          leave: leaveBy[item.id].flatMap { $0 >= date ? LeaveByPlanner.label($0, calendar: calendar) : nil },
                          clashes: item.clashes)
        }
        return WatchPage.Glance(
            from: date, weekday: board.weekday, day: board.dayNumber, tomorrow: board.showsTomorrow, line: line, events: board.eventCount,
            note: board.nextNote,
            leave: settings.level == .details ? nil : leaving.map { LeaveByPlanner.label($0, calendar: calendar) },
            soon: [leaving, ahead.map(\.start).min()].compactMap { $0 }.min(),
            rows: Array(rows), more: max(0, board.listed.count - mostRows + board.more))
    }

    private static func checkIns(settings: LockScreenSettings, ledger: [CheckInLedger.Line], days: [Date], calendar: Calendar) -> [WatchPage.CheckIn] {
        let stamps = Set(days.map { CheckInPlanner.stamp($0, calendar) })
        return (settings.checkIns ?? []).filter { item in
            stamps.contains(item.day) && !ledger.contains { $0.checkIn == item.checkIn && $0.day == item.day }
        }.map { item in
            WatchPage.CheckIn(checkIn: item.checkIn, day: item.day, from: item.from,
                              title: settings.level == .details ? item.title.map(BriefingBuilder.short) : nil)
        }
    }

    /// The things still to buy, by aisle as in a shop. Nil unless switched on, at Titles, times and names.
    private static func shoppingItems(settings: LockScreenSettings, shopping: GroceryList?, last: WatchPage?,
                                      now: Date) -> (items: [WatchPage.Item], read: Date)? {
        guard settings.level == .details, settings.watch?.shopping == true else { return nil }
        guard let shopping else {
            // Locked: what the watch has already, for as long as it is likely to be right.
            guard let last, let items = last.shopping, let read = last.shoppingRead, now < last.expires,
                  now.timeIntervalSince(read) < shoppingLasts else { return nil }
            return (items, read)
        }
        let aisles = Aisle.allCases
        let open = shopping.items.filter { !$0.ticked && !$0.isForNextShop(at: now) }
        let sorted = open.enumerated().sorted { one, other in
            let first = aisles.firstIndex(of: one.element.aisle) ?? aisles.count, second = aisles.firstIndex(of: other.element.aisle) ?? aisles.count
            return (first, one.offset) < (second, other.offset)
        }
        let items = sorted.prefix(mostItems).map { WatchPage.Item(id: $0.element.id.uuidString, name: BriefingBuilder.short($0.element.line)) }
        return (Array(items), now)
    }

    // MARK: What comes back

    /// Whether Done from the watch may be written to the ledger: only for a check-in outside the lock already, on the
    /// day it was pressed, as the widget's tick is.
    public static func mayTick(checkIn: String, day: String, at: Date, settings: LockScreenSettings, now: Date, calendar: Calendar) -> Bool {
        guard settings.level != .off, settings.watch != nil, at <= now.addingTimeInterval(60),
              CheckInPlanner.stamp(at, calendar) == day else { return false }
        return (settings.checkIns ?? []).contains { $0.checkIn == checkIn && $0.day == day }
    }

    /// The things to tick off the list. Only while the list is switched on for the watch, and never a thing that isn't
    /// on it, is ticked already or was added after the tap.
    public static func ticked(_ ticks: [WatchTick], in list: GroceryList, choices: WatchChoices) -> [UUID] {
        guard choices.shopping else { return [] }
        return ticks.compactMap { tick in
            guard let id = UUID(uuidString: tick.item), let item = list.items.first(where: { $0.id == id }),
                  !item.ticked, item.addedAt <= tick.at.addingTimeInterval(60) else { return nil }
            return id
        }
    }

    // MARK: A question

    /// The question, when the phone may answer it on the watch. That is only at Titles, times and names, only while the
    /// phone itself is unlocked, as Siri's "What's on today" needs, and only what's on or what's left to do, which
    /// plain code reads from the calendar and Reminders outside the lock. Nil for anything else, which waits on the
    /// phone: an answer from a brain, or from anything Inglenook keeps, never goes to the watch.
    public static func question(_ text: String, settings: LockScreenSettings, phoneUnlocked: Bool, now: Date, calendar: Calendar) -> DiaryQuestion? {
        guard phoneUnlocked, settings.level == .details, settings.watch != nil else { return nil }
        let names = Set(settings.personTags.values).union((settings.eventOwners ?? [:]).values)
        let people = Dictionary(uniqueKeysWithValues: names.map { ($0, [String]()) })
        guard let question = DiaryQuestion.read(text, people: people, now: now, calendar: calendar) else { return nil }
        if question.about == .toDo, !settings.remindersReadable { return nil }
        return question
    }

    public static func words(_ question: DiaryQuestion, events: [FamilyEvent], settings: LockScreenSettings, now: Date, calendar: Calendar) -> String {
        let shown = events.filter { !settings.onlyMe.contains($0.calendarID) }.map { event in
            var event = event
            event.title = BriefingBuilder.short(event.title)
            return event
        }
        let found = DiaryAnswer.events(question, in: shown, now: now, calendar: calendar)
        return cut(DiaryAnswer.words(question, events: found, now: now, calendar: calendar))
    }

    public static func words(_ question: DiaryQuestion, reminders: [FamilyReminder], settings: LockScreenSettings, now: Date, calendar: Calendar) -> String {
        let shown = reminders.filter { !settings.onlyMe.contains($0.listID) }.map { reminder in
            var reminder = reminder
            reminder.title = BriefingBuilder.short(reminder.title)
            return reminder
        }
        let found = DiaryAnswer.reminders(question, in: shown, calendar: calendar)
        return cut(DiaryAnswer.words(question, reminders: found, now: now, calendar: calendar))
    }

    private static func cut(_ words: String) -> String {
        words.count > mostAnswerCharacters ? String(words.prefix(mostAnswerCharacters - 1)) + "\u{2026}" : words
    }

    /// Words from the watch, as one short line. Nil when there are none.
    public static func said(_ text: String) -> String? {
        let line = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        return line.isEmpty ? nil : String(line.prefix(WatchAsk.mostCharacters))
    }

    // MARK: Settings

    /// What shows on the watch at a level, for its page in Settings.
    public static func shows(_ level: BriefingLevel) -> String {
        switch level {
        case .off: "Nothing shows on the watch while Notifications is Off."
        case .summary: "It shows counts, such as 3 events and Next at 17:00, when to leave, and that a check-in is waiting. No titles or names."
        case .details: "It shows what's next, when to leave and who it's for, the rest of today, and check-ins with Done."
        }
    }

    /// What never goes there, whatever is chosen: the same as for the Lock Screen, so a kind added there is here too.
    public static var never: [String] { NeverOutside.Kind.allCases.map(\.label) }
}
