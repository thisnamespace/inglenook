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

    /// The names under the title of an event that may be for several people: "Sam and Ella", or
    /// "Everyone" when it is for no one in particular.
    public static func names(for event: FamilyEvent) -> String {
        let people = event.people
        return people.isEmpty ? everyone : list(people)
    }

    /// "Piano", "Piano and Swimming", "Piano, Swimming and Chess".
    public static func list(_ items: [String]) -> String {
        switch items.count {
        case 0: return ""
        case 1: return items[0]
        case 2: return "\(items[0]) and \(items[1])"
        default: return items.dropLast().joined(separator: ", ") + " and " + items[items.count - 1]
        }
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
        return "Clashes with \(list(titles))"
    }

    /// About how long the other title may be on a row before it is cut (design pass, 5.5).
    public static let shortTitleLength = 24

    /// The other event's title as a row on Today or the Board says it: up to its first comma, and
    /// then no longer than about `shortTitleLength` characters, cut at a space where there is one,
    /// with an ellipsis. "Vet, Percy's rabbit has her yearly check" is "Vet". The opened event and
    /// VoiceOver keep the whole title.
    public static func shortTitle(_ title: String) -> String {
        var text = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let comma = text.firstIndex(of: ",") {
            let head = text[..<comma].trimmingCharacters(in: .whitespacesAndNewlines)
            if !head.isEmpty { text = head }
        }
        guard text.count > shortTitleLength else { return text }
        let cut = text.prefix(shortTitleLength)
        // At a space, unless that leaves less than half: one long word is cut where it reaches the limit.
        if let space = cut.lastIndex(of: " "), cut.distance(from: cut.startIndex, to: space) >= shortTitleLength / 2 {
            return cut[..<space].trimmingCharacters(in: .whitespaces) + "\u{2026}"
        }
        return cut.trimmingCharacters(in: .whitespaces) + "\u{2026}"
    }

    /// The clash line as a row on Today or the Board shows it, each other title shortened:
    /// "Clashes with Vet". Nil when there is no clash. Say `clashLine` to VoiceOver.
    public static func shortClashLine(for event: FamilyEvent, in clashes: [Clash]) -> String? {
        let titles = clashing(with: event, in: clashes).map { shortTitle($0.title) }
        guard !titles.isEmpty else { return nil }
        return "Clashes with \(list(titles))"
    }
}
