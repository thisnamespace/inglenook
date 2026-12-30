import Foundation
import InglenookCore

// What the answers a person has given already decide (see `SetupAnswers.swift` in core).
extension AppModel {
    /// Who the event and reminder forms offer for the calendars or lists given: the profiles, but
    /// not an empty "Me" Inglenook made, then any name already given to a calendar or list.
    /// Read from what is already kept; the forms keep nothing of it.
    func whoMatcher(for calendars: [DeviceSources.CalendarInfo]) -> FormWhoMatcher {
        FormWhoMatcher(names: vault.ownerChoices.map(\.name), tags: vault.personTags, calendarIDs: calendars.map(\.id))
    }
}

#if DEBUG
extension AppModel {
    /// For looking at the tabs as they are after the set-up, without tapping through it:
    /// three invented people, calendars and reminders at Read only, the briefing at Counts only.
    /// Only in the throwaway vault UI test mode runs with (rule 7). iOS still has to allow each.
    static func seededAfterSetUp(_ fresh: Vault) -> Vault {
        var vault = fresh
        for name in ["Sam", "Ella", "Percy"] { _ = try? vault.profiles.addProfile(named: name) }
        for id in [ConnectorID.calendar, .reminders] {
            var grant = vault.policy.grant(for: id)
            grant.access = .read
            vault.policy.set(grant, for: id)
        }
        vault.briefing = BriefingSettings(level: .summary, hour: vault.briefing.hour, minute: vault.briefing.minute)
        for step in OnboardingStep.allCases { vault.app.markAnswered(step) }
        return vault
    }
}
#endif
