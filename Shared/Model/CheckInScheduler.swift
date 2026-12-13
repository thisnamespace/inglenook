import Foundation
import Observation
import InglenookCore
import UserNotifications

/// Hands the check-ins' asks to iOS as local notifications, while Inglenook is unlocked. No push
/// server: `CheckInPlanner` works out the whole chain in advance, since an app can't wake itself
/// to decide to ask again, and an answer cancels what is left of it.
enum CheckInScheduler {
    /// Every ask's key already starts with this.
    static let prefix = "checkin-"
    static let category = "inglenook.checkin"
    /// A routine's asks. Its Done ticks one step, which needs the vault, so it opens Inglenook.
    static let routineCategory = "inglenook.checkin.routine"
    static let categories: Set<String> = [category, routineCategory]
    /// How far ahead to plan. Inglenook plans again at each unlock.
    static let daysAhead = 7

    enum Action: String {
        case done = "inglenook.checkin.done"
        /// Done without unlocking: a line in the ledger, and Inglenook stays shut.
        case tick = "inglenook.checkin.tick"
        case later = "inglenook.checkin.later"
        case skip = "inglenook.checkin.skip"
    }

    /// Done, Ask me later and Skip today. Done on a plain check-in is recorded without unlocking,
    /// through the ledger (rule 10; decision 1 in docs/plans/extra-support.md). The others open
    /// Inglenook, which asks for Face ID before it records anything.
    static func registerCategory() {
        let opens: UNNotificationActionOptions = [.foreground, .authenticationRequired]
        let later = UNNotificationAction(identifier: Action.later.rawValue, title: "Ask me in 10 minutes", options: opens)
        let skip = UNNotificationAction(identifier: Action.skip.rawValue, title: "Skip today", options: opens)
        let plain = UNNotificationCategory(
            identifier: category,
            actions: [UNNotificationAction(identifier: Action.tick.rawValue, title: "Done", options: []), later, skip],
            intentIdentifiers: [])
        let routine = UNNotificationCategory(
            identifier: routineCategory,
            actions: [UNNotificationAction(identifier: Action.done.rawValue, title: "Done", options: opens), later, skip],
            intentIdentifiers: [])
        UNUserNotificationCenter.current().setNotificationCategories([plain, routine])
    }

    /// Replaces every scheduled ask. Returns how many iOS holds afterwards, across the briefing,
    /// nudges and check-ins, so the most can be checked against the limit of 64.
    @discardableResult
    static func reschedule(_ asks: [CheckInAsk], routines: Set<String> = [], calendar: Calendar = .current,
                           now: Date = Date()) async -> Int {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)

        let status = await center.notificationSettings().authorizationStatus
        if status == .authorized || status == .provisional {
            for ask in asks where ask.fire > now {
                let content = UNMutableNotificationContent()
                content.title = ask.title
                content.body = ask.body
                content.sound = .default
                content.categoryIdentifier = routines.contains(ask.checkInID) ? routineCategory : category
                content.threadIdentifier = prefix + ask.checkInID
                // The check-in's random id and the day: no title, name or question.
                content.userInfo = ["checkIn": ask.checkInID, "day": CheckInPlanner.stamp(ask.fire, calendar)]
                let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: ask.fire)
                let trigger = UNCalendarNotificationTrigger(dateMatching: parts, repeats: false)
                try? await center.add(UNNotificationRequest(identifier: ask.key, content: content, trigger: trigger))
            }
        }
        return await center.pendingNotificationRequests().count
    }

    /// Clears a check-in's asks already showing, once it is answered.
    static func removeDelivered(_ checkIn: CheckIn, on day: Date, calendar: Calendar = .current) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: CheckInPlanner.keys(for: checkIn, on: day, calendar: calendar))
    }

    /// Done pressed while locked: adds the line to the ledger, then clears that check-in's asks for
    /// the day, showing and still to come, by the id and day they carry. False when the line
    /// couldn't be written, and then the asks are left alone.
    static func tick(checkInID: String, day: String, at: Date) async -> Bool {
        guard CheckInLedgerStore.append(CheckInLedger.Line(checkIn: checkInID, day: day, at: at)) else { return false }
        let center = UNUserNotificationCenter.current()
        func matches(_ content: UNNotificationContent) -> Bool {
            content.userInfo["checkIn"] as? String == checkInID && content.userInfo["day"] as? String == day
        }
        let pending = await center.pendingNotificationRequests().filter { matches($0.content) }.map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: pending)
        let delivered = await center.deliveredNotifications().filter { matches($0.request.content) }.map(\.request.identifier)
        center.removeDeliveredNotifications(withIdentifiers: delivered)
        return true
    }
}

/// An answer from a notification, held until Inglenook is unlocked and can write it to the vault.
struct CheckInResponse: Equatable {
    var checkInID: String
    var day: String
    /// Nil when the notification itself was tapped: Inglenook opens on Today.
    var action: CheckInScheduler.Action?
    /// When the button was pressed, which is the time recorded.
    var at: Date
}

/// Receives taps on check-in notifications. Set as the notification centre's delegate at launch,
/// so a tap that launches Inglenook isn't lost.
@MainActor @Observable
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    static let shared = NotificationResponder()

    /// Waiting for the vault. `AppModel` takes it after unlocking.
    var pendingCheckIn: CheckInResponse?
    /// Goes up when Done is written to the ledger, so an unlocked Inglenook takes it in at once.
    var ledgerTicks = 0

    func install() {
        UNUserNotificationCenter.current().delegate = self
        CheckInScheduler.registerCategory()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let id = info["checkIn"] as? String, let day = info["day"] as? String else { return }
        let action = CheckInScheduler.Action(rawValue: response.actionIdentifier)
        if action == .tick {
            // Inglenook isn't opened. If the line can't be written the asks stay, and keep asking.
            if await CheckInScheduler.tick(checkInID: id, day: day, at: Date()) {
                await MainActor.run { NotificationResponder.shared.ledgerTicks += 1 }
            }
            return
        }
        let answer = CheckInResponse(checkInID: id, day: day, action: action, at: Date())
        await MainActor.run { NotificationResponder.shared.pendingCheckIn = answer }
    }

    /// While Inglenook is open, a check-in still shows as a banner, and so does a task timer's
    /// time's-up. The briefing and nudges don't, as before.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        let request = notification.request
        let shows = CheckInScheduler.categories.contains(request.content.categoryIdentifier)
            || request.identifier == TaskTimer.notificationID
        return shows ? [.banner, .sound, .list] : []
    }
}
