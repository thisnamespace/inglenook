import Foundation
import InglenookCore

/// Chores from "Ask AI to build it" (Michael, 27 Dec 2026). Each is a repeating reminder in the
/// person's own list, written only after `ActionValidator` (rule 4). A brain may suggest its stars,
/// 1 to 5, and is never shown a total, a reward or what was earned.
extension AppModel {
    /// The card's words for a proposed chore, or why it can't be added.
    func choreBuildSummary(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            let chore = try choreBuild(action)
            return .success(chore.sentence(collectsStars: vault.stars.collects(chore.person)))
        } catch {
            return .failure(PastedRefusal("\(who) \((error as? ChoreBuild.Problem)?.reason ?? "sent a chore Inglenook can't read")"))
        }
    }

    /// The same for one asked for, to say back. Nil where it can't be added, or needs a list made for someone, which Undo
    /// would leave behind: the card explains either.
    func choreSentence(_ action: ProposedAction) -> String? {
        guard let chore = try? choreBuild(action), chore.newList == nil else { return nil }
        return chore.sentence(collectsStars: vault.stars.collects(chore.person))
    }

    /// The list it would go in.
    func choreListID(_ action: ProposedAction) -> String? {
        (try? choreBuild(action)).flatMap { sources.reminderListID(forPerson: $0.person, personTags: vault.personTags) }
    }

    /// Adds a chore a brain proposed, once it was confirmed. Reached only after `ActionValidator` (rule 4).
    func performChoreBuild(_ action: ProposedAction) async throws -> (message: String, undo: UndoStep?) {
        guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
        do {
            let chore = try choreBuild(action)
            var listID = sources.reminderListID(forPerson: chore.person, personTags: vault.personTags)
            // Someone with no list of their own gets one, tagged with their name as Settings, People and invites
            // does, as the card said. Undo takes the chore back and leaves the list.
            if let title = chore.newList, let person = chore.person {
                let made = try sources.choreListID(titled: title)
                update { $0.personTags[made] = person }
                listID = made
            }
            let made = try sources.addDraftedReminder(chore.draft, listID: listID)
            // Kept only for someone who collects stars: the card said nothing about them otherwise.
            if let stars = chore.stars, vault.stars.collects(chore.person) {
                setStars { $0.setValue(stars, for: made.id) }
            }
            Task { await refreshReminders() }
            let whose = chore.person.map { " for \($0)" } ?? ""
            let list = chore.newList.map { " in \($0)" } ?? ""
            return ("Added a chore\(whose)\(list): \(made.title), \(chore.repeats.label.lowercased()).", .removeReminder(id: made.id))
        } catch let problem as ChoreBuild.Problem {
            throw DeviceSourceError.invalid("The AI \(problem.reason).")
        }
    }

    /// Reads it against the names with a list of their own, and refuses one already there. Someone
    /// in the family with no list of their own has one made when it is confirmed.
    private func choreBuild(_ action: ProposedAction) throws -> ChoreBuild {
        let chore = try ChoreBuild(from: action.arguments, people: sources.reminderListPeople(personTags: vault.personTags),
                                   family: vault.people, profiles: vault.profiles)
        guard !chore.isAlready(in: reminders) else { throw ChoreBuild.Problem.already }
        return chore
    }

    /// The line for the action log.
    static func describeChoreBuild(_ arguments: [String: String]) -> String {
        "Add a chore: \(ProposalSentence.clean(arguments["title"] ?? ""))"
    }
}
