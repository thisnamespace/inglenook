import Foundation

// Check-ins: Inglenook asks whether a thing has been done on the days it is due, and keeps
// asking until it gets an answer or reaches the last time. Plain code, no AI (rule 12).
// The plan is docs/plans/extra-support.md; this file is roadmap item 8.1, the core only.

/// What a check-in is about. Medication, meals and anything private are Inglenook's own and stay
/// in the vault. A chore that is already an Apple reminder stays one: the vault keeps only its
/// identifier, and its title is read live (rule 6).
public enum CheckInSubject: Codable, Sendable, Hashable {
    case own(question: String)
    case reminder(id: String)
}

/// One step up the ladder of asks. Every step is optional, per check-in.
public enum CheckInStep: String, Codable, Sendable, CaseIterable, Comparable {
    /// A soft sound and a banner.
    case banner
    /// A short spoken clip: "Sam, morning check-in."
    case voice
    /// A longer clip that says it twice.
    case voiceTwice
    /// An AlarmKit alarm, after every other ask went unanswered. It isn't climbed to like the rest:
    /// it rings once, at the end (`CheckInAlarms.swift`). iPhone and iPad only.
    case alarm

    public static func < (lhs: CheckInStep, rhs: CheckInStep) -> Bool {
        allCases.firstIndex(of: lhs)! < allCases.firstIndex(of: rhs)!
    }
}

/// A question Inglenook asks on the days it applies, between a start time and a last time.
public struct CheckIn: Codable, Sendable, Hashable, Identifiable {
    /// Stable and random. Never a title, so keys and notification identifiers built from it say nothing.
    public var id: String
    public var subject: CheckInSubject
    /// Whose check-in it is. Said only at Titles, times and names.
    public var person: String?
    /// Calendar weekdays it applies on: 1 is Sunday, 7 is Saturday.
    public var weekdays: Set<Int>
    /// Minutes after midnight of the first ask.
    public var start: Int
    /// Minutes after midnight of the last ask. After it, an unanswered check-in is "Not marked".
    public var lastAsk: Int
    /// Minutes between asks while it waits.
    public var gap: Int
    /// The most asks in a day, whatever the gap and last time allow.
    public var maxTries: Int
    /// Off: ask once. On: ask again at the gap until an answer or the last time.
    public var keepAsking: Bool
    /// The steps switched on, climbed in order, one per ask, staying on the highest.
    public var steps: [CheckInStep]
    /// From the third step on, the gap halves each ask, down to `CheckInPlanner.shortestGap`.
    public var shrinkingGap: Bool
    /// A medication check-in can't be marked done twice in a day. Inglenook records, and never advises on a dose.
    public var isMedication: Bool
    /// The first day it applies. Days before it have no entry.
    public var created: Date
    /// A routine's steps, shown one at a time: "Medication", "Breakfast", "Teeth". Nil for a single
    /// question. Optional so check-ins saved before routines still load.
    public var routine: [String]?
    /// On: the first ask waits for the day's last timed event to end, in place of `start`. A day
    /// with no events starts at `start`. Optional so check-ins saved before it still load.
    public var afterLastEvent: Bool?
    /// Minutes the user plans for it, written on each day's entry when it is answered. Nil when
    /// not set. Optional so check-ins saved before it still load. Part of Learning what works.
    public var planned: Int?
    /// With someone's own devices kept in step, the one that asks, by its random id, or
    /// `CheckIn.everyDevice`. Nil until one of them takes it (`Vault.claimCheckIns`). Optional so
    /// check-ins saved before it still load.
    public var asksOn: String?
    /// The sound of an ask that isn't spoken, by its name (`CheckInChime`). Nil for the phone's own. Kept as
    /// text so one from a newer version is not lost with its check-in.
    public var chimeName: String?

    public static let everyDevice = "every"

    public init(id: String = UUID().uuidString, subject: CheckInSubject, person: String? = nil,
                weekdays: Set<Int> = Set(1...7), start: Int, lastAsk: Int, gap: Int = 20, maxTries: Int = 10,
                keepAsking: Bool = false, steps: [CheckInStep] = [.banner], shrinkingGap: Bool = false,
                isMedication: Bool = false, created: Date, routine: [String] = [], afterLastEvent: Bool = false,
                planned: Int? = nil) {
        self.id = id
        self.subject = subject
        self.person = person
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.start = min(max(start, 0), 24 * 60 - 1)
        self.lastAsk = min(max(lastAsk, self.start), 24 * 60 - 1)
        self.gap = max(gap, CheckInPlanner.shortestGap)
        self.maxTries = max(maxTries, 1)
        self.keepAsking = keepAsking
        let chosen = Set(steps)
        self.steps = chosen.isEmpty ? [.banner] : CheckInStep.allCases.filter(chosen.contains)
        self.shrinkingGap = shrinkingGap
        self.isMedication = isMedication
        self.created = created
        let cleaned = routine.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
        self.routine = cleaned.isEmpty ? nil : cleaned
        self.afterLastEvent = afterLastEvent ? true : nil
        self.planned = CheckInEntry.cleanPlanned(planned)
    }

    public var startsAfterLastEvent: Bool { afterLastEvent ?? false }

    /// The day's first ask: `start`, or when the day's last event ends if the check-in waits for
    /// it. Never after the last ask, so an event that runs late leaves one ask at the last time.
    func firstAsk(on day: Date, lastEventEnd: Date?, calendar: Calendar) -> Date? {
        guard let start = time(self.start, on: day, calendar: calendar) else { return nil }
        guard startsAfterLastEvent, let end = lastEventEnd,
              let last = time(lastAsk, on: day, calendar: calendar) else { return start }
        return min(end, last)
    }

    /// The routine's steps, or none for a single question.
    public var routineSteps: [String] { routine ?? [] }

    public func isDue(on day: Date, calendar: Calendar) -> Bool {
        calendar.startOfDay(for: day) >= calendar.startOfDay(for: created)
            && weekdays.contains(calendar.component(.weekday, from: day))
    }

    func time(_ minutes: Int, on day: Date, calendar: Calendar) -> Date? {
        calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: calendar.startOfDay(for: day))
    }
}

/// How a due day ended.
public enum CheckInOutcome: String, Codable, Sendable, Hashable {
    case done
    case skipped
    /// What Inglenook knows when nothing was answered by the last time.
    case notMarked
}

/// One check-in on one due day. A paused or not-due day has none. Kept in the vault, and
/// listed in What Inglenook knows (rule 6). No title: the check-in's own id says which.
public struct CheckInEntry: Codable, Sendable, Hashable {
    public var checkInID: String
    /// The day, as year-month-day in the user's calendar.
    public var day: String
    public var outcome: CheckInOutcome
    /// When it was done or skipped. Nil for not marked.
    public var at: Date?
    /// How many times Inglenook asked.
    public var asks: Int
    /// How many times it was put off with Ask me later.
    public var putOffs: Int
    /// Corrected afterwards, not answered on the day.
    public var addedLater: Bool
    /// The user's own words about the day, if they added any. Optional so older entries still load.
    public var note: String?
    /// Minutes planned for it that day. Nil when not set.
    public var planned: Int?

    public init(checkInID: String, day: String, outcome: CheckInOutcome, at: Date? = nil, asks: Int = 0,
                putOffs: Int = 0, addedLater: Bool = false, note: String? = nil, planned: Int? = nil) {
        self.checkInID = checkInID
        self.day = day
        self.outcome = outcome
        self.at = at
        self.asks = asks
        self.putOffs = putOffs
        self.addedLater = addedLater
        self.note = Self.cleanNote(note)
        self.planned = Self.cleanPlanned(planned)
    }

    /// The longest note kept: a sentence or two, like a note in Sit with me.
    public static let longestNote = 280
    /// The longest planned length: a check-in is one thing, not a day.
    public static let longestPlanned = 240

    /// Trimmed and cut short; nil when there is nothing left.
    public static func cleanNote(_ note: String?) -> String? {
        let trimmed = note?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return trimmed.isEmpty ? nil : String(trimmed.prefix(longestNote))
    }

    /// Between 1 minute and `longestPlanned`; nil for none.
    public static func cleanPlanned(_ minutes: Int?) -> Int? {
        guard let minutes, minutes > 0 else { return nil }
        return min(minutes, longestPlanned)
    }
}

/// A stretch with no asks. Always has an end.
public struct CheckInPause: Codable, Sendable, Hashable {
    public var from: Date
    public var until: Date

    public init(from: Date, until: Date) {
        self.from = from
        self.until = max(until, from)
    }

    func covers(_ date: Date) -> Bool { date >= from && date < until }
}

/// Today's answer while the day is still open. Closed days live in `CheckInLog.entries`.
public struct CheckInToday: Codable, Sendable, Hashable {
    public var checkInID: String
    public var day: String
    /// Ask me later: nothing before this time.
    public var laterUntil: Date?
    /// Asks already gone off, from chains since replaced.
    public var asked: Int
    /// When the asks now with iOS go off.
    public var scheduled: [Date]
    public var putOffs: Int
    /// How many of a routine's steps are done today. Nil until the first.
    public var stepsDone: Int?

    public init(checkInID: String, day: String, laterUntil: Date? = nil, asked: Int = 0, scheduled: [Date] = [],
                putOffs: Int = 0, stepsDone: Int? = nil) {
        self.checkInID = checkInID
        self.day = day
        self.laterUntil = laterUntil
        self.asked = asked
        self.scheduled = scheduled
        self.putOffs = putOffs
        self.stepsDone = stepsDone
    }

    /// How many asks had gone off by `time`.
    public func asks(by time: Date) -> Int {
        asked + scheduled.filter { $0 <= time }.count
    }
}

/// The three answers.
public enum CheckInAnswer: Sendable, Hashable {
    case done(at: Date)
    case later(until: Date)
    case skip(at: Date)
}

/// Where a check-in stands on a day.
public enum CheckInState: Sendable, Hashable {
    case waiting(laterUntil: Date?)
    case done(at: Date?)
    case skipped(at: Date?)
    case notMarked
    case notDue

    /// True when Done can still be pressed today: while it waits, and after the last ask, when a
    /// late Done replaces Not marked.
    public var takesDone: Bool {
        switch self {
        case .waiting, .notMarked: true
        case .done, .skipped, .notDue: false
        }
    }
}

public enum CheckInError: Error, Equatable {
    /// A medication check-in already has Done for the day.
    case alreadyDone
    /// The day isn't one the check-in applies to, or it is paused.
    case notDue
    /// Corrections are for past days; today is answered.
    case notPast
}

/// Everything recorded, kept in the vault.
public struct CheckInLog: Codable, Sendable, Equatable {
    public var entries: [CheckInEntry]
    public var open: [CheckInToday]
    public var pauses: [CheckInPause]

    public init(entries: [CheckInEntry] = [], open: [CheckInToday] = [], pauses: [CheckInPause] = []) {
        self.entries = entries
        self.open = open
        self.pauses = pauses
    }

    public static let empty = CheckInLog()

    public func entry(_ checkInID: String, day: String) -> CheckInEntry? {
        entries.first { $0.checkInID == checkInID && $0.day == day }
    }

    func openDay(_ checkInID: String, day: String) -> CheckInToday? {
        open.first { $0.checkInID == checkInID && $0.day == day }
    }

    /// Paused when a pause covers the whole of the day's asking window. A pause covering part of
    /// it only drops the asks inside it, and the day is still recorded.
    public func isPaused(_ checkIn: CheckIn, on day: Date, calendar: Calendar) -> Bool {
        guard let first = checkIn.time(checkIn.start, on: day, calendar: calendar),
              let last = checkIn.time(checkIn.lastAsk, on: day, calendar: calendar) else { return false }
        return pauses.contains { $0.from <= first && $0.until > last }
    }

    public func state(of checkIn: CheckIn, on day: Date, now: Date, calendar: Calendar) -> CheckInState {
        guard checkIn.isDue(on: day, calendar: calendar), !isPaused(checkIn, on: day, calendar: calendar) else { return .notDue }
        let stamp = CheckInPlanner.stamp(day, calendar)
        if let entry = entry(checkIn.id, day: stamp) {
            switch entry.outcome {
            case .done: return .done(at: entry.at)
            case .skipped: return .skipped(at: entry.at)
            case .notMarked: return .notMarked
            }
        }
        if let last = checkIn.time(checkIn.lastAsk, on: day, calendar: calendar), now > last { return .notMarked }
        return .waiting(laterUntil: openDay(checkIn.id, day: stamp)?.laterUntil)
    }

    // MARK: Answers

    /// Records an answer for today. Done and Skip today close the day; Ask me later keeps it open.
    public mutating func answer(_ answer: CheckInAnswer, for checkIn: CheckIn, now: Date, calendar: Calendar) throws {
        guard checkIn.isDue(on: now, calendar: calendar), !isPaused(checkIn, on: now, calendar: calendar) else {
            throw CheckInError.notDue
        }
        let day = CheckInPlanner.stamp(now, calendar)
        let existing = entry(checkIn.id, day: day)
        if let existing {
            if checkIn.isMedication, existing.outcome == .done { throw CheckInError.alreadyDone }
            entries.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        }
        // A note already written for today stays; the planned length is the check-in's unless the day has its own.
        let note = existing?.note, planned = existing?.planned ?? checkIn.planned
        var today = openDay(checkIn.id, day: day) ?? CheckInToday(checkInID: checkIn.id, day: day)
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        switch answer {
        case .done(let at):
            entries.append(CheckInEntry(checkInID: checkIn.id, day: day, outcome: .done, at: at,
                                        asks: today.asks(by: now), putOffs: today.putOffs, note: note, planned: planned))
        case .skip(let at):
            entries.append(CheckInEntry(checkInID: checkIn.id, day: day, outcome: .skipped, at: at,
                                        asks: today.asks(by: now), putOffs: today.putOffs, note: note, planned: planned))
        case .later(let until):
            today.asked = today.asks(by: now)
            today.scheduled = []
            today.laterUntil = until
            today.putOffs += 1
            open.append(today)
        }
    }

    /// Undo on today's Done or Skip: back to waiting, keeping the count of asks so far. A routine
    /// goes back to its last step, not the first.
    public mutating func undo(_ checkIn: CheckIn, now: Date, calendar: Calendar) {
        let day = CheckInPlanner.stamp(now, calendar)
        guard let entry = entry(checkIn.id, day: day) else { return }
        entries.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        let steps = checkIn.routineSteps.count
        open.append(CheckInToday(checkInID: checkIn.id, day: day, asked: entry.asks, putOffs: entry.putOffs,
                                 stepsDone: entry.outcome == .done && steps > 1 ? steps - 1 : nil))
    }

    // MARK: Routines

    /// The step to show now, from 0, while a routine waits today. Nil for a single question or once answered.
    public func currentStep(of checkIn: CheckIn, now: Date, calendar: Calendar) -> Int? {
        guard !checkIn.routineSteps.isEmpty, case .waiting = state(of: checkIn, on: now, now: now, calendar: calendar) else {
            return nil
        }
        let done = openDay(checkIn.id, day: CheckInPlanner.stamp(now, calendar))?.stepsDone ?? 0
        return min(done, checkIn.routineSteps.count - 1)
    }

    /// Done on a check-in: for a routine, ticks the step showing and moves to the next; the last
    /// step, or a check-in with no steps, records Done for the day. Returns true once the day is done.
    @discardableResult
    public mutating func completeStep(_ checkIn: CheckIn, at: Date, now: Date, calendar: Calendar) throws -> Bool {
        let steps = checkIn.routineSteps.count
        guard steps > 1, let current = currentStep(of: checkIn, now: now, calendar: calendar), current < steps - 1 else {
            try answer(.done(at: at), for: checkIn, now: now, calendar: calendar)
            return true
        }
        let day = CheckInPlanner.stamp(now, calendar)
        var today = openDay(checkIn.id, day: day) ?? CheckInToday(checkInID: checkIn.id, day: day)
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        today.stepsDone = current + 1
        open.append(today)
        return false
    }

    /// Notes when today's asks, just handed to iOS in place of any before, go off, so the history
    /// can count those that did. Asks from the old chain that have gone off are kept in the count.
    public mutating func noteAsks(_ fires: [Date], for checkIn: CheckIn, now: Date, calendar: Calendar) {
        let day = CheckInPlanner.stamp(now, calendar)
        guard entry(checkIn.id, day: day) == nil else { return }
        var today = openDay(checkIn.id, day: day) ?? CheckInToday(checkInID: checkIn.id, day: day)
        let ahead = fires.filter { $0 > now && CheckInPlanner.stamp($0, calendar) == day }.sorted()
        guard today.scheduled.filter({ $0 > now }) != ahead else { return }
        open.removeAll { $0.checkInID == checkIn.id && $0.day == day }
        today.asked = today.asks(by: now)
        today.scheduled = ahead
        open.append(today)
    }

    /// A past day corrected by hand: "I did this" with a time, or "I missed this". Labelled Added later.
    public mutating func correct(_ checkIn: CheckIn, day: Date, doneAt: Date?, now: Date, calendar: Calendar) throws {
        guard calendar.startOfDay(for: day) < calendar.startOfDay(for: now) else { throw CheckInError.notPast }
        guard checkIn.isDue(on: day, calendar: calendar), !isPaused(checkIn, on: day, calendar: calendar) else {
            throw CheckInError.notDue
        }
        let stamp = CheckInPlanner.stamp(day, calendar)
        let old = entry(checkIn.id, day: stamp)
        entries.removeAll { $0.checkInID == checkIn.id && $0.day == stamp }
        entries.append(CheckInEntry(checkInID: checkIn.id, day: stamp, outcome: doneAt == nil ? .notMarked : .done,
                                    at: doneAt, asks: old?.asks ?? 0, putOffs: old?.putOffs ?? 0, addedLater: true,
                                    note: old?.note, planned: old?.planned))
    }

    // MARK: Learning what works

    /// A note and a planned length on one day's entry, from What Inglenook knows or the History.
    /// Nothing else about the day changes. Returns false when the day has no entry.
    @discardableResult
    public mutating func annotate(_ checkInID: String, day: String, note: String?, planned: Int?) -> Bool {
        guard let index = entries.firstIndex(where: { $0.checkInID == checkInID && $0.day == day }) else { return false }
        entries[index].note = CheckInEntry.cleanNote(note)
        entries[index].planned = CheckInEntry.cleanPlanned(planned)
        return true
    }

    /// Deletes what was recorded for one past day: its time, asks, note and planned length. Every
    /// due day keeps one entry, so the day stays as a bare Not marked. Today is left alone: Undo
    /// is how today's answer is taken back.
    @discardableResult
    public mutating func clear(_ checkInID: String, day: String, now: Date, calendar: Calendar) -> Bool {
        guard day < CheckInPlanner.stamp(now, calendar),
              let index = entries.firstIndex(where: { $0.checkInID == checkInID && $0.day == day }) else { return false }
        entries[index] = CheckInEntry(checkInID: checkInID, day: day, outcome: .notMarked)
        return true
    }

    /// Deletes every past day recorded for a check-in, keeping today's answer. The caller moves the
    /// check-in's first day to today, so the deleted days are not written up again as Not marked.
    public mutating func clearHistory(_ checkInID: String, now: Date, calendar: Calendar) {
        let today = CheckInPlanner.stamp(now, calendar)
        entries.removeAll { $0.checkInID == checkInID && $0.day < today }
    }

    /// A chore ticked in Apple's Reminders counts as done at the time it was ticked.
    public mutating func absorb(reminders: [FamilyReminder], checkIns: [CheckIn], now: Date, calendar: Calendar) {
        for checkIn in checkIns {
            guard case .reminder(let id) = checkIn.subject,
                  let completed = reminders.first(where: { $0.id == id })?.completed,
                  calendar.isDate(completed, inSameDayAs: now),
                  entry(checkIn.id, day: CheckInPlanner.stamp(now, calendar)) == nil else { continue }
            try? answer(.done(at: completed), for: checkIn, now: now, calendar: calendar)
        }
    }

    // MARK: Closing days

    /// Writes "Not marked" for every due day that has ended unanswered, from each check-in's first
    /// day to today, so every due day ends with exactly one entry. Paused and not-due days get none,
    /// and entries for check-ins that no longer exist are kept until `forget` removes them. Days
    /// older than `keepDays` are deleted; nil keeps them until the user deletes them.
    public mutating func close(checkIns: [CheckIn], now: Date, calendar: Calendar, keepDays: Int? = CheckInPlanner.keepDays) {
        let today = calendar.startOfDay(for: now)
        // Never written up further back than a year, however long history is kept.
        let back = min(keepDays ?? CheckInPlanner.keepDays, CheckInPlanner.keepDays)
        let oldest = calendar.date(byAdding: .day, value: -back, to: today) ?? today
        for checkIn in checkIns {
            var day = max(calendar.startOfDay(for: checkIn.created), oldest)
            while day <= today {
                if case .notMarked = state(of: checkIn, on: day, now: now, calendar: calendar),
                   entry(checkIn.id, day: CheckInPlanner.stamp(day, calendar)) == nil {
                    let stamp = CheckInPlanner.stamp(day, calendar)
                    let opened = openDay(checkIn.id, day: stamp)
                    let last = checkIn.time(checkIn.lastAsk, on: day, calendar: calendar) ?? now
                    entries.append(CheckInEntry(checkInID: checkIn.id, day: stamp, outcome: .notMarked,
                                                asks: opened?.asks(by: last) ?? 0, putOffs: opened?.putOffs ?? 0))
                }
                guard let next = calendar.date(byAdding: .day, value: 1, to: day) else { break }
                day = next
            }
        }
        let todayStamp = CheckInPlanner.stamp(now, calendar)
        open.removeAll { $0.day != todayStamp }
        open.removeAll { today in entries.contains { $0.checkInID == today.checkInID && $0.day == today.day } }
        pauses.removeAll { $0.until <= oldest }
        if keepDays != nil {
            // Stamps are year, month, day, so they sort as text.
            let cut = CheckInPlanner.stamp(oldest, calendar)
            entries.removeAll { $0.day < cut }
        }
    }

    /// Deletes everything recorded for a check-in.
    public mutating func forget(_ checkInID: String) {
        entries.removeAll { $0.checkInID == checkInID }
        open.removeAll { $0.checkInID == checkInID }
    }
}

/// One ask, worded at the briefing level, ready for the notification centre.
public struct CheckInAsk: Sendable, Equatable, Identifiable {
    /// Opaque: a hash of the check-in's id, the day and the try. Also the notification's identifier,
    /// so the chain can be cancelled from `CheckInPlanner.keys` without opening the vault.
    public var key: String
    public var checkInID: String
    public var fire: Date
    /// Which ask of the day, from 0.
    public var attempt: Int
    public var step: CheckInStep
    public var title: String
    public var body: String

    public var id: String { key }
}

/// How long a check-in's history is kept, chosen in Settings, Check-ins.
public enum CheckInHistoryLength: String, Codable, Sendable, CaseIterable, Identifiable {
    case threeMonths
    case oneYear
    case untilDeleted

    public var id: String { rawValue }

    /// Nil keeps every day until the user deletes it.
    public var days: Int? {
        switch self {
        case .threeMonths: 92
        case .oneYear: CheckInPlanner.keepDays
        case .untilDeleted: nil
        }
    }

    public var label: String {
        switch self {
        case .threeMonths: "3 months"
        case .oneYear: "1 year"
        case .untilDeleted: "Until I delete it"
        }
    }
}

/// Plans the day's asks for each check-in and words them. Plain code, no AI.
public enum CheckInPlanner {
    /// iOS keeps at most 64 pending notification requests per app.
    public static let systemLimit = 64
    /// No gap is shorter than this.
    public static let shortestGap = 5
    /// How far back an unanswered day is written up as Not marked, and how long history is kept
    /// unless Settings, Check-ins says otherwise (`CheckInHistoryLength`).
    public static let keepDays = 365

    /// The asks still to come for one check-in on the day of `now`. None when it isn't due, is
    /// paused, is answered, or has passed its last time. Never after the last time, never more
    /// than `maxTries` in one chain, and nothing before Ask me later's time, after which a new
    /// chain climbs again from the first step.
    ///
    /// `alarms` is true when this device can ring one (`alarms(checkIns:)`): a check-in that finishes
    /// with an alarm then leaves the last few minutes to it. Otherwise every ask is an ordinary one.
    public static func asks(for checkIn: CheckIn, now: Date, log: CheckInLog, level: BriefingLevel,
                            title: String? = nil, lastEventEnd: Date? = nil, alarms: Bool = false,
                            calendar: Calendar) -> [CheckInAsk] {
        guard let planned = chain(checkIn, now: now, log: log, lastEventEnd: lastEventEnd, alarms: alarms, calendar: calendar) else {
            return []
        }
        let day = stamp(now, calendar)
        let next = log.currentStep(of: checkIn, now: now, calendar: calendar)
        return planned.asks.filter { $0.fire > now }.map { slot in
            let words = wording(checkIn, step: slot.step, level: level, title: title, routineStep: next)
            return CheckInAsk(key: key(checkIn.id, day: day, attempt: slot.attempt), checkInID: checkIn.id, fire: slot.fire,
                              attempt: slot.attempt, step: slot.step, title: words.title, body: words.body)
        }
    }

    /// The most pending requests check-ins may use: iOS's limit, less the 7 mornings of the
    /// briefing, the evenings' line about tomorrow, the most nudges `NudgeBuilder` schedules, the most leave-by nudges, the most about bills and a task
    /// timer's time's-up, so together they never pass 64.
    public static let budget = systemLimit - 7 - TomorrowLine.scheduled
        - (NudgeBuilder.maxClashNudges + 1 + NudgeBuilder.maxBirthdayNudges)
        - LeaveByPlanner.maxNudges
        - BillNudges.most
        - TaskTimer.notifications

    /// Added to the asks on the last day planned, since nothing more is planned until Inglenook is
    /// opened again. It holds no title, name or question, so it suits every briefing level.
    public static let keepComing = "Open Inglenook to keep these coming."

    /// Every check-in's asks for today and the next `days - 1` days, within `budget`. Each day's
    /// first ask for every check-in comes before any ask again, so a full plan runs out of
    /// repeats and not of days; repeats then go soonest first. The asks on the last day planned
    /// say to open Inglenook to keep them coming. Inglenook plans again at each unlock.
    /// `lastEventEnds` is from `lastEventEnds(_:calendar:)`, for check-ins that wait for the
    /// day's last event.
    public static func plan(checkIns: [CheckIn], now: Date, log: CheckInLog, level: BriefingLevel,
                            titles: [String: String] = [:], lastEventEnds: [String: Date] = [:], days: Int = 1,
                            budget: Int = budget, alarms: Bool = false, calendar: Calendar) -> [CheckInAsk] {
        let today = calendar.startOfDay(for: now)
        let all = (0..<max(days, 1)).flatMap { offset -> [CheckInAsk] in
            guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { return [] }
            let from = offset == 0 ? now : day
            return checkIns.flatMap { checkIn -> [CheckInAsk] in
                var title: String?
                if case .reminder(let id) = checkIn.subject { title = titles[id] }
                return asks(for: checkIn, now: from, log: log, level: level, title: title,
                            lastEventEnd: lastEventEnds[stamp(day, calendar)], alarms: alarms, calendar: calendar)
            }
        }
        // The first ask still to come for each check-in on each day.
        var firsts = Set<String>()
        var seen = Set<String>()
        for ask in all.sorted(by: { ($0.fire, $0.key) < ($1.fire, $1.key) }) {
            if seen.insert(ask.checkInID + "|" + stamp(ask.fire, calendar)).inserted { firsts.insert(ask.key) }
        }
        var chosen = all.sorted { a, b in
            let aFirst = firsts.contains(a.key), bFirst = firsts.contains(b.key)
            if aFirst != bFirst { return aFirst }
            return (a.fire, a.key) < (b.fire, b.key)
        }
        chosen = Array(chosen.prefix(max(budget, 0))).sorted { ($0.fire, $0.key) < ($1.fire, $1.key) }
        if let last = chosen.last {
            let lastDay = stamp(last.fire, calendar)
            for index in chosen.indices where stamp(chosen[index].fire, calendar) == lastDay {
                chosen[index].body = withKeepComing(chosen[index].body)
            }
        }
        return chosen
    }

    /// "A check-in is waiting. Open Inglenook to answer and to keep these coming.", or the
    /// question with "Open Inglenook to keep these coming." after it.
    static func withKeepComing(_ body: String) -> String {
        let answer = "Open Inglenook to answer."
        if body.hasSuffix(answer) { return String(body.dropLast()) + " and to keep these coming." }
        return body + " " + keepComing
    }

    /// The last time each check-in is planned to ask, by its id, from what `plan` returned. A
    /// check-in with nothing planned has no entry: it isn't due, or Inglenook needs opening.
    public static func plannedUntil(_ asks: [CheckInAsk]) -> [String: Date] {
        var until: [String: Date] = [:]
        for ask in asks { until[ask.checkInID] = max(until[ask.checkInID] ?? ask.fire, ask.fire) }
        return until
    }

    /// When each day's last timed event ends, keyed by the day's stamp. An all-day event has no
    /// end to wait for. An event counts on the day it starts, and only its time is used: no title
    /// or place leaves the calendar.
    public static func lastEventEnds(_ events: [FamilyEvent], calendar: Calendar) -> [String: Date] {
        var ends: [String: Date] = [:]
        for event in events where !event.isAllDay {
            let day = stamp(event.start, calendar)
            ends[day] = max(ends[day] ?? event.end, event.end)
        }
        return ends
    }

    /// Every notification identifier a check-in could use on a day, so an answer can cancel the
    /// whole chain, including asks scheduled before a later or an undo moved them.
    public static func keys(for checkIn: CheckIn, on day: Date, calendar: Calendar) -> [String] {
        let stamp = stamp(day, calendar)
        return (0..<checkIn.maxTries).map { key(checkIn.id, day: stamp, attempt: $0) }
    }

    /// The fire times and steps for a day, before dropping any that have passed, and when the one
    /// after them would be. The alarm is no part of the climb: it comes after it.
    static func schedule(_ checkIn: CheckIn, first: Date, last: Date, laterUntil: Date?)
        -> (asks: [(fire: Date, step: CheckInStep)], next: Date) {
        let climbed = checkIn.steps.filter { $0 != .alarm }
        let steps = climbed.isEmpty ? [.banner] : climbed
        var result: [(fire: Date, step: CheckInStep)] = []
        // Ask me later restarts the climb from the first step at its time.
        var fire = max(first, laterUntil ?? first)
        var climb = 0
        var gap = checkIn.gap
        let tries = checkIn.keepAsking ? checkIn.maxTries : 1
        while result.count < tries, fire <= last {
            let step = steps[min(climb, steps.count - 1)]
            result.append((fire, step))
            if checkIn.shrinkingGap, climb >= 2 { gap = max(gap / 2, shortestGap) }
            climb += 1
            fire = fire.addingTimeInterval(Double(gap) * 60)
        }
        return (result, fire)
    }

    // MARK: Wording

    /// At Titles, times and names: whose it is and the question. Below that: only that a check-in
    /// is waiting, with no question, title or name, as the briefing level allows on the lock screen.
    public static func wording(_ checkIn: CheckIn, step: CheckInStep, level: BriefingLevel,
                               title: String? = nil, routineStep: Int? = nil) -> (title: String, body: String) {
        switch level {
        case .details:
            var question: String
            switch checkIn.subject {
            case .own(let text): question = BriefingBuilder.short(text)
            case .reminder: question = title.map { "Have you done \(BriefingBuilder.short($0))?" } ?? "A check-in is waiting."
            }
            // A routine says which step is next: "Morning: Breakfast, 2 of 3".
            let steps = checkIn.routineSteps
            if !steps.isEmpty {
                let index = min(routineStep ?? 0, steps.count - 1)
                question += ": \(BriefingBuilder.short(steps[index])), \(index + 1) of \(steps.count)"
            }
            if let person = checkIn.person.map(BriefingBuilder.short), !person.isEmpty {
                return ("\(person), check-in", question)
            }
            return ("Check-in", question)
        case .summary, .off:
            return ("Check-in", "A check-in is waiting. Open Inglenook to answer.")
        }
    }

    /// The only count shown: today's. "4 of 6 done". No streaks.
    public static func todayLine(checkIns: [CheckIn], log: CheckInLog, now: Date, calendar: Calendar) -> String? {
        let states = checkIns.map { log.state(of: $0, on: now, now: now, calendar: calendar) }
        let due = states.filter { if case .notDue = $0 { false } else { true } }
        guard !due.isEmpty else { return nil }
        let done = due.filter { if case .done = $0 { true } else { false } }.count
        return "\(done) of \(due.count) done"
    }

    // MARK: Helpers

    static func key(_ checkInID: String, day: String, attempt: Int) -> String {
        "checkin-" + NudgeBuilder.key("checkin", checkInID, day, String(attempt))
    }

    public static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        let month = parts.month ?? 0, day = parts.day ?? 0
        return "\(parts.year ?? 0)-\(month < 10 ? "0" : "")\(month)-\(day < 10 ? "0" : "")\(day)"
    }
}

/// The history as CSV, for the share sheet. Only what the user chose to export leaves, and only
/// when they share it.
public enum CheckInExport {
    public static func csv(_ checkIn: CheckIn, title: String, log: CheckInLog, calendar: Calendar) -> String {
        var lines = ["Check-in,Day,Outcome,Time,Asks,Put off,Added later,Planned minutes,Note"]
        func quoted(_ text: String) -> String { "\"" + text.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        let name = quoted(title)
        for entry in log.entries.filter({ $0.checkInID == checkIn.id }).sorted(by: { $0.day < $1.day }) {
            let outcome: String
            switch entry.outcome {
            case .done: outcome = "Done"
            case .skipped: outcome = "Skipped"
            case .notMarked: outcome = "Not marked"
            }
            let time = entry.at.map { BriefingBuilder.time($0, calendar) } ?? ""
            lines.append([name, entry.day, outcome, time, String(entry.asks), String(entry.putOffs),
                          entry.addedLater ? "Yes" : "No", entry.planned.map(String.init) ?? "",
                          entry.note.map(quoted) ?? ""].joined(separator: ","))
        }
        return lines.joined(separator: "\n") + "\n"
    }
}

/// Plain counting over the history. Nothing shows from fewer than `minimumEntries`, and every line
/// carries its count.
public enum CheckInPatterns {
    public static let minimumEntries = 5
    public static let recentDays = 14

    /// The last due days, newest first, with their entries.
    public static func recent(_ checkIn: CheckIn, log: CheckInLog, limit: Int = recentDays) -> [CheckInEntry] {
        Array(log.entries.filter { $0.checkInID == checkIn.id }.sorted { $0.day > $1.day }.prefix(limit))
    }

    /// "Done 7 of the last 8 Tuesdays" for a check-in on one weekday, otherwise "Done 7 of the
    /// last 8 days". Nil under the minimum.
    public static func fact(_ checkIn: CheckIn, log: CheckInLog, calendar: Calendar) -> String? {
        let entries = recent(_: checkIn, log: log, limit: 8)
        guard entries.count >= minimumEntries else { return nil }
        let done = entries.filter { $0.outcome == .done }.count
        var noun = "days"
        if checkIn.weekdays.count == 1, let weekday = checkIn.weekdays.first {
            noun = weekdayNames[weekday - 1] + "s"
        }
        return "Done \(done) of the last \(entries.count) \(noun)"
    }

    /// The usual time it is done, as minutes after midnight: the median of done entries. Nil under the minimum.
    public static func usualDoneTime(_ checkIn: CheckIn, log: CheckInLog, calendar: Calendar) -> (minutes: Int, count: Int)? {
        let times = log.entries.filter { $0.checkInID == checkIn.id && $0.outcome == .done }.compactMap(\.at)
            .map { calendar.component(.hour, from: $0) * 60 + calendar.component(.minute, from: $0) }.sorted()
        guard times.count >= minimumEntries else { return nil }
        return (times[times.count / 2], times.count)
    }

    static let weekdayNames = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
}
