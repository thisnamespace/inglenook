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

    /// Who the event and reminder forms offer for the calendars or lists given: the profiles, but
    /// not an empty "Me" Inglenook made, then any name already given to a calendar or list.
    /// Read from what is already kept; the forms keep nothing of it.
    func whoMatcher(for calendars: [DeviceSources.CalendarInfo]) -> FormWhoMatcher {
        FormWhoMatcher(names: vault.ownerChoices.map(\.name), tags: vault.personTags, calendarIDs: calendars.map(\.id))
    }

    /// The calendars' or lists' titles by id, for matching to the names given in the walk-through.
    /// Empty while the source can't be read.
    func titles(for id: ConnectorID) -> [String: String] {
        guard vault.policy.allows(.read, on: id) else { return [:] }
        return Dictionary(sources.calendars(for: id).map { ($0.id, $0.title) }) { first, _ in first }
    }

    /// Continue on Calendars or Reminders in the walk-through: the names on show, suggested and
    /// picked, are kept. Until then a suggestion is only on screen (Michael's decision, 24 Dec
    /// 2026). Only the name is kept, against the calendar's identifier (rule 6).
    func save(_ draft: PersonTagDraft) {
        let tags = draft.applied(to: vault.personTags)
        guard tags != vault.personTags else { return }
        update { $0.personTags = tags }
        // Today, the Board and To do show the names from the next read.
        Task { await refresh() }
    }
}

#if DEBUG
extension AppModel {
    /// For looking at the tabs as they are after the walk-through, without tapping through it:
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

    /// "-InglenookWalkThroughStep answers" opens the guide as Settings does: the list of answers.
    static var walkThroughShowsAnswersForTest: Bool {
        let arguments = ProcessInfo.processInfo.arguments
        guard arguments.contains("-InglenookUITestMode"), let flag = arguments.firstIndex(of: "-InglenookWalkThroughStep"),
              flag + 1 < arguments.count else { return false }
        return arguments[flag + 1] == "answers"
    }
}
#endif
