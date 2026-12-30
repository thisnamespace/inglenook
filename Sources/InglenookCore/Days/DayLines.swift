import Foundation

/// The short lines about a day that go outside the lock: in the morning notification, in the line about tomorrow and
/// to Siri. Worded at the briefing's level as every other title is, from what is read live, and never with an amount
/// or a security code (`NeverOutside`).
public enum DayLines {
    /// The most events one line names.
    static let mostNamed = 3

    /// What an event's own notes ask for, as it may be said outside: never a sum of money, and nothing of the notes
    /// but these lines.
    static func things(_ event: FamilyEvent, calendar: Calendar) -> [String] {
        let asked = EventLines.read(event.notes, start: event.start, isAllDay: event.isAllDay, calendar: calendar)
        guard !asked.things.isEmpty else { return [] }
        let details = EventLines.read(outside(event.notes ?? ""), start: event.start, isAllDay: event.isAllDay, calendar: calendar)
        func said(_ items: [String]) -> [String] {
            items.map(BriefingBuilder.short).filter { !$0.isEmpty && $0 != NeverOutside.withheld }
        }
        return said(details.wear) + said(details.bring) + (asked.pay.isEmpty ? [] : ["something to pay"])
            + said(details.sign).map { "\($0) to sign" }
    }

    /// The notes with what never goes outside taken out line by line, before a line is cut into things at its commas:
    /// "the door code, 4821" and "£1,250" are each one thing.
    private static func outside(_ notes: String) -> String {
        let spaced = String(notes.prefix(CaptureReader.maxCharacters))
            .replacingOccurrences(of: "(?<![0-9]),(?=[0-9])", with: ", ", options: .regularExpression)
        let lines = SecurityCodes.screen(spaced).text.split(whereSeparator: \.isNewline)
        return lines.map { NeverOutside.title(String($0)) }.joined(separator: "\n")
    }

    /// "To get ready: Ballet, fairy outfit. Swimming, a towel." A count at Counts only, and nil with nothing to say.
    public static func ready(_ events: [FamilyEvent], level: BriefingLevel, calendar: Calendar) -> String? {
        let asking = events.filter { !$0.cancelled && !$0.declined }.map { (event: $0, things: things($0, calendar: calendar)) }
            .filter { !$0.things.isEmpty }
        guard !asking.isEmpty else { return nil }
        switch level {
        case .off:
            return nil
        case .summary:
            return asking.count == 1 ? "1 thing to get ready" : "\(asking.count) things to get ready"
        case .details:
            let named = asking.prefix(mostNamed).map { "\(BriefingBuilder.short($0.event.title)), \(EventNeeds.few($0.things).joined(separator: ", "))" }
            let more = asking.count - named.count
            return "To get ready: " + named.joined(separator: ". ") + (more > 0 ? ". And \(more) more" : "")
        }
    }
}
