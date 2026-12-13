import Foundation

/// Learning what works: plain counting over what the vault already holds, shown only from five
/// entries up and always with the count. No brain (rule 12), and nothing is copied from the
/// calendar, reminders or email (rule 6): only Inglenook's own check-in history and sessions.
public enum SitPatterns {
    public static let minimumSessions = 5

    public struct Fact: Sendable, Equatable, Identifiable {
        public var task: String
        /// The usual minutes taken and planned: the medians.
        public var takes: Int
        public var planned: Int
        public var count: Int

        public var id: String { task.lowercased() }

        /// "Washing up takes about 14 minutes. You usually plan 20. From 6 sessions."
        public var sentence: String {
            let first = "\(task) takes about \(SitWithMe.minutes(takes))."
            let second = takes == planned ? "That is what you plan." : "You usually plan \(planned)."
            return "\(first) \(second) From \(count) sessions."
        }

        /// A length to offer for the next session: the usual time, rounded up to 5 minutes.
        public var suggestedMinutes: Int {
            min(max(((takes + 4) / 5) * 5, SitWithMe.shortest), SitWithMe.longest)
        }
    }

    static func key(_ task: String) -> String {
        task.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    /// What is known about one task, from its finished sessions. Nil under the minimum.
    public static func fact(for task: String, in sessions: [SitSession]) -> Fact? {
        let wanted = key(task)
        guard !wanted.isEmpty else { return nil }
        let same = sessions.filter { $0.done && key($0.task) == wanted }
        guard same.count >= minimumSessions, let name = same.first?.task else { return nil }
        let took = same.map(\.took).sorted(), planned = same.map(\.planned).sorted()
        return Fact(task: name, takes: took[took.count / 2], planned: planned[planned.count / 2], count: same.count)
    }

    /// Every task with enough sessions, the most sessions first.
    public static func facts(in sessions: [SitSession]) -> [Fact] {
        var seen: Set<String> = []
        var facts: [Fact] = []
        for session in sessions where seen.insert(key(session.task)).inserted {
            if let fact = fact(for: session.task, in: sessions) { facts.append(fact) }
        }
        return facts.sorted { ($1.count, $0.task) < ($0.count, $1.task) }
    }
}

/// One change Inglenook offers for a check-in, with the counting behind it. The user chooses;
/// nothing changes by itself. It may move when a check-in asks, and never anything about a dose.
public struct CheckInSuggestion: Sendable, Equatable, Identifiable {
    public var checkInID: String
    public var change: CheckInChange
    /// The usual time it is marked done, in minutes after midnight, that the offer rests on.
    public var usualMinutes: Int
    /// How many days the counting rests on.
    public var count: Int

    public var id: String { checkInID }

    /// The first ask it offers, for a change to the first ask.
    public var start: Int? {
        if case .firstAsk(let minutes) = change { return minutes }
        return nil
    }
}

extension CheckInPatterns {
    /// How long a suggestion stays away once the user says Not now.
    public static let skipDays = 30
    /// The usual time must be at least this long after the first ask before a move is offered.
    public static let worthMoving = 30

    /// Which ask of the day it is usually answered on, from 1: the median of done days that were
    /// asked at least once. Nil under the minimum.
    public static func usualAsk(_ checkIn: CheckIn, log: CheckInLog) -> (ask: Int, count: Int)? {
        let asks = log.entries.filter { $0.checkInID == checkIn.id && $0.outcome == .done && $0.asks > 0 }.map(\.asks).sorted()
        guard asks.count >= minimumEntries else { return nil }
        return (asks[asks.count / 2], asks.count)
    }

    /// Offers a later first ask when the check-in is usually done well after it starts asking:
    /// ten minutes before the usual time, on a five minute mark, and never after the last ask.
    /// Nil under the minimum, while a Not now is still in force, or for a check-in that waits for
    /// the day's last event.
    public static func suggestion(_ checkIn: CheckIn, log: CheckInLog, skippedUntil: Date? = nil, now: Date,
                                  calendar: Calendar) -> CheckInSuggestion? {
        if let skippedUntil, now < skippedUntil { return nil }
        guard !checkIn.startsAfterLastEvent,
              let usual = usualDoneTime(checkIn, log: log, calendar: calendar),
              usual.minutes - checkIn.start >= worthMoving else { return nil }
        let start = min(((usual.minutes - 10) / 5) * 5, checkIn.lastAsk)
        guard start > checkIn.start else { return nil }
        return CheckInSuggestion(checkInID: checkIn.id, change: .firstAsk(start), usualMinutes: usual.minutes,
                                 count: usual.count)
    }

    /// Everything counted about a check-in, each line with its count, for a suggestion's card, the
    /// brain's context and What Inglenook knows. Empty under the minimum.
    public static func lines(_ checkIn: CheckIn, log: CheckInLog, calendar: Calendar) -> [String] {
        var lines: [String] = []
        if let fact = fact(checkIn, log: log, calendar: calendar) { lines.append(fact + ".") }
        if let usual = usualDoneTime(checkIn, log: log, calendar: calendar) {
            lines.append("Usually marked done at about \(CheckInChange.clock(usual.minutes)), from \(usual.count) days.")
        }
        if let ask = usualAsk(checkIn, log: log) {
            lines.append("Usually answered on ask \(ask.ask) of the day, from \(ask.count) days.")
        }
        if let planned = usualPlanned(checkIn, log: log) {
            lines.append("Usually planned for \(SitWithMe.minutes(planned.minutes)), from \(planned.count) days.")
        }
        return lines
    }

    /// The usual planned length: the median of days with one. Nil under the minimum.
    public static func usualPlanned(_ checkIn: CheckIn, log: CheckInLog) -> (minutes: Int, count: Int)? {
        let planned = log.entries.filter { $0.checkInID == checkIn.id }.compactMap(\.planned).sorted()
        guard planned.count >= minimumEntries else { return nil }
        return (planned[planned.count / 2], planned.count)
    }

    /// When a Not now stops holding.
    public static func skipUntil(from now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .day, value: skipDays, to: now) ?? now.addingTimeInterval(TimeInterval(skipDays * 86_400))
    }
}
