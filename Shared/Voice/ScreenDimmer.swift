#if os(iOS)
import InglenookCore
import Observation
import UIKit
import UIKit.UIGestureRecognizerSubclass

/// Keeps the screen from sleeping while anything holds it (`AwakeHolds`): the Board's Keep screen
/// on, the Board as a screen of its own, a hands-free conversation, a Sit with me session. Each holds and lets go of its own, so one
/// ending never lets the screen sleep under another.
@MainActor
enum ScreenAwake {
    private static var holds = AwakeHolds()

    static func hold(_ holder: AwakeHolds.Holder) { change { $0.hold(holder) } }

    static func release(_ holder: AwakeHolds.Holder) { change { $0.release(holder) } }

    /// The Board's hold: on while its Keep screen on is on and the Board is on screen.
    static func board(keepOn: Bool, onScreen: Bool) { change { $0.board(keepOn: keepOn, onScreen: onScreen) } }

    /// The Board is up for the room to see, so a yes could be anyone's (`SpokenYes.Room`).
    static var isForTheRoom: Bool { holds.isForTheRoom }

    private static func change(_ edit: (inout AwakeHolds) -> Void) {
        edit(&holds)
        UIApplication.shared.isIdleTimerDisabled = holds.keepsAwake
    }
}

/// Dims the screen after a short time without a touch, for whatever keeps the phone awake: a
/// hands-free conversation, or a Sit with me session on screen. Each shows its own dark cover
/// while `dimmed` is true. One dimmer for both, so the brightness saved is always the user's own
/// and goes back when the last of them lets go.
@MainActor
@Observable
final class ScreenDimmer {
    static let shared = ScreenDimmer()

    /// How long without a touch before the screen dims. In a UI test, not at all, so the screens
    /// under test stay in view, unless the test asks to see the cover with `-InglenookDimSoon`.
    static let dimAfter: Duration = {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("-InglenookUITestMode") {
            return arguments.contains("-InglenookDimSoon") ? .seconds(2) : .seconds(24 * 60 * 60)
        }
        #endif
        return .seconds(20)
    }()
    /// Brightness while dimmed, unless the user's own setting is already lower.
    static let dimmedBrightness: CGFloat = 0.1

    enum Holder: Hashable {
        case call
        case sitting
    }

    /// The screen is dimmed, and the cover of whatever holds it is showing.
    private(set) var dimmed = false

    @ObservationIgnored private var holders: Set<Holder> = []
    @ObservationIgnored private var savedBrightness: CGFloat?
    @ObservationIgnored private var dimTimer: Task<Void, Never>?
    @ObservationIgnored private var touchWatcher: TouchWatcher?

    /// Starts the clock to dim, and restarts it on every touch.
    func hold(_ holder: Holder) {
        holders.insert(holder)
        if touchWatcher == nil, let window = Self.activeScene?.keyWindow {
            let watcher = TouchWatcher()
            watcher.onTouch = { [weak self] in
                // On a cover a touch wakes it through the cover's own tap, so its buttons work.
                guard let self, !self.dimmed else { return }
                self.scheduleDim()
            }
            window.addGestureRecognizer(watcher)
            touchWatcher = watcher
        }
        scheduleDim()
    }

    /// Lets go. Once nothing holds it, brightness goes back to where it was.
    func release(_ holder: Holder) {
        holders.remove(holder)
        guard holders.isEmpty else { return }
        dimTimer?.cancel()
        dimTimer = nil
        restoreBrightness()
        dimmed = false
        if let touchWatcher {
            touchWatcher.view?.removeGestureRecognizer(touchWatcher)
            self.touchWatcher = nil
        }
    }

    /// A touch on a cover: brightness back, the app back, and the clock restarted.
    func wake() {
        restoreBrightness()
        dimmed = false
        scheduleDim()
    }

    private func scheduleDim() {
        dimTimer?.cancel()
        // VoiceOver users don't see the screen dim, and the cover would only be in their way.
        guard !holders.isEmpty, !UIAccessibility.isVoiceOverRunning else { return }
        dimTimer = Task { [weak self] in
            try? await Task.sleep(for: Self.dimAfter)
            guard let self, !Task.isCancelled, !self.holders.isEmpty else { return }
            self.dim()
        }
    }

    private func dim() {
        guard let screen = Self.activeScene?.screen else { return }
        if savedBrightness == nil { savedBrightness = screen.brightness }
        screen.brightness = min(screen.brightness, Self.dimmedBrightness)
        dimmed = true
    }

    private func restoreBrightness() {
        guard let saved = savedBrightness else { return }
        savedBrightness = nil
        Self.activeScene?.screen.brightness = saved
    }

    static var activeScene: UIWindowScene? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
    }
}

/// Notices any touch on the window without taking it from the view underneath.
private final class TouchWatcher: UIGestureRecognizer, UIGestureRecognizerDelegate {
    var onTouch: (() -> Void)?

    init() {
        super.init(target: nil, action: nil)
        cancelsTouchesInView = false
        delaysTouchesBegan = false
        delaysTouchesEnded = false
        delegate = self
    }

    override func touchesBegan(_ touches: Set<UITouch>, with event: UIEvent) {
        onTouch?()
        state = .failed
    }

    func gestureRecognizer(_ gestureRecognizer: UIGestureRecognizer,
                           shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool {
        true
    }
}
#endif
