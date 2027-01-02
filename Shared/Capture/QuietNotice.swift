import Foundation
import InglenookCore
import UserNotifications

/// What was saved without opening Inglenook is counted in the morning message (`DailyMessage`). With that message off, the
/// quiet inbox has one notification a day of its own: a count and nothing else.
enum QuietNotice {
    static let identifier = "com.thisnamespace.inglenook.quiet"

    /// After something was saved. Nothing without permission, which is never asked for here.
    static func sendIfDue(_ inbox: QuietInboxFolder, now: Date = Date()) async {
        guard LockScreenStore.load().level == .off else {
            #if os(iOS)
            // The message already set for the morning gets the new count.
            await BackgroundNudges.run(now: now)
            #endif
            return
        }
        // Not once the person has it quiet for the evening: the next thing saved says it.
        if let evening = LockScreenStore.load().evening, evening.isQuiet(now, calendar: .current) { return }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional, let text = inbox.noticeIfDue(now: now) else { return }
        let content = UNMutableNotificationContent()
        content.title = "Inglenook"
        content.body = text
        try? await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: nil))
    }

    /// Once they are read, or Capture is off, the count is out of date.
    static func clear() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [identifier])
    }
}
