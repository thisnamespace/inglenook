import Foundation
import InglenookCore
import Observation

/// Says when one of iOS's own permission prompts is up because Inglenook just asked, so the privacy cover can wait behind
/// it. The rule, its limit and what ends it are `CoverHold`, in InglenookCore.
@MainActor
@Observable
final class PermissionPrompt {
    static let shared = PermissionPrompt()

    private(set) var hold = CoverHold()
    /// Asked to look again when a wait ends by itself (`PrivacyCoverWindows`).
    @ObservationIgnored var ended: @MainActor () -> Void = {}

    static var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    /// Asks. The cover waits only if a prompt will really come up.
    func ask<Answer>(willShow: Bool, _ question: @MainActor () async throws -> Answer) async rethrows -> Answer {
        guard willShow else { return try await question() }
        hold.asked(at: Self.now)
        lookAgain()
        defer {
            hold.answered(at: Self.now)
            lookAgain()
        }
        return try await question()
    }

    /// A window is going out of front. When it isn't for the prompt the wait is over, and any other window left behind it
    /// is covered too.
    func wentInactive(_ window: String) {
        let waited = hold.isHeld(at: Self.now)
        hold.wentInactive(window, at: Self.now)
        if waited, !hold.isHeld(at: Self.now) { ended() }
    }

    func wentToBackground() { hold.wentToBackground() }

    private func lookAgain() {
        guard let left = hold.left(at: Self.now) else { return }
        Task {
            try? await Task.sleep(for: .seconds(left + 0.05))
            // A later prompt has a wait of its own.
            if !hold.isHeld(at: Self.now) { ended() }
        }
    }
}
