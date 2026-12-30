import Foundation
import InglenookCore
import UserNotifications

/// Hands the walk and stretch nudges, a health plan's look back at the week and the question about next week to iOS as local notifications, as `NudgeScheduler` does for the
/// others. No push server: `MovementNudges` plans them while Inglenook is unlocked. The words are the
/// same at every level, with no figure in them.
enum MovementScheduler {
    static let prefix = LockScreenItem.movementPrefix

    static func cancelAll() async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: pending)
    }

    /// Replaces every one still to come.
    static func reschedule(_ nudges: [MovementNudge], now: Date = Date(), calendar: Calendar = .current) async {
        await cancelAll()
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
            }
            content.categoryIdentifier = preview.category
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: nudge.fire)
            let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
            try? await center.add(UNNotificationRequest(identifier: prefix + nudge.key, content: content, trigger: trigger))
        }
    }
}
