import Foundation
import InglenookCore

/// People from "Ask AI to build it" (Michael, 27 Dec 2026). Not built yet: each proposal is refused
/// with a reason, so nothing runs.
extension AppModel {
    /// The card's words for a proposed person, or why it can't be added.
    func personBuildSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        .failure(PastedRefusal("Not ready yet"))
    }

    /// Adds what a brain drafted for a person, once it was confirmed. Reached only after `ActionValidator` (rule 4).
    func performPersonBuild(_ action: ProposedAction) throws -> (message: String, undo: UndoStep?) {
        throw DeviceSourceError.invalid("Not ready yet")
    }

    /// The line for the action log.
    static func describePersonBuild(_ arguments: [String: String]) -> String {
        "Add to the profile of \(ProposalSentence.clean(arguments["name"] ?? ""))"
    }
}
