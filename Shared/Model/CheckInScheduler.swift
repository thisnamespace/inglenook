import Foundation
import Observation
import InglenookCore
import UserNotifications

/// Hands the check-ins' asks to iOS as local notifications, while Inglenook is unlocked. No push
/// server: `CheckInPlanner` works out the whole chain in advance, since an app can't wake itself
/// to decide to ask again, and an answer cancels what is left of it.
enum CheckInScheduler {
    /// Every ask's key already starts with this.
    static let prefix = LockScreenItem.checkInPrefix
    static let category = NotificationPreview.checkIn.category
    /// A routine's asks. Its Done ticks one step, which needs the vault, so it opens Inglenook.
    static let routineCategory = NotificationPreview.checkInRoutine.category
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
        // Every category carries a placeholder, which iOS shows in place of the title and body while
        // Show Previews hides them (`NotificationPreview`). No `.hiddenPreviewsShowTitle`, so the
        // title is hidden too.
        let plain = UNNotificationCategory(
            identifier: category,
            actions: [UNNotificationAction(identifier: Action.tick.rawValue, title: "Done", options: []), later, skip],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: NotificationPreview.checkIn.placeholder,
            options: [])
        let routine = UNNotificationCategory(
            identifier: routineCategory,
            actions: [UNNotificationAction(identifier: Action.done.rawValue, title: "Done", options: opens), later, skip],
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: NotificationPreview.checkInRoutine.placeholder,
            options: [])
        // The briefing, each kind of nudge and the task timer: no buttons, only the placeholder.
        #if os(iOS)
        let withButtons: Set<UNNotificationCategory> = [plain, routine, WorkoutReminderButtons.category]
        #else
        let withButtons: Set<UNNotificationCategory> = [plain, routine]
        #endif
        let others = NotificationPreview.allCases.filter { preview in !withButtons.contains { $0.identifier == preview.category } }.map { preview in
            UNNotificationCategory(identifier: preview.category, actions: [], intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: preview.placeholder, options: [])
        }
        UNUserNotificationCenter.current().setNotificationCategories(withButtons.union(others))
    }

    /// Replaces every scheduled ask. Returns how many iOS holds afterwards, across the briefing,
    /// nudges and check-ins, so the most can be checked against the limit of 64.
    /// `sounds` maps a check-in's id and a voice step to its spoken clip's file name, for the clips
    /// that exist. An ask with none plays the ordinary sound.
    @discardableResult
    static func reschedule(_ asks: [CheckInAsk], routines: Set<String> = [], sounds: [String: String] = [:],
                           calendar: Calendar = .current, now: Date = Date()) async -> Int {
        let center = UNUserNotificationCenter.current()
        let old = await center.pendingNotificationRequests().map(\.identifier).filter { $0.hasPrefix(prefix) }
        center.removePendingNotificationRequests(withIdentifiers: old)

        let status = await center.notificationSettings().authorizationStatus
        if status == .authorized || status == .provisional {
            for ask in asks where ask.fire > now {
                let content = UNMutableNotificationContent()
                content.title = ask.title
                content.body = ask.body
                if let clip = sounds[soundKey(ask.checkInID, ask.step)] {
                    content.sound = UNNotificationSound(named: UNNotificationSoundName(clip))
                } else {
                    content.sound = .default
                }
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

    static func soundKey(_ checkInID: String, _ step: CheckInStep) -> String {
        checkInID + "|" + step.rawValue
    }

    /// Clears a check-in's asks already showing, once it is answered.
    static func removeDelivered(_ checkIn: CheckIn, on day: Date, calendar: Calendar = .current) {
        UNUserNotificationCenter.current().removeDeliveredNotifications(
            withIdentifiers: CheckInPlanner.keys(for: checkIn, on: day, calendar: calendar))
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
    /// The morning message was tapped. Home opens on the day.
    var opensDay = false

    func install() {
        UNUserNotificationCenter.current().delegate = self
        #if os(iOS)
        // Here because `CheckInTick` is compiled into the widget too, which sets no alarms.
        CheckInTick.cancelAlarm = { id, day in await CheckInAlarmScheduler.cancel(checkInID: id, day: day) }
        CheckInTick.recorded = { await WatchLink.shared.changed() }
        #endif
        CheckInScheduler.registerCategory()
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        // The evening's line about tomorrow, with Read it to me on: heard once Inglenook is unlocked.
        if let part = (info["hear"] as? String).flatMap(HeardPart.init(rawValue:)), response.actionIdentifier == UNNotificationDefaultActionIdentifier {
            await MainActor.run {
                IntentInbox.shared.pendingHeard = part
                IntentInbox.shared.startTalking = true
            }
            return
        }
        // The morning message opens Home on the day, with what needs a yes over it.
        if LockScreenItem(notificationID: response.notification.request.identifier) == .briefing {
            await MainActor.run { NotificationResponder.shared.opensDay = true }
            return
        }
        #if os(iOS)
        if await WorkoutReminderButtons.take(response) { return }
        #endif
        // "New message in your family chat": the chats, once Inglenook is unlocked.
        if response.notification.request.identifier == FamilyChatNotice.notificationID {
            await MainActor.run { FamilyChatDesk.shared.opened = FamilyChatDesk.Opened(chat: nil) }
            return
        }
        guard let id = info["checkIn"] as? String, let day = info["day"] as? String else { return }
        let action = CheckInScheduler.Action(rawValue: response.actionIdentifier)
        if action == .tick {
            // Inglenook isn't opened. If the line can't be written the asks stay, and keep asking.
            if await CheckInTick.record(checkInID: id, day: day) {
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
