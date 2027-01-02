import Foundation
import InglenookCore
import UserNotifications

/// Schedules the one morning message (`DailyMessage`) as local notifications. No push server: each one is worked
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
    /// - Parameter evening: when the one line about tomorrow comes, if it does (`TomorrowLine`).
    /// - Parameter occasions: birthdays and the like up to three weeks ahead, for the mornings they are said (`Occasions`).
    /// - Parameter morning: what the message says besides the day (`MorningNote`), and the changes waiting for a yes. What was
    ///   handed over and not looked at is counted here, without being opened.
    /// Returns false when iOS won't take notifications, so that nothing counts as said.
    /// Each morning made from what was read `now` says when that was, if it is long before it shows.
    @discardableResult
    static func reschedule(level: BriefingLevel, hour: Int, minute: Int, events: [FamilyEvent], leaveBy: [String: Date] = [:],
                           weekCycle: WeekCycle? = nil, calendarsReadable: Bool = true, chores: [FamilyReminder]? = nil,
                           remindersReadable: Bool = true, meals: LockScreenMeals? = nil, evening: EveningSettings = .standard, occasions: [FamilyEvent] = [],
                           birthdayCalendarIDs: Set<String> = [], morning: LockScreenMorning? = nil, now: Date = Date(),
                           calendar: Calendar = .current) async -> Bool {
        await cancelAll()
        guard level != .off else { return false }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }

        let today = calendar.startOfDay(for: now)
        let handedOver = CaptureInboxLocation.root.map { (QuietInboxFolder(root: $0), CaptureInboxFolder(root: $0)) }
        for offset in 0..<DailyMessage.mornings {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: day),
                  fire > now,
                  let briefing = DailyMessage.build(
                      shownAt: fire, events: events, level: level, calendar: calendar, leaveBy: leaveBy, weekCycle: weekCycle,
                      calendarsReadable: calendarsReadable, chores: chores, remindersReadable: remindersReadable, meals: meals,
                      readAt: now, occasions: occasions, birthdayCalendarIDs: birthdayCalendarIDs,
                      notes: morning?.notes(on: day, calendar: calendar) ?? [],
                      waiting: (morning?.changes ?? 0) + (handedOver.map { $0.0.toLookAt(on: fire) + $0.1.toLookAt(on: fire) } ?? 0))
            else { continue }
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
        await scheduleTomorrow(level: level, events: events, evening: evening, calendarsReadable: calendarsReadable, now: now, calendar: calendar)
        return true
    }

    /// The line about tomorrow for the next few evenings, which `cancelAll` took off with the mornings. Nothing for an
    /// evening before a day with nothing on, or one whose events were read too long before to be sure of.
    private static func scheduleTomorrow(level: BriefingLevel, events: [FamilyEvent], evening: EveningSettings, calendarsReadable: Bool,
                                         now: Date, calendar: Calendar) async {
        guard let minutes = evening.tomorrowAt, calendarsReadable else { return }
        let center = UNUserNotificationCenter.current()
        let today = calendar.startOfDay(for: now)
        for offset in 0..<TomorrowLine.scheduled {
            guard let day = calendar.date(byAdding: .day, value: offset, to: today),
                  let fire = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: day), fire > now,
                  let text = TomorrowLine.text(evening: day, events: events, level: level, calendar: calendar) else { continue }
            let content = UNMutableNotificationContent()
            content.title = "Tomorrow"
            content.body = BriefingBuilder.isOld(readAt: now, shownAt: fire) ? text + " Open Inglenook to see any changes." : text
            content.sound = .default
            content.categoryIdentifier = NotificationPreview.tomorrow.category
            content.threadIdentifier = NotificationPreview.tomorrow.thread
            if evening.readsTomorrow { content.userInfo = ["hear": HeardPart.tomorrow.rawValue] }
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: LockScreenItem.tomorrowPrefix + String(offset), content: content, trigger: trigger))
        }
    }
}
