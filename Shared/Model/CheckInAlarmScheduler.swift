#if os(iOS)
import ActivityKit
import AlarmKit
import AppIntents
import Foundation
import InglenookCore
import SwiftUI
import UserNotifications

/// AlarmKit asks for a type of our own to go with an alarm. Nothing goes in it: what an alarm says is
/// in its title, worded at the briefing level.
struct CheckInAlarmData: AlarmMetadata {}

/// Hands a check-in's alarm to iOS, which rings it through silent mode and a Focus while Inglenook is
/// locked or closed. `CheckInPlanner.alarms` works out when, for which and what stops it. iOS holds
/// the time and the words until the alarm rings or is cancelled. It is iOS's default sound: one of
/// our own was reported to fall back to it, or not to loop.
@MainActor
enum CheckInAlarmScheduler {
    /// True once the person has let Inglenook set alarms. Nothing here asks by itself.
    static var isAllowed: Bool { AlarmManager.shared.authorizationState == .authorized }
    /// True once they have said no, so only the Settings app can change it.
    static var isRefused: Bool { AlarmManager.shared.authorizationState == .denied }

    /// iOS's own question. Only called as "Finish with an alarm" is switched on.
    static func askPermission() async -> Bool {
        guard let answer = try? await AlarmManager.shared.requestAuthorization() else { return false }
        return answer == .authorized
    }

    /// Makes iOS's alarms match the plan. Returns at once: changes are made one after another, in the
    /// order asked for, so an old plan still being set never outlasts a newer one or an answer.
    static func apply(_ plan: CheckInAlarmPlan) {
        enqueue { await match(plan) }
    }

    /// Cancels one check-in's alarm for a day, set or ringing. Needs no vault, so Done on the
    /// notification, the widget or Siri can use it while Inglenook is locked.
    static func cancel(checkInID: String, day: String) async {
        let id = CheckInPlanner.alarmID(checkInID, day: day)
        let cancelled = enqueue { cancelHeld { $0 == id } }
        await cancelled.value
    }

    /// Cancels every alarm at once, and again once any plan still being set has finished.
    static func cancelAll() {
        cancelHeld()
        enqueue { cancelHeld() }
    }

    /// Stops one that is ringing.
    static func stop(_ id: UUID) {
        try? AlarmManager.shared.stop(id: id)
    }

    /// False when iOS holds fewer alarms than were planned, as when it says it has enough.
    static func holdsAll(_ plan: CheckInAlarmPlan) async -> Bool {
        await latest?.value
        let held = Set(heldAlarms.map(\.id))
        return plan.alarms.allSatisfy { held.contains($0.id) || $0.fire <= Date() }
    }

    // MARK: AlarmKit

    private static var latest: Task<Void, Never>?

    @discardableResult
    private static func enqueue(_ change: @escaping @MainActor () async -> Void) -> Task<Void, Never> {
        let before = latest
        let task = Task { @MainActor in
            await before?.value
            await change()
        }
        latest = task
        return task
    }

    /// Only Inglenook's own: AlarmKit shows an app no others. Check-ins are the only thing it sets them for.
    private static var heldAlarms: [Alarm] { (try? AlarmManager.shared.alarms) ?? [] }

    private static func cancelHeld(where goes: (UUID) -> Bool = { _ in true }) {
        for held in heldAlarms where goes(held.id) { try? AlarmManager.shared.cancel(id: held.id) }
    }

    private static func match(_ plan: CheckInAlarmPlan) async {
        // An alarm's words show on a locked phone, and iOS's Show Previews doesn't hide them.
        let previews = await UNUserNotificationCenter.current().notificationSettings().showPreviewsSetting
        let now = Date()
        var left = Set<UUID>()
        for held in heldAlarms {
            if plan.leavesAlone(held.id, ringing: held.state == .alerting, fire: fireDate(held.schedule), now: now) {
                left.insert(held.id)
            } else {
                try? AlarmManager.shared.cancel(id: held.id)
            }
        }
        // Without this, setting one would bring up iOS's question by itself.
        guard isAllowed else { return }
        for alarm in plan.alarms where !left.contains(alarm.id) && alarm.fire > Date() {
            _ = try? await AlarmManager.shared.schedule(
                id: alarm.id, configuration: configuration(alarm, title: alarm.title(previewsAlwaysShow: previews == .always)))
        }
    }

    private static func fireDate(_ schedule: Alarm.Schedule?) -> Date? {
        guard let schedule, case .fixed(let date) = schedule else { return nil }
        return date
    }

    /// An alert with iOS's own way to stop it, and Open. No countdown, so AlarmKit needs nothing in
    /// the widget. Stopping it records nothing: only an answer in Inglenook does.
    private static func configuration(_ alarm: CheckInAlarm, title: String) -> AlarmManager.AlarmConfiguration<CheckInAlarmData> {
        let alert = AlarmPresentation.Alert(
            // The words are their own key, so there is nothing to look up when it rings.
            title: LocalizedStringResource(stringLiteral: title),
            secondaryButton: AlarmButton(text: "Open", textColor: .white, systemImageName: "arrow.up.forward.app"),
            secondaryButtonBehavior: .custom)
        let attributes = AlarmAttributes<CheckInAlarmData>(
            presentation: AlarmPresentation(alert: alert), metadata: CheckInAlarmData(), tintColor: MarkColours.ground)
        return AlarmManager.AlarmConfiguration(
            // A set moment. Inglenook plans again each time it opens, as after a change of time zone.
            schedule: .fixed(alarm.fire),
            attributes: attributes,
            secondaryIntent: OpenCheckInAlarmIntent(alarmID: alarm.id.uuidString),
            sound: .default)
    }
}

/// Open, on a check-in's alarm: stops it and opens Inglenook, which asks for Face ID before showing or
/// recording anything (rule 10).
struct OpenCheckInAlarmIntent: LiveActivityIntent {
    static let title: LocalizedStringResource = "Open a check-in"
    static let isDiscoverable = false
    static let openAppWhenRun = true

    /// The alarm's identifier, which says nothing about the check-in.
    @Parameter(title: "Alarm")
    var alarmID: String

    init() {}

    init(alarmID: String) {
        self.alarmID = alarmID
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        if let id = UUID(uuidString: alarmID) { CheckInAlarmScheduler.stop(id) }
        return .result()
    }
}
#endif
