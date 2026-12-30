#if os(iOS)
import CloudKit
import UIKit

// How iOS hands Inglenook an invite someone tapped in Messages, Mail or Safari. SwiftUI has no way to
// receive one, so this is the small part that does. It makes no container and accepts nothing: the invite
// waits in memory, and the Family screen opens over whatever is showing once Inglenook is unlocked. It is also where iCloud's
// word that there is something new in the family's chat arrives.

final class FamilyInviteAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication { configuration.delegateClass = FamilyInviteSceneDelegate.self }
        return configuration
    }

    /// iCloud woke Inglenook because something was written in the family's chat (`FamilyCloudKitTransport.setChatNotice`).
    /// The push says nothing else, and with Inglenook locked nothing is read or fetched.
    func application(_ application: UIApplication, didReceiveRemoteNotification userInfo: [AnyHashable: Any]) async -> UIBackgroundFetchResult {
        guard CKNotification(fromRemoteNotificationDictionary: userInfo)?.subscriptionID == FamilyCloudKitTransport.chatNoticeID else { return .noData }
        // In front, an open chat looks for itself.
        guard application.applicationState != .active else {
            FamilyChatDesk.shared.bells += 1
            return .newData
        }
        return await FamilyChatNotifier.show() ? .newData : .noData
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        FamilyChatDesk.shared.noticeProblem = nil
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        FamilyChatDesk.shared.noticeProblem = "This build can't be told of new messages while it's locked. You'll see them when you open Inglenook."
    }
}

final class FamilyInviteSceneDelegate: NSObject, UIWindowSceneDelegate {
    /// The link opened Inglenook.
    func scene(_ scene: UIScene, willConnectTo session: UISceneSession, options connectionOptions: UIScene.ConnectionOptions) {
        if let invite = connectionOptions.cloudKitShareMetadata { FamilyActivity.shared.receive(invite) }
    }

    /// The link was tapped with Inglenook already running.
    func windowScene(_ windowScene: UIWindowScene, userDidAcceptCloudKitShareWith cloudKitShareMetadata: CKShare.Metadata) {
        FamilyActivity.shared.receive(cloudKitShareMetadata)
    }
}
#endif
