import Foundation

// Learning what works, the second part (roadmap 8.9): changes to when a check-in asks, offered by
// Inglenook's own counting or proposed by a brain, tried for 7 days and then kept or undone.
// Plain code (rule 12); a brain only proposes, through `checkins.change`, which always waits for a
// tap (rule 4).

/// A change to when a check-in asks: the only kind Inglenook offers, from its own counting or from
/// a brain. It may move when a medication check-in asks, and never anything about a dose or a
/// prescribed time: there is nothing here that could.
public enum CheckInChange: Codable, Sendable, Hashable {
    /// The first ask, in minutes after midnight.
    case firstAsk(Int)
    /// The last ask, in minutes after midnight.
    case lastAsk(Int)
    /// Minutes between asks while it waits.
    case gap(Int)

    /// The longest gap offered: two hours, as in the editor.
    public static let longestGap = 120
    /// The action a brain proposes a change with. It always waits for a tap (rule 4).
    public static let tool = "checkins.change"

    /// The same kind of change, holding the check-in's value now: what Go back restores.
    public func current(in checkIn: CheckIn) -> CheckInChange {
        switch self {
        case .firstAsk: .firstAsk(checkIn.start)
        case .lastAsk: .lastAsk(checkIn.lastAsk)
        case .gap: .gap(checkIn.gap)
        }
    }

    /// The check-in with the change made. Nil when it changes nothing or can't apply: a first ask
    /// after the last, a last ask before the first, a gap outside 5 minutes to 2 hours, or a new
    /// first ask for a check-in that waits for the day's last event.
    public func applied(to checkIn: CheckIn) -> CheckIn? {
        guard current(in: checkIn) != self else { return nil }
        var changed = checkIn
        switch self {
        case .firstAsk(let minutes):
            guard !checkIn.startsAfterLastEvent, minutes >= 0, minutes <= checkIn.lastAsk else { return nil }
            changed.start = minutes
        case .lastAsk(let minutes):
            guard minutes >= checkIn.start, minutes < 24 * 60 else { return nil }
            changed.lastAsk = minutes
        case .gap(let minutes):
            guard (CheckInPlanner.shortestGap...Self.longestGap).contains(minutes) else { return nil }
            changed.gap = minutes
        }
        return changed
    }

    /// Going back after a trial: the old value, kept inside what the check-in allows now, in case
    /// it was edited during the trial.
    public func restored(in checkIn: CheckIn) -> CheckIn {
        var changed = checkIn
        switch self {
        case .firstAsk(let minutes): changed.start = min(max(minutes, 0), checkIn.lastAsk)
        case .lastAsk(let minutes): changed.lastAsk = min(max(minutes, checkIn.start), 24 * 60 - 1)
        case .gap(let minutes): changed.gap = min(max(minutes, CheckInPlanner.shortestGap), Self.longestGap)
        }
        return changed
    }

    /// "first ask at 08:30, not 08:00", against the check-in as it is now.
    public func sentence(for checkIn: CheckIn) -> String {
        label + ", not " + current(in: checkIn).value
    }

    /// "first ask at 08:30", for a change on its own.
    public var label: String {
        switch self {
        case .firstAsk: "first ask at \(value)"
        case .lastAsk: "last ask at \(value)"
        case .gap: "asks every \(value)"
        }
    }

    /// "08:30", or "20 minutes" for a gap.
    public var value: String {
        switch self {
        case .firstAsk(let minutes), .lastAsk(let minutes): Self.clock(minutes)
        case .gap(let minutes): SitWithMe.minutes(minutes)
        }
    }

    /// The change a brain proposed, from its arguments: exactly one of a first ask or a last ask,
    /// each as 24-hour "08:30", or a gap in minutes. Anything else is nil, and refused.
    public static func parse(_ arguments: [String: String]) -> CheckInChange? {
        let given = ["firstAsk", "lastAsk", "gap"].filter {
            !(arguments[$0]?.trimmingCharacters(in: .whitespaces).isEmpty ?? true)
        }
        guard given.count == 1, let value = arguments[given[0]]?.trimmingCharacters(in: .whitespaces) else { return nil }
        switch given[0] {
        case "firstAsk": return minutes(value).map(CheckInChange.firstAsk)
        case "lastAsk": return minutes(value).map(CheckInChange.lastAsk)
        default:
            let digits = value.prefix { $0.isNumber }
            guard !digits.isEmpty, digits.count <= 4, let gap = Int(digits) else { return nil }
            return .gap(gap)
        }
    }

    /// "08:30" or "8:30" as minutes after midnight.
    static func minutes(_ text: String) -> Int? {
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ (1...2).contains($0.count) && $0.allSatisfy(\.isASCII) && $0.allSatisfy(\.isNumber) }),
              let hour = Int(parts[0]), let minute = Int(parts[1]), hour < 24, minute < 60 else { return nil }
        return hour * 60 + minute
    }

    /// Minutes after midnight as 24-hour "08:30", as the briefing writes times.
    public static func clock(_ minutes: Int) -> String {
        let hour = minutes / 60, minute = minutes % 60
        return (hour < 10 ? "0" : "") + String(hour) + ":" + (minute < 10 ? "0" : "") + String(minute)
    }
}

/// A suggested change tried for 7 days, one per check-in, ending in the counts before and after
/// and a choice to keep it or go back. Kept in the vault and listed in What Inglenook knows.
public struct CheckInTrial: Codable, Sendable, Hashable, Identifiable {
    public var checkInID: String
    /// What is being tried.
    public var change: CheckInChange
    /// What it was before, for Go back.
    public var before: CheckInChange
    public var started: Date
    /// Who suggested it: nil for Inglenook's own counting, otherwise the brain or app that proposed it.
    public var suggestedBy: String?

    public var id: String { checkInID }

    public static let days = 7

    public init(checkInID: String, change: CheckInChange, before: CheckInChange, started: Date, suggestedBy: String? = nil) {
        self.checkInID = checkInID
        self.change = change
        self.before = before
        self.started = started
        self.suggestedBy = suggestedBy
    }

    /// The trial's first day.
    public func firstDay(_ calendar: Calendar) -> Date { calendar.startOfDay(for: started) }

    /// The day after its last: from then on it shows before and after.
    public func ends(_ calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: Self.days, to: firstDay(calendar)) ?? firstDay(calendar)
    }

    public func isOver(now: Date, calendar: Calendar) -> Bool { now >= ends(calendar) }

    /// Where it came from, for What Inglenook knows.
    public var provenance: String {
        "Suggested by " + (suggestedBy.map(BrainKind.inSentence) ?? "Inglenook, from counting this check-in's history")
    }
}

/// Done days out of due days over a stretch, always shown together.
public struct CheckInTally: Sendable, Equatable {
    public var done: Int
    /// Due days recorded: one entry each. Paused and not-due days have none.
    public var due: Int

    public init(done: Int, due: Int) {
        self.done = done
        self.due = due
    }

    /// "done 4 of 7 due days", or "no due days recorded".
    public var phrase: String {
        due == 0 ? "no due days recorded" : "done \(done) of \(due) due \(due == 1 ? "day" : "days")"
    }
}

public enum CheckInTrials {
    /// Starts a trial: the check-in with the change made, and the trial to keep. Nil when the change
    /// can't apply or a trial is already running for this check-in.
    public static func start(_ change: CheckInChange, on checkIn: CheckIn, running: [CheckInTrial], now: Date,
                             suggestedBy: String? = nil) -> (checkIn: CheckIn, trial: CheckInTrial)? {
        guard !running.contains(where: { $0.checkInID == checkIn.id }), let changed = change.applied(to: checkIn) else {
            return nil
        }
        return (changed, CheckInTrial(checkInID: checkIn.id, change: change, before: change.current(in: checkIn),
                                      started: now, suggestedBy: suggestedBy))
    }

    /// The 7 days before the trial and the 7 days of it, counted the same way from the history.
    public static func result(_ trial: CheckInTrial, log: CheckInLog, calendar: Calendar) -> (before: CheckInTally, during: CheckInTally) {
        let first = trial.firstDay(calendar), end = trial.ends(calendar)
        let earlier = calendar.date(byAdding: .day, value: -CheckInTrial.days, to: first) ?? first
        return (tally(trial.checkInID, from: earlier, to: first, log: log, calendar: calendar),
                tally(trial.checkInID, from: first, to: end, log: log, calendar: calendar))
    }

    /// "In the 7 days before the trial: done 4 of 7 due days. In the 7 days of it: done 6 of 7 due
    /// days." Plain counts, with nothing judged.
    public static func sentence(_ trial: CheckInTrial, log: CheckInLog, calendar: Calendar) -> String {
        let counts = result(trial, log: log, calendar: calendar)
        return "In the 7 days before the trial: \(counts.before.phrase). In the 7 days of it: \(counts.during.phrase)."
    }

    static func tally(_ checkInID: String, from: Date, to: Date, log: CheckInLog, calendar: Calendar) -> CheckInTally {
        // Stamps are year, month, day, so they sort as text.
        let low = CheckInPlanner.stamp(from, calendar), high = CheckInPlanner.stamp(to, calendar)
        let entries = log.entries.filter { $0.checkInID == checkInID && $0.day >= low && $0.day < high }
        return CheckInTally(done: entries.filter { $0.outcome == .done }.count, due: entries.count)
    }
}

/// What a brain may be shown of check-ins, and the question that asks it for one change. A brain
/// sees check-ins only through the Check-ins source in Connections, at its cloud visibility, and
/// whatever it proposes waits for a tap (rule 4).
public enum CheckInLearning {
    /// One context item per check-in. The schedule and the plain counts go in `when`, which a cloud
    /// brain at Titles and times sees. Notes go in `detail`, which only Everything shows. With
    /// learning from check-ins off, nothing counted and no note is shown, only the schedule.
    /// - Parameter titles: each check-in's words by id, a reminder's read live.
    public static func contextItems(checkIns: [CheckIn], titles: [String: String], log: CheckInLog, trials: [CheckInTrial],
                                    counting: Bool, calendar: Calendar) -> [ContextItem] {
        checkIns.map { checkIn in
            var when = schedule(checkIn)
            var detail: String?
            if counting {
                for line in CheckInPatterns.lines(checkIn, log: log, calendar: calendar) { when += ". " + line.dropLast() }
                if let trial = trials.first(where: { $0.checkInID == checkIn.id }) {
                    when += ". On a 7 day trial of \(trial.change.label)"
                }
                let notes = CheckInPatterns.recent(checkIn, log: log).compactMap { entry in
                    entry.note.map { "\(entry.day): \(ContextLine.flat($0))" }
                }
                if !notes.isEmpty { detail = "Notes: " + notes.joined(separator: "; ") }
            }
            return ContextItem(id: checkIn.id, source: .checkIns, title: titles[checkIn.id] ?? "A check-in",
                               when: when, detail: detail)
        }
    }

    /// "Check-in. Asks from 08:00 to 11:00, every 20 minutes".
    static func schedule(_ checkIn: CheckIn) -> String {
        let first = checkIn.startsAfterLastEvent ? "after the day's last event" : CheckInChange.clock(checkIn.start)
        let repeats = checkIn.keepAsking ? ", every \(SitWithMe.minutes(checkIn.gap))" : ", once"
        return "Check-in. Asks from \(first) to \(CheckInChange.clock(checkIn.lastAsk))\(repeats)"
    }

    /// The question put through Ask by "Ask for a suggestion". It names the check-in by its random
    /// id only, never its words, and says nothing about the person or why they use check-ins.
    public static func askPrompt(checkInID: String) -> String {
        "Look at check-in \(checkInID) in the context and suggest at most one change to when it asks: "
            + "its first ask, its last ask or the gap between asks. Propose it as a \(CheckInChange.tool) action for me to confirm, "
            + "and say in one sentence which counts it rests on. Never suggest anything about a dose or a prescribed time. "
            + "If nothing should change, say so and propose nothing."
    }
}

/// One line of text, for a note shown to a brain: a note can't start a new context line.
enum ContextLine {
    static func flat(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }
}
