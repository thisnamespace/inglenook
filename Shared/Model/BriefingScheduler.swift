import Foundation
import InglenookCore
import UserNotifications

/// Schedules the morning briefing as local notifications. No push server: each one is worked
/// out on the device while Inglenook is open, and again by the background check while it is closed
/// (`BackgroundNudges`), for the next 7 mornings, and held by iOS until its time. A morning made
/// from what was read long before says when it was read, never "Nothing on".
enum BriefingScheduler {
    static let prefix = LockScreenItem.briefingPrefix

    static func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }

    /// Replaces every scheduled briefing. With the level off, it only removes them.
    /// - Parameter weekCycle: the copy that may go outside the lock, nil below Titles, times and names.
    /// - Parameter calendarsReadable: false when iOS has taken calendar access away, so each
    ///   morning says it can't read them rather than "Nothing on".
    /// - Parameter chores: the reminders read now, for the chores due each day; nil with Reminders off.
    /// - Parameter meals: the meals that may sit outside the lock, for each evening's meal.
    /// Each morning made from what was read `now` says when that was, if it is long before it shows.
    static func reschedule(level: BriefingLevel, hour: Int, minute: Int, events: [FamilyEvent], leaveBy: [String: Date] = [:],
                           weekCycle: WeekCycle? = nil, calendarsReadable: Bool = true, chores: [FamilyReminder]? = nil,
                           remindersReadable: Bool = true, meals: LockScreenMeals? = nil, now: Date = Date(),
                           calendar: Calendar = .current) async {
        await cancelAll()
        guard level != .off else { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return }

        let today = calendar.startOfDay(for: now)
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  fire > now,
                  let briefing = BriefingBuilder.build(for: day, events: events, level: level, calendar: calendar,
                                                        leaveBy: leaveBy, weekCycle: weekCycle,
                                                        calendarsReadable: calendarsReadable, chores: chores,
                                                        remindersReadable: remindersReadable, meals: meals,
                                                        readAt: now, shownAt: fire) else { continue }
            let content = UNMutableNotificationContent()
            content.title = briefing.title
            content.body = briefing.body
            content.sound = .default
            // Show Previews decides whether the words show before Face ID; when it hides them, iOS
            // says the category's placeholder instead (`NotificationPreview`).
            content.categoryIdentifier = NotificationPreview.briefing.category
            content.threadIdentifier = NotificationPreview.briefing.thread
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + String(offset), content: content, trigger: trigger))
        }
    }
}
