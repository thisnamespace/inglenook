import Foundation

// Something found in a letter, a screenshot or an email, held against the calendar. If the class is already there,
// what to wear goes on that event and not a second one; if the day, the time or the place differs, both are said,
// with where each came from, and nothing changes until the person's own Save (rule 4). Plain code (rule 12), over
// events read live and never kept (rule 6).

/// What was found, from Capture or from an email.
public struct FoundDay: Sendable, Equatable {
    public var title: String
    public var start: Date
    public var end: Date
    public var isAllDay: Bool
    public var person: String?
    public var details: DayDetails
    /// Where it came from: "an email from bookings@museum.example.com, 3 December" (`TimeSource`).
    public var source: String
    /// The words it was read from, for a time to be there by that needs the event's own start.
    public var words: String

    public init(title: String, start: Date, end: Date, isAllDay: Bool, person: String? = nil, details: DayDetails = .none,
                source: String, words: String = "") {
        self.title = title
        self.start = start
        self.end = end
        self.isAllDay = isAllDay
        self.person = person
        self.details = details
        self.source = source
        self.words = words
    }

    public init(_ draft: CaptureDraft, on date: Date, calendar: Calendar) {
        self.init(title: draft.title, start: draft.start, end: draft.end, isAllDay: draft.isAllDay, person: draft.person,
                  details: draft.details ?? .none, source: TimeSource.shared(on: date, calendar: calendar), words: draft.line)
    }

    public init(_ suggestion: MailSuggestion, calendar: Calendar) {
        self.init(title: suggestion.draft.cleanTitle, start: suggestion.draft.start, end: suggestion.draft.end, isAllDay: suggestion.draft.isAllDay,
                  person: suggestion.draft.person, details: suggestion.details,
                  source: TimeSource.email(from: suggestion.provenance.fromAddress, on: suggestion.sent ?? Date(), calendar: calendar),
                  words: suggestion.provenance.snippet)
    }
}

/// An event already in the calendar that this is about, and what the two disagree on.
public struct EventMatch: Sendable, Equatable {
    public enum Difference: String, Sendable, CaseIterable { case day, time, place }

    public var event: FamilyEvent
    public var differs: Set<Difference>
    /// What was found that isn't on the event yet.
    public var toAdd: DayDetails

    /// Nothing to add and nothing to change: it is in the calendar as it says.
    public var isSettled: Bool { differs.isEmpty && toAdd.isEmpty }
}

public enum EventMatcher {
    /// How far either side of the day found an event may be and still be the same thing, moved.
    public static let furthestDays = 28
    /// On one day, further apart than this and the times are taken for two different things.
    static let furthestHours = 4.0

    /// Words that say nothing about which thing it is.
    private static let general: Set<String> = [
        "the", "a", "an", "at", "on", "for", "of", "and", "to", "with", "in", "is", "be", "by", "from", "your", "our", "my", "their", "his", "her", "this", "next",
        "day", "date", "time", "visit", "trip", "class", "club", "lesson", "lessons", "session", "practice", "booking", "booked", "confirmation", "confirmed",
        "reminder", "update", "change", "changed", "moved", "new", "now", "will", "has", "been", "dress", "up", "wear", "bring", "please", "tickets", "ticket",
        "appointment", "re", "fwd", "news", "about", "special", "event", "starts", "start", "outfit", "costume", "fancy", "tomorrow", "today"
    ]

    /// The words in a title that say which thing it is. When every word is a general one, "Trip" is all there is.
    static func words(_ title: String, people: Set<String>) -> Set<String> {
        let all = Set(EventNeeds.words(title)).subtracting(people)
        let telling = all.subtracting(general)
        return telling.isEmpty ? all : telling
    }

    /// The event this is about, or nil. On the same day first, and then a one-off of the same name within four weeks,
    /// which is how a visit that has moved looks.
    /// - Parameter repeats: whether an event is one of a series. A weekly class on another day hasn't moved.
    public static func match(_ found: FoundDay, in events: [FamilyEvent], people: [String] = [], repeats: (FamilyEvent) -> Bool = { _ in false },
                             calendar: Calendar) -> EventMatch? {
        let names = Set(people.flatMap(EventNeeds.words))
        let wanted = words(found.title, people: names)
        guard !wanted.isEmpty else { return nil }
        let known = events.filter { !$0.cancelled && !$0.declined }.compactMap { event -> (event: FamilyEvent, same: Bool)? in
            let theirs = words(event.title, people: names)
            guard !theirs.isEmpty, theirs.isSubset(of: wanted) || wanted.isSubset(of: theirs) else { return nil }
            // Someone else's of the same name is not this one.
            if let person = found.person, !event.people.isEmpty, !event.isFor(person) { return nil }
            return (event, theirs == wanted)
        }
        let sameDay = known.filter { covers($0.event, found.start, calendar) }
            .filter { found.isAllDay || $0.event.isAllDay || $0.same || hours($0.event.start, found.start) <= furthestHours }
            .sorted { rank($0, found) < rank($1, found) }
        if let first = sameDay.first?.event {
            return EventMatch(event: first, differs: differences(found, first, sameDay: true, calendar: calendar), toAdd: missing(found, on: first, calendar: calendar))
        }
        let moved = known.filter { $0.same && days($0.event.start, found.start, calendar) <= furthestDays && !repeats($0.event) }
            .sorted { rank($0, found) < rank($1, found) }
        guard let first = moved.first?.event else { return nil }
        return EventMatch(event: first, differs: differences(found, first, sameDay: false, calendar: calendar), toAdd: missing(found, on: first, calendar: calendar))
    }

    private static func rank(_ item: (event: FamilyEvent, same: Bool), _ found: FoundDay) -> (Int, Double, String) {
        (item.same ? 0 : 1, abs(item.event.start.timeIntervalSince(found.start)), item.event.id)
    }

    private static func covers(_ event: FamilyEvent, _ day: Date, _ calendar: Calendar) -> Bool {
        let start = calendar.startOfDay(for: day)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return false }
        return event.start < end && (event.end > start || event.start >= start)
    }

    private static func hours(_ a: Date, _ b: Date) -> Double { abs(a.timeIntervalSince(b)) / 3600 }

    private static func days(_ a: Date, _ b: Date, _ calendar: Calendar) -> Int {
        abs(calendar.dateComponents([.day], from: calendar.startOfDay(for: a), to: calendar.startOfDay(for: b)).day ?? .max)
    }

    static func differences(_ found: FoundDay, _ event: FamilyEvent, sameDay: Bool, calendar: Calendar) -> Set<EventMatch.Difference> {
        var differs: Set<EventMatch.Difference> = []
        if !sameDay { differs.insert(.day) }
        // Only a time that was said: a letter with no time says nothing about the calendar's.
        if !found.isAllDay {
            let said = calendar.dateComponents([.hour, .minute], from: found.start), has = calendar.dateComponents([.hour, .minute], from: event.start)
            if event.isAllDay || said.hour != has.hour || said.minute != has.minute { differs.insert(.time) }
        }
        if let place = found.details.place, let theirs = event.location, !samePlace(place, theirs) { differs.insert(.place) }
        return differs
    }

    /// "Town Hall" and "Town Hall, 12 Mill Lane" are one place.
    static func samePlace(_ a: String, _ b: String) -> Bool {
        let first = Set(EventNeeds.words(a)).subtracting(["the"]), second = Set(EventNeeds.words(b)).subtracting(["the"])
        guard !first.isEmpty, !second.isEmpty else { return true }
        return first.isSubset(of: second) || second.isSubset(of: first)
    }

    /// What the words ask for that the event's notes don't say yet.
    static func missing(_ found: FoundDay, on event: FamilyEvent, calendar: Calendar) -> DayDetails {
        let there = EventLines.read(event.notes, start: event.start, isAllDay: event.isAllDay, calendar: calendar)
        var missing = DayDetails.none
        for kind in DayDetails.Kind.allCases {
            missing.add(found.details.items(kind).filter { item in !there.items(kind).contains { $0.caseInsensitiveCompare(item) == .orderedSame } }, to: kind)
        }
        let by = found.details.beThereBy ?? (event.isAllDay ? nil : ArriveBy.time(in: found.words, start: event.start, calendar: calendar))
        if by != there.beThereBy { missing.beThereBy = by }
        if (event.location ?? "").trimmingCharacters(in: .whitespaces).isEmpty { missing.place = found.details.place }
        return missing
    }

    // MARK: What the form opens with

    /// The event with what was found on it, for the form to open on: the lines in its notes, a place if it had none,
    /// and with `changing` the day, time and place found. The person's Save is what writes it.
    public static func draft(of match: EventMatch, with found: FoundDay, changing: Bool, calendar: Calendar) -> EventDraft {
        let event = match.event
        var draft = EventDraft(title: event.title, start: event.start, end: event.end, isAllDay: event.isAllDay, person: event.person,
                               location: event.location ?? "", notes: event.notes ?? "")
        var details = match.toAdd
        if let place = match.toAdd.place { draft.location = place }
        let before = event.beThereBy(calendar: calendar)
        if changing, !match.differs.isEmpty {
            let length = max(event.end.timeIntervalSince(event.start), 0)
            if match.differs.contains(.time), !found.isAllDay {
                draft.start = found.start
                draft.isAllDay = false
                draft.end = event.isAllDay ? found.end : found.start.addingTimeInterval(length)
            } else if match.differs.contains(.day) {
                draft.start = moved(event.start, to: found.start, calendar)
                draft.end = draft.start.addingTimeInterval(length)
            }
            if match.differs.contains(.place), let place = found.details.place { draft.location = place }
            // "Be there by" goes with the start it was for, unless the words gave a new one.
            if details.beThereBy == nil, let before { details.beThereBy = draft.start.addingTimeInterval(before.timeIntervalSince(event.start)) }
            if !draft.isAllDay, let by = ArriveBy.time(in: found.words, start: draft.start, calendar: calendar) { details.beThereBy = by }
        }
        let changedTime = changing && !match.differs.isDisjoint(with: [.day, .time])
        draft.notes = EventLines.adding(details, source: changedTime ? found.source : nil, readFrom: found.source,
                                        to: changedTime ? withoutBeThere(event.notes) : event.notes, start: draft.start, isAllDay: draft.isAllDay, calendar: calendar)
        return draft
    }

    /// The notes without their "Be there by" line, which was for the time being changed.
    private static func withoutBeThere(_ notes: String?) -> String? {
        notes.map { $0.components(separatedBy: .newlines).filter { CaptureReader.match("^\\s*be there by\\b", in: $0) == nil }.joined(separator: "\n") }
    }

    private static func moved(_ time: Date, to day: Date, _ calendar: Calendar) -> Date {
        let parts = calendar.dateComponents([.hour, .minute], from: time)
        return calendar.date(bySettingHour: parts.hour ?? 0, minute: parts.minute ?? 0, second: 0, of: day) ?? day
    }

    /// The form for a new event from what was found: its lines in the notes, and the place.
    public static func newDraft(_ draft: EventDraft, found: FoundDay, calendar: Calendar) -> EventDraft {
        var draft = draft
        if let place = found.details.place, (draft.location ?? "").isEmpty { draft.location = place }
        draft.notes = EventLines.adding(found.details, source: found.isAllDay ? nil : found.source, readFrom: found.source, to: draft.notes,
                                        start: draft.start, isAllDay: draft.isAllDay, calendar: calendar)
        return draft
    }

    // MARK: Words

    /// "Already in your Family calendar: Ballet, Saturday 16 January, 10:00."
    public static func alreadyLine(_ match: EventMatch, calendar: Calendar) -> String {
        "Already in your \(calendarName(match.event).map { $0 + " " } ?? "")calendar: \(match.event.title), \(when(match.event.start, isAllDay: match.event.isAllDay, calendar))."
    }

    /// Both, plainly, and where each came from. Nil when they agree.
    /// "Your Family calendar says Thursday 14 January, 10:00, from an email from a@b.example, 3 December. This says 10:30."
    public static func differenceLine(_ match: EventMatch, found: FoundDay, calendar: Calendar) -> String? {
        guard !match.differs.isEmpty else { return nil }
        let event = match.event
        let has = [match.differs.isDisjoint(with: [.day, .time]) ? nil : when(event.start, isAllDay: event.isAllDay, calendar),
                   match.differs.contains(.place) ? event.location : nil].compactMap { $0 }.joined(separator: ", at ")
        let start: String? = match.differs.contains(.day) ? when(found.start, isAllDay: found.isAllDay, calendar)
            : match.differs.contains(.time) ? BriefingBuilder.time(found.start, calendar) : nil
        let says = [start, match.differs.contains(.place) ? found.details.place : nil].compactMap { $0 }.joined(separator: ", at ")
        let from = EventLines.source(in: event.notes).map { ", from \($0)" } ?? ""
        return "Your \(calendarName(event).map { $0 + " " } ?? "")calendar says \(has)\(from). This says \(says), from \(found.source)."
    }

    /// "Family", for "your Family calendar". Nil for one with no name, or called just that.
    static func calendarName(_ event: FamilyEvent) -> String? {
        let name = event.calendarTitle.trimmingCharacters(in: .whitespaces)
        return name.isEmpty || name.lowercased().hasSuffix("calendar") ? nil : name
    }

    /// "Thursday 14 January, 10:00", or the day alone for all day.
    public static func when(_ date: Date, isAllDay: Bool, _ calendar: Calendar) -> String {
        NudgeBuilder.dayName(date, calendar) + (isAllDay ? "" : ", " + BriefingBuilder.time(date, calendar))
    }
}
