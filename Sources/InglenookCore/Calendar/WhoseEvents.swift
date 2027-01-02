import Foundation

/// Whose events Calendar shows, chosen from the names over the day (Pip, 2 Jan 2027: one view, and a choice of whose
/// events). Everyone until someone is picked, and then only those picked, one person or several. It narrows the
/// screen and nothing else, and is never kept, so a day opened afresh has everything on it. Plain code, no brain (rule 12).
public struct WhoseEvents: Sendable, Equatable {
    /// One of the names over the day.
    public enum Choice: Sendable, Hashable, Identifiable {
        case everyone
        case person(String)
        /// What is in a calendar or a list that is no one's, which its row calls Everyone.
        case wholeFamily

        public var id: String {
            switch self {
            case .everyone: "everyone"
            case .person(let name): "person-\(name)"
            case .wholeFamily: "family"
            }
        }
    }

    /// Who is picked. Empty is everyone.
    public private(set) var picked: Set<Choice> = []

    public init() {}

    public var isEveryone: Bool { picked.isEmpty }

    /// The names to offer: everyone, each person in the order given, then the whole family. None with nobody to choose between.
    public static func choices(people: [String]) -> [Choice] {
        var names: [String] = []
        for name in people.map(ProfileText.oneLine) where !name.isEmpty && !names.contains(where: { ProfileText.isSame($0, name) }) { names.append(name) }
        return names.isEmpty ? [] : [.everyone] + names.map(Choice.person) + [.wholeFamily]
    }

    /// What is picked of those still offered, so a person taken out of the family never leaves the day empty.
    public func among(_ choices: [Choice]) -> WhoseEvents {
        var kept = self
        kept.picked.formIntersection(choices)
        return kept
    }

    public func isOn(_ choice: Choice) -> Bool { choice == .everyone ? isEveryone : picked.contains(choice) }

    /// A tap: on a name adds it or takes it off, and on Everyone takes them all off. With the last one off it is everyone again.
    public mutating func tap(_ choice: Choice) {
        if choice == .everyone { return picked = [] }
        if picked.remove(choice) == nil { picked.insert(choice) }
    }

    public func shows(_ event: FamilyEvent) -> Bool {
        guard !isEveryone else { return true }
        let people = event.people
        return people.isEmpty ? picked.contains(.wholeFamily) : people.contains(where: has)
    }

    public func shows(_ reminder: FamilyReminder) -> Bool {
        guard !isEveryone else { return true }
        guard let name = reminder.person, !ProfileText.oneLine(name).isEmpty else { return picked.contains(.wholeFamily) }
        return has(name)
    }

    /// A clash is someone's, so it shows with either of its events.
    public func shows(_ clash: Clash) -> Bool { shows(clash.first) || shows(clash.second) }

    /// "Ella", "Ella and Sam" or "Ella and the whole family", in the order offered. Nil for everyone.
    public func words(in choices: [Choice]) -> String? {
        let names = choices.filter { picked.contains($0) }.compactMap { choice -> String? in
            switch choice {
            case .everyone: nil
            case .person(let name): name
            case .wholeFamily: "the whole family"
            }
        }
        return names.isEmpty ? nil : EventRowStyle.list(names)
    }

    /// Those picked who have no calendar of their own, so that nothing can be theirs yet.
    public func withoutCalendar(in choices: [Choice], calendars: [String]) -> [String] {
        choices.compactMap { choice in
            guard case .person(let name) = choice, picked.contains(choice), !calendars.contains(where: { ProfileText.isSame($0, name) }) else { return nil }
            return name
        }
    }

    /// Whether a name on a calendar or a list is one of those picked, whatever its capitals, as People joins them.
    private func has(_ name: String) -> Bool {
        picked.contains { choice in
            if case .person(let person) = choice { ProfileText.isSame(person, name) } else { false }
        }
    }
}
