import Foundation

/// What an event's row shows beside its title (docs/design/components/EventRow.md): whose it is,
/// in which of the six person colours, and what it clashes with, said in words.
public enum EventRowStyle {
    /// The name shown for an event with no person tag.
    public static let everyone = "Everyone"

    /// The number of person colours, `person-1` to `person-6`.
    public static let colourCount = 6

    /// Which person colour, 1 to 6, an event's avatar takes. People are numbered in the order of
    /// `people` (the vault's, which is sorted), so the same family member keeps the same colour on
    /// every row and every screen. An event with no person tag, or a tag no longer in `people`,
    /// takes `person-6`, the colour for Everyone. A seventh person starts again at `person-1`.
    public static func colourSlot(for person: String?, among people: [String]) -> Int {
        guard let person, let index = people.firstIndex(of: person) else { return colourCount }
        return index % colourCount + 1
    }

    /// The letter on the avatar: the first letter of the person's name, in capitals. Nil for an
    /// event with no person tag, which shows a symbol for Everyone instead.
    public static func initial(for person: String?) -> String? {
        guard let name = person?.trimmingCharacters(in: .whitespacesAndNewlines),
              let first = name.first else { return nil }
        return String(first).uppercased()
    }

    /// The name under the title: the person's, or "Everyone".
    public static func name(for person: String?) -> String {
        let name = person?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty ? everyone : name
    }

    /// The events this one clashes with, in start order, each once.
    public static func clashing(with event: FamilyEvent, in clashes: [Clash]) -> [FamilyEvent] {
        var seen = Set<String>()
        var result: [FamilyEvent] = []
        for clash in clashes {
            let other: FamilyEvent
            if clash.first.id == event.id { other = clash.second }
            else if clash.second.id == event.id { other = clash.first }
            else { continue }
            if seen.insert(other.id).inserted { result.append(other) }
        }
        return result.sorted { ($0.start, $0.id) < ($1.start, $1.id) }
    }

    /// "Clashes with Piano", or "Clashes with Piano and Swimming". Nil when there is no clash.
    /// A clash is always said in words: the colour and symbol only support it.
    public static func clashLine(for event: FamilyEvent, in clashes: [Clash]) -> String? {
        let titles = clashing(with: event, in: clashes).map(\.title)
        guard !titles.isEmpty else { return nil }
        let list: String
        switch titles.count {
        case 1: list = titles[0]
        case 2: list = "\(titles[0]) and \(titles[1])"
        default: list = titles.dropLast().joined(separator: ", ") + " and " + titles[titles.count - 1]
        }
        return "Clashes with \(list)"
    }
}
