import Foundation

/// The evening look at the day: what got done, what didn't and where it could go, what tomorrow
/// starts with, and what to get ready tonight. Plain code over what is read live, with no brain.
/// Nothing here is kept: it is worked out when the screen opens (rule 6).
public struct DayClose: Sendable, Equatable {
    /// To-dos ticked off today.
    public let done: Int
    /// To-dos due today or before and still open, as To do orders them.
    public let open: [FamilyReminder]
    /// Tomorrow's events, in the order they happen.
    public let tomorrow: [FamilyEvent]
    /// What tomorrow's events need, from facts the family has told Inglenook.
    public let needs: [EventNeed]

    /// Tomorrow's first event with a time.
    public var firstTomorrow: FamilyEvent? { tomorrow.first { !$0.isAllDay } }
}

public enum CloseTheDay {
    /// How many open to-dos the evening line names before it says "and 2 more".
    static let named = 3

    public static func build(reminders: [FamilyReminder], events: [FamilyEvent], facts: [MemoryItem],
                             people: [String] = [], now: Date, calendar: Calendar) -> DayClose {
        let board = ToDoBoardBuilder.build(now: now, reminders: reminders, calendar: calendar)
        let done = reminders.filter { $0.isDone && ($0.completed.map { calendar.isDate($0, inSameDayAs: now) } ?? false) }.count
        let next = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) ?? now
        let tomorrow = events.filter { calendar.isDate($0.start, inSameDayAs: next) }
            .sorted { ($0.start, $0.title) < ($1.start, $1.title) }
        return DayClose(done: done, open: board.items(.overdue) + board.items(.today), tomorrow: tomorrow,
                        needs: EventNeeds.needs(on: next, events: events, facts: facts, people: people, calendar: calendar))
    }

    /// Moving what is still open to tomorrow, for the person to confirm in one tap. A to-do that
    /// repeats is left where it is: moving one date would shift every date after it.
    public static func moves(_ close: DayClose, now: Date, calendar: Calendar) -> [RoughDayProposal.Move] {
        close.open.filter { $0.repeats == .never }.compactMap { reminder in
            RoughDay.tomorrow(for: reminder, now: now, calendar: calendar).map { RoughDayProposal.Move(reminder: reminder, to: $0) }
        }
    }

    /// The evening in a few lines, at the briefing's level. Counts only gives numbers and never a
    /// title or a name; nothing is said with the briefing off.
    public static func lines(_ close: DayClose, level: BriefingLevel, calendar: Calendar) -> [String] {
        switch level {
        case .off:
            return []
        case .summary:
            var lines = ["\(close.done) done today, \(close.open.count) still open."]
            if !close.tomorrow.isEmpty { lines.append("\(close.tomorrow.count) on tomorrow.") }
            if !close.needs.isEmpty { lines.append("\(close.needs.count) to get ready.") }
            return lines
        case .details:
            var lines = ["\(close.done) done today."]
            if !close.open.isEmpty {
                let titles = close.open.prefix(named).map(\.title).joined(separator: ", ")
                let more = close.open.count - min(close.open.count, named)
                lines.append("Still open: \(titles)" + (more > 0 ? ", and \(more) more." : "."))
            }
            if let first = close.firstTomorrow {
                let others = close.tomorrow.count - 1
                lines.append("Tomorrow starts with \(first.title) at \(BriefingBuilder.time(first.start, calendar))"
                             + (others > 0 ? ", then \(others) more." : "."))
            } else if !close.tomorrow.isEmpty {
                lines.append("Tomorrow: \(close.tomorrow.map(\.title).joined(separator: ", ")).")
            } else {
                lines.append("Nothing on tomorrow.")
            }
            if !close.needs.isEmpty {
                lines.append("To get ready tonight. " + close.needs.map(\.text).joined(separator: ". ") + ".")
            }
            return lines
        }
    }
}
