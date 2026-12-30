#if os(iOS)
import CloudKit
import UIKit

/// iOS's own sheet for sharing with people, for the family's share. iOS asks who, sends the invite and makes the
/// link: Inglenook never sees the address. Only people added can join, to read and write, which is what a family
/// is. Nothing of the family's opens for them until the code has been compared (`FamilyReplica`).
///
/// It is presented by UIKit from the top screen, not wrapped in a SwiftUI sheet: wrapped, iOS built it twice and
/// showed neither (30 Dec, Sync iPhone).
@MainActor
enum FamilyShareSheet {
    /// Kept while the sheet is up, since the controller holds its delegate weakly.
    private static var showing: Coordinator?

    /// Shows the sheet, and says false if there was no screen to show it from.
    @discardableResult
    static func present(_ invite: FamilyInvite, failed: @escaping (String) -> Void) -> Bool {
        guard let top = topScreen() else { return false }
        let coordinator = Coordinator(failed: failed)
        let controller = UICloudSharingController(share: invite.share, container: invite.container)
        controller.availablePermissions = [.allowPrivate, .allowReadWrite]
        controller.delegate = coordinator
        controller.modalPresentationStyle = .formSheet
        if let popover = controller.popoverPresentationController {
            popover.sourceView = top.view
            popover.sourceRect = CGRect(x: top.view.bounds.midX, y: top.view.bounds.midY, width: 0, height: 0)
        }
        showing = coordinator
        top.present(controller, animated: true)
        return true
    }

    private static func topScreen() -> UIViewController? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let window = scenes.filter { $0.activationState == .foregroundActive }.flatMap(\.windows).first(where: \.isKeyWindow)
            ?? scenes.flatMap(\.windows).first(where: \.isKeyWindow)
        var top = window?.rootViewController
        while let next = top?.presentedViewController, !next.isBeingDismissed { top = next }
        return top
    }

    final class Coordinator: NSObject, UICloudSharingControllerDelegate {
        let failed: (String) -> Void

        init(failed: @escaping (String) -> Void) { self.failed = failed }

        func itemTitle(for controller: UICloudSharingController) -> String? { "Our family in Inglenook" }

        func cloudSharingController(_ controller: UICloudSharingController, failedToSaveShareWithError error: Error) {
            print("Inglenook family: the share wasn't saved, \(error)")
            failed("iCloud didn't save the invite. Check the connection and try again.")
        }

        func cloudSharingControllerDidSaveShare(_ controller: UICloudSharingController) {
            Task { @MainActor in FamilyShareSheet.showing = nil }
        }

        func cloudSharingControllerDidStopSharing(_ controller: UICloudSharingController) {
            Task { @MainActor in FamilyShareSheet.showing = nil }
        }
    }
}
#endif
