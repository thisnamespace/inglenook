import Foundation

// What to wear, bring, pay and sign, when to be there and where the time came from, as short lines in the event's
// own notes. They sit in the calendar and nowhere else, so both parents have them, Apple's Calendar shows them, and
// anyone can type or change one by hand. Inglenook reads them back live and keeps no copy (rule 6):
//
//     Wear: fairy outfit
//     Bring: a drink, a towel
//     Pay: £2
//     Sign: consent form
//     Be there by 09:45
//     Time from an email from bookings@museum.example.com, 3 December
//
// Where the words gave no time, the last line is "Read from an email from ..." in its place. Either one says that some
// of the event is somebody else's words (`isFromOthers`).

public enum EventLines {
    static let beThere = "Be there by"
    static let timeFrom = "Time from"
    static let readFrom = "Read from"

    /// The lines for an event's notes, or an empty string with nothing to say.
    /// - Parameter source: where the time came from: "an email from bookings@museum.example.com, 3 December".
    public static func text(_ details: DayDetails, source: String? = nil, calendar: Calendar) -> String {
        var lines = DayDetails.Kind.allCases.compactMap { kind -> String? in
            let items = details.items(kind)
            return items.isEmpty ? nil : "\(kind.label): \(items.joined(separator: ", "))"
        }
        if let by = details.beThereBy { lines.append("\(beThere) \(BriefingBuilder.time(by, calendar))") }
        if let source = source.map(oneLine), !source.isEmpty { lines.append("\(timeFrom) \(source)") }
        return lines.joined(separator: "\n")
    }

    /// An event's notes with these added: things join the line of their kind, each once, and a new time to be there
    /// or a new source takes the old one's place. Every other line stays as it was, in its order.
    /// - Parameter readFrom: where the words came from, for when they gave no time. A line about the time says it already.
    public static func adding(_ details: DayDetails, source: String? = nil, readFrom: String? = nil, to notes: String?, start: Date, isAllDay: Bool,
                              calendar: Calendar) -> String {
        let before = read(notes, start: start, isAllDay: isAllDay, calendar: calendar)
        var merged = before
        for kind in DayDetails.Kind.allCases { merged.add(details.items(kind), to: kind) }
        merged.beThereBy = details.beThereBy ?? before.beThereBy
        let kept = (notes ?? "").components(separatedBy: .newlines).filter { line in
            kindOf(line) == nil && !isBeThere(line) && !(source != nil && isSource(line)) && !((source ?? readFrom) != nil && isReadFrom(line))
        }
        let added = text(merged, source: source, calendar: calendar)
        let rest = kept.joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
        let words = source == nil && !kept.contains(where: { isSource($0) }) ? readFrom.map(oneLine) ?? "" : ""
        return [rest, added, words.isEmpty ? "" : "\(Self.readFrom) \(words)"].filter { !$0.isEmpty }.joined(separator: "\n")
    }

    /// Reads the lines back. Only a line that starts with one of the labels and a colon counts, so a note such as
    /// "Bring the grade 2 book" stays a note.
    public static func read(_ notes: String?, start: Date, isAllDay: Bool = false, calendar: Calendar) -> DayDetails {
        guard let notes, !notes.isEmpty else { return .none }
        var details = DayDetails.none
        for line in notes.prefix(CaptureReader.maxCharacters).split(whereSeparator: \.isNewline).map(String.init) {
            if let (kind, rest) = kindOf(line) {
                let items = rest.split(separator: ",").map { $0.trimmingCharacters(in: CharacterSet(charactersIn: " .;")) }
                    .filter { !$0.isEmpty }.map { String($0.prefix(DayDetails.longestItem)) }
                details.add(items, to: kind)
            } else if !isAllDay, details.beThereBy == nil, isBeThere(line),
                      let m = CaptureReader.match("(\\d{1,2})[:.](\\d{2})", in: line), let hour = m.int(1), let minute = m.int(2),
                      hour < 24, minute < 60,
                      let by = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start),
                      by < start, start.timeIntervalSince(by) <= ArriveBy.longest {
                details.beThereBy = by
            }
        }
        return details
    }

    /// Where the event's time came from, as its line says: "an email from bookings@museum.example.com, 3 December".
    public static func source(in notes: String?) -> String? {
        guard let line = (notes ?? "").split(whereSeparator: \.isNewline).map(String.init).first(where: isSource) else { return nil }
        let rest = line.trimmingCharacters(in: .whitespaces).dropFirst(timeFrom.count).trimmingCharacters(in: CharacterSet(charactersIn: " :."))
        return rest.isEmpty ? nil : rest
    }

    /// Whether an event's notes say that some of it was read from an email, or from something shared with Inglenook.
    public static func isFromOthers(_ notes: String?) -> Bool {
        (notes ?? "").split(whereSeparator: \.isNewline).map(String.init).contains { isSource($0) || isReadFrom($0) }
    }

    private static func kindOf(_ line: String) -> (DayDetails.Kind, String)? {
        guard let m = CaptureReader.match("^\\s*(wear|bring|pay|sign)\\s*:\\s*(.+?)\\s*$", in: line), let label = m.string(1)?.lowercased(),
              let kind = DayDetails.Kind(rawValue: label), let rest = m.string(2) else { return nil }
        return (kind, rest)
    }

    private static func isBeThere(_ line: String) -> Bool {
        CaptureReader.match("^\\s*be there by\\s*:?\\s*\\d{1,2}[:.]\\d{2}\\s*\\.?\\s*$", in: line) != nil
    }

    private static func isSource(_ line: String) -> Bool { CaptureReader.match("^\\s*time from\\s*:?\\s+\\S", in: line) != nil }

    private static func isReadFrom(_ line: String) -> Bool { CaptureReader.match("^\\s*read from\\s*:?\\s+(?:an email|something shared)\\b", in: line) != nil }

    private static func oneLine(_ text: String) -> String {
        String(text.split(whereSeparator: \.isNewline).joined(separator: " ").trimmingCharacters(in: .whitespaces).prefix(160))
    }
}

/// Where a time came from, in words for the line in an event's notes and for the card.
public enum TimeSource {
    /// "an email from bookings@museum.example.com, 3 December". The address, never the name on its own.
    public static func email(from address: String, on date: Date, calendar: Calendar) -> String {
        "an email from \(address), \(day(date, calendar))"
    }

    /// "something you shared, 3 December", for a letter, a screenshot or a message handed to Capture.
    public static func shared(on date: Date, calendar: Calendar) -> String { "something shared with Inglenook, \(day(date, calendar))" }

    /// The kind alone, for outside the lock, where no address goes: "an email", "something shared".
    public static func kindOnly(_ source: String) -> String {
        source.lowercased().hasPrefix("an email") ? "an email" : "something shared"
    }

    static func day(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "d MMMM"
        return formatter.string(from: date)
    }
}
