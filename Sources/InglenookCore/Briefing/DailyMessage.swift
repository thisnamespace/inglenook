import Foundation

/// Something the morning message says besides the day itself: a clash on a later day, a birthday with nothing planned, or
/// a bill whose notice starts. Each was a notification of its own until Pip asked for one message (2 Jan 2027).
/// Worded at the briefing level, as the notification was, so the background check can set the mornings again without the
/// vault (rule 10).
public struct MorningNote: Codable, Sendable, Equatable {
    /// The nudge's key: a hash, which says nothing.
    public var key: String
    public var kind: NudgeKind
    /// The morning it is said on.
    public var fire: Date
    public var line: String
    /// The day it is about, for a clash, so that one on the day itself isn't said twice.
    public var about: Date?

    public init(key: String, kind: NudgeKind, fire: Date, line: String, about: Date? = nil) {
        self.key = key
        self.kind = kind
        self.fire = fire
        self.line = line
        self.about = about
    }
}

/// What the morning message needs that only the unlocked app knows, kept outside the lock while the message is on.
public struct LockScreenMorning: Codable, Sendable, Equatable {
    public var notes: [MorningNote]
    /// How many changes wait for a yes. A count, and never what they are.
    public var changes: Int

    public init(notes: [MorningNote] = [], changes: Int = 0) {
        self.notes = notes
        self.changes = changes
    }

    public var isEmpty: Bool { notes.isEmpty && changes == 0 }

    public func notes(on day: Date, calendar: Calendar) -> [MorningNote] {
        notes.filter { calendar.isDate($0.fire, inSameDayAs: day) }
    }

    /// With what the background check found, and without a clash that is gone from the calendar since. One already there
    /// isn't added again.
    /// - Parameter clashes: the keys of every clash there is now, or nil when they weren't looked for.
    public func updated(with found: [MorningNote], clashes: [String]?) -> LockScreenMorning {
        let kept = notes.filter { note in note.kind != .newClash || (clashes.map { $0.contains(note.key) } ?? true) }
        return LockScreenMorning(notes: kept + found.filter { new in !kept.contains { $0.key == new.key } }, changes: changes)
    }
}

/// The one message each morning (Pip's decision, 2 Jan 2027): four lines at most, in this order, leaving out any with
/// nothing to say. What can't wait, the day, what is due, and what needs a yes. Plain code, no AI. The widget and Siri
/// keep the whole day (`BriefingBuilder`).
public enum DailyMessage {
    /// How many mornings are handed to iOS at a time.
    public static let mornings = 7
    /// The most things the line of what is due says in full.
    static let mostDue = 3

    /// Which nudges the message says, and which still come by themselves: a clash before the next message, the time to
    /// leave, and anything past the mornings that are planned, which iOS holds as before in case Inglenook isn't opened.
    public static func fold(_ nudges: [Nudge], briefing: BriefingSettings, now: Date, calendar: Calendar) -> (alone: [Nudge], notes: [MorningNote]) {
        guard briefing.level != .off,
              let end = calendar.date(byAdding: .day, value: mornings, to: calendar.startOfDay(for: now)) else { return (nudges, []) }
        var alone: [Nudge] = [], notes: [MorningNote] = []
        for nudge in nudges {
            let time = calendar.dateComponents([.hour, .minute], from: nudge.fire)
            let isMorning = time.hour == briefing.hour && time.minute == briefing.minute && nudge.fire > now && nudge.fire < end
            guard nudge.kind != .leaveBy, isMorning else {
                alone.append(nudge)
                continue
            }
            notes.append(MorningNote(key: nudge.key, kind: nudge.kind, fire: nudge.fire, line: nudge.body.split(whereSeparator: \.isNewline).joined(separator: " "),
                                     about: nudge.about))
        }
        return (alone, notes)
    }

    /// The message for the morning of `shownAt`, or nil with the briefing off. The parameters are `BriefingBuilder.build`'s, and:
    /// - Parameter notes: what it says besides the day, already worded at this level.
    /// - Parameter waiting: how many things need a yes: letters and the like handed over, and changes an AI suggested.
    public static func build(shownAt: Date, events: [FamilyEvent], level: BriefingLevel, calendar: Calendar, leaveBy: [String: Date] = [:],
                             weekCycle: WeekCycle? = nil, calendarsReadable: Bool = true, chores: [FamilyReminder]? = nil,
                             remindersReadable: Bool = true, meals: LockScreenMeals? = nil, readAt: Date? = nil,
                             occasions: [FamilyEvent] = [], birthdayCalendarIDs: Set<String> = [], notes: [MorningNote] = [],
                             waiting: Int = 0) -> Briefing? {
        guard level != .off else { return nil }
        let start = calendar.startOfDay(for: shownAt)
        guard let end = calendar.date(byAdding: .day, value: 1, to: start) else { return nil }
        let todays = events.filter { $0.start < end && $0.end > start }
            .sorted { ($0.isAllDay ? 0 : 1, $0.start, $0.id) < ($1.isAllDay ? 0 : 1, $1.start, $1.id) }
        let oldRead = BriefingBuilder.isOld(readAt: readAt, shownAt: shownAt) ? readAt : nil

        // 1. What can't wait.
        var urgent: [String] = []
        let clashes = calendarsReadable ? ClashDetector.clashes(in: todays) : []
        if let first = clashes.first {
            switch level {
            case .details:
                urgent.append("\(BriefingBuilder.short(first.person)) has \(BriefingBuilder.short(first.first.title)) and \(BriefingBuilder.short(first.second.title)) at the same time")
                if clashes.count > 1 { urgent.append(clashes.count == 2 ? "1 more clash" : "\(clashes.count - 1) more clashes") }
            case .summary, .off:
                urgent.append(clashes.count == 1 ? "1 clash" : "\(clashes.count) clashes")
            }
        }
        if let ready = DayLines.ready(todays, level: level, calendar: calendar) { urgent.append(ready) }
        let leaving = todays.compactMap { event in leaveBy[event.id].map { (at: $0, event: event) } }.filter { $0.at >= shownAt }
        if let next = leaving.min(by: { $0.at < $1.at }) {
            urgent.append(LeaveByPlanner.label(next.at, calendar: calendar) + (level == .details ? " for \(BriefingBuilder.short(next.event.title))" : ""))
        }

        // 2. The day.
        var day: [String] = []
        if level == .details, let name = weekCycle?.nameIfOn(on: start, calendar: calendar) { day.append("It's \(name)") }
        if !calendarsReadable {
            day.append(BriefingBuilder.unreadableLine)
        } else if todays.isEmpty {
            day.append(oldRead.map { BriefingBuilder.nothingWhenReadLine($0, calendar: calendar) } ?? "Nothing on")
        } else {
            day.append(theDay(todays, shownAt: shownAt, start: start, end: end, level: level, calendar: calendar))
        }
        if let meal = BriefingBuilder.mealLine(meals, day: start, level: level, calendar: calendar) { day.append(meal) }

        // 3. What is due.
        var due = BriefingBuilder.choreLines(chores, readable: remindersReadable, day: start, end: end, level: level, calendar: calendar)
        let order: [NudgeKind] = [.bills, .birthday, .newClash]
        for kind in order {
            // A clash today is said first, from the calendar as it is now.
            due += notes.filter { $0.kind == kind && !($0.about.map { calendar.isDate($0, inSameDayAs: start) } ?? false) }.map(\.line)
        }
        if let visit = BookedVisits.outside(events, tomorrow: end, level: level, calendar: calendar) { due.append(visit) }
        if let occasion = Occasions.outside(on: start, events: occasions, birthdayCalendarIDs: birthdayCalendarIDs, level: level, calendar: calendar) {
            due.append(occasion)
        }
        if due.count > mostDue { due = due.prefix(mostDue) + ["And \(due.count - mostDue) more"] }

        // 4. What needs a yes.
        let yes = waiting <= 0 ? [] : [waiting == 1 ? "1 thing needs your yes" : "\(waiting) things need your yes"]

        var lines = [urgent, day, due, yes].filter { !$0.isEmpty }.map(sentences)
        // An old list isn't taken for today's. With nothing on, the day has said so already.
        if let oldRead, !(calendarsReadable && todays.isEmpty) { lines.append(BriefingBuilder.asOfLine(oldRead, calendar: calendar)) }
        return Briefing(title: BriefingBuilder.dayTitle(start, calendar: calendar), lines: lines)
    }

    /// "Dentist (Ella) at 09:05, and 3 more": the first thing still to come, or the first of the day.
    private static func theDay(_ todays: [FamilyEvent], shownAt: Date, start: Date, end: Date, level: BriefingLevel, calendar: Calendar) -> String {
        let timed = todays.filter { !$0.isAllDay && $0.start >= start }
        let first = timed.first { $0.start >= shownAt } ?? timed.first
        switch level {
        case .off:
            return ""
        case .summary:
            return (todays.count == 1 ? "1 event" : "\(todays.count) events")
                + (timed.first.map { ", the first at \(BriefingBuilder.time($0.start, calendar))" } ?? "")
        case .details:
            let event = first ?? todays[0]
            var line = BriefingBuilder.short(event.title)
            if !event.people.isEmpty { line += " (\(EventRowStyle.list(event.people.map(BriefingBuilder.short))))" }
            if first != nil {
                line += " at \(BriefingBuilder.time(event.start, calendar))"
            } else {
                line += ", " + EventDayTime.between(start, end, for: event).words(range: false) { BriefingBuilder.time($0, calendar) }.lowercased()
            }
            return todays.count > 1 ? line + ", and \(todays.count - 1) more" : line
        }
    }

    /// One line of sentences, each ended once.
    private static func sentences(_ parts: [String]) -> String {
        parts.map { $0.hasSuffix(".") || $0.hasSuffix("…") || $0.hasSuffix("?") || $0.hasSuffix("!") ? $0 : $0 + "." }.joined(separator: " ")
    }
}
