import Foundation
import InglenookCore

// What the walk-through's answers already decide (see `SetupAnswers.swift` in core).
extension AppModel {
    /// Continue on a question takes what is ticked as the answer, Off included.
    func answer(_ step: OnboardingStep) {
        guard !vault.app.hasAnswered(step), OnboardingStep.questions.contains(step) else { return }
        update { $0.app.markAnswered(step) }
    }

    /// The names in the family, for choosing whose a calendar or list is: the profiles, then any
    /// name already given to a calendar.
    var familyNames: [String] {
        let profiles = vault.profiles.people.map(\.name)
        return profiles + vault.people.filter { name in !profiles.contains(name) }
    }

    /// After Calendars or Reminders is switched on in the walk-through: a calendar or list whose
    /// title is one person's name, such as "Sam" or "Sam's swimming", is taken as theirs. The
    /// walk-through shows each match on the same screen, where it can be changed. One already
    /// named is left alone, and only the name is kept (rule 6).
    func matchPeople(to id: ConnectorID) {
        guard vault.policy.allows(.read, on: id) else { return }
        let titles = Dictionary(uniqueKeysWithValues: sources.calendars(for: id).map { ($0.id, $0.title) })
        let found = PersonTagMatcher.suggestions(titles: titles, names: vault.profiles.people.map(\.name),
                                                 existing: vault.personTags)
        guard !found.isEmpty else { return }
        update { $0.personTags.merge(found) { current, _ in current } }
    }

    /// Whose a calendar or list is, chosen from the family's names. Nil for no one in particular.
    func setPerson(_ name: String?, forCalendar id: String) {
        guard vault.personTags[id] != name else { return }
        update { $0.personTags[id] = name }
    }
}

#if DEBUG
extension AppModel {
    /// For looking at the tabs as they are after the walk-through, without tapping through it:
    /// three invented people, calendars and reminders at Read only, the briefing at Counts only.
    /// Only in the throwaway vault UI test mode runs with (rule 7). iOS still has to allow each.
    static func seededAfterSetUp(_ fresh: Vault) -> Vault {
        var vault = fresh
        for name in ["Sam", "Ella", "Pip"] { _ = try? vault.profiles.addProfile(named: name) }
        for id in [ConnectorID.calendar, .reminders] {
            var grant = vault.policy.grant(for: id)
            grant.access = .read
            vault.policy.set(grant, for: id)
        }
        vault.briefing = BriefingSettings(level: .summary, hour: vault.briefing.hour, minute: vault.briefing.minute)
        for step in OnboardingStep.questions { vault.app.markAnswered(step) }
        return vault
    }

    /// "-InglenookWalkThroughStep briefing" opens the walk-through on that question.
    static var walkThroughStepForTest: OnboardingStep? {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: "-InglenookWalkThroughStep"),
              flag + 1 < arguments.count else { return nil }
        return OnboardingStep(rawValue: arguments[flag + 1])
    }
}
#endif
