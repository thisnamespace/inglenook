import Foundation
@testable import InglenookCore
import Testing

/// "Ask AI to build it" for people and chores, and bills typed in a sentence. The family is invented.
@Suite("Ask AI to build people and chores, and bills in a sentence") struct AskToBuildMoreTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }()

    static func day(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 0, _ minute: Int = 0) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute))!
    }

    /// A Sunday.
    let now = day(2026, 12, 27, 14)
    let ella = FamilyProfile(name: "Ella", stage: .child, birthYear: 2019, likes: [ProfileTag(text: "Climbing")])
    var book: ProfileBook { ProfileBook(people: [FamilyProfile(name: "Sam"), ella]) }

    func profile(_ person: String, _ text: String) throws -> ProfileBuild {
        try ProfileBuild(from: ["person": person, "text": text], profiles: book, now: now, calendar: Self.calendar)
    }

    // MARK: People

    @Test func aNewPersonIsReadFromTheLines() throws {
        let draft = try profile("Pip", "stage: child\nborn: 2023-06\nallergies: nuts, eggs and milk\n- likes: dinosaurs\naccess: buggy\nmemberships: none")
        #expect(draft.existing == nil && draft.stage == .child)
        #expect(draft.birthMonth == 6 && draft.birthYear == 2023)
        #expect(draft.tags == [.allergies: ["nuts", "eggs", "milk"], .likes: ["dinosaurs"], .access: ["buggy"]])
        #expect(draft.sentence(now: now, calendar: Self.calendar)
            == "Add a profile for Pip: a child, born June 2023. Allergies: nuts, eggs, milk. Likes: dinosaurs. Access: buggy. Check the allergies are right and none is missing")
        var people = book
        let made = try draft.apply(to: &people, source: .ask, learnedBy: "Claude (Anthropic)", now: now)
        #expect(made.before == nil)
        let pip = try #require(people.profile(made.id))
        #expect(pip.allergies.map(\.text) == ["nuts", "eggs", "milk"])
        // Rule 6: each says where it came from, and nobody but a person says there are no allergies.
        #expect(pip.allergies.allSatisfy { $0.source == .ask && $0.learnedBy == "Claude (Anthropic)" })
        #expect(!pip.noKnownAllergies)
    }

    @Test func anAgeGivesTheYearAndSaysChildOrAdult() throws {
        let child = try profile("Pip", "age: 3")
        #expect(child.birthYear == 2023 && child.stage == .child)
        #expect(try profile("Gran", "age: 71").stage == .adult)
        #expect(try profile("Robin", "likes: chess").stage == .adult)
    }

    @Test func someoneTheyHaveIsOnlyAddedTo() throws {
        let draft = try profile("Child B", "stage: adult\nage: 9\nlikes: climbing, museums")
        #expect(draft.name == "Ella" && draft.stage == .child)
        // Her year is kept, and what she likes already isn't added twice.
        #expect(draft.birthYear == nil)
        #expect(draft.tags == [.likes: ["museums"]])
        #expect(draft.sentence(now: now, calendar: Self.calendar) == "Add to Ella's profile. Likes: museums")
        var people = book
        let made = try draft.apply(to: &people, source: .ask, learnedBy: nil, now: now)
        #expect(made.id == ella.id && made.before == ella)
        #expect(people.profile(ella.id)?.likes.map(\.text) == ["Climbing", "museums"])
        #expect(people.profile(ella.id)?.birthYear == 2019)
    }

    @Test func anAllergyIsNeverLostWithoutAWord() throws {
        #expect(try profile("Pip", "Allergic to peanuts and sesame").tags[.allergies] == ["peanuts", "sesame"])
        #expect(try profile("Pip", "Allergies: no known allergies").tags[.allergies] == nil)
        #expect(try profile("Pip", "No allergies").tags[.allergies] == nil)
        let long = String(repeating: "nut ", count: 20).trimmingCharacters(in: .whitespaces)
        #expect(throws: ProfileBuild.Problem.allergy(long)) { try profile("Pip", "allergies: \(long)") }
        // All of them are on the card, however many.
        let many = (1...12).map { "food \($0)" }
        let card = try profile("Pip", "allergies: " + many.joined(separator: ", ")).sentence(now: now, calendar: Self.calendar)
        #expect(many.allSatisfy(card.contains))
        #expect(try profile("Pip", "likes: chess\nfavourite colour: green").sentence(now: now, calendar: Self.calendar).contains("Left out: favourite colour: green"))
    }

    @Test func aLabelOrNothingIsNotAPerson() {
        for person in ["", "Child F", "[name 1]", "12"] {
            #expect(throws: ProfileBuild.Problem.noName, "\(person)") { try profile(person, "likes: chess") }
        }
        #expect(throws: ProfileBuild.Problem.nothing) { try profile("Ella", "likes: climbing") }
    }

    /// Rules 4 and 6: it follows the grant and the learning switch, and starts by asking.
    @Test func aProfileFollowsTheLearningSwitch() {
        let action = ProposedAction(tool: ProfileBuild.tool, arguments: ["person": "Pip", "text": "likes: chess"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .read), for: .profiles)
        guard case .denied = ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) else {
            Issue.record("Read only let a profile through")
            return
        }
        policy.set(Grant(access: .readWrite), for: .profiles)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
    }

    // MARK: Chores

    func chores(_ person: String, _ text: String, people: [String] = []) throws -> ChoresBuild {
        try ChoresBuild(from: ["person": person, "text": text], profiles: book, people: people, now: now, calendar: Self.calendar)
    }

    @Test func choresAreReadWithTheirDaysTimesAndStars() throws {
        let draft = try chores("Ella", "Feed the cat | daily | 07:30\n2. Tidy bedroom | Saturday | 2 stars\nPocket money | monthly | 2026-01-05\nReturn library books | once | 2026-12-30")
        #expect(draft.chores.map(\.title) == ["Feed the cat", "Tidy bedroom", "Pocket money", "Return library books"])
        #expect(draft.chores.map(\.repeats) == [.daily, .weekly, .monthly, .never])
        #expect(draft.chores.map(\.first) == [Self.day(2026, 12, 27, 7, 30), Self.day(2027, 1, 2), Self.day(2027, 1, 5), Self.day(2026, 12, 30)])
        #expect(draft.chores.map(\.stars) == [1, 2, 1, 1])
        #expect(draft.sentence(now: now, calendar: Self.calendar) == "Give Ella 4 chores. Feed the cat: every day at 07:30. Tidy bedroom: every Saturday, 2 stars. "
            + "Pocket money: every month from Tuesday 5 January. Return library books: once, Wednesday 30 December")
        #expect(draft.chores.allSatisfy { $0.draft.problems.isEmpty })
    }

    @Test func severalDaysAreOneEach() throws {
        let bins = try chores("Ella", "Bins out | Mon, Thu")
        #expect(bins.chores.map(\.first) == [Self.day(2026, 12, 28), Self.day(2026, 12, 31)])
        #expect(bins.chores.allSatisfy { $0.repeats == .weekly })
        #expect(try chores("Ella", "Pack school bag | weekdays").chores.count == 5)
        #expect(try chores("Ella", "Pack school bag | Monday to Friday").chores.count == 5)
        #expect(try chores("Ella", "Clean the hutch | every 2 weeks on Sunday").chores.map(\.repeats) == [.fortnightly])
        #expect(try chores("Ella", "Clean the hutch | Sunday").chores.map(\.first) == [Self.day(2026, 12, 27)])
    }

    @Test func aChoreIsForSomeoneInTheFamilyAndNeverAddedTwice() throws {
        #expect(try chores("child b", "Feed the cat | daily").person == "Ella")
        // Someone with a list and no profile, by the name on the list.
        #expect(try chores("robin", "Feed the cat | daily", people: ["Robin"]).person == "Robin")
        #expect(throws: ChoresBuild.Problem.noPerson("Nobody")) { try chores("Nobody", "Feed the cat | daily") }
        #expect(throws: ChoresBuild.Problem.nothing) { try chores("Ella", " \n| daily") }
        let open = [FamilyReminder(id: "1", title: "Feed the Cat", listID: "l", listTitle: "Ella", person: "Ella", repeats: .daily),
                    FamilyReminder(id: "2", title: "Tidy bedroom", listID: "s", listTitle: "Sam", person: "Sam", repeats: .daily)]
        let draft = try chores("Ella", "Feed the cat | daily\nTidy bedroom | daily\nfeed the cat | daily")
        #expect(draft.chores.count == 2)
        #expect(draft.adding(to: open).map(\.title) == ["Tidy bedroom"])
        #expect(try chores("Ella", (1...30).map { "Job \($0) | daily" }.joined(separator: "\n")).leftOut == 10)
    }

    @Test func choresFollowRemindersGrant() {
        let action = ProposedAction(tool: ChoresBuild.tool, arguments: ["person": "Ella", "text": "Feed the cat | daily"])
        var policy = AccessPolicy()
        policy.set(Grant(access: .readWrite), for: .reminders)
        #expect(ActionValidator.decide(action, policy: policy, from: .cloudBrain) == .needsConfirmation)
        policy.set(Grant(access: .read), for: .reminders)
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) != .needsConfirmation)
    }

    // MARK: Bills, without any AI

    func bills(_ text: String) -> [String] {
        BillsTyped.read(text, now: now, calendar: Self.calendar).map { bill in
            let due = bill.due.map { ProposedDay.text($0, Self.calendar) } ?? "no date"
            return "\(bill.title) | \(bill.kind.rawValue) | \(due) | \(bill.extras.price?.text ?? "no price")"
        }
    }

    enum ProposedDay {
        static func text(_ date: Date, _ calendar: Calendar) -> String {
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return "\(parts.year!)-\(parts.month!)-\(parts.day!)"
        }
    }

    @Test func aSentenceBecomesAListOfBills() {
        #expect(bills("Netflix £10.99 a month on the 14th, car insurance runs out 3 March and council tax £180 a month, from 1 April") == [
            "Netflix | subscription | 2027-1-14 | £10.99 a month",
            "Car insurance | insurance | 2027-3-3 | no price",
            "Council tax | bill | 2027-4-1 | £180 a month"
        ])
        #expect(bills("home and contents insurance £1,240 a year due 9 May 2027") == [
            "Home and contents insurance | insurance | 2027-5-9 | £1240 a year"
        ])
    }

    @Test func eachLineIsItsOwn() {
        #expect(bills("MOT 10 June\nSam's passport expires 2 February 2029\nrent 950 pounds on the 1st\nSpotify trial ends 5 January; TV licence") == [
            "MOT | mot | 2027-6-10 | no price",
            "Sam's passport | passport | 2029-2-2 | no price",
            "Rent | bill | 2027-1-1 | £950 a month",
            "Spotify trial | trial | 2027-1-5 | no price",
            "TV licence | bill | no date | no price"
        ])
    }

    @Test func aMonthAloneIsItsFirstDayAndWordsWithNothingDueAreLeft() {
        #expect(bills("car insurance in March") == ["Car insurance | insurance | 2027-3-1 | no price"])
        #expect(bills("hello there").isEmpty)
        #expect(bills("£5").isEmpty)
        #expect(BillsTyped.read(String(repeating: "Gym £9 a month\n", count: 200), now: now, calendar: Self.calendar).count == BillsTyped.maxBills)
    }

    // MARK: What each screen asks

    @Test func thePromptsNameTheirActionAndForbidGuessing() throws {
        let one = try #require(AskToBuild.person(named: "Ella").prompt("vegetarian"))
        #expect(one.contains(ProfileBuild.tool) && one.contains("Ella") && one.contains("Never add or guess an allergy"))
        #expect(try #require(AskToBuild.person(named: nil).prompt("Pip is 3")).contains("for each person"))
        #expect(try #require(AskToBuild.chores.prompt("Pip feeds the cat")).contains(ChoresBuild.tool))
        #expect(AskToBuild.chores.connector == .reminders && AskToBuild.person(named: nil).connector == .profiles)
    }
}
