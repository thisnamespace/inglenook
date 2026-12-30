import Foundation
import Testing
@testable import InglenookCore

@Suite("What the answers given already decide")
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

    /// Someone who left the old guide part-way isn't asked again about what they answered in it.
    @Test func whatWasAnsweredElsewhereIsntOnTheSetUpsList() {
        var part = vault(answered: [.people, .calendars])
        #expect(part.whatIUse.isOffered)
        part.beginWhatIUse()
        part.whatIUse.tick(.days, true)
        part.whatIUse.tick(.remembering, true)
        part.confirmWhatIUse()
        #expect(!part.whatIUse.toList(part.policy).contains(.calendar))
        #expect(part.whatIUse.toAsk(part.policy) == [.reminders] && part.whatIUse.leftOff(part.policy) == [.calendar])
    }

    @Test func goingPastTheListAnswersForEverythingOnItButWhatTheDeviceRefused() {
        var passed = vault()
        let before = passed.policy
        passed.passConnections([.calendar, .reminders, .photos], refused: [.reminders])
        // Left by choice, so its tab says so. Refused by iOS, so its tab still offers it.
        #expect(passed.whyOff(.calendar) == .chosen && passed.whyOff(.reminders) == .notAsked)
        #expect(passed.policy == before)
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

    @Test func aTitleThatIsANamePointsToSomeoneNew() {
        for title in ["Ella", "Ella\u{2019}s school", "Ella (reminders)", "Ella's"] { #expect(PersonTagMatcher.newName(inTitle: title) == "Ella", "\(title)") }
        #expect(PersonTagMatcher.newName(inTitle: "Anne-Marie") == "Anne-Marie")
        for title in ["Family", "Work", "Birthdays", "UK Holidays", "football", "GCSE", "Year 4", "", "Swimming"] {
            #expect(PersonTagMatcher.newName(inTitle: title) == nil, "\(title)")
        }
    }
}

@Suite("People found in the calendars, and who you are")
struct WalkThroughChoicesTests {
    @Test func whatIsFoundIsKeptOnlyOnceItIsSaidYesTo() throws {
        var vault = Vault.fresh
        let ella = try vault.profiles.addProfile(named: "Ella", stage: .child)
        vault.personTags = ["c": "Percy"]
        let before = vault
        let found = vault.peopleFound(in: ["a": "Ella", "b": "Family", "c": "Sam", "d": "Robin's clubs", "e": "Robin"])
        // One already named is left alone, whatever its title.
        #expect(found.map(\.name) == ["Ella", "Robin"])
        #expect(found[0].person == ella.id && found[0].calendars == ["a"])
        #expect(found[1].person == nil && found[1].calendars == ["d", "e"])
        #expect(vault == before)
        try vault.add(found[1], stage: .child)
        #expect(vault.personTags == ["c": "Percy", "d": "Robin", "e": "Robin"])
        #expect(vault.profiles.people.last?.name == "Robin" && vault.profiles.people.last?.stage == .child)
        // Said yes to, so it isn't offered again.
        #expect(vault.peopleFound(in: ["d": "Robin's clubs", "e": "Robin"]).isEmpty)
    }

    @Test func aCalendarGivenToEveryoneLosesTheNameItHad() throws {
        var vault = Vault.fresh
        let sam = try vault.profiles.addProfile(named: "Sam")
        vault.setPerson(sam.id, ofCalendar: "a")
        #expect(vault.personTags == ["a": "Sam"] && vault.calendars(of: sam.id) == ["a"])
        vault.setPerson(nil, ofCalendar: "a")
        #expect(vault.personTags.isEmpty && vault.person(ofCalendar: "a") == nil)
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

    @Test func aNewInstallHasNothingSwitchedOnAndNothingTicked() {
        let run = ConnectionRun(ticked: [])
        #expect(run.steps.isEmpty && run.sources.isEmpty && !run.addsToo)
        for id in ConnectorID.allCases { #expect(Vault.fresh.policy.grant(for: id).access == .off) }
    }

    @Test func theAccessLinesSayWhatIsTrueOfTheGrantAsItStands() {
        let write = OnboardingStep.accessLine(.readWrite, reminders: false, grant: Grant(), brains: [.onDevice])
        #expect(write.contains("waits for your tap"))
        var loose = Grant(access: .readWrite)
        for tool in ToolDescriptor.all where tool.connector == .calendar && tool.mayRunWithoutAsking { loose.approvals[tool.id] = .allowAndTell }
        let told = OnboardingStep.accessLine(.readWrite, reminders: false, grant: loose, brains: [.onDevice])
        #expect(!told.contains("Each change waits for your tap") && told.contains("without asking"))
        #expect(OnboardingStep.accessLine(.read, reminders: true, grant: Grant()).contains("Changes nothing"))
    }
}
