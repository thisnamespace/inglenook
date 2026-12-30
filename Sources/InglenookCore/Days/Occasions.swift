import Foundation

/// Days with something to get ready long before: a birthday wants a card and a present, World Book Day an outfit. The
/// week Inglenook reads is too short for either, so these are looked for three weeks ahead and said once in the
/// morning, as early as that kind needs, and on Home until they are sorted. Plain code on the event's own title.
public struct Occasion: Sendable, Equatable, Identifiable {
    public enum Kind: String, Sendable, CaseIterable {
        case birthday, anniversary, dressUp, giving

        /// How many days before it is said.
        public var lead: Int {
            switch self {
            case .birthday, .anniversary: 14
            case .dressUp: 10
            case .giving: 7
            }
        }

        /// What there is to do about it.
        public var needs: String {
            switch self {
            case .birthday, .giving: "Time for a card and a present."
            case .anniversary: "Time for a card."
            case .dressUp: "Time to sort an outfit."
            }
        }
    }

    public var kind: Kind
    public var title: String
    /// The start of its day.
    public var date: Date
    /// A one-way hash of the title and the day, so what is kept of a sorted one says nothing.
    public var id: String
}

public enum Occasions {
    /// How far ahead the calendar is read for these: the longest lead, and the week of mornings that are planned at once.
    public static let readAhead = 22

    private static let dressing = "\\b(?:world book day|dress[- ]?up|fancy dress|costumes?|non[- ]uniform|own clothes|mufti|children in need|comic relief|red nose day|pyjama day|christmas jumper|halloween|odd socks)\\b"
    private static let giving = "\\b(?:mother'?s'? day|mothering sunday|father'?s'? day|valentine'?s|christening|wedding|baby shower|party)\\b"
    private static let notGiving = "\\b(?:party wall|third party|political party|plan(?:ning)?|venue|fair|meeting|fitting|rehearsal)\\b"

    public static func kind(of event: FamilyEvent, birthdayCalendarIDs: Set<String> = []) -> Occasion.Kind? {
        guard event.takesTime else { return nil }
        if NudgeBuilder.isBirthday(event, birthdayCalendarIDs: birthdayCalendarIDs) { return .birthday }
        let title = event.title.replacingOccurrences(of: "\u{2019}", with: "'")
        func says(_ pattern: String) -> Bool { CaptureReader.match(pattern, in: title) != nil }
        if says("\\banniversary\\b") { return .anniversary }
        if says(dressing) { return .dressUp }
        return says(giving) && !says(notGiving) ? .giving : nil
    }

    static func id(_ event: FamilyEvent, _ calendar: Calendar) -> String {
        NudgeBuilder.key("occasion", SameEvent.tidied(event.title), NudgeBuilder.stamp(event.start, calendar))
    }

    /// The ones to act on now, soonest first: from their lead until the day before, and not those sorted already.
    public static func toSort(_ events: [FamilyEvent], birthdayCalendarIDs: Set<String> = [], settled: Set<String> = [], now: Date,
                              calendar: Calendar) -> [Occasion] {
        var seen = settled
        return events.sorted { ($0.start, $0.id) < ($1.start, $1.id) }.compactMap { event in
            guard let kind = Self.kind(of: event, birthdayCalendarIDs: birthdayCalendarIDs), let days = Self.days(to: event.start, from: now, calendar),
                  (1...kind.lead).contains(days) else { return nil }
            let id = Self.id(event, calendar)
            guard seen.insert(id).inserted else { return nil }
            return Occasion(kind: kind, title: event.title, date: calendar.startOfDay(for: event.start), id: id)
        }
    }

    /// "Gran's birthday is in 2 weeks, on Thursday 28 January. Time for a card and a present."
    public static func line(_ occasion: Occasion, now: Date, calendar: Calendar) -> String {
        "\(occasion.title) is \(when(occasion, now: now, calendar)). \(occasion.kind.needs)"
    }

    private static func when(_ occasion: Occasion, now: Date, _ calendar: Calendar) -> String {
        let days = Self.days(to: occasion.date, from: now, calendar) ?? 0
        if days == 1 { return "tomorrow" }
        let away = days % 7 == 0 ? (days == 7 ? "in a week" : "in \(days / 7) weeks") : "in \(days) days"
        return "\(away), on \(NudgeBuilder.dayName(occasion.date, calendar))"
    }

    /// The morning's line, on the one morning that is its lead, so it is said once and never each day (rule 10 for the
    /// level: a count and no title at Counts only).
    public static func outside(on day: Date, events: [FamilyEvent], birthdayCalendarIDs: Set<String> = [], level: BriefingLevel, calendar: Calendar) -> String? {
        let due = toSort(events, birthdayCalendarIDs: birthdayCalendarIDs, now: day, calendar: calendar)
            .filter { days(to: $0.date, from: day, calendar) == $0.kind.lead }
        guard let first = due.first else { return nil }
        switch level {
        case .off:
            return nil
        case .summary:
            return due.count == 1 ? "1 occasion coming up to get ready for" : "\(due.count) occasions coming up to get ready for"
        case .details:
            let more = due.count > 1 ? " And \(due.count - 1) more." : ""
            return "\(BriefingBuilder.short(first.title)) is \(when(first, now: day, calendar)). \(first.kind.needs)\(more)"
        }
    }

    private static func days(to date: Date, from now: Date, _ calendar: Calendar) -> Int? {
        calendar.dateComponents([.day], from: calendar.startOfDay(for: now), to: calendar.startOfDay(for: date)).day
    }
}
