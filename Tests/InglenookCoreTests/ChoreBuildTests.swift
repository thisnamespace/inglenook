import Foundation
@testable import InglenookCore
import Testing

/// "Ask AI to build it" for a chore. The family is invented.
@Suite("Ask AI to build a chore") struct ChoreBuildTests {
    static let now = Date(timeIntervalSince1970: 1_798_376_400) // Sun 27 Dec 2026, 13:00 in London
    static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        return calendar
    }

    let sam = FamilyProfile(name: "Sam", stage: .child)
    let robin = FamilyProfile(name: "Robin", stage: .adult)
    var profiles: ProfileBook { ProfileBook(people: [robin, sam]) }
    /// Sam has a list of their own; Robin doesn't.
    let people = ["Sam"]

    func build(_ arguments: [String: String]) throws -> ChoreBuild {
        try ChoreBuild(from: arguments, people: people, profiles: profiles, now: Self.now, calendar: Self.calendar)
    }

    func day(_ text: String) -> Date { ProposedDate.parse(text, timeZone: Self.calendar.timeZone)! }

    @Test func readsEachField() throws {
        let chore = try build(["title": " Empty the\ndishwasher ", "person": "sam", "repeats": "Daily", "due": "2026-12-28"])
        #expect(chore.title == "Empty the dishwasher" && chore.person == "Sam" && chore.repeats == .daily)
        #expect(chore.firstDay == day("2026-12-28"))
        #expect(chore.draft == ReminderDraft(title: "Empty the dishwasher", due: day("2026-12-28"), dueHasTime: false, repeats: .daily))
        #expect(chore.draft.problems.isEmpty)
    }

    @Test func noDayIsTodayAndNoPersonIsTheUsualList() throws {
        let chore = try build(["title": "Bins out", "repeats": "every week"])
        #expect(chore.person == nil && chore.repeats == .weekly)
        #expect(chore.firstDay == Self.calendar.startOfDay(for: Self.now))
        #expect(try build(["title": "Bins out", "repeats": "weekly", "due": "2026-12-27T18:00"]).firstDay == day("2026-12-27"))
    }

    @Test func eachRepeatAChoreMayHave() throws {
        let words: [String: ReminderRepeat] = ["daily": .daily, "weekly": .weekly, "fortnightly": .fortnightly,
                                               "every 2 weeks": .fortnightly, "Monthly": .monthly]
        for (said, repeats) in words {
            #expect(try build(["title": "Water the plants", "repeats": said]).repeats == repeats, "\(said)")
        }
    }

    @Test func eachProblem() throws {
        #expect(throws: ChoreBuild.Problem.noTitle) { try build(["title": " - ", "repeats": "daily"]) }
        #expect(throws: ChoreBuild.Problem.noPerson("Robin")) { try build(["title": "Hoover", "person": "Robin", "repeats": "daily"]) }
        #expect(throws: ChoreBuild.Problem.noPerson("Jo")) { try build(["title": "Hoover", "person": "Jo", "repeats": "daily"]) }
        #expect(throws: ChoreBuild.Problem.noRepeat("")) { try build(["title": "Hoover"]) }
        #expect(throws: ChoreBuild.Problem.noRepeat("yearly")) { try build(["title": "Hoover", "repeats": "yearly"]) }
        #expect(throws: ChoreBuild.Problem.noRepeat("never")) { try build(["title": "Hoover", "repeats": "never"]) }
        #expect(throws: ChoreBuild.Problem.badDay("2026-12-26")) { try build(["title": "Hoover", "repeats": "daily", "due": "2026-12-26"]) }
        #expect(throws: ChoreBuild.Problem.badDay("Tuesday")) { try build(["title": "Hoover", "repeats": "daily", "due": "Tuesday"]) }
        for problem in [ChoreBuild.Problem.noTitle, .noPerson("Jo"), .noRepeat(""), .noRepeat("yearly"), .badDay("x"), .already] {
            #expect(!problem.reason.isEmpty)
        }
    }

    /// A cloud brain at Ages and interests knows Sam only as "Child A".
    @Test func aLabelFindsThePersonItStandsFor() throws {
        let label = try #require(profiles.labels.label(for: sam.id))
        #expect(try build(["title": "Feed the cat", "person": label, "repeats": "daily"]).person == "Sam")
    }

    @Test func knowsAChoreAlreadyThere() throws {
        let chore = try build(["title": "feed the cat", "person": "Sam", "repeats": "daily"])
        let theirs = FamilyReminder(id: "r1", title: "Feed the cat", due: Self.now, listID: "l1", listTitle: "Sam", person: "Sam", repeats: .daily)
        #expect(chore.isAlready(in: [theirs]))
        var done = theirs
        done.isDone = true
        var someoneElses = theirs
        someoneElses.person = nil
        var once = theirs
        once.repeats = .never
        #expect(!chore.isAlready(in: [done, someoneElses, once]))
    }

    @Test func theCardSaysWhereStarsAreSet() throws {
        let chore = try build(["title": "Feed the cat", "person": "Sam", "repeats": "daily", "due": "2026-12-28"])
        #expect(chore.sentence(calendar: Self.calendar) == "Add a chore for Sam: Feed the cat, every day from Mon 28 Dec.")
        #expect(chore.sentence(collectsStars: true, calendar: Self.calendar).hasSuffix("Settings, People, Chore stars changes that."))
    }

    /// No stars and no list are declared, so a brain can't set either.
    @Test func starsAreNotDeclared() throws {
        let tool = try #require(ToolDescriptor.descriptor(BuildTools.chore))
        #expect(tool.connector == .reminders && tool.effect == .write)
        let action = ProposedAction(tool: BuildTools.chore, arguments: ["title": "Feed the cat", "repeats": "daily", "stars": "50", "list": "Work"])
        #expect(action.keepingDeclaredArguments.arguments["stars"] == nil)
        #expect(action.keepingDeclaredArguments.arguments["list"] == nil)
    }

    @Test func followsTheRemindersGrant() throws {
        let action = ProposedAction(tool: BuildTools.chore, arguments: ["title": "Feed the cat", "repeats": "daily"])
        var policy = AccessPolicy()
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Reminders off let a chore through")
            return
        }
        policy.set(Grant(access: .read), for: .reminders)
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only let a chore through")
            return
        }
        policy.set(Grant(access: .readWrite), for: .reminders)
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .needsConfirmation)
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.chore: .allowAndTell]), for: .reminders)
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) == .runAndTell)
        #expect(ActionValidator.decide(action, policy: policy, from: .cloudBrain) == .needsConfirmation)
        for proposer in [Proposer.macApp, .pastedAnswer, .skill] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
        policy.set(Grant(access: .readWrite, approvals: [BuildTools.chore: .never]), for: .reminders)
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Never let a chore through")
            return
        }
    }
}
