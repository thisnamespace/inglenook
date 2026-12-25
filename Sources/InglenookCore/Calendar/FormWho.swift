import Foundation

/// Who an event or a reminder is for, on the event and reminder forms. Nothing of it is kept: it
/// is read from the names given to calendars and lists in Settings, People and the walk-through,
/// so choosing a person picks their calendar, and choosing a calendar shows whose it is.
public enum FormWho: Hashable, Sendable {
    /// A calendar or list that is no one's, as Today and the Board call it.
    case everyone
    case person(String)

    /// "Everyone", or the person's name.
    public var label: String {
        switch self {
        case .everyone: EventRowStyle.everyone
        case .person(let name): name
        }
    }
}

/// Matches the Who row to the calendars (or Reminders lists) a form can save to.
public struct FormWhoMatcher: Sendable, Equatable {
    /// The people Who offers, each once, in the order given and then any other name a calendar has.
    public let people: [String]
    /// The calendar or list ids the form offers, in the order shown.
    public let calendarIDs: [String]
    /// Whose each calendar or list is, by id: the person tags in the vault.
    public let tags: [String: String]

    /// - Parameters:
    ///   - names: the family, in the order they were added.
    ///   - tags: the vault's person tags, calendar or list id to name.
    ///   - calendarIDs: the calendars or lists the form offers.
    public init(names: [String], tags: [String: String], calendarIDs: [String]) {
        var people: [String] = []
        let tagged = calendarIDs.compactMap { tags[$0] } + tags.values.sorted()
        for name in names + tagged {
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty, !people.contains(where: { Self.same($0, trimmed) }) else { continue }
            people.append(trimmed)
        }
        self.people = people
        self.calendarIDs = calendarIDs
        self.tags = tags
    }

    /// Everyone, then each person.
    public var choices: [FormWho] {
        [.everyone] + people.map(FormWho.person)
    }

    /// Whose a calendar is: the person its tag names, or Everyone when it has none.
    public func who(forCalendar id: String) -> FormWho {
        guard let tag = tags[id]?.trimmingCharacters(in: .whitespacesAndNewlines), !tag.isEmpty else { return .everyone }
        return .person(people.first { Self.same($0, tag) } ?? tag)
    }

    /// Who a name is, as the row offers it: the family's spelling, or Everyone for no name.
    public func who(named name: String?) -> FormWho {
        guard let name = name?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty else { return .everyone }
        return .person(people.first { Self.same($0, name) } ?? name)
    }

    /// The footer under Who when the person chosen has no calendar or list of their own here, so
    /// the form kept the one it had. `stayingIn` is that calendar's or list's name.
    public static func note(for who: FormWho, reminder: Bool, stayingIn: String) -> String {
        let place = reminder ? "list" : "calendar"
        let item = reminder ? "reminder" : "event"
        switch who {
        case .everyone:
            return "Every \(place) here is someone's, so the \(item) stays in \(stayingIn)."
        case .person(let name):
            return "\(name) has no \(place) of their own, so the \(item) stays in \(stayingIn). "
                + "Choose whose each \(place) is in Settings, People."
        }
    }

    /// The calendar to pick for `who`. The current one stays if it already matches, then the
    /// device's default if it matches (`preferred`), then the first that matches. Nil when none
    /// does: the person has no calendar of their own here, and the form keeps the one it has.
    public func calendar(for who: FormWho, current: String, preferred: String? = nil) -> String? {
        let matching = calendarIDs.filter { self.who(forCalendar: $0) == who }
        if matching.contains(current) { return current }
        if let preferred, matching.contains(preferred) { return preferred }
        return matching.first
    }

    private static func same(_ one: String, _ other: String) -> Bool {
        one.caseInsensitiveCompare(other) == .orderedSame
    }
}
