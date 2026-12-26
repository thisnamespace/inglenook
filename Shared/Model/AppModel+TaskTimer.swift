import Foundation
import InglenookCore

/// A timer on one to-do. Your own tap starts and stops it: no brain, nothing to confirm (rule 12).
/// The vault keeps the to-do's id and the times; the title is read live.
extension AppModel {
    var taskTimer: TaskTimer? { vault.taskTimer }

    /// The to-do the timer is on, if it is still open.
    var taskTimerReminder: FamilyReminder? {
        guard let timer = vault.taskTimer else { return nil }
        return reminders.first { $0.id == timer.reminderID && !$0.isDone }
    }

    /// Starts a timer on a to-do, in place of any already running.
    func startTimer(on reminder: FamilyReminder, minutes: Int, now: Date = Date()) async {
        let timer = TaskTimer(reminderID: reminder.id, minutes: minutes, started: now)
        update { $0.taskTimer = timer }
        guard !isUITest else { return }
        // Read before the wait: a lock while iOS asks would leave an empty vault, and the level off.
        let level = vault.lockScreenSettings.level
        _ = await BriefingScheduler.requestPermission()
        await TaskTimerScheduler.start(timer, title: titleForOthers(reminder), level: level, now: now)
    }

    func stopTimer() async {
        guard vault.taskTimer != nil else { return }
        update { $0.taskTimer = nil }
        guard !isUITest else { return }
        await TaskTimerScheduler.stop()
    }

    /// Ticks the timer's to-do off and stops the timer.
    func finishTimedTask() async throws {
        if let reminder = taskTimerReminder { try setReminder(reminder, done: true) }
        await stopTimer()
    }

    /// Clears a timer whose to-do has been ticked off or deleted, or that ended long ago and
    /// was never dismissed.
    func syncTaskTimer(now: Date = Date()) async {
        guard let timer = vault.taskTimer else { return }
        let gone = remindersOn && taskTimerReminder == nil
        let old = now.timeIntervalSince(timer.ends) > 2 * 60 * 60
        if gone || old || !remindersOn { await stopTimer() }
    }
}
