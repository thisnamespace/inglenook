import Foundation
import InglenookCore

/// Chores from "Ask AI to build it" (Michael, 27 Dec 2026). Not built yet: each proposal is refused
/// with a reason, so nothing runs.
extension AppModel {
    /// The card's words for a proposed chore, or why it can't be added.
    func choreBuildSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        .failure(PastedRefusal("Not ready yet"))
    }

    /// Adds a chore a brain proposed, once it was confirmed. Reached only after `ActionValidator` (rule 4).
    func performChoreBuild(_ action: ProposedAction) async throws -> (message: String, undo: UndoStep?) {
        throw DeviceSourceError.invalid("Not ready yet")
    }

    /// The line for the action log.
    static func describeChoreBuild(_ arguments: [String: String]) -> String {
        "Add a chore: \(ProposalSentence.clean(arguments["title"] ?? ""))"
    }
}
