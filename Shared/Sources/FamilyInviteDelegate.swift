#if os(iOS)
import CloudKit
import UIKit

// How iOS hands Inglenook an invite someone tapped in Messages, Mail or Safari. SwiftUI has no way to
// receive one, so this is the small part that does. It makes no container and accepts nothing: the invite
// waits in memory, and the Family screen opens over whatever is showing once Inglenook is unlocked.

final class FamilyInviteAppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, configurationForConnecting connectingSceneSession: UISceneSession,
                     options: UIScene.ConnectionOptions) -> UISceneConfiguration {
        let configuration = UISceneConfiguration(name: nil, sessionRole: connectingSceneSession.role)
        if connectingSceneSession.role == .windowApplication { configuration.delegateClass = FamilyInviteSceneDelegate.self }
        return configuration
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
