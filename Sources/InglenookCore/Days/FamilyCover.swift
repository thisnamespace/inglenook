import Foundation

// Show the family as (asked for by Michael, 30 Dec 2026): an appointment that is yours alone shows the family only
// "Doctor", "Appointment", "Busy" or your own words. The real event stays in a calendar that is Only me, so
// everything that keeps those off the Board, the widget, notifications, the home and every brain off the device
// (`OnlyMe`) keeps this off too. The family's is a plain event of its own in the calendar they share: a name and a
// time, with no notes, no place and nothing that leads back. Inglenook keeps which stands in for which, by
// identifier, and never the real one's title, place or notes (rule 6).

public enum CoverName: Hashable, Sendable {
    case doctor, appointment, busy
    case own(String)

    /// What can be picked without typing.
    public static let choices: [CoverName] = [.doctor, .appointment, .busy]
    public static let longest = 40

    public var words: String {
        switch self {
        case .doctor: "Doctor"
        case .appointment: "Appointment"
        case .busy: BusyTime.label
        case .own(let text): String(ProfileText.oneLine(text).prefix(Self.longest))
        }
    }

    public init(words: String) {
        self = Self.choices.first { $0.words == words } ?? .own(words)
    }
}

/// One event of yours and the plain one the family sees in its place.
public struct FamilyCover: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    /// The real event, by `FamilyEvent.id`, and the calendar it is in. Never its title.
    public var event: String
    public var eventCalendar: String
    /// The real one is a day of a series, so the day in its id counts.
    public var isOneOfMany: Bool
    /// The plain event, and the calendar the family shares.
    public var copy: String
    public var calendar: String
    /// What the family sees.
    public var words: String
    /// The plain event's time, as Inglenook last wrote it.
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    /// The real one's start when the person said to leave the plain one where it is.
    public var leftAt: Date?

    public init(id: UUID = UUID(), event: String, eventCalendar: String, isOneOfMany: Bool = false, copy: String, calendar: String,
                words: String, start: Date, end: Date, isAllDay: Bool, leftAt: Date? = nil) {
        self.id = id
        self.event = event
        self.eventCalendar = eventCalendar
        self.isOneOfMany = isOneOfMany
        self.copy = copy
        self.calendar = calendar
        self.words = words
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.leftAt = leftAt
    }

    static func same(_ kept: String, _ id: String, byDay: Bool) -> Bool {
        if kept == id { return true }
        // A one-off's id carries its day, which changes when it moves: its identifier is what names it.
        return !byDay && EventOccurrenceRef(token: kept).identifier == EventOccurrenceRef(token: id).identifier
    }

    func covers(_ event: FamilyEvent) -> Bool { event.inCalendars.contains { Self.same(self.event, $0.id, byDay: isOneOfMany) } }
    func isCopy(_ id: String) -> Bool { Self.same(copy, id, byDay: false) }

    /// The plain event, made from what is kept here and nothing else.
    var plain: FamilyEvent {
        FamilyEvent(id: copy, title: words, start: start, end: end, isAllDay: isAllDay, calendarID: calendar)
    }
}

public struct FamilyCovers: Codable, Sendable, Hashable {
    public static let most = 200
    public private(set) var items: [FamilyCover]

    public init(items: [FamilyCover] = []) { self.items = items }

    enum CodingKeys: String, CodingKey { case items }

    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        items = ((try? c.decodeIfPresent([Lenient<FamilyCover>].self, forKey: .items)) ?? []).compactMap(\.value)
    }

    public func cover(for event: FamilyEvent) -> FamilyCover? { items.first { $0.covers(event) } }

    /// One for each event: a new one takes the old one's place.
    public mutating func set(_ cover: FamilyCover) {
        items.removeAll { $0.id == cover.id || FamilyCover.same($0.event, cover.event, byDay: $0.isOneOfMany) }
        items.append(cover)
        if items.count > Self.most { items.removeFirst(items.count - Self.most) }
    }

    public mutating func remove(_ id: FamilyCover.ID) { items.removeAll { $0.id == id } }

    /// Those long over are dropped: what is in both calendars stays as it is.
    public mutating func dropOld(now: Date) { items.removeAll { now.timeIntervalSince($0.end) > 30 * 86_400 } }

    /// Events as read, in two parts. `own` is for the person's own screens, where the plain one would be the same
    /// thing twice and a clash with itself. `shown` is the plain ones taken out, for everyone else.
    public func split(_ read: [FamilyEvent]) -> (own: [FamilyEvent], shown: [FamilyEvent]) {
        guard !items.isEmpty else { return (read, []) }
        let here = items.filter { cover in read.contains { cover.covers($0) } }
        guard !here.isEmpty else { return (read, []) }
        var own: [FamilyEvent] = [], shown: [FamilyEvent] = []
        for event in read {
            if let cover = here.first(where: { cover in cover.covers(event) }) {
                // Named the same since, the two were read as one: they are told apart by what is kept.
                if event.inCalendars.contains(where: { cover.isCopy($0.id) }) {
                    own.append(Self.without(cover, event))
                    if !shown.contains(where: { cover.isCopy($0.id) }) { shown.append(cover.plain) }
                } else {
                    own.append(event)
                }
            } else if here.contains(where: { $0.isCopy(event.id) }) {
                if !shown.contains(where: { $0.id == event.id }) { shown.append(event) }
            } else {
                own.append(event)
            }
        }
        return (own, shown)
    }

    /// An event read as one with the plain one, as the real one alone again.
    private static func without(_ cover: FamilyCover, _ event: FamilyEvent) -> FamilyEvent {
        let rest = event.inCalendars.filter { !cover.isCopy($0.id) }
        guard let first = rest.first else { return event }
        var mine = event
        mine.id = first.id
        mine.calendarID = first.calendarID
        mine.calendarTitle = first.calendarTitle
        mine.calendarMayChange = first.mayChange
        mine.person = first.person
        mine.copies = rest.count > 1 ? rest : []
        return mine
    }
}

extension Vault {
    /// The events other people may see, from everything that was read: nothing Only me, and in place of one shown to
    /// the family as something else, only that. The Board, the widget, notifications, the home, a day that is shared
    /// and an AI app all read this and never the events themselves.
    public func eventsForOthers(_ read: [FamilyEvent]) -> [FamilyEvent] {
        let covers = daysThatMatter.covers
        let (own, shown) = covers.split(read)
        // Held back even if its calendar isn't Only me any more, until the plain one is dealt with.
        let others = onlyMe.forOthers(own.filter { covers.cover(for: $0) == nil })
        return shown.isEmpty ? others : (others + shown).sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }
}

public enum CoverRules {
    /// Words that give nothing away, so your own words may have them too.
    private static let plainWords: Set<String> = ["doctor", "doctors", "appointment", "busy", "meeting", "away", "out", "call", "work", "private", "time",
                                                  "the", "and", "with", "for", "from", "day", "morning", "afternoon", "evening"]

    /// Why these words can't be shown for this event, or nil. The preset ones are only refused when that is what the
    /// event is called already.
    public static func problem(_ name: CoverName, for event: FamilyEvent) -> String? {
        let words = name.words
        guard !words.isEmpty else { return "Type what the family should see." }
        if SameEvent.tidied(words) == SameEvent.tidied(event.title) { return "That's what it's called already. Choose something else." }
        guard case .own = name else { return nil }
        let real = Set([event.title, event.location ?? "", event.notes ?? ""].flatMap(EventNeeds.words)).filter { $0.count > 2 }.subtracting(plainWords)
        guard let telling = EventNeeds.words(words).first(where: { real.contains($0) }) else { return nil }
        return "\u{201C}\(telling)\u{201D} is in the real one too, so it could give it away. Choose other words."
    }

    /// What goes in the family's calendar: a name and a time, and nothing else of the event.
    public static func draft(_ name: CoverName, for event: FamilyEvent) -> EventDraft {
        EventDraft(title: name.words, start: event.start, end: event.end, isAllDay: event.isAllDay, person: nil, location: "",
                   repeats: .never, alerts: [], notes: "")
    }

    /// What was found on looking for one of the two.
    public enum Seen: Sendable, Equatable {
        case here(start: Date, end: Date, isAllDay: Bool)
        case gone
        /// Its calendar isn't on this device, or can't be read, so nothing is done on a guess.
        case cantTell
    }

    public enum Step: Sendable, Equatable {
        case nothing
        /// Move the plain one to match: nobody has changed it since Inglenook wrote it.
        case move
        /// The two match again without Inglenook: only what is kept changes.
        case settled
        /// Someone changed the plain one too, so ask.
        case askToMove
        /// The real one has gone, was called off or isn't Only me any more. A delete always waits for a tap (rule 4).
        case askToRemove
        /// Someone took the plain one off: there is nothing to keep.
        case forget
    }

    /// - Parameter standsAlone: the real one was cancelled, or isn't in a calendar that is Only me.
    public static func step(_ cover: FamilyCover, real: Seen, copy: Seen, standsAlone: Bool = false) -> Step {
        let kept = Seen.here(start: cover.start, end: cover.end, isAllDay: cover.isAllDay)
        switch (real, copy) {
        case (.cantTell, _), (_, .cantTell): return .nothing
        case (_, .gone): return .forget
        case (.gone, .here): return .askToRemove
        case (.here(let start, _, _), .here):
            if standsAlone { return .askToRemove }
            if real == copy { return real == kept ? .nothing : .settled }
            if cover.leftAt == start { return .nothing }
            if copy == kept { return .move }
            // The real one hasn't moved: the family put theirs somewhere else on purpose.
            return real == kept ? .nothing : .askToMove
        }
    }
}
