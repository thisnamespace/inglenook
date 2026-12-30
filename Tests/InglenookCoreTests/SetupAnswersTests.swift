import Foundation
import Testing
@testable import InglenookCore

@Suite("What the set-up guide's answers decide")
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

    @Test func whatIsLeftLeavesOutWhatWasAnswered() {
        let part = vault(answered: [.people, .calendars, .reminders])
        #expect(SetupStep.left(in: part) == [.briefing, .brain])
        let all = vault(answered: OnboardingStep.questions)
        #expect(SetupStep.left(in: all).isEmpty)
        // The brain is optional, so it alone doesn't keep the list on Today.
        #expect(SetupStep.left(in: vault(answered: [.calendars, .reminders, .briefing])).isEmpty)
    }

    /// Nobody new is given the guide's list. Someone who left the guide part-way when it opened a first run still has it.
    @Test func onlySomeoneWhoLeftTheGuidePartWayIsGivenTheRest() {
        #expect(SetupStep.toCarryOn(in: .fresh).isEmpty)
        // A new person who closed the short set-up, and then switched calendars on in Settings.
        var new = vault(calendar: .read, answered: [.calendars])
        #expect(SetupStep.toCarryOn(in: new).isEmpty)
        new.whatIUse.begin()
        #expect(SetupStep.toCarryOn(in: new).isEmpty)

        var part = vault(answered: [.people, .calendars])
        #expect(SetupStep.toCarryOn(in: part) == [.reminders, .briefing, .brain])
        // What they answered is as they left it, and the short set-up is still offered.
        #expect(part.app.hasAnswered(.calendars) && part.whatIUse.isOffered)
        part.whatIUse = WhatIUse([.days])
        #expect(SetupStep.toCarryOn(in: part).isEmpty)
        part.whatIUse = .everything
        part.app.setupHidden = true
        #expect(SetupStep.toCarryOn(in: part).isEmpty)
        #expect(SetupStep.toCarryOn(in: vault(answered: OnboardingStep.questions)).isEmpty)
    }

    @Test func theWelcomeAndTheAnswersAreNotQuestions() {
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
        let names = ["Sam", "Ella", "Percy"]
        #expect(PersonTagMatcher.name(forTitle: "Sam", among: names) == "Sam")
        #expect(PersonTagMatcher.name(forTitle: " ella ", among: names) == "Ella")
        #expect(PersonTagMatcher.name(forTitle: "Percy\u{2019}s clubs", among: names) == "Percy")
        #expect(PersonTagMatcher.name(forTitle: "Sam (reminders)", among: names) == "Sam")
        #expect(PersonTagMatcher.name(forTitle: "Family", among: names) == nil)
        #expect(PersonTagMatcher.name(forTitle: "Samantha", among: names) == nil)
        // Two people it could be: neither is picked.
        #expect(PersonTagMatcher.name(forTitle: "Sam", among: ["Sam", "sam"]) == nil)
    }

    @Test func aCalendarAlreadyNamedIsLeftAlone() {
        let found = PersonTagMatcher.suggestions(
            titles: ["a": "Sam", "b": "Ella's school", "c": "Work"], names: ["Sam", "Ella"], existing: ["a": "Percy"])
        #expect(found == ["b": "Ella"])
    }
}

@Suite("The set-up guide suggests, and saves on Continue")
struct WalkThroughChoicesTests {
    @Test func aSuggestedNameIsNotSavedUntilTheDraftIsApplied() {
        var vault = Vault.fresh
        vault.personTags = ["c": "Percy"]
        let draft = PersonTagDraft(titles: ["a": "Ella", "b": "Family", "c": "Sam"], names: ["Sam", "Ella"],
                                   existing: vault.personTags)
        // Shown as a suggestion, and the vault is as it was: leaving the step now keeps nothing.
        #expect(draft.suggestion(for: "a") == "Ella")
        #expect(draft.name(for: "a", existing: vault.personTags) == "Ella")
        #expect(draft.suggestion(for: "b") == nil)
        // One already named is left alone.
        #expect(draft.suggestion(for: "c") == nil)
        #expect(draft.name(for: "c", existing: vault.personTags) == "Percy")
        #expect(vault.personTags == ["c": "Percy"])
        // Continue saves it.
        vault.personTags = draft.applied(to: vault.personTags)
        #expect(vault.personTags == ["a": "Ella", "c": "Percy"])
    }

    @Test func aSuggestionCanBeChangedBeforeItIsSaved() {
        var draft = PersonTagDraft(titles: ["a": "Ella", "b": "Sam's football"], names: ["Sam", "Ella"], existing: [:])
        draft.choose("Sam", for: "a")
        draft.choose(nil, for: "b")
        #expect(draft.suggestion(for: "a") == nil)
        #expect(draft.name(for: "a", existing: [:]) == "Sam")
        #expect(draft.name(for: "b", existing: [:]) == nil)
        #expect(draft.applied(to: [:]) == ["a": "Sam"])
        // Calendars that arrive later don't bring a changed suggestion back.
        draft.suggest(titles: ["a": "Ella", "d": "Ella's piano"], names: ["Sam", "Ella"], existing: [:])
        #expect(draft.name(for: "a", existing: [:]) == "Sam")
        #expect(draft.suggestion(for: "d") == "Ella")
    }

    @Test func aHandPickOfEveryoneClearsANameAlreadyKept() {
        var draft = PersonTagDraft()
        draft.choose(nil, for: "a")
        #expect(draft.applied(to: ["a": "Sam", "b": "Ella"]) == ["b": "Ella"])
    }

    @Test func whichOneAreYouSetsTheOwnerAndKeepsNothingElse() throws {
        var vault = Vault.fresh
        vault.profiles.ensureOwner()
        try vault.profiles.addProfile(named: "Sam")
        try vault.profiles.addProfile(named: "Ella")
        // The empty "Me" Inglenook made is not an answer, and is not offered as one.
        #expect(vault.chosenOwner == nil)
        #expect(vault.ownerChoices.map(\.name) == ["Sam", "Ella"])
        let ella = try #require(vault.profiles.people.first { $0.name == "Ella" })
        vault.chooseOwner(ella.id)
        #expect(vault.chosenOwner?.name == "Ella")
        #expect(vault.profiles.owner == ella.id)
        // The untouched "Me" goes, and nobody else's profile changes.
        #expect(vault.profiles.people.map(\.name) == ["Sam", "Ella"])
    }

    @Test func skippingWhichOneAreYouLeavesTheOwnerAsItWas() throws {
        var vault = Vault.fresh
        vault.profiles.ensureOwner()
        let before = vault.profiles
        try vault.profiles.addProfile(named: "Sam")
        #expect(vault.profiles.owner == before.owner)
        #expect(vault.chosenOwner == nil)
    }

    @Test func aNewInstallTicksNothingInTheGuide() {
        let vault = Vault.fresh
        for step in OnboardingStep.allCases { #expect(!vault.showsChoice(for: step)) }
        var answered = vault
        answered.app.markAnswered(.calendars)
        #expect(answered.showsChoice(for: .calendars))
        #expect(!answered.showsChoice(for: .reminders))
        // A setting moved on its own screen shows as it is.
        var moved = vault
        moved.app.lockAfter = .fiveMinutes
        #expect(moved.showsChoice(for: .lock))
    }

    @Test func theAccessLinesSayWhatIsTrueOfTheGrantAsItStands() {
        let fresh = Grant()
        let write = OnboardingStep.choiceLine(.readWrite, reminders: false, grant: fresh)
        #expect(write.contains("waits for your tap"))
        var loose = Grant(access: .readWrite)
        loose.approvals["any"] = .allowAndTell
        let told = OnboardingStep.choiceLine(.readWrite, reminders: false, grant: loose)
        #expect(!told.contains("waits for your tap"))
        #expect(told.contains("without asking"))
        #expect(OnboardingStep.choiceLine(.read, reminders: true, grant: fresh).contains("changes nothing"))
    }

    @Test func theListOfAnswersNamesAllSixQuestions() {
        let vault = Vault.fresh
        for step in OnboardingStep.questions {
            #expect(!step.answerTitle.isEmpty)
            #expect(!step.answer(in: vault).isEmpty)
            #expect(step.shortQuestion.count < step.question.count)
        }
        #expect(OnboardingStep.done.question == "Your answers")
        #expect(OnboardingStep.done.detail(policy: vault.policy, brains: []) == "Tap an answer to change it.")
        #expect(SetupStep.calendars.actionLabel(in: vault) == "Switch on")
        #expect(SetupStep.brain.actionLabel(in: vault) == "Change")
    }
}
