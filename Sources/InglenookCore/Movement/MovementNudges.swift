import Foundation

/// One nudge to move, ready to hand to iOS. It says the same at every briefing level, since it holds no
/// title, name or figure: Health can't be read while the phone is locked, so it never says how many.
public struct MovementNudge: Sendable, Hashable, Identifiable {
    /// `week` is a health plan's look back at the week (`PlanNudge`). `nextWeek` isn't about moving: it is the one
    /// question about next week (`NextWeekBook`), which needs the same things, fixed words and the room left over.
    public enum Kind: String, Sendable, CaseIterable { case walk, stand, week, nextWeek, workout }

    public var kind: Kind
    public var fire: Date
    public var title: String
    public var body: String

    /// The kind and the time, and nothing else.
    public var key: String { "\(kind.rawValue)-\(Int(fire.timeIntervalSince1970))" }
    public var id: String { key }
    /// May be said aloud, where that is on (`WorkoutReminders.aloud`).
    public var isLastAsk: Bool { kind == .workout && body == WorkoutReminders.last }
}

/// Plans the afternoon nudge and the reminders to stand, ahead of time. Plain code, no AI.
public enum MovementNudges {
    /// As far ahead as the calendar is read, so each can keep out of an event's way.
    static let daysAhead = 7
    /// The most at once, whatever room there is.
    static let most = 24

    static let walk = (title: "Fancy a walk?", body: "Only if now suits you.")
    /// It can't know whether anyone is sitting, so it doesn't say so.
    static let stand = (title: "Time for a stretch?", body: "Stand up or move about for a minute, if you can.")

    /// How many may wait beside this many check-in asks. Check-ins have their whole share of iOS's 64
    /// first (`CheckInPlanner.budget`) and these get only what they leave, so one never pushes out a check-in.
    public static func room(besideAsks asks: Int) -> Int {
        min(most, max(0, CheckInPlanner.budget - asks))
    }

    /// - Parameters:
    ///   - today: today's steps, if there are any to show. At the goal, today's walk isn't nudged.
    ///   - level: nothing is sent with the briefing off, as with every nudge.
    ///   - events: what the calendar holds, or none when it is off. One the owner is in is left alone.
    ///   - owner: what the person whose device this is is called.
    ///   - room: from `room(besideAsks:)`.
    public static func plan(_ settings: MovementSettings, stepsOn: Bool, standingOn: Bool, today: Int?, level: BriefingLevel,
                            events: [FamilyEvent], owner: [String], room: Int, now: Date, calendar: Calendar) -> [MovementNudge] {
        guard level != .off, room > 0 else { return [] }
        let start = calendar.startOfDay(for: now)
        let days = (0..<daysAhead).compactMap { calendar.date(byAdding: .day, value: $0, to: start) }
        func at(_ minutes: Int, on day: Date) -> Date? {
            guard let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day),
                  fire > now, !isBusy(fire, events: events, owner: owner) else { return nil }
            return fire
        }

        var walks: [MovementNudge] = []
        if stepsOn, settings.walkNudge {
            walks = days.compactMap { day in
                if day == start, MovementWords.reached(today, goal: settings.stepGoal) { return nil }
                return at(settings.walkAt, on: day).map { MovementNudge(kind: .walk, fire: $0, title: walk.title, body: walk.body) }
            }
        }
        var stands: [MovementNudge] = []
        if standingOn, settings.standReminders {
            stands = days.filter { settings.standDays.contains(calendar.component(.weekday, from: $0)) }.flatMap { day in
                stride(from: settings.standFrom, through: settings.standUntil, by: settings.standEvery).compactMap { minutes in
                    at(minutes, on: day).map { MovementNudge(kind: .stand, fire: $0, title: stand.title, body: stand.body) }
                }
            }
        }
        // The one a day first, then the many, the soonest first.
        let chosenWalks = Array(walks.prefix(room))
        var chosenStands = Array(stands.prefix(room - chosenWalks.count))
        // No more are planned until Inglenook is opened, so the last says so, as a check-in's last does.
        if let last = chosenStands.indices.last { chosenStands[last].body += " " + CheckInPlanner.keepComing }
        return chosenWalks + chosenStands
    }

    /// Whether the owner has something on: an event of theirs, or one that is no one's in particular.
    /// Someone else's day at school doesn't count, nor does an all-day event or one that isn't happening.
    static func isBusy(_ moment: Date, events: [FamilyEvent], owner: [String]) -> Bool {
        events.contains { event in
            guard event.takesTime, !event.isAllDay, event.start <= moment, event.end > moment else { return false }
            let people = event.people
            return people.isEmpty || people.contains { name in owner.contains { $0.caseInsensitiveCompare(name) == .orderedSame } }
        }
    }
}
