import Foundation
import InglenookCore
import UserNotifications
#if os(iOS)
import ActivityKit
#endif

/// Shows a task timer outside the app: one local notification when time is up, and on iPhone
/// and iPad a Live Activity on the Lock Screen while it runs. Both are worded by `TaskTimer` at
/// the briefing level (rule 10). No push server: the Live Activity counts down by itself.
enum TaskTimerScheduler {
    static func start(_ timer: TaskTimer, title: String?, level: BriefingLevel, now: Date = Date()) async {
        await stop()
        guard timer.ends > now else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        if status == .authorized || status == .provisional {
            let words = TaskTimer.timeUp(title: title, level: level)
            let content = UNMutableNotificationContent()
            content.title = words.title
            content.body = words.body
            content.sound = .default
            content.categoryIdentifier = NotificationPreview.taskTimer.category
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: timer.ends.timeIntervalSince(now), repeats: false)
            try? await center.add(UNNotificationRequest(identifier: TaskTimer.notificationID, content: content, trigger: trigger))
        }
        #if os(iOS)
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = TaskTimerAttributes(label: TaskTimer.label(title: title, level: level), started: timer.started)
        // Stale at the end, so the Lock Screen says "Time's up" without Inglenook running.
        let content = ActivityContent(state: TaskTimerAttributes.ContentState(ends: timer.ends), staleDate: timer.ends)
        _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
        #endif
    }

    /// Takes the timer off the Lock Screen and cancels its time's-up, delivered or not.
    static func stop() async {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: [TaskTimer.notificationID])
        center.removeDeliveredNotifications(withIdentifiers: [TaskTimer.notificationID])
        #if os(iOS)
        for activity in Activity<TaskTimerAttributes>.activities where activity.attributes.sitting != true {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }
}

/// Shows a Sit with me session on the Lock Screen and in the Dynamic Island while it counts down,
/// as the task timer is shown: the task at Titles, times and names, and "Timer" below that
/// (rule 10). It has no buttons, so a tap opens Inglenook. Nothing is kept: the activity goes
/// when the session ends or is stopped.
enum SitWithMeActivity {
    static func start(task: String, started: Date, ends: Date, level: BriefingLevel) async {
        await stop()
        #if os(iOS)
        guard ends > Date(), ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let attributes = TaskTimerAttributes(label: TaskTimer.label(title: task, level: level),
                                             started: started, sitting: true)
        let content = ActivityContent(state: TaskTimerAttributes.ContentState(ends: ends), staleDate: ends)
        _ = try? Activity.request(attributes: attributes, content: content, pushType: nil)
        #endif
    }

    static func stop() async {
        #if os(iOS)
        for activity in Activity<TaskTimerAttributes>.activities where activity.attributes.sitting == true {
            await activity.end(nil, dismissalPolicy: .immediate)
        }
        #endif
    }
}
