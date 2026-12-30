import Foundation
import InglenookCore

/// People from "Ask AI to build it" (Michael, 27 Dec 2026). A new profile, or more for someone
/// already there. It always waits for a tap (rule 4), and its tags are the family's own words.
extension AppModel {
    /// The card's words for a proposed person, or why it can't be added.
    func personBuildSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            return .success(try PersonBuild(from: action.arguments, profiles: vault.profiles).sentence)
        } catch {
            return .failure(PastedRefusal("\(who) \((error as? PersonBuild.Problem)?.reason ?? "sent a person Inglenook can't read")"))
        }
    }

    /// Adds what a brain drafted for a person, once it was confirmed. Reached only after `ActionValidator` (rule 4).
    func performPersonBuild(_ action: ProposedAction) throws -> (message: String, undo: UndoStep?) {
        do {
            let build = try PersonBuild(from: action.arguments, profiles: vault.profiles)
            var book = vault.profiles
            let made = try build.apply(to: &book)
            update { $0.profiles = book }
            let message = made.before == nil
                ? "Added \(build.name) to People. You can change anything on their page in Settings, People and invites."
                : "Added to \(build.name)'s profile in Settings, People and invites."
            return (message, .restoreProfile(id: made.id, before: made.before))
        } catch let problem as PersonBuild.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }

    /// The line for the action log.
    static func describePersonBuild(_ arguments: [String: String]) -> String {
        "Add to People: \(ProposalSentence.clean(arguments["name"] ?? ""))"
    }
}
