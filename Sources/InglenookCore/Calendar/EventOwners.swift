import Foundation

// Who an event is for, chosen on the event's screen when its calendar is no one's (Michael's
// decision under rule 6, 26 Dec 2026). Only the event's identifier, the day for one day of a
// repeating event, and the profile are kept: never its title, time or anything else of it, so it
// is not a copy of the calendar (rule 6's third test). Listed in Settings, What Inglenook knows,
// where it can be changed and deleted, and deleted once the event is gone.

/// One choice: this event, or this day of it, is for this person.
public struct EventOwner: Codable, Sendable, Hashable, Identifiable {
    public var id: UUID
    /// The event's identifier for all of it, or `EventOccurrenceRef.token` (identifier and day)
    /// for one day of a repeating event.
    public var event: String
    public var profile: FamilyProfile.ID
    /// When it was chosen, for What Inglenook knows.
    public var chosen: Date

    public init(id: UUID = UUID(), event: String, profile: FamilyProfile.ID, chosen: Date = Date()) {
        self.id = id
        self.event = event
        self.profile = profile
        self.chosen = chosen
    }

    public var reference: EventOccurrenceRef { EventOccurrenceRef(token: event) }

    /// True for one day of a repeating event; false for every day of it, or a one-off.
    public var isOneDay: Bool { reference.day != nil }
}

/// Every choice of who an event is for. Kept in the vault.
public struct EventOwners: Codable, Sendable, Equatable {
    public var entries: [EventOwner]

    public init(entries: [EventOwner] = []) {
        self.entries = entries
    }

    public static let none = EventOwners()

    /// The most kept: far more events than a family names by hand.
    public static let most = 500

    /// The choice that applies to an event read from the calendar: the one for its day first, then
    /// the one for all of it.
    public func entry(for eventID: String) -> EventOwner? {
        let ref = EventOccurrenceRef(token: eventID)
        if ref.day != nil, let day = entries.first(where: { $0.event == ref.token }) { return day }
        return entries.first { $0.event == ref.identifier }
    }

    /// Sets who an event is for. With `wholeSeries`, every day of it (and a one-off is always
    /// that); otherwise this day alone, which wins over a choice for the whole series.
    public mutating func set(_ profile: FamilyProfile.ID, for eventID: String, wholeSeries: Bool, now: Date = Date()) {
        let ref = EventOccurrenceRef(token: eventID)
        let key = wholeSeries ? ref.identifier : ref.token
        if wholeSeries {
            // All of it, so a day chosen on its own no longer says otherwise.
            entries.removeAll { $0.reference.identifier == ref.identifier }
        } else {
            entries.removeAll { $0.event == key }
        }
        entries.append(EventOwner(event: key, profile: profile, chosen: now))
        if entries.count > Self.most { entries.removeFirst(entries.count - Self.most) }
    }

    /// Takes away the choice that applies to an event: its day's if it has one, else the series'.
    public mutating func clear(for eventID: String) {
        guard let entry = entry(for: eventID) else { return }
        entries.removeAll { $0.id == entry.id }
    }

    public mutating func remove(_ id: EventOwner.ID) {
        entries.removeAll { $0.id == id }
    }

    /// After a delete from Inglenook. One day of a repeating event takes its own choice with it;
    /// a one-off, or this and every later day, takes every choice for that event's later days,
    /// and a one-off its whole entry.
    public mutating func forget(deleted eventID: String, span: EventSpan, repeats: Bool, calendar: Calendar = .current) {
        let ref = EventOccurrenceRef(token: eventID)
        guard repeats else {
            entries.removeAll { $0.reference.identifier == ref.identifier }
            return
        }
        switch span {
        case .thisEvent:
            entries.removeAll { $0.event == ref.token }
        case .futureEvents:
            let from = ref.searchCentre(calendar: calendar)
            entries.removeAll { entry in
                guard entry.reference.identifier == ref.identifier, let from,
                      let day = entry.reference.searchCentre(calendar: calendar) else { return false }
                return day >= from
            }
        }
    }

    /// Without the choices whose person's profile is gone, or whose event `isGone` says is no longer
    /// in the calendar. `isGone` answers false when it can't tell, such as with Calendars off.
    public func pruned(profiles: ProfileBook, isGone: (EventOccurrenceRef) -> Bool) -> EventOwners {
        EventOwners(entries: entries.filter { profiles.profile($0.profile) != nil && !isGone($0.reference) })
    }

    /// The events as read, each one whose calendar is no one's given to the person chosen for it.
    /// An event in several calendars gives the person to each copy with no one's name and a choice
    /// of its own. A calendar's person always wins: the choice is only for a calendar with none.
    public func applied(to events: [FamilyEvent], profiles: ProfileBook) -> [FamilyEvent] {
        guard !entries.isEmpty else { return events }
        return Self.applied(to: events) { id in
            guard let entry = entry(for: id), let profile = profiles.profile(entry.profile) else { return nil }
            let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            return name.isEmpty ? nil : name
        }
    }

    /// Each choice as the lock screen keeps it: the event's key (identifier, or identifier and day)
    /// to the person's name, so the widget, Siri and the background nudges give the event to them
    /// as Today does (Michael's yes to question 18, 26 Dec 2026). Never a title or a time.
    public func lockScreenNames(profiles: ProfileBook) -> [String: String] {
        var names: [String: String] = [:]
        for entry in entries {
            guard let profile = profiles.profile(entry.profile) else { continue }
            let name = profile.name.trimmingCharacters(in: .whitespacesAndNewlines)
            if !name.isEmpty { names[entry.event] = name }
        }
        return names
    }

    /// The person for an event from keys kept as `lockScreenNames` makes them: its day's first, then
    /// the whole series'.
    public static func name(for eventID: String, in names: [String: String]) -> String? {
        let ref = EventOccurrenceRef(token: eventID)
        if ref.day != nil, let day = names[ref.token] { return day }
        return names[ref.identifier]
    }

    /// The events with `name` giving the person for each one whose calendar is no one's.
    public static func applied(to events: [FamilyEvent], name: (String) -> String?) -> [FamilyEvent] {
        func unnamed(_ person: String?) -> Bool { (person?.trimmingCharacters(in: .whitespacesAndNewlines) ?? "").isEmpty }
        return events.map { event in
            var event = event
            if event.copies.isEmpty {
                if unnamed(event.person), let chosen = name(event.id) { event.person = chosen }
            } else {
                for index in event.copies.indices where unnamed(event.copies[index].person) {
                    if let chosen = name(event.copies[index].id) { event.copies[index].person = chosen }
                }
                event.person = event.copies.lazy.compactMap(\.person).first { !$0.isEmpty }
            }
            return event
        }
    }

    /// What What Inglenook knows says about one: "Sam, every day it repeats", "Sam, on 14 January".
    public static func scope(of entry: EventOwner, calendar: Calendar = .current) -> String {
        guard entry.isOneDay, let day = entry.reference.searchCentre(calendar: calendar) else {
            return "Every day of it"
        }
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE d MMMM"
        return "Only on \(formatter.string(from: day))"
    }
}
