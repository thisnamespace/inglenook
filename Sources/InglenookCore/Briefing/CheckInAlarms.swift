import Foundation

// The last step of the ladder (roadmap 8.5): a check-in that must not be missed may finish with an
// alarm, which sounds through silent mode and a Focus. Off until "Finish with an alarm" is switched
// on for that check-in, and only after its other asks went unanswered. Here is when it rings, for
// which check-ins, what it says and what stops it; the app hands the result to AlarmKit
// (`CheckInAlarmScheduler`). Plain code, no AI (rule 12).

/// One alarm to hand iOS: at most one for a check-in on a day.
public struct CheckInAlarm: Sendable, Equatable, Identifiable {
    /// Made from the check-in's random id and the day, so an answer can cancel it with the vault
    /// shut, and planning the day again puts it in the old one's place.
    public var id: UUID
    public var checkInID: String
    public var fire: Date
    /// What it says at the briefing level.
    public var title: String

    /// What it says with iOS's Show Previews taken into account. iOS shows a notification's
    /// placeholder until Face ID knows it's you, but an alarm's words show on a locked phone as they
    /// are. So unless previews always show, the alarm says only what the placeholder does.
    public func title(previewsAlwaysShow: Bool) -> String {
        previewsAlwaysShow ? title : NotificationPreview.checkIn.placeholder
    }
}

/// Every alarm that should be set, and which of those already due may go on ringing. Any other
/// alarm iOS holds for Inglenook is cancelled.
public struct CheckInAlarmPlan: Sendable, Equatable {
    public var alarms: [CheckInAlarm]
    /// Today's check-ins still unanswered. An alarm of theirs that is ringing isn't silenced by
    /// Inglenook planning again: only an answer does that, or the person's own tap.
    public var unanswered: Set<UUID>

    public init(alarms: [CheckInAlarm] = [], unanswered: Set<UUID> = []) {
        self.alarms = alarms
        self.unanswered = unanswered
    }

    /// No alarms, and any ringing stops: the briefing is off, or this device may not set alarms.
    public static let empty = CheckInAlarmPlan()

    /// How close to its time an alarm is left as it is, rather than cancelled and set again too late.
    static let tooLate: TimeInterval = 2

    /// True for an alarm iOS holds that stays as it is. `fire` is when iOS has it set for.
    public func leavesAlone(_ id: UUID, ringing: Bool, fire: Date?, now: Date) -> Bool {
        if let planned = alarms.first(where: { $0.id == id }) {
            guard !ringing, let fire else { return false }
            return abs(fire.timeIntervalSince(planned.fire)) < 1 && planned.fire.timeIntervalSince(now) < Self.tooLate
        }
        // Due by now but not yet said to be ringing is the same thing, a moment earlier.
        return unanswered.contains(id) && (ringing || (fire.map { $0 <= now } ?? false))
    }
}

extension CheckIn {
    /// "Finish with an alarm" is on for this check-in.
    public var finishesWithAlarm: Bool { steps.contains(.alarm) }
}

extension CheckInPlanner {
    /// An alarm comes at least this long after the ask before it, so there is time to answer. An ask
    /// that would fall closer gives way to it, unless it is the only one.
    static let beforeAlarm = TimeInterval(shortestGap * 60)

    /// The same for a check-in and a day every time, and it says nothing about either.
    public static func alarmID(_ checkInID: String, day: String) -> UUID {
        var hex = Array(NudgeBuilder.key("checkin-alarm", checkInID, day))
        for place in [20, 16, 12, 8] { hex.insert("-", at: place) }
        // 32 hex digits always make a UUID.
        return UUID(uuidString: String(hex)) ?? UUID()
    }

    /// A day's asks for a check-in that is still waiting, passed or not, and when its alarm rings: a
    /// gap after the last ask, and never after the last time. Nil once it is answered, not due or
    /// paused. No alarm when it is off, when it falls in a pause, or when no ask comes before it.
    static func chain(_ checkIn: CheckIn, now: Date, log: CheckInLog, lastEventEnd: Date?, alarms: Bool, calendar: Calendar)
        -> (asks: [(attempt: Int, fire: Date, step: CheckInStep)], alarm: Date?)? {
        guard case .waiting(let laterUntil) = log.state(of: checkIn, on: now, now: now, calendar: calendar),
              let first = checkIn.firstAsk(on: now, lastEventEnd: lastEventEnd, calendar: calendar),
              let last = checkIn.time(checkIn.lastAsk, on: now, calendar: calendar) else { return nil }
        func paused(_ date: Date) -> Bool { log.pauses.contains { $0.covers(date) } }
        let times = schedule(checkIn, first: first, last: last, laterUntil: laterUntil)
        let asks = times.asks.enumerated().map { (attempt: $0.offset, fire: $0.element.fire, step: $0.element.step) }
            .filter { !paused($0.fire) }
        let alarm = min(times.next, last)
        guard alarms, checkIn.finishesWithAlarm, !paused(alarm) else { return (asks, nil) }
        // An ask from before the check-in was made never went, so it doesn't count as unanswered.
        let made = asks.filter { $0.fire >= checkIn.created }
        guard let only = made.first, only.fire < alarm else { return (asks, nil) }
        let kept = asks.filter { $0.attempt == only.attempt || alarm.timeIntervalSince($0.fire) >= beforeAlarm }
        return (kept, alarm)
    }

    /// The alarms for today and the next `days - 1` days, one for each check-in on each day it is due.
    /// `asks` is what `plan` returned with `alarms` true: a day whose asks found no room there gets no
    /// alarm, since an alarm is never the first ask. None with the briefing off.
    public static func alarms(checkIns: [CheckIn], asks: [CheckInAsk], now: Date, log: CheckInLog, level: BriefingLevel,
                              titles: [String: String] = [:], lastEventEnds: [String: Date] = [:], days: Int = 1,
                              calendar: Calendar) -> CheckInAlarmPlan {
        guard level != .off else { return .empty }
        let today = calendar.startOfDay(for: now)
        var plan = CheckInAlarmPlan()
        for checkIn in checkIns where checkIn.finishesWithAlarm {
            for offset in 0..<max(days, 1) {
                guard let day = calendar.date(byAdding: .day, value: offset, to: today) else { continue }
                let from = offset == 0 ? now : day
                let dayStamp = stamp(day, calendar)
                guard let planned = chain(checkIn, now: from, log: log, lastEventEnd: lastEventEnds[dayStamp], alarms: true,
                                          calendar: calendar),
                      let fire = planned.alarm, fire > now else { continue }
                let went = planned.asks.contains { $0.fire <= now && $0.fire >= checkIn.created }
                let goes = asks.contains { $0.checkInID == checkIn.id && $0.fire < fire && $0.fire >= day }
                guard went || goes else { continue }
                var title: String?
                if case .reminder(let id) = checkIn.subject { title = titles[id] }
                let words = alarmTitle(checkIn, level: level, title: title,
                                       routineStep: log.currentStep(of: checkIn, now: from, calendar: calendar))
                plan.alarms.append(CheckInAlarm(id: alarmID(checkIn.id, day: dayStamp), checkInID: checkIn.id, fire: fire, title: words))
            }
            if isUnanswered(checkIn, log: log, now: now, calendar: calendar) {
                plan.unanswered.insert(alarmID(checkIn.id, day: stamp(now, calendar)))
            }
        }
        plan.alarms.sort { ($0.fire, $0.checkInID) < ($1.fire, $1.checkInID) }
        return plan
    }

    /// Waiting for an answer today, or past its last time without one. Not while it is put off: Ask
    /// me later is an answer, so it stops the ringing.
    private static func isUnanswered(_ checkIn: CheckIn, log: CheckInLog, now: Date, calendar: Calendar) -> Bool {
        switch log.state(of: checkIn, on: now, now: now, calendar: calendar) {
        case .waiting, .notMarked: (log.openDay(checkIn.id, day: stamp(now, calendar))?.laterUntil ?? now) <= now
        case .done, .skipped, .notDue: false
        }
    }

    /// An alarm has one line, so it is the notification's two in one: "Sam, check-in: Have you taken
    /// your morning medication?" at Titles, times and names, and only that one is waiting below that.
    public static func alarmTitle(_ checkIn: CheckIn, level: BriefingLevel, title: String? = nil, routineStep: Int? = nil) -> String {
        guard level == .details else { return NotificationPreview.checkIn.placeholder }
        let words = wording(checkIn, step: .alarm, level: level, title: title, routineStep: routineStep)
        return checkIn.person.map(BriefingBuilder.short)?.isEmpty == false ? "\(words.title): \(words.body)" : words.body
    }
}
