#if os(iOS)
import Foundation
import InglenookCore
import UserNotifications

/// "New message in your family chat", put up while Inglenook is locked (Michael's decision, 30 Dec 2026). iCloud wakes the
/// app with a push that says nothing; this reads only the small file outside the vault, for the briefing level and the
/// quiet hours, and shows the same fixed words every time. It never opens the vault and never asks iCloud for anything.
enum FamilyChatNotifier {
    static func show(now: Date = Date()) async -> Bool {
        guard FamilyChatNotice.isDue(LockScreenStore.load(), now: now, calendar: .current) else { return false }
        let center = UNUserNotificationCenter.current()
        let status = await center.notificationSettings().authorizationStatus
        guard status == .authorized || status == .provisional else { return false }
        let content = UNMutableNotificationContent()
        content.title = FamilyChatNotice.title
        content.body = FamilyChatNotice.body
        content.sound = .default
        content.categoryIdentifier = NotificationPreview.familyChat.category
        content.threadIdentifier = NotificationPreview.familyChat.thread
        // One at a time: another message takes its place, so no count builds up.
        try? await center.add(UNNotificationRequest(identifier: FamilyChatNotice.notificationID, content: content, trigger: nil))
        return true
    }

    /// Once the chat has been looked at, or is off.
    static func clear() {
        UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: [FamilyChatNotice.notificationID])
    }
}
#endif
