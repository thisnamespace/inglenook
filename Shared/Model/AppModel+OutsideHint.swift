import Foundation
import InglenookCore
import UserNotifications

// Below Titles, times and names, the first notification Inglenook sends says how to show more, in
// one short line (Michael's decision, 26 Dec 2026). `OutsideHint` picks which; this puts it on.
extension AppModel {
    /// Adds `OutsideHint.line` to the earliest of Inglenook's waiting notifications, and keeps when
    /// that one comes, so once it has come the line is never added again. Run after the briefing,
    /// nudges or check-ins are scheduled again, since that replaces the notification that held it.
    /// A nudge the background check adds while locked never carries it.
    func placeOutsideHint() async {
        guard state == .unlocked, !isUITest else { return }
        let mark = openMark
        let now = Date()
        let level = vault.lockScreenSettings.level
        guard !OutsideHint.given(hintAt: vault.app.outsideHintAt, now: now), level != .details else { return }
        let center = UNUserNotificationCenter.current()
        let requests = await center.pendingNotificationRequests()
        var fires: [String: Date] = [:]
        for request in requests {
            if let fire = Self.fireDate(of: request.trigger) { fires[request.identifier] = fire }
        }
        guard let carrier = OutsideHint.carrier(fires.map { (id: $0.key, fire: $0.value) }, level: level,
                                                hintAt: vault.app.outsideHintAt, now: now),
              let request = requests.first(where: { $0.identifier == carrier.id }),
              let content = request.content.mutableCopy() as? UNMutableNotificationContent else { return }
        if !content.body.hasSuffix(OutsideHint.line) {
            content.body = OutsideHint.body(content.body)
            // The same identifier replaces the waiting one, with its trigger, sound and category kept.
            try? await center.add(UNNotificationRequest(identifier: request.identifier, content: content,
                                                        trigger: request.trigger))
        }
        guard stillOpen(mark) else { return }
        if vault.app.outsideHintAt != carrier.fire { update { $0.app.outsideHintAt = carrier.fire } }
    }

    /// When a waiting notification comes, for the two kinds of trigger Inglenook uses.
    nonisolated static func fireDate(of trigger: UNNotificationTrigger?) -> Date? {
        if let calendar = trigger as? UNCalendarNotificationTrigger { return calendar.nextTriggerDate() }
        if let interval = trigger as? UNTimeIntervalNotificationTrigger { return interval.nextTriggerDate() }
        return nil
    }
}
