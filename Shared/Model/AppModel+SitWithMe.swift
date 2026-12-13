import Foundation
import InglenookCore

/// Sit with me: starting a session and keeping what it ends with. The session itself runs in
/// `SitWithMeSession`, in memory. Plain code, no brain (rule 12).
extension AppModel {
    func startSitting(_ plan: SitPlan) async {
        // UI tests don't speak: the simulator's voice would hold the test up.
        await SitWithMeSession.shared.start(plan, voice: vault.voice.identifier, speak: !isUITest)
    }

    /// The answer to "Done?": keeps the task, the time planned and taken, and the note if any.
    func concludeSitting(done: Bool, note: String) async {
        guard let session = SitWithMeSession.shared.conclude(done: done, note: note) else { return }
        update { $0.sitSessions = SitWithMe.adding(session, to: $0.sitSessions) }
    }

    func deleteSittings(_ ids: [String]) {
        update { vault in vault.sitSessions.removeAll { ids.contains($0.id) } }
    }
}
