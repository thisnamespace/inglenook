import SwiftUI
import UserNotifications
import WatchKit

/// Inglenook on Apple Watch: a glance and a voice. What may show, and why it is safe, is at the top of `WatchPage.swift`.
@main
struct InglenookWatchApp: App {
    @WKApplicationDelegateAdaptor(WatchDelegate.self) private var delegate
    @Environment(\.scenePhase) private var scenePhase

    var body: some Scene {
        WindowGroup {
            NavigationStack {
                GlanceView()
            }
            .environment(PhoneLink.shared)
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { PhoneLink.shared.cameToFront() } else { PhoneLink.shared.forgetAnswer() }
        }
    }
}

/// Launch, the moments watchOS wakes the app to take in a page, and the phone's notifications as the wrist sees them.
///
/// The watch schedules none of its own. iOS passes the phone's on while the phone is locked, "time to leave" and a
/// check-in among them, and watchOS taps the wrist for each, once.
final class WatchDelegate: NSObject, WKApplicationDelegate, UNUserNotificationCenterDelegate {
    func applicationDidFinishLaunching() {
        UNUserNotificationCenter.current().delegate = self
        PhoneLink.shared.start()
    }

    func handle(_ backgroundTasks: Set<WKRefreshBackgroundTask>) {
        for task in backgroundTasks {
            if let task = task as? WKWatchConnectivityRefreshBackgroundTask {
                PhoneLink.shared.hold(task)
            } else if let task = task as? WKSnapshotRefreshBackgroundTask {
                task.setTaskCompleted(restoredDefaultState: true, estimatedSnapshotExpiration: .distantFuture, userInfo: nil)
            } else {
                task.setTaskCompletedWithSnapshot(false)
            }
        }
    }

    /// Done on a plain check-in goes straight to the phone. The buttons that open Inglenook come here instead, now that
    /// the watch has the app, and wait for Face ID on the phone.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        guard let button = WatchButton(action: response.actionIdentifier), let checkIn = info["checkIn"] as? String,
              let day = info["day"] as? String else { return }
        await PhoneLink.shared.press(button, checkIn: checkIn, day: day)
    }

    /// With the watch app in front, one passed on from the phone still shows and taps the wrist, as it would without.
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification)
        async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }
}
