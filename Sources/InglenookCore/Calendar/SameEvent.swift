import Foundation

// The same event in several calendars, shown once. Plain code, run as events are read, so Today,
// the Board, the widget, the briefing, Siri, Ask and clash checks all see one event. Nothing in a
// calendar changes, and nothing here is kept: the copies are read live with the event (rule 6).

/// One calendar's copy of an event that is in several.
public struct CalendarCopy: Sendable, Hashable, Identifiable {
    /// The copy's own event identifier, for a change or delete.
    public var id: String
    public var calendarID: String
    public var calendarTitle: String
    /// Whose the copy's calendar is, from its person tag.
    public var person: String?
    /// False in a read-only, subscribed or birthday calendar: Inglenook leaves that copy alone.
    public var mayChange: Bool

    public init(id: String, calendarID: String, calendarTitle: String, person: String? = nil, mayChange: Bool = true) {
        self.id = id
        self.calendarID = calendarID
        self.calendarTitle = calendarTitle
        self.person = person
        self.mayChange = mayChange
    }

    public init(of event: FamilyEvent) {
        self.init(id: event.id, calendarID: event.calendarID, calendarTitle: event.calendarTitle, person: event.person,
                  mayChange: event.calendarMayChange)
    }
}

extension FamilyEvent {
    /// Every calendar it is in, this one first. One, for an event in one calendar.
    public var inCalendars: [CalendarCopy] { copies.isEmpty ? [CalendarCopy(of: self)] : copies }

    /// True when the same event is in more than one calendar.
    public var hasCopies: Bool { copies.count > 1 }

    /// Everyone it is for, each once, in the order of its copies.
    public var people: [String] {
        var seen = Set<String>()
        return inCalendars.compactMap { copy in
            let name = copy.person?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            return !name.isEmpty && seen.insert(name).inserted ? name : nil
        }
    }

    /// Whether it is for this person, on any of its copies.
    public func isFor(_ person: String) -> Bool { people.contains(person) }

    /// The names of the calendars it is in, each once.
    public var calendarTitles: [String] {
        var seen = Set<String>()
        return inCalendars.map(\.calendarTitle).filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    /// The copies Inglenook may change or delete.
    public var changeableCopies: [CalendarCopy] { inCalendars.filter(\.mayChange) }

    /// The copies left as they are: read-only, subscribed or birthday calendars.
    public var fixedCopies: [CalendarCopy] { inCalendars.filter { !$0.mayChange } }

    /// The line the event's own screen shows when it has copies, or nil for one. Copies in the same
    /// calendar are an extra to remove, not a calendar each, so the line says so and points to Tidy.
    public var copiesLine: String? {
        guard hasCopies else { return nil }
        var calendars: [String] = []
        var twice: [String] = []
        for copy in inCalendars {
            let name = copy.calendarTitle.isEmpty ? "one calendar" : copy.calendarTitle
            if calendars.contains(name) {
                if !twice.contains(name) { twice.append(name) }
            } else {
                calendars.append(name)
            }
        }
        var line: String
        if calendars.count > 1 {
            line = "The same event is in \(calendars.count) calendars, so Inglenook shows it once."
            if changeableCopies.count > 1 { line += " Edit and Delete offer to change every copy Inglenook may change." }
        } else {
            line = "The same event is in \(calendars[0]) \(inCalendars.count == 2 ? "twice" : "\(inCalendars.count) times"), so Inglenook shows it once."
        }
        if !twice.isEmpty, calendars.count > 1 {
            line += " \(Recipients.list(twice)) \(twice.count == 1 ? "has" : "have") it more than once."
        }
        if !twice.isEmpty {
            line += " To remove the extra, use Tidy in the More menu on Today."
        }
        let fixed = Set(fixedCopies.map(\.calendarTitle).filter { !$0.isEmpty })
        let fixedNames = calendars.filter { fixed.contains($0) }
        if !fixedNames.isEmpty {
            line += " \(Recipients.list(fixedNames)) can't be changed from here."
        }
        return line
    }
}

public enum SameEvent {
    /// What makes two events the same: the title once tidied, all day or not, and the times. A
    /// timed event matches on the very same start and end, an all-day one on the same dates.
    public struct Key: Hashable, Sendable {
        let title: String
        let isAllDay: Bool
        let start: Int64
        let end: Int64
    }

    /// "  Christmas Day. " and "christmas day" are the same. Trimmed, spaces collapsed, case and
    /// accents set aside, punctuation dropped: the rule Tidy uses for duplicates.
    public static func tidied(_ title: String) -> String { DuplicateEvents.normalise(title) }

    public static func key(_ event: FamilyEvent, calendar: Calendar = .current) -> Key {
        if event.isAllDay {
            let first = day(event.start, calendar: calendar)
            // An all-day event ends at midnight after its last day, or a second before it.
            let last = event.end > event.start ? day(event.end.addingTimeInterval(-1), calendar: calendar) : first
            return Key(title: tidied(event.title), isAllDay: true, start: first, end: max(first, last))
        }
        return Key(title: tidied(event.title), isAllDay: false, start: seconds(event.start), end: seconds(event.end))
    }

    /// True when two events are copies of one: never a clash with each other.
    public static func isCopy(_ first: FamilyEvent, _ second: FamilyEvent, calendar: Calendar = .current) -> Bool {
        if first.id == second.id { return true }
        return key(first, calendar: calendar) == key(second, calendar: calendar) && samePlace(first.location, second.location)
    }

    /// The place once tidied, or nil when there is none.
    static func place(_ text: String?) -> String? {
        let tidy = tidied(text ?? "")
        return tidy.isEmpty ? nil : tidy
    }

    /// False only when both name a place and the places differ: Swimming at the leisure centre and
    /// Swimming at school, at the same time, are two events. One with no place may be a copy of either.
    static func samePlace(_ first: String?, _ second: String?) -> Bool {
        guard let first = place(first), let second = place(second) else { return true }
        return first == second
    }

    /// Splits events that share a key by their place: one group per place, and those with no place
    /// joining the first. One group when at most one place is named.
    static func splitByPlace<T>(_ members: [T], place location: (T) -> String?) -> [[T]] {
        var places: [String] = []
        var byPlace: [String: [T]] = [:]
        var placeless: [T] = []
        for member in members {
            if let name = place(location(member)) {
                if byPlace[name] == nil { places.append(name) }
                byPlace[name, default: []].append(member)
            } else {
                placeless.append(member)
            }
        }
        guard !places.isEmpty else { return [placeless] }
        var groups = places.map { byPlace[$0]! }
        groups[0] += placeless
        return groups
    }

    /// The events with each one shown once. A shown event is the copy Inglenook may change, if any,
    /// with every copy's calendar and person under `copies`. Events that differ in time stay apart.
    ///
    /// - Parameter hidden: calendars hidden in Inglenook, each with the calendar kept in its place
    ///   (`HolidayCalendars`). A hidden calendar's event goes only where the kept calendar has
    ///   the same event. One with no match in the kept calendar is always shown.
    public static func merge(_ events: [FamilyEvent], hidden: [String: String] = [:],
                             calendar: Calendar = .current) -> [FamilyEvent] {
        var order: [Key] = []
        var groups: [Key: [FamilyEvent]] = [:]
        for event in events {
            let key = key(event, calendar: calendar)
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append(event)
        }
        // The same title and times at two different places are two events, not copies.
        let shown = order.flatMap { splitByPlace(groups[$0]!, place: \.location) }.map { one($0, hidden: hidden) }
        guard !hidden.isEmpty else { return shown }
        return shown.filter { !coveredByKept($0, in: shown, hidden: hidden, calendar: calendar) }
    }

    /// One event for copies of the same one.
    static func one(_ members: [FamilyEvent], hidden: [String: String]) -> FamilyEvent {
        var all: [CalendarCopy] = []
        var seen = Set<String>()
        for member in members {
            for copy in member.inCalendars where seen.insert(copy.id).inserted { all.append(copy) }
        }
        // A hidden calendar's copy goes when the calendar kept in its place has one too.
        let calendars = Set(all.map(\.calendarID))
        let kept = all.filter { copy in
            guard let keeper = hidden[copy.calendarID] else { return true }
            return !calendars.contains(keeper)
        }
        let ordered = kept.sorted { a, b in
            (a.mayChange ? 0 : 1, a.calendarTitle, a.id) < (b.mayChange ? 0 : 1, b.calendarTitle, b.id)
        }
        guard members.count > 1 || ordered.count != all.count || !members[0].copies.isEmpty,
              let lead = ordered.first,
              var event = members.first(where: { $0.inCalendars.contains { $0.id == lead.id } }) else {
            return members[0]
        }
        // The lead copy's own fields: its id, title, calendar, place and notes.
        if event.id != lead.id {
            event.id = lead.id
            event.calendarID = lead.calendarID
            event.calendarTitle = lead.calendarTitle
            event.calendarMayChange = lead.mayChange
        }
        event.copies = ordered.count > 1 ? ordered : []
        event.person = ordered.lazy.compactMap(\.person).first(where: { !$0.isEmpty })
        // Someone else's words on any copy count for the event, so a brain's change waits (rule 4).
        event.fromOthers = members.contains(where: \.fromOthers)
        // Free only if every copy says so: one person's decline doesn't free another's copy.
        event.cancelled = members.allSatisfy(\.cancelled)
        event.declined = members.allSatisfy(\.declined)
        return event
    }

    /// True for an all-day event only in hidden calendars, when the calendar kept in their place
    /// has an all-day event on the same dates with much the same title: "Christmas" and "Christmas
    /// Day". Its words, all of them, are in the other title.
    static func coveredByKept(_ event: FamilyEvent, in shown: [FamilyEvent], hidden: [String: String],
                              calendar: Calendar) -> Bool {
        guard event.isAllDay else { return false }
        let keepers = event.inCalendars.map { hidden[$0.calendarID] }
        guard !keepers.isEmpty, keepers.allSatisfy({ $0 != nil }) else { return false }
        let wanted = Set(keepers.compactMap { $0 })
        let mine = key(event, calendar: calendar)
        let words = Set(mine.title.split(separator: " "))
        guard !words.isEmpty else { return false }
        return shown.contains { other in
            guard other.id != event.id, other.isAllDay,
                  other.inCalendars.contains(where: { wanted.contains($0.calendarID) }) else { return false }
            let theirs = key(other, calendar: calendar)
            guard theirs.start == mine.start, theirs.end == mine.end else { return false }
            let otherWords = Set(theirs.title.split(separator: " "))
            return !otherWords.isEmpty && (words.isSubset(of: otherWords) || otherWords.isSubset(of: words))
        }
    }

    private static func day(_ date: Date, calendar: Calendar) -> Int64 {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        // In steps: as one sum, Swift 6.2 on Linux gave up type-checking it.
        let year = parts.year ?? 0
        let month = parts.month ?? 0
        let day = parts.day ?? 0
        return Int64(year * 10_000 + month * 100 + day)
    }

    private static func seconds(_ date: Date) -> Int64 { Int64(date.timeIntervalSinceReferenceDate.rounded()) }
}

/// Subscribed calendars that hold much the same events, such as three holiday calendars for one
/// country. Inglenook uses one and hides the rest in Inglenook only: nothing in Calendar changes.
public enum HolidayCalendars {
    /// At least this many shared events, and at least this share of the smaller calendar's.
    public static let minimumShared = 2
    public static let minimumShare = 0.5

    /// Hidden calendar to the one kept in its place. The one kept has the most events in the
    /// range, then comes first by name. Only subscribed or birthday calendars Inglenook can't
    /// change are compared, never the family's own.
    /// - Parameter events: events read from those calendars over a year or so, not yet merged.
    /// - Parameter personTags: calendar identifier to person, from the vault.
    public static func choose(_ calendars: [TidyCalendar], events: [FamilyEvent], personTags: [String: String] = [:],
                              calendar: Calendar = .current) -> [String: String] {
        let candidates = calendars.filter { ($0.isSubscribed || $0.isBirthday) && !$0.mayChangeContents }
        guard candidates.count > 1 else { return [:] }
        // A calendar the family gave a person to is theirs: it may be kept, never hidden by itself.
        let tagged = Set(personTags.keys)
        var keys: [String: Set<SameEvent.Key>] = [:]
        for event in events { keys[event.calendarID, default: []].insert(SameEvent.key(event, calendar: calendar)) }
        let ordered = candidates.sorted { a, b in
            let (ca, cb) = (keys[a.id]?.count ?? 0, keys[b.id]?.count ?? 0)
            if ca != cb { return ca > cb }
            let byName = a.title.localizedStandardCompare(b.title)
            return byName != .orderedSame ? byName == .orderedAscending : a.id < b.id
        }
        var result: [String: String] = [:]
        var keepers = Set<String>()
        for keeper in ordered where result[keeper.id] == nil {
            let theirs = keys[keeper.id] ?? []
            guard !theirs.isEmpty else { continue }
            for other in ordered where other.id != keeper.id && result[other.id] == nil && !keepers.contains(other.id)
                && !tagged.contains(other.id) {
                let mine = keys[other.id] ?? []
                let shared = mine.intersection(theirs).count
                let smaller = min(mine.count, theirs.count)
                if shared >= minimumShared, smaller > 0, Double(shared) >= minimumShare * Double(smaller) {
                    result[other.id] = keeper.id
                }
            }
            if result.values.contains(keeper.id) { keepers.insert(keeper.id) }
        }
        return result
    }
}

/// The family's choice of calendars hidden in Inglenook. Kept in the vault and listed in Settings,
/// Calendars, each with Show again (rule 6). Only calendar identifiers: never a title or an event.
/// A display preference, not something learned, so it has no learning switch (confirmed by Michael,
/// 26 Dec 2026). The same identifiers go in `LockScreenSettings` for the widget, Siri and nudges.
public struct HiddenCalendars: Codable, Sendable, Hashable {
    /// Hidden calendar to the calendar kept in its place.
    public var hidden: [String: String]
    /// Calendars the family showed again. Inglenook never hides these by itself again.
    public var shownAgain: Set<String>
    /// The calendars the one note is about, until it is put away or undone. Empty once told.
    public var toTell: [String]

    public init(hidden: [String: String] = [:], shownAgain: Set<String> = [], toTell: [String] = []) {
        self.hidden = hidden
        self.shownAgain = shownAgain
        self.toTell = toTell
    }

    public static let none = HiddenCalendars()

    /// Takes a fresh choice from `HolidayCalendars.choose`. A calendar already hidden stays as it
    /// is, one shown again stays shown, and a kept calendar is never hidden. What is newly hidden
    /// is added to the note. True when anything changed.
    @discardableResult
    public mutating func adopt(_ choice: [String: String]) -> Bool {
        var added: [String] = []
        for (id, keeper) in choice.sorted(by: { $0.key < $1.key }) {
            guard hidden[id] == nil, !shownAgain.contains(id), hidden[keeper] == nil,
                  !hidden.values.contains(id) else { continue }
            hidden[id] = keeper
            added.append(id)
        }
        toTell += added.filter { !toTell.contains($0) }
        return !added.isEmpty
    }

    /// Show again, from Settings: the calendar's events are back in Inglenook, and it stays shown.
    public mutating func showAgain(_ id: String) {
        hidden[id] = nil
        shownAgain.insert(id)
        toTell.removeAll { $0 == id }
    }

    /// Undo, on the note: every calendar it told of is shown again.
    public mutating func undoNote() {
        for id in toTell { showAgain(id) }
        toTell = []
    }

    /// The note is put away.
    public mutating func told() { toTell = [] }

    /// Drops calendars no longer on the device, from both lists.
    public mutating func keepOnly(_ calendarIDs: Set<String>) {
        hidden = hidden.filter { calendarIDs.contains($0.key) && calendarIDs.contains($0.value) }
        shownAgain = shownAgain.intersection(calendarIDs)
        toTell = toTell.filter { hidden[$0] != nil }
    }
}
