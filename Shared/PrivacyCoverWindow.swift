#if os(iOS)
import InglenookCore
import SwiftUI
import UIKit

/// The cover for the app switcher, in a window of its own above everything Inglenook shows.
///
/// iOS takes its snapshot of every window in the scene as Inglenook leaves the foreground. A cover
/// laid over the root view sits under any sheet that is open, such as an event form or Ask over
/// Today, so the snapshot showed the sheet. This window is above sheets, alerts and the keyboard,
/// is shown as the scene stops being active, and is hidden again once it is active.
///
/// While one of iOS's permission prompts is up because Inglenook just asked, it waits, for a minute at most
/// (Michael's decision, 30 Dec 2026). It never waits once the scene goes to the background, which is when iOS takes its
/// picture. `CoverHold`, in InglenookCore, decides.
@MainActor
final class PrivacyCoverWindows {
    static let shared = PrivacyCoverWindows()

    /// Above alerts, so nothing Inglenook presents can sit over the cover.
    static let level = UIWindow.Level.alert + 1

    private var windows: [ObjectIdentifier: UIWindow] = [:]
    private var observers: [NSObjectProtocol] = []
    private var shouldCover: () -> Bool = { false }

    /// Starts covering. `shouldCover` says whether there is anything to hide: the lock screen
    /// shows nothing private, and Face ID's own prompt makes the scene inactive too.
    func install(shouldCover: @escaping () -> Bool) {
        self.shouldCover = shouldCover
        PermissionPrompt.shared.ended = { PrivacyCoverWindows.shared.coverWhatIsLeft() }
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: UIScene.willDeactivateNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated { PrivacyCoverWindows.shared.cover(scene) }
        })
        observers.append(center.addObserver(forName: UIScene.didEnterBackgroundNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated {
                PermissionPrompt.shared.wentToBackground()
                PrivacyCoverWindows.shared.cover(scene, inBackground: true)
            }
        })
        observers.append(center.addObserver(forName: UIScene.didActivateNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated { PrivacyCoverWindows.shared.uncover(scene) }
        })
        observers.append(center.addObserver(forName: UIScene.didDisconnectNotification, object: nil, queue: .main) { note in
            guard let scene = note.object as? UIWindowScene else { return }
            MainActor.assumeIsolated { PrivacyCoverWindows.shared.forget(scene) }
        })
    }

    private func cover(_ scene: UIWindowScene, inBackground: Bool = false) {
        guard PermissionPrompt.shared.hold.covers(isUnlocked: shouldCover(), isActive: false, inBackground: inBackground, at: PermissionPrompt.now) else { return }
        let key = ObjectIdentifier(scene)
        let window = windows[key] ?? Self.makeWindow(in: scene)
        windows[key] = window
        window.isHidden = false
        // Drawn before this returns: iOS takes its picture straight after, and a prompt may have kept it hidden until now.
        if inBackground { window.layoutIfNeeded() }
    }

    /// A prompt was left unanswered for its minute, or was answered with Inglenook still not in front.
    private func coverWhatIsLeft() {
        for case let scene as UIWindowScene in UIApplication.shared.connectedScenes where scene.activationState != .foregroundActive {
            cover(scene, inBackground: scene.activationState == .background)
        }
    }

    private func uncover(_ scene: UIWindowScene) {
        windows[ObjectIdentifier(scene)]?.isHidden = true
    }

    private func forget(_ scene: UIWindowScene) {
        windows[ObjectIdentifier(scene)]?.isHidden = true
        windows[ObjectIdentifier(scene)] = nil
    }

    private static func makeWindow(in scene: UIWindowScene) -> UIWindow {
        let window = UIWindow(windowScene: scene)
        window.windowLevel = level
        let host = UIHostingController(rootView: PrivacyCover())
        host.view.backgroundColor = .systemBackground
        window.rootViewController = host
        // It is never there while Inglenook is in use, but it takes no touches either way.
        window.isUserInteractionEnabled = false
        return window
    }
}
#endif
