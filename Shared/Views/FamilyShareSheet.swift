#if os(iOS)
import CloudKit
import SwiftUI
import UIKit

/// iOS's own sheet for sharing with people, for the family's share. iOS asks who, sends the invite and makes the
/// link: Inglenook never sees the address. Only people added can join, to read and write, which is what a family
/// is. Nothing of the family's opens for them until the code has been compared (`FamilyReplica`).
struct FamilyShareSheet: UIViewControllerRepresentable {
    let invite: FamilyInvite
    let failed: (String) -> Void

    func makeUIViewController(context: Context) -> UICloudSharingController {
        let controller = UICloudSharingController(share: invite.share, container: invite.container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = context.coordinator
        return controller
    }

    func updateUIViewController(_ controller: UICloudSharingController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(failed: failed) }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let failed: (String) -> Void

        init(failed: @escaping (String) -> Void) { self.failed = failed }

        func itemTitle(for controller: UICloudSharingController) -> String? { "Our family in Inglenook" }

        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: Error) {
            print("Inglenook family: the share wasn't saved, \(error)")
            failed("iCloud didn't save the invite. Check the connection and try again.")
        }
    }
}
#endif
