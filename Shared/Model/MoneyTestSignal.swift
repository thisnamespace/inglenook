#if DEBUG
import Foundation

/// How a UI test says when money locks, in place of a time ("-InglenookMoneyCloses asked"). The test runs in an app of
/// its own, so it posts a name that anything on the simulator can hear. There is nothing in it but the name, and only a
/// debug build in UI test mode listens.
enum MoneyTestSignal {
    static let name = "com.thisnamespace.inglenook.uitest.money-closes"

    static func wait() async {
        CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), nil, { _, _, _, _, _ in
            NotificationCenter.default.post(name: Notification.Name(MoneyTestSignal.name), object: nil)
        }, name as CFString, nil, .deliverImmediately)
        for await _ in NotificationCenter.default.notifications(named: Notification.Name(name)) { return }
    }
}
#endif
