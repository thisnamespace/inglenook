import Foundation

/// "Is this week possible?": the next seven days' to-dos added up beside what is on, so a day
/// that can't work shows before it arrives. Plain counting, with no brain.
///
/// It says what is there and never how much time is free: Inglenook can't see work, school runs
/// or sleep, so any figure for free time would be made up. How long a to-do takes comes from Sit
/// with me, once it has enough sessions to say (`SitPatterns`); anything else is counted at
/// `WeekShapeRules.usualMinutes`, and the line says how many were.
public struct WeekShape: Sendable, Equatable {
    public struct Day: Sendable, Equatable, Identifiable {
        /// The start of the day.
        public let day: Date
        public let toDos: Int
        /// The to-dos' minutes: learned where Sit with me knows, the usual figure otherwise.
        public let minutes: Int
        /// Events with a time on that day. All-day events aren't counted: they don't take a slot.
        public let events: Int
        public var id: Date { day }
    }

    public let days: [Day]
    /// How many to-dos were counted at the usual figure, because nothing is known about them.
    public let guessed: Int

    public var toDos: Int { days.reduce(0) { $0 + $1.toDos } }
    public var minutes: Int { days.reduce(0) { $0 + $1.minutes } }

    /// The day with the most to-do time, if any day has to-dos. Ties go to the day with more
    /// events, then the earlier day.
    public var heaviest: Day? {
        days.filter { $0.toDos > 0 }.max { ($0.minutes, $0.events, $1.day) < ($1.minutes, $1.events, $0.day) }
    }
}

public enum WeekShapeRules {
    /// What a to-do is counted at when Sit with me hasn't learned how long it takes.
    public static let usualMinutes = 30
    public static let days = 7

    /// - Parameter sessions: finished Sit with me sessions, for how long each task usually takes.
    public static func build(reminders: [FamilyReminder], events: [FamilyEvent], sessions: [SitSession] = [],
                             now: Date, calendar: Calendar) -> WeekShape {
        let today = calendar.startOfDay(for: now)
        let starts = (0..<days).compactMap { calendar.date(byAdding: .day, value: $0, to: today) }
        guard let last = starts.last, let end = calendar.date(byAdding: .day, value: 1, to: last) else {
            return WeekShape(days: [], guessed: 0)
        }
        var guessed = 0
        var perDay: [Date: (toDos: Int, minutes: Int)] = [:]
        for reminder in reminders where !reminder.isDone {
            guard let due = reminder.due, due < end else { continue }
            // What is already late still has to be done, so it counts on today.
            let day = max(calendar.startOfDay(for: due), today)
            let minutes: Int
            if let fact = SitPatterns.fact(for: reminder.title, in: sessions) {
                minutes = fact.takes
            } else {
                minutes = usualMinutes
                guessed += 1
            }
            let so = perDay[day] ?? (0, 0)
            perDay[day] = (so.toDos + 1, so.minutes + minutes)
        }
        let result = starts.map { day -> WeekShape.Day in
            let timed = events.filter { !$0.isAllDay && calendar.isDate($0.start, inSameDayAs: day) }.count
            return WeekShape.Day(day: day, toDos: perDay[day]?.toDos ?? 0, minutes: perDay[day]?.minutes ?? 0, events: timed)
        }
        return WeekShape(days: result, guessed: guessed)
    }

    /// The week in a few lines, at the briefing's level. Counts only gives numbers; the day's name
    /// is not a title or a person, so it is said at both levels. Nothing is said with the briefing
    /// off, or when the week has no to-dos.
    public static func lines(_ week: WeekShape, level: BriefingLevel, calendar: Calendar) -> [String] {
        guard level != .off, week.toDos > 0 else { return [] }
        var lines = ["The next \(days) days: \(count(week.toDos)), about \(length(week.minutes))."]
        if let heaviest = week.heaviest, week.days.filter({ $0.toDos > 0 }).count > 1 {
            var line = "\(weekday(heaviest.day, calendar)) has the most: \(count(heaviest.toDos)), about \(length(heaviest.minutes))"
            if heaviest.events > 0 { line += ", on a day with \(heaviest.events) \(heaviest.events == 1 ? "event" : "events")" }
            lines.append(line + ".")
        }
        if week.guessed > 0 {
            lines.append(week.guessed == week.toDos
                ? "Each is counted at \(usualMinutes) minutes: Inglenook hasn't learned how long any of them takes."
                : "\(week.guessed) \(week.guessed == 1 ? "is" : "are") counted at \(usualMinutes) minutes; the rest are from Sit with me.")
        }
        return lines
    }

    static func count(_ toDos: Int) -> String { toDos == 1 ? "1 to-do" : "\(toDos) to-dos" }

    /// "45 minutes", "2 hours", "2 hours 30 minutes".
    static func length(_ minutes: Int) -> String {
        let hours = minutes / 60, rest = minutes % 60
        if hours == 0 { return SitWithMe.minutes(rest) }
        let whole = hours == 1 ? "1 hour" : "\(hours) hours"
        return rest == 0 ? whole : "\(whole) \(SitWithMe.minutes(rest))"
    }

    static func weekday(_ date: Date, _ calendar: Calendar) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.locale = Locale(identifier: "en_GB")
        formatter.dateFormat = "EEEE"
        return formatter.string(from: date)
    }
}
