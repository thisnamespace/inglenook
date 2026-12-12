import Foundation

/// The Now view: what is on, the one thing to do, and what comes next, with the rest of the day
/// left out. Plain code, no brain (rule 12). Roadmap 8.7, from docs/plans/extra-support.md.
public struct NowFocus: Sendable, Equatable {
    /// The one thing to do: a check-in that is asking, or a to-do.
    public enum Task: Sendable, Equatable {
        case checkIn(CheckIn)
        case reminder(FamilyReminder)
    }

    /// The timed event on now. With two at once, the one that ends first.
    public var current: FamilyEvent?
    public var task: Task?
    /// The next timed event still to start today.
    public var next: FamilyEvent?

    public var isEmpty: Bool { current == nil && task == nil && next == nil }

    /// Picks from today only. The one thing is the check-in that has been asking longest: one
    /// whose first ask has come and that isn't put off until later. With none, it is the to-do
    /// due first among those overdue or due today; one with no time comes after those with one.
    public static func pick(events: [FamilyEvent], checkIns: [CheckIn], log: CheckInLog,
                            reminders: [FamilyReminder], now: Date, calendar: Calendar) -> NowFocus {
        let timed = events.filter { !$0.isAllDay }
        let current = timed.filter { $0.start <= now && $0.end > now }
            .min { ($0.end, $0.id) < ($1.end, $1.id) }
        let next = timed.filter { $0.start > now && calendar.isDate($0.start, inSameDayAs: now) }
            .min { ($0.start, $0.id) < ($1.start, $1.id) }

        let asking = checkIns.filter { checkIn in
            guard case .waiting(let laterUntil) = log.state(of: checkIn, on: now, now: now, calendar: calendar),
                  let first = checkIn.time(checkIn.start, on: now, calendar: calendar) else { return false }
            return first <= now && (laterUntil ?? now) <= now
        }.min { ($0.start, $0.id) < ($1.start, $1.id) }

        var task = asking.map(Task.checkIn)
        if task == nil, let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now)) {
            task = reminders.filter { reminder in
                guard !reminder.isDone, let due = reminder.due else { return false }
                return due < tomorrow
            }.min { first, second in
                // A day with no time sorts as the end of that day.
                func key(_ reminder: FamilyReminder) -> Date {
                    guard let due = reminder.due else { return .distantFuture }
                    if reminder.dueHasTime { return due }
                    return calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: due)) ?? due
                }
                return (key(first), first.id) < (key(second), second.id)
            }.map(Task.reminder)
        }
        return NowFocus(current: current, task: task, next: next)
    }
}

extension DayTimeline {
    /// "55 minutes left" for an event that is on now. Nil otherwise.
    public static func remaining(_ event: FamilyEvent, now: Date) -> String? {
        guard !event.isAllDay, event.start <= now, event.end > now else { return nil }
        let minutes = Int((event.end.timeIntervalSince(now) / 60).rounded(.up))
        return duration(minutes) + " left"
    }
}
