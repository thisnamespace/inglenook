import Foundation

/// The plan under the night's sentence, once Home has gone quiet (agreed 1 Jan 2027): the day it is about, with what
/// each thing needs. Tomorrow until midnight, and in the small hours the day that is coming. With nothing on then, the
/// next thing in the week. To-dos and the other cards stay behind "The rest of Home".
/// Plain code on what is already read, so nothing is kept.
public struct HomeNight: Sendable, Equatable {
    public enum Kind: Sendable, Equatable { case today, tomorrow, comingUp }

    public let kind: Kind
    public let day: Date
    public let rows: [HomeDayRow]

    /// The events on the rows, in order.
    public var events: [FamilyEvent] {
        rows.compactMap { if case .event(let event, _, _) = $0 { event } else { nil } }
    }

    /// Nil when nothing is coming.
    /// - Parameters:
    ///   - events: every event Home may show, as held for the week.
    ///   - needs: what each of a day's events needs, from `EventNeeds.needs`.
    public init?(events: [FamilyEvent], people: [FamilyProfile] = [], me: String? = nil, now: Date, calendar: Calendar,
                 needs: (Date, [FamilyEvent]) -> [EventNeed] = { _, _ in [] }) {
        let isSmallHours = HomeMoment.minutes(now, calendar) < HomeMoment.morningFrom
        let days = WeekStrip.days(from: now, calendar: calendar).enumerated().dropFirst(isSmallHours ? 0 : 1)
        let next = days.lazy.map { index, day in (index: index, day: day, on: Self.coming(events, on: day, now: now, calendar: calendar)) }
            .first { !$0.on.isEmpty }
        guard let next else { return nil }
        let isNextDay = next.index == (isSmallHours ? 0 : 1)
        kind = !isNextDay ? .comingUp : isSmallHours ? .today : .tomorrow
        day = next.day
        // As the day will stand when it starts, or now if it has.
        let all = HomeDayRows.rows(next.on, needs: needs(next.day, next.on), people: people, me: me,
                                   now: max(now, calendar.startOfDay(for: next.day)), calendar: calendar)
        rows = isNextDay ? all : Array(all.prefix(1))
    }

    /// What takes time on a day and isn't over, without what only runs on into it from the night before.
    private static func coming(_ events: [FamilyEvent], on day: Date, now: Date, calendar: Calendar) -> [FamilyEvent] {
        let start = calendar.startOfDay(for: day), midday = start.addingTimeInterval(12 * 3_600)
        return WeekStrip.events(events, on: start, calendar: calendar).filter {
            $0.takesTime && ($0.isAllDay || ($0.end > now && ($0.start >= start || $0.end > midday)))
        }
    }
}
