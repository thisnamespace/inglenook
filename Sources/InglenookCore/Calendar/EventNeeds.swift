import Foundation

/// What an event needs, from facts the family has told Inglenook: "Swimming needs kit, a towel and
/// £1". The fact sits in memory like any other, listed in What Inglenook knows, where it can be
/// changed or deleted (rule 6). Plain code matches it to tomorrow's events, so the evening before
/// Inglenook can say what to get ready. Lines in the event's own notes count too, such as "Wear: fairy
/// outfit" (`EventLines`), read live. No brain, and nothing is copied from the calendar.
public struct EventNeed: Sendable, Equatable, Identifiable {
    /// The event's id.
    public let id: String
    public let title: String
    /// "17:00", or nil for an all-day event.
    public let time: String?
    public let items: [String]

    /// "Swimming, 17:00: kit, a towel, £1".
    public var text: String {
        title + (time.map { ", \($0)" } ?? "") + ": " + EventNeeds.few(items).joined(separator: ", ")
    }
}

public enum EventNeeds {
    /// The most things one line names. A whole day out has a list of its own to tick, so the line only points at it.
    static let mostNamed = 4

    /// The first few things and how many more there are, for a line that is glanced at or heard.
    static func few(_ items: [String]) -> [String] {
        items.count > mostNamed ? Array(items.prefix(mostNamed)) + ["\(items.count - mostNamed) more"] : items
    }

    /// What a fact says something needs, or nil when it isn't that kind of fact.
    /// "Swimming needs kit, a towel and £1" gives ("swimming", ["kit", "a towel", "£1"]).
    public static func parse(_ fact: String) -> (subject: String, items: [String])? {
        guard let m = CaptureReader.match("^\\s*(.+?)\\s+needs?:?\\s+(.+?)[.!]?\\s*$", in: fact),
              let subject = m.string(1), let list = m.string(2) else { return nil }
        let items = list
            .replacingOccurrences(of: " and ", with: ", ", options: .caseInsensitive)
            .split(separator: ",")
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard !words(subject).isEmpty, !items.isEmpty else { return nil }
        return (subject.trimmingCharacters(in: .whitespaces), items)
    }

    /// What the events on one day need, in the order they happen. An event matches a fact when
    /// every word of the fact's subject is a word of the event's title, so "PE" matches "PE with
    /// Class 4" and not "Opera". Several facts for one event are joined, each thing once.
    /// A fact about a person, such as "Sam needs new shoes", is not about an event: with the
    /// family's names passed in, a subject that is only a name is left out.
    public static func needs(on day: Date, events: [FamilyEvent], facts: [MemoryItem], people: [String] = [],
                             calendar: Calendar) -> [EventNeed] {
        let names = Set(people.flatMap(words))
        let known = facts.compactMap { parse($0.text) }
            .map { (words: Set(words($0.subject)), items: $0.items) }
            .filter { !$0.words.isSubset(of: names) }
        return events
            .filter { calendar.isDate($0.start, inSameDayAs: day) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
            .compactMap { event -> EventNeed? in
                let title = Set(words(event.title))
                // First what the event's own notes ask for: "Wear: fairy outfit" (`EventLines`).
                var items = EventLines.read(event.notes, start: event.start, isAllDay: event.isAllDay, calendar: calendar).things
                for fact in known where fact.words.isSubset(of: title) {
                    for item in fact.items where !items.contains(where: { $0.caseInsensitiveCompare(item) == .orderedSame }) {
                        items.append(item)
                    }
                }
                guard !items.isEmpty else { return nil }
                return EventNeed(id: event.id, title: event.title,
                                 time: event.isAllDay ? nil : BriefingBuilder.time(event.start, calendar), items: items)
            }
    }

    /// The line for the evening before, at the briefing's level. Counts only says how many events
    /// need something and never which; nothing is said with the briefing off.
    public static func line(_ needs: [EventNeed], level: BriefingLevel) -> String? {
        guard !needs.isEmpty else { return nil }
        switch level {
        case .off:
            return nil
        case .summary:
            return needs.count == 1 ? "1 thing tomorrow needs getting ready" : "\(needs.count) things tomorrow need getting ready"
        case .details:
            return "For tomorrow. " + needs.map(\.text).joined(separator: ". ") + "."
        }
    }

    static func words(_ text: String) -> [String] {
        text.lowercased().split { !($0.isLetter || $0.isNumber) }.map { String($0) }
    }
}
