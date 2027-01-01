import Foundation
import InglenookCore
import UserNotifications

/// Hands the walk and stretch nudges, a health plan's look back at the week and the question about next week to iOS as local notifications, as `NudgeScheduler` does for the
/// others. No push server: `MovementNudges` plans them while Inglenook is unlocked. The words are the
/// same at every level, with no figure in them.
enum MovementScheduler {
    static let prefix = LockScreenItem.movementPrefix

    /// One put off from the reminder itself, which planning the rest again leaves alone.
    private static let laterID = prefix + "workout-later"

    static func cancelAll(butLater: Bool = false) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) && !(butLater && $0 == laterID) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }

    /// Today's reminders to work out still to come, and any showing, once one is answered.
    static func cancelWorkouts(on day: Date, calendar: Calendar = .current) async {
        let center = UNUserNotificationCenter.current(), workouts = prefix + MovementNudge.Kind.workout.rawValue
        func isToday(_ request: UNNotificationRequest, _ date: Date?) -> Bool {
            request.identifier == laterID || request.identifier.hasPrefix(workouts) && date.map { calendar.isDate($0, inSameDayAs: day) } ?? false
        }
        let pending = await center.pendingNotificationRequests().filter { isToday($0, ($0.trigger as? UNCalendarNotificationTrigger)?.nextTriggerDate()) }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let showing = await center.deliveredNotifications().filter { $0.request.identifier.hasPrefix(workouts) }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: showing)
    }

    /// Once more, an hour on, and not after 8 in the evening unless it was asked for later than that.
    static func askLater(now: Date = Date(), calendar: Calendar = .current) async {
        let nudge = WorkoutReminders.later, hour = calendar.component(.hour, from: nudge.fire)
        guard calendar.isDate(nudge.fire, inSameDayAs: now), hour < (calendar.component(.hour, from: now) >= 20 ? NudgeBuilder.quietFromHour : 20) else { return }
        let content = UNMutableNotificationContent()
        content.title = nudge.title
        content.body = nudge.body
        content.sound = .default
        content.threadIdentifier = prefix + nudge.kind.rawValue
        content.categoryIdentifier = NotificationPreview.workout.category
        let trigger = UNTimeIntervalNotificationTrigger(timeInterval: WorkoutReminders.laterAfter, repeats: false)
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: laterID, content: content, trigger: trigger))
    }

    /// Replaces every one still to come.
    static func reschedule(_ nudges: [MovementNudge], aloud: Bool = false, now: Date = Date(), calendar: Calendar = .current) async {
        await cancelAll(butLater: true)
        guard !nudges.isEmpty else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }
        for nudge in nudges where nudge.fire > now {
            let content = UNMutableNotificationContent()
            content.title = nudge.title
            content.body = nudge.body
            content.sound = .default
            content.threadIdentifier = prefix + nudge.kind.rawValue
            // With previews hidden, iOS says only that it is a nudge (`NotificationPreview`).
            let preview: NotificationPreview = switch nudge.kind {
            case .walk: .walk
            case .stand: .stand
            case .week: .weekBack
            case .nextWeek: .nextWeek
            case .workout: .workout
            }
            #if os(iOS)
            // The last ask, aloud, where its clip has been made (`AppModel.workoutClips`).
            if nudge.isLastAsk, aloud, FileManager.default.fileExists(atPath: CheckInClipStore.folder.appendingPathComponent(WorkoutReminders.aloud.file).path) {
                content.sound = UNNotificationSound(named: UNNotificationSoundName(WorkoutReminders.aloud.file))
            }
            #endif
            content.categoryIdentifier = preview.category
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nudge.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + nudge.key, content: content, trigger: trigger))
        }
    }
}
