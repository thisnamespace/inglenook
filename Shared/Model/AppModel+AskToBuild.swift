import Foundation
import InglenookCore

/// "Ask AI to build it" for people and chores (Michael, 26 Dec 2026). Each is reached only after
/// `ActionValidator` (rule 4), and only adds.
extension AppModel {
    func buildProposal(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            if action.tool == ProfileBuild.tool {
                return .success(try ProfileBuild(from: action.arguments, profiles: vault.profiles, now: Date(), calendar: .current)
                    .sentence(now: Date(), calendar: .current))
            }
            var build = try chores(in: action)
            let new = build.adding(to: reminders)
            guard !new.isEmpty else { return .failure(PastedRefusal("\(build.person) already has those chores")) }
            build.chores = new
            return .success(build.sentence(now: Date(), calendar: .current))
        } catch {
            return .failure(PastedRefusal("\(who) \(Self.reason(error))"))
        }
    }

    private static func reason(_ error: Error) -> String {
        (error as? ProfileBuild.Problem)?.reason ?? (error as? ChoresBuild.Problem)?.reason ?? "sent something Inglenook can't read"
    }

    private func chores(in action: ProposedAction) throws -> ChoresBuild {
        try ChoresBuild(from: action.arguments, profiles: vault.profiles, people: vault.people, now: Date(), calendar: .current)
    }

    /// Each tag keeps where it came from, as one learned in Ask does (rule 6).
    func performProfileBuild(_ action: ProposedAction, from proposer: Proposer, by: String?) throws -> (message: String, undo: UndoStep?) {
        do {
            let build = try ProfileBuild(from: action.arguments, profiles: vault.profiles, now: Date(), calendar: .current)
            var book = vault.profiles
            let made = try build.apply(to: &book, source: LearningSource(proposer: proposer, fromMail: action.fromMail), learnedBy: by, now: Date())
            update { $0.profiles = book }
            let message = build.existing == nil ? "Added a profile for \(build.name)." : "Added to \(Possessive.of(build.name)) profile."
            return (message + " It's in Settings, People.", .restoreProfile(id: made.id, before: made.before))
        } catch let problem as ProfileBuild.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }

    func undoProfileBuild(_ id: UUID, before: FamilyProfile?) {
        update { vault in
            if let before, let index = vault.profiles.people.firstIndex(where: { $0.id == id }) {
                vault.profiles.people[index] = before
            } else if before == nil {
                _ = vault.profiles.remove(id)
            }
        }
    }

    /// Adds chores to the person's list, made for them if they have none, with the stars each is worth
    /// where they collect them.
    func performChores(_ action: ProposedAction) throws -> (message: String, undo: UndoStep?) {
        let build: ChoresBuild
        do {
            build = try chores(in: action)
        } catch {
            throw DeviceSourceError.invalid("The brain \(Self.reason(error)).")
        }
        let new = build.adding(to: reminders)
        guard !new.isEmpty else { return ("\(build.person) already has those chores.", nil) }
        let list = try sources.choreList(for: build.person, personTags: vault.personTags)
        if list.made { update { $0.personTags[list.id] = build.person } }
        var ids: [String] = []
        do {
            for chore in new {
                let id = try sources.addChore(chore.draft, listID: list.id)
                ids.append(id)
                if chore.stars > 1, vault.stars.collects(build.person) { setStars { $0.setValue(chore.stars, for: id) } }
            }
        } catch {
            // None is better than some: it can be asked for again without adding any twice.
            for id in ids { try? sources.deleteReminder(id: id) }
            throw error
        }
        Task { await refreshReminders() }
        let count = new.count == 1 ? "a chore" : "\(new.count) chores"
        return ("Gave \(build.person) \(count), in Reminders" + (list.made ? " in a new list, \(Possessive.of(build.person)) chores." : "."),
                .removeChores(ids: ids, list: list.made ? list.id : nil))
    }

    func undoChores(_ ids: [String], list: String?) async throws {
        for id in ids { try sources.deleteReminder(id: id) }
        // Only when it is empty again, which `removeCalendars` checks.
        if let list, (try? await sources.removeCalendars([list], lists: true)) != nil { update { $0.personTags[list] = nil } }
    }
}
