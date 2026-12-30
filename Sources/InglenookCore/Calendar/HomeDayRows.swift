import Foundation

// The day on Home, a row for each thing, with what belongs to it inside its own row: what to take, what to sign, who
// is taking them, and tonight's dinner (30 Dec 2026). Worked out from what is read already, so nothing is kept.

/// Something an event needs, to tick off as it goes in the bag.
public struct HomeDayNeed: Sendable, Hashable, Identifiable {
    public let eventID: String
    /// As the family wrote it, with a capital: "PE kit", "Form to sign".
    public let name: String
    /// The day of the event, since a repeating one can keep its id.
    public let day: Date

    public var id: String { "\(eventID)/\(name)" }

    public init(eventID: String, name: String, day: Date) {
        self.eventID = eventID
        self.name = name.prefix(1).uppercased() + name.dropFirst()
        self.day = day
    }
}

/// Tonight's dinner, as a line in the day.
public struct HomeDinner: Sendable, Hashable {
    public let title: String
    /// "Out of the freezer by lunch", "Uses Sunday's roast chicken", or nil.
    public let note: String?
    /// One tap can put another dinner in its place: one dish for everyone.
    public let canSwap: Bool

    public init(title: String, note: String? = nil, canSwap: Bool) {
        self.title = title
        self.note = note
        self.canSwap = canSwap
    }
}

public enum HomeDayRow: Sendable, Hashable, Identifiable {
    case event(FamilyEvent, needs: [HomeDayNeed], taking: String?)
    case dinner(HomeDinner)

    public var id: String {
        switch self {
        case .event(let event, _, _): "event-\(event.id)"
        case .dinner: "dinner"
        }
    }
}

public enum HomeDayRows {
    /// The most things shown under one event. The event has the rest.
    public static let mostNeeds = 4
    /// Dinner goes after whatever starts before this.
    static let dinnerFrom = 18
    /// And it is over by this.
    static let dinnerUntil = 21

    /// What is on now or still to come, all day first and then by time, with dinner in its place.
    /// - Parameters:
    ///   - events: the day's own.
    ///   - needs: from `EventNeeds.needs`.
    ///   - people: the family's profiles, for who is a child.
    ///   - me: whose Home it is.
    public static func rows(_ events: [FamilyEvent], needs: [EventNeed] = [], people: [FamilyProfile] = [], me: String? = nil, dinner: HomeDinner? = nil,
                            now: Date, calendar: Calendar) -> [HomeDayRow] {
        let day = HomeDay(events, now: now)
        let left = day.rest.filter(\.isAllDay) + (([day.main].compactMap { $0 }) + day.rest.filter { !$0.isAllDay })
            .sorted { ($0.start, $0.title, $0.id) < ($1.start, $1.title, $1.id) }
        var rows = left.map { event -> HomeDayRow in
            let things = needs.first { $0.id == event.id }?.items ?? []
            return .event(event, needs: things.prefix(mostNeeds).map { HomeDayNeed(eventID: event.id, name: $0, day: calendar.startOfDay(for: event.start)) },
                          taking: taking(event, people: people, me: me))
        }
        if let dinner, calendar.component(.hour, from: now) < dinnerUntil {
            let place = left.firstIndex { !$0.isAllDay && $0.start > now && calendar.component(.hour, from: $0.start) >= dinnerFrom }
            rows.insert(.dinner(dinner), at: place ?? rows.count)
        }
        return rows
    }

    /// "Robin is taking Percy", where an event is for a child and a grown-up. "Robin and Sam" for two grown-ups. Nil for
    /// one person, who is the letter on the row already, and for everyone.
    public static func taking(_ event: FamilyEvent, people: [FamilyProfile], me: String?) -> String? {
        let names = event.people
        guard names.count > 1 else { return nil }
        func isChild(_ name: String) -> Bool { people.contains { $0.name == name && $0.stage == .child } }
        let children = names.filter(isChild), adults = names.filter { !isChild($0) }
        guard !children.isEmpty, !adults.isEmpty else { return EventRowStyle.list(names) }
        let who = EventRowStyle.list(children)
        if adults.count == 1, let one = adults.first { return one == me ? "You're taking \(who)" : "\(one) is taking \(who)" }
        return "\(EventRowStyle.list(adults)) are taking \(who)"
    }
}

/// What has been ticked off in the bag today. Only numbers that mean nothing outside this run of the app, so nothing
/// about an event is held while Inglenook is locked, and nothing is written anywhere. They go when iOS closes the app.
public struct KitTicks: Sendable, Equatable {
    private var done: Set<Int> = []

    public init() {}

    private static func number(_ need: HomeDayNeed) -> Int {
        // The seed is new each time the app starts.
        var hasher = Hasher()
        hasher.combine(need)
        return hasher.finalize()
    }

    public func isIn(_ need: HomeDayNeed) -> Bool { done.contains(Self.number(need)) }

    public mutating func set(_ need: HomeDayNeed, _ isIn: Bool) {
        if isIn { done.insert(Self.number(need)) } else { done.remove(Self.number(need)) }
    }
}
