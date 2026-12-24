import Foundation
import Testing
@testable import InglenookCore

@Suite("What the walk-through's answers decide")
struct SetupAnswersTests {
    private func vault(calendar: AccessLevel = .off, reminders: AccessLevel = .off, answered: [OnboardingStep] = []) -> Vault {
        var vault = Vault.fresh
        var grant = vault.policy.grant(for: .calendar)
        grant.access = calendar
        vault.policy.set(grant, for: .calendar)
        grant = vault.policy.grant(for: .reminders)
        grant.access = reminders
        vault.policy.set(grant, for: .reminders)
        for step in answered { vault.app.markAnswered(step) }
        return vault
    }

    @Test func aNewInstallHasAnsweredNothingAndEverythingIsStillOff() {
        let vault = Vault.fresh
        #expect(vault.app.answered.isEmpty)
        #expect(vault.whyOff(.calendar) == .notAsked)
        #expect(vault.whyOff(.reminders) == .notAsked)
        #expect(SetupStep.left(in: vault) == SetupStep.allCases)
    }

    @Test func offByChoiceIsToldApartFromNeverAsked() {
        let chosen = vault(answered: [.calendars])
        #expect(chosen.whyOff(.calendar) == .chosen)
        #expect(chosen.whyOff(.reminders) == .notAsked)
        // Answering never switches anything on (rules 1 and 3).
        #expect(chosen.policy.grant(for: .calendar).access == .off)
    }

    @Test func aSourceThatMayBeReadIsNotOff() {
        #expect(vault(calendar: .read).whyOff(.calendar) == nil)
        #expect(vault(calendar: .readWrite, answered: [.calendars]).whyOff(.calendar) == nil)
    }

    @Test func readOnlyByChoiceIsToldApartFromNeverAsked() {
        #expect(vault(reminders: .read).whyReadOnly(.reminders) == .notAsked)
        #expect(vault(reminders: .read, answered: [.reminders]).whyReadOnly(.reminders) == .chosen)
        #expect(vault(reminders: .readWrite).whyReadOnly(.reminders) == nil)
        #expect(vault().whyReadOnly(.reminders) == nil)
    }

    @Test func theFirstRunListLeavesOutWhatWasAnswered() {
        let part = vault(answered: [.people, .calendars, .reminders])
        #expect(SetupStep.left(in: part) == [.briefing, .brain])
        let all = vault(answered: OnboardingStep.questions)
        #expect(SetupStep.left(in: all).isEmpty)
        // The brain is optional, so it alone doesn't keep the list on Today.
        #expect(SetupStep.left(in: vault(answered: [.calendars, .reminders, .briefing])).isEmpty)
    }

    @Test func theWelcomeAndTheSummaryAreNotQuestions() {
        var app = AppSettings()
        app.markAnswered(.welcome)
        app.markAnswered(.done)
        #expect(app.answered.isEmpty)
        app.markAnswered(.lock)
        #expect(app.hasAnswered(.lock))
    }

    @Test func answersAreKeptAndAnOlderVaultHasNone() throws {
        let older = Data(#"{"lockAfter":"atOnce","setupHidden":true}"#.utf8)
        #expect(try JSONDecoder().decode(AppSettings.self, from: older).answered.isEmpty)
        var app = AppSettings()
        app.markAnswered(.briefing)
        let back = try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(app))
        #expect(back.hasAnswered(.briefing))
        #expect(!back.hasAnswered(.calendars))
    }

    @Test func aCalendarIsMatchedToTheOneNameItsTitlePointsTo() {
        let names = ["Sam", "Ella", "Pip"]
        #expect(PersonTagMatcher.name(forTitle: "Sam", among: names) == "Sam")
        #expect(PersonTagMatcher.name(forTitle: " ella ", among: names) == "Ella")
        #expect(PersonTagMatcher.name(forTitle: "Pip\u{2019}s clubs", among: names) == "Pip")
        #expect(PersonTagMatcher.name(forTitle: "Sam (reminders)", among: names) == "Sam")
        #expect(PersonTagMatcher.name(forTitle: "Family", among: names) == nil)
        #expect(PersonTagMatcher.name(forTitle: "Samantha", among: names) == nil)
        // Two people it could be: neither is picked.
        #expect(PersonTagMatcher.name(forTitle: "Sam", among: ["Sam", "sam"]) == nil)
    }

    @Test func aCalendarAlreadyNamedIsLeftAlone() {
        let found = PersonTagMatcher.suggestions(
            titles: ["a": "Sam", "b": "Ella's school", "c": "Work"], names: ["Sam", "Ella"], existing: ["a": "Pip"])
        #expect(found == ["b": "Ella"])
    }
}
