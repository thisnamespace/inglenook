import Foundation
import InglenookCore

/// The alarm a check-in may finish with (roadmap 8.5), on iPhone and iPad. Off until switched on for
/// that check-in. The Mac keeps the choice and rings nothing.
extension AppModel {
    /// True when this device can ring one: the person allowed alarms, and something may show outside
    /// the lock.
    var checkInAlarmsReady: Bool {
        #if os(iOS)
        return !isUITest && vault.lockScreenSettings.level != .off && CheckInAlarmScheduler.isAllowed
        #else
        return false
        #endif
    }

    /// Why no alarm would ring, though one is switched on. Nil when nothing is in the way.
    var checkInAlarmProblem: String? {
        #if os(iOS)
        if vault.lockScreenSettings.level == .off { return CheckInText.alarmNeedsBriefing }
        guard !isUITest, !CheckInAlarmScheduler.isAllowed else { return nil }
        return CheckInAlarmScheduler.isRefused ? CheckInText.alarmsRefused : CheckInText.alarmsNotAsked
        #else
        return nil
        #endif
    }

    /// The alarms to come, worked out from the vault as it is now.
    func plannedCheckInAlarms(now: Date = Date()) -> CheckInAlarmPlan {
        guard checkInAlarmsReady else { return .empty }
        var titles: [String: String] = [:]
        for reminder in remindersForOthers { titles[reminder.id] = reminder.title }
        return CheckInPlanner.alarms(checkIns: checkInsAskedHere, asks: plannedCheckInAsks(log: vault.checkInLog, now: now), now: now,
                                     log: vault.checkInLog, level: vault.lockScreenSettings.level, titles: titles,
                                     lastEventEnds: CheckInPlanner.lastEventEnds(events, calendar: .current),
                                     days: CheckInScheduler.daysAhead, calendar: .current)
    }

    /// Hands iOS the alarms to come, and cancels those an answer, a change or a deleted check-in has
    /// done away with. Nothing is awaited between working them out and queueing them, so the last
    /// one queued is always the newest.
    func syncCheckInAlarms(now: Date = Date()) {
        #if os(iOS)
        guard state == .unlocked, !isUITest else { return }
        CheckInAlarmScheduler.apply(plannedCheckInAlarms(now: now))
        #endif
    }

    /// Why a check-in here that finishes with an alarm wouldn't, for Settings, Check-ins.
    func checkInAlarmNotice() async -> String? {
        #if os(iOS)
        guard checkInsAskedHere.contains(where: \.finishesWithAlarm) else { return nil }
        if let problem = checkInAlarmProblem { return problem }
        guard !isUITest else { return nil }
        // Set again first, so a check-in saved a moment ago isn't reported as missing.
        syncCheckInAlarms()
        return await CheckInAlarmScheduler.holdsAll(plannedCheckInAlarms()) ? nil : CheckInText.alarmsNotAllSet
        #else
        return nil
        #endif
    }
}
