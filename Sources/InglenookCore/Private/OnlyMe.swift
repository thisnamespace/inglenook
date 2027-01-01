import Foundation

// Only me (Michael, 26 Dec 2026): presents and other private things, on this phone alone. An event or a
// reminder is private by the calendar or list it is in, one the user chose in Settings, such as a
// calendar called Private in their own iCloud account. Everything else is marked one at a time. What is
// private stays off the Board, the widget, the lock screen, Siri and anything handed to someone else,
// and never goes to a brain off the device or an AI app. Nothing says that something was left out.

/// Something Inglenook keeps that can be marked. Gift ideas and "Bought" need no mark: they are never
/// shared at all (`FamilyRules`).
public enum OnlyMeKind: String, Codable, Sendable, CaseIterable {
    case outing, fact, conversation, listItem

    public var label: String {
        switch self {
        case .outing: "Day out"
        case .fact: "Something Inglenook knows"
        case .conversation: "Conversation"
        case .listItem: "List item"
        }
    }
}

public struct OnlyMeMark: Codable, Sendable, Hashable, Identifiable {
    public var kind: OnlyMeKind
    /// The marked thing's own id, never its words.
    public var itemID: String
    /// The one linked adult it is hidden from, or nil for everyone.
    public var hiddenFrom: UUID?
    /// When to ask whether to share it, such as a birthday. It is never shared by itself.
    public var askAfter: Date?
    public var markedAt: Date

    public var id: String { kind.rawValue + ":" + itemID }

    public init(kind: OnlyMeKind, itemID: String, hiddenFrom: UUID? = nil, askAfter: Date? = nil, markedAt: Date = Date()) {
        self.kind = kind
        self.itemID = itemID
        self.hiddenFrom = hiddenFrom
        self.askAfter = askAfter
        self.markedAt = markedAt
    }
}

/// When someone is busy, and nothing else: what another adult sees of a private calendar, and of any
/// calendar that isn't shared with them, in the same words, so it never marks out a present.
public struct BusyTime: Codable, Sendable, Hashable {
    public var start: Date
    public var end: Date
    public static let label = "Busy"

    public init(start: Date, end: Date) {
        self.start = start
        self.end = end
    }
}

public struct OnlyMe: Codable, Sendable, Hashable {
    public static let most = 1000

    /// Calendars and reminder lists whose contents are Only me, by identifier.
    public var calendars: Set<String>
    public var marks: [OnlyMeMark]
    /// Whether another adult may see "Busy" for them once phones are linked. On to start with.
    public var showsBusy: Bool

    public init(calendars: Set<String> = [], marks: [OnlyMeMark] = [], showsBusy: Bool = true) {
        self.calendars = calendars
        self.marks = marks
        self.showsBusy = showsBusy
    }

    public static let none = OnlyMe()

    enum CodingKeys: String, CodingKey { case calendars, marks, showsBusy }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        calendars = (try? c.decodeIfPresent(Set<String>.self, forKey: .calendars)) ?? []
        marks = ((try? c.decodeIfPresent([Lenient<OnlyMeMark>].self, forKey: .marks)) ?? []).compactMap(\.value)
        showsBusy = (try? c.decodeIfPresent(Bool.self, forKey: .showsBusy)) ?? true
    }

    // MARK: Marks

    public func isMarked(_ kind: OnlyMeKind, _ itemID: String) -> Bool {
        marks.contains { $0.kind == kind && $0.itemID == itemID }
    }

    /// Whether this may go to one adult's phone. A mark whose date has passed still holds until the
    /// user says otherwise, so nothing is ever shared by itself.
    public func maySend(_ kind: OnlyMeKind, _ itemID: String, to adult: UUID) -> Bool {
        !marks.contains { $0.kind == kind && $0.itemID == itemID && ($0.hiddenFrom == nil || $0.hiddenFrom == adult) }
    }

    public mutating func set(_ mark: OnlyMeMark) {
        marks.removeAll { $0.id == mark.id }
        marks.append(mark)
        if marks.count > Self.most { marks.removeFirst(marks.count - Self.most) }
    }

    public mutating func clear(_ kind: OnlyMeKind, _ itemID: String) {
        marks.removeAll { $0.kind == kind && $0.itemID == itemID }
    }

    /// The marks to ask about now: "Share it, or keep it Only me?"
    public func toAskAbout(now: Date) -> [OnlyMeMark] {
        marks.filter { $0.askAfter.map { $0 <= now } ?? false }
    }

    // MARK: Events and reminders

    /// True when the event is only in private calendars.
    public func isPrivate(_ event: FamilyEvent) -> Bool {
        !calendars.isEmpty && event.inCalendars.allSatisfy { calendars.contains($0.calendarID) }
    }

    public func isPrivate(_ reminder: FamilyReminder) -> Bool { calendars.contains(reminder.listID) }

    /// The events other people may see. One that is in a shared calendar too stays, without its
    /// private copy, since whoever shares that calendar has it already.
    public func forOthers(_ events: [FamilyEvent]) -> [FamilyEvent] {
        guard !calendars.isEmpty else { return events }
        return events.compactMap { event in
            guard event.inCalendars.contains(where: { calendars.contains($0.calendarID) }) else { return event }
            let shared = event.inCalendars.filter { !calendars.contains($0.calendarID) }
            guard let first = shared.first else { return nil }
            var shown = event
            shown.id = first.id
            shown.calendarID = first.calendarID
            shown.calendarTitle = first.calendarTitle
            shown.person = first.person
            shown.calendarMayChange = first.mayChange
            shown.copies = shared.count > 1 ? shared : []
            // The private copy came first, so the notes and the place are its own: they stay with it.
            if calendars.contains(event.calendarID) {
                shown.notes = nil
                shown.location = nil
                shown.place = nil
            }
            return shown
        }
    }

    public func forOthers(_ reminders: [FamilyReminder]) -> [FamilyReminder] {
        calendars.isEmpty ? reminders : reminders.filter { !isPrivate($0) }
    }

    /// The times another adult sees as "Busy": timed events that take time, joined where they touch,
    /// with no title, place, calendar or count. None while it is switched off.
    public func busy(_ events: [FamilyEvent]) -> [BusyTime] {
        guard showsBusy else { return [] }
        var joined: [BusyTime] = []
        for event in events.filter({ isPrivate($0) && !$0.isAllDay && $0.takesTime }).sorted(by: { $0.start < $1.start }) {
            if let last = joined.last, event.start <= last.end {
                joined[joined.count - 1].end = max(last.end, event.end)
            } else {
                joined.append(BusyTime(start: event.start, end: event.end))
            }
        }
        return joined
    }

    /// Drops calendars and lists that this device has seen and that are gone from it. One marked on
    /// another device stays marked (`SeenHere`). Nothing is dropped when none could be read, since an
    /// account may only be signed out.
    public mutating func keepOnly(calendarIDs: Set<String>, seen: inout SeenHere) {
        guard !calendarIDs.isEmpty, !calendars.isDisjoint(with: calendarIDs) else { return }
        let gone = seen.gone(.calendar, named: calendars) { calendarIDs.contains($0) ? .here : .gone }
        calendars.subtract(gone)
        seen.forget(.calendar, gone)
    }
}

extension Vault {
    /// What Inglenook knows, for a brain: one marked Only me is for Apple's on-device model alone (`ContextGate`).
    public var memoryItems: [ContextItem] {
        memory.map { fact in
            var item = fact.contextItem
            item.onlyMe = onlyMe.isMarked(.fact, item.id)
            return item
        }
    }

    /// What Inglenook knows, for an AI app on the Mac: nothing marked Only me.
    public var memoryForOthers: [MemoryItem] {
        memory.filter { !onlyMe.isMarked(.fact, $0.contextItem.id) }
    }
}
