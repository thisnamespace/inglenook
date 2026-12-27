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

    /// Robin has a profile but no list of their own, so confirming makes "Robin's chores" (Michael,
    /// 27 Dec 2026). Jo is on a calendar only. Someone Inglenook doesn't know is still refused.
    @Test func someoneWithNoListHasOneMade() throws {
        let robins = try build(["title": "Hoover", "person": "robin", "repeats": "daily", "due": "2026-12-28"])
        #expect(robins.person == "Robin" && robins.makesList && robins.newList == "Robin's chores")
        #expect(robins.sentence(calendar: Self.calendar) == "Add a chore for Robin: Hoover, every day from Mon 28 Dec. "
            + "Robin has no list in Reminders yet, so this makes one called Robin's chores, marked as theirs.")
        let jos = try ChoreBuild(from: ["title": "Hoover", "person": "Jo", "repeats": "daily"], people: people, family: ["Jo", "Sam"],
                                 profiles: profiles, now: Self.now, calendar: Self.calendar)
        #expect(jos.person == "Jo" && jos.newList == "Jo's chores")
        let sams = try build(["title": "Hoover", "person": "Sam", "repeats": "daily"])
        #expect(!sams.makesList && sams.newList == nil && !sams.sentence().contains("makes one"))
        let anyone = try build(["title": "Hoover", "repeats": "daily"])
        #expect(!anyone.makesList && anyone.newList == nil)
        #expect(ChoreBuild.listTitle(for: "James") == "James's chores")
        #expect(throws: ChoreBuild.Problem.noPerson("Alex")) { try build(["title": "Hoover", "person": "Alex", "repeats": "daily"]) }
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

    /// A brain may suggest a chore's stars, 1 to 5 (Michael, 27 Dec 2026). No list is declared, so a
    /// brain can't pick one.
    @Test func starsAreDeclaredButNotAList() throws {
        let tool = try #require(ToolDescriptor.descriptor(BuildTools.chore))
        #expect(tool.connector == .reminders && tool.effect == .write)
        #expect(tool.arguments["stars"] != nil)
        let action = ProposedAction(tool: BuildTools.chore, arguments: ["title": "Feed the cat", "repeats": "daily", "stars": "3", "list": "Work"])
        #expect(action.keepingDeclaredArguments.arguments["stars"] == "3")
        #expect(action.keepingDeclaredArguments.arguments["list"] == nil)
    }

    @Test func readsSuggestedStars() throws {
        #expect(try build(["title": "Feed the cat", "repeats": "daily"]).stars == nil)
        #expect(try build(["title": "Feed the cat", "repeats": "daily"]).earns == 1)
        for count in 1...5 {
            let chore = try build(["title": "Feed the cat", "repeats": "daily", "stars": " \(count) "])
            #expect(chore.stars == count && chore.earns == count)
        }
    }

    @Test func refusesStarsOutOfRange() throws {
        for words in ["0", "6", "50", "-1", "2.5", "three", "1000000"] {
            #expect(throws: ChoreBuild.Problem.badStars(words)) { try build(["title": "Hoover", "repeats": "daily", "stars": words]) }
        }
        let reason = ChoreBuild.Problem.badStars("50").reason
        #expect(reason.contains("50") && reason.contains("1 to 5"))
    }

    @Test func theCardSaysTheSuggestedStars() throws {
        let chore = try build(["title": "Hoover the stairs", "person": "Sam", "repeats": "weekly", "due": "2026-12-28", "stars": "3"])
        #expect(chore.sentence(collectsStars: true, calendar: Self.calendar)
            == "Add a chore for Sam: Hoover the stairs, every week from Mon 28 Dec. It earns 3 stars. Settings, People, Chore stars changes that.")
        #expect(chore.sentence(collectsStars: false, calendar: Self.calendar) == "Add a chore for Sam: Hoover the stairs, every week from Mon 28 Dec.")
    }

    /// What a brain is given to suggest stars: the screen's question, its standing instructions and
    /// the context. None of it holds a star total, a reward, or what was earned or traded.
    @Test func theBrainNeverSeesTotalsRewardsOrHistory() throws {
        var book = StarBook(on: true, people: ["Sam"])
        book.setValue(4, for: "chore-hoover")
        book.setReward(StarReward(name: "Cinema trip", stars: 37))
        for day in 20...26 {
            book.award(for: "chore-cat", person: "Sam", on: try #require(ProposedDate.parse("2026-12-\(day)", timeZone: Self.calendar.timeZone)),
                       calendar: Self.calendar)
        }
        let reward = try #require(book.rewards(for: "Sam").first)
        book.setReward(StarReward(id: "r2", name: "Extra story", stars: 3))
        #expect(book.trade("r2", for: "Sam", on: Self.now, calendar: Self.calendar) != nil)
        #expect(book.total(for: "Sam") == 4 && reward.name == "Cinema trip")

        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .reminders)
        policy.set(Grant(access: .read), for: .profiles)
        let question = try #require(AskToBuild.chores(person: "Sam").prompt("feeds the cat every day, hoovers on Saturdays"))
        let context = ProfileBrief.items(profiles, level: .full, now: Self.now, calendar: Self.calendar)
            + [ContextItem(id: "chore-cat", source: .reminders, title: "Feed the cat", when: "today", detail: "list: Sam; for Sam")]
        let prompts = [PromptBuilder.system(policy: policy, people: ["Robin", "Sam"], now: Self.now, timeZone: Self.calendar.timeZone),
                       PromptBuilder.system(policy: policy, people: ["Robin", "Sam"], now: Self.now, timeZone: Self.calendar.timeZone, guided: true),
                       PromptBuilder.user(question: question, context: context)]
        for prompt in prompts {
            #expect(prompt.contains(BuildTools.chore) || prompt.contains("Feed the cat"))
            for never in ["Cinema trip", "Extra story", "37", "reward", "Reward", "total", "earned", "traded", "spent", "saving"] {
                #expect(!prompt.contains(never), "The prompt holds \(never)")
            }
        }
        #expect(prompts[2].contains("stars") && prompts[0].contains("stars ("))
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
