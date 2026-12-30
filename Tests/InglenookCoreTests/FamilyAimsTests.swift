import Foundation
import Testing
@testable import InglenookCore

/// Family aims (health plan, H5): what counts, what an aim may be about, and that nothing in one is a health
/// figure or sets one person beside another. Every name and date is invented (rule 7).
@Suite("Family aims")
struct FamilyAimsTests {
    static let calendar = StickersTests.london
    /// Friday 15 January 2027, 08:00.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)
    static let today = "2027-01-15"
    static let sam = FamilyProfile(name: "Sam"), ella = FamilyProfile(name: "Ella"), percy = FamilyProfile(name: "Percy", stage: .child)

    static func later(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: now)! }

    static func vault() -> Vault {
        var vault = Vault.fresh
        vault.profiles.people = [sam, ella, percy]
        vault.profiles.owner = sam.id
        vault.stars = StarBook(on: true, people: ["Percy"])
        return vault
    }

    @discardableResult
    static func walks(in book: inout AimBook, times: Int = 5, ends: String = "2027-01-31", stars: Bool = false) throws -> FamilyAim.ID {
        try book.add(title: "Family walks", people: [sam.id, ella.id, percy.id], times: times, ends: ends, givesStars: stars, now: now, calendar: calendar).id
    }

    // MARK: Counting

    @Test func aFreshInstallHasNoneAndShowsNothing() {
        let book = Vault.fresh.aims
        #expect(book == .empty && !book.onBoard && !book.offersWorkouts)
        #expect(book.showing(now: Self.now, calendar: Self.calendar).isEmpty)
        #expect(AimWords.board([]) == nil)
        #expect(!FamilySharingChoices().aims)
    }

    @Test func aDayCountsOnceAndTheTotalIsTheFamilys() throws {
        var book = AimBook()
        let id = try Self.walks(in: &book)
        // Outside `#expect`, which can't call something that changes the book.
        let first = book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        let again = book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        #expect(first && !again && book.aim(id)?.total == 1)
        // Not a day to come, one before it began, or one that isn't a day.
        for day in ["2027-01-16", "2027-01-14", "soon", "2027-02-30"] {
            let counted = book.tick(id, on: day, now: Self.now, calendar: Self.calendar)
            #expect(!counted, "\(day)")
        }
        book.tick(id, on: "2027-01-16", now: Self.later(1), calendar: Self.calendar)
        #expect(book.aim(id).map(AimWords.total) == "2 of 5")
        book.untick(id, on: Self.today)
        #expect(book.aim(id)?.days == ["2027-01-16"])
    }

    @Test func gettingThereIsSaidQuietlyAndGoesFromHomeAfterAWhile() throws {
        var book = AimBook()
        let id = try Self.walks(in: &book, times: 2)
        for back in 0...1 { book.tick(id, on: MealDay.stamp(Self.later(back), calendar: Self.calendar), now: Self.later(back), calendar: Self.calendar) }
        let aim = try #require(book.aim(id))
        #expect(aim.state(today: "2027-01-16") == .reached)
        #expect(AimWords.line(aim, today: "2027-01-16", calendar: Self.calendar) == "All 2, together")
        #expect(AimWords.board([aim]) == "Family walks: all 2, together")
        let extra = book.tick(id, on: "2027-01-17", now: Self.later(2), calendar: Self.calendar)
        #expect(!extra)
        #expect(book.showing(now: Self.later(3), calendar: Self.calendar).map(\.id) == [id])
        #expect(book.showing(now: Self.later(4), calendar: Self.calendar).isEmpty)
        #expect(book.past(today: "2027-01-20").map(\.id) == [id])
    }

    @Test func oneThatIsOverSaysWhatWasDoneAndNothingElse() throws {
        var book = AimBook()
        let id = try Self.walks(in: &book)
        book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        var aim = try #require(book.aim(id))
        #expect(AimWords.line(aim, today: Self.today, calendar: Self.calendar) == "1 of 5, until Sunday 31 January")
        #expect(aim.state(today: "2027-01-31") == .running && aim.state(today: "2027-02-01") == .finished)
        #expect(AimWords.line(aim, today: "2027-02-01", calendar: Self.calendar) == "Finished, once together")
        // A walk on its last day can still be ticked off afterwards.
        #expect(aim.mayCount("2027-01-31", today: "2027-02-01") && !aim.mayCount("2027-02-01", today: "2027-02-01"))
        book.untick(id, on: Self.today)
        aim = try #require(book.aim(id))
        #expect(AimWords.line(aim, today: "2027-02-01", calendar: Self.calendar) == "Finished")
    }

    @Test func itCanBeEndedAndCarriedOn() throws {
        var book = AimBook()
        let id = try Self.walks(in: &book)
        book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        book.end(id, now: Self.later(2), calendar: Self.calendar)
        #expect(book.aim(id)?.state(today: "2027-01-17") == .finished && book.aim(id)?.lastDay == "2027-01-17")
        #expect(book.running(today: "2027-01-17").isEmpty)
        try book.change(id, title: "Family walks", people: [Self.sam.id], times: 6, ends: "2027-02-28", givesStars: false, now: Self.later(3), calendar: Self.calendar)
        let aim = try #require(book.aim(id))
        #expect(aim.state(today: "2027-01-18") == .running && aim.days == [Self.today] && aim.times == 6)
        book.delete(id)
        #expect(book == .empty)
    }

    @Test func whatCantBeMadeSaysWhy() throws {
        var book = AimBook()
        func add(_ title: String = "Family walks", people: [UUID] = [FamilyAimsTests.sam.id], times: Int = 5, ends: String = "2027-01-31") throws {
            try book.add(title: title, people: people, times: times, ends: ends, now: Self.now, calendar: Self.calendar)
        }
        #expect(throws: AimProblem.noTitle) { try add(" - ") }
        #expect(throws: AimProblem.titleTooLong) { try add(String(repeating: "a", count: 61)) }
        #expect(throws: AimProblem.noOne) { try add(people: []) }
        #expect(throws: AimProblem.badTimes) { try add(times: 0) }
        #expect(throws: AimProblem.badTimes) { try add(times: 101) }
        #expect(throws: AimProblem.dayGone) { try add(ends: "2027-01-14") }
        #expect(throws: AimProblem.dayGone) { try add(ends: "later") }
        #expect(throws: AimProblem.tooFar) { try add(ends: "2028-03-01") }
        for _ in 0..<AimBook.most { try add() }
        #expect(throws: AimProblem.full) { try add() }
        for problem in [AimProblem.noTitle, .titleTooLong, .noOne, .badTimes, .dayGone, .tooFar, .full, .gone, .refused(.weightOrFood), .refused(.health)] {
            #expect(problem.errorDescription?.isEmpty == false && problem.errorDescription?.contains("\u{2014}") == false)
        }
    }

    @Test func eachIdeaCanBeStartedAsItIs() throws {
        // On the 30th there isn't time for five walks this month, so it runs to the end of the next.
        #expect(AimIdea.endOfMonth(now: Self.now, calendar: Self.calendar) == "2027-01-31")
        #expect(AimIdea.endOfMonth(now: Self.later(15), calendar: Self.calendar) == "2027-02-28")
        #expect(AimIdea.walks.words(now: Self.now, calendar: Self.calendar) == "5 times by Sunday 31 January")
        #expect(AimIdea.vegetable.words(now: Self.now, calendar: Self.calendar) == "Once a week for 4 weeks")
        #expect(AimIdea.vegetable.ends(now: Self.now, calendar: Self.calendar) == "2027-02-11")
        for idea in AimIdea.allCases {
            var book = AimBook()
            #expect(AimSafety.refusal(of: idea.title) == nil, "\(idea)")
            try book.add(title: idea.title, people: [Self.sam.id], times: idea.times, ends: idea.ends(now: Self.now, calendar: Self.calendar),
                         now: Self.now, calendar: Self.calendar)
        }
    }

    // MARK: What an aim may be about

    @Test(arguments: ["Lose weight", "Lose 5kg between us", "Lose a stone by summer", "Drop two pounds each", "A healthy weight for summer", "Eat less",
                      "Eat less at dinner", "Smaller portions", "Count our calories", "1,200 calories a day", "Skip breakfast", "Skip a meal each week",
                      "Cut out all snacks", "No sweets this month", "Slimming club", "Get Sam's BMI down", "Weigh ourselves on Sundays", "Less food at tea",
                      "A family diet", "Fasting on Fridays", "Sugar-free January", "Low-carb week", "Go without food for 2 days"])
    func aimsAboutWeightOrEatingLessAreRefusedKindly(title: String) throws {
        #expect(AimSafety.refusal(of: title) == .weightOrFood)
        var book = AimBook()
        #expect(throws: AimProblem.refused(.weightOrFood)) { try Self.start(title, in: &book) }
        #expect(book == .empty)
        #expect(AimSafety.Refusal.weightOrFood.message.contains("together"))
    }

    @Test(arguments: ["Lower our blood pressure", "Walk 10,000 steps a day", "Ella's asthma exercises", "Percy's allergy test", "Physiotherapy with Sam"])
    func healthDetailsAndFiguresAreRefused(title: String) throws {
        #expect(AimSafety.refusal(of: title) == .health)
        var book = AimBook()
        #expect(throws: AimProblem.refused(.health)) { try Self.start(title, in: &book) }
    }

    @Test(arguments: ["Family walks", "Try a new vegetable", "Raise 50 pounds for the donkeys", "Waste less food", "No food waste for a week",
                      "Weight lifting with Sam", "A digital detox on Sundays", "Less time on tablets", "Learn 10 dance steps", "Climb the 199 steps",
                      "Go for a fast bike ride", "Dinner at the table together", "Skipping rope before dinner", "Sit down to breakfast together"])
    func ordinaryThingsAreNot(title: String) { #expect(AimSafety.refusal(of: title) == nil) }

    @Test func aChangeIsCheckedToo() throws {
        var book = AimBook()
        let id = try Self.walks(in: &book)
        #expect(throws: AimProblem.refused(.weightOrFood)) {
            try book.change(id, title: "Walks to lose weight", people: [Self.sam.id], times: 5, ends: "2027-01-31", givesStars: false, now: Self.now, calendar: Self.calendar)
        }
        #expect(book.aim(id)?.title == "Family walks")
    }

    static func start(_ title: String, in book: inout AimBook) throws {
        try book.add(title: title, people: [sam.id], times: 5, ends: "2027-01-31", now: now, calendar: calendar)
    }

    // MARK: From Apple Health

    static func workout(_ kind: ActivityKind, _ days: Int, hour: Int = -1) -> PlanWorkout {
        let start = later(days).addingTimeInterval(Double(hour) * 3_600)
        return PlanWorkout(start: start, end: start.addingTimeInterval(2_400), minutes: 37, kind: kind)
    }

    static func offering() throws -> (AimBook, FamilyAim.ID) {
        var book = AimBook()
        let id = try book.add(title: "Family walks", people: [sam.id, percy.id], times: 5, ends: "2027-01-31", now: later(-10), calendar: calendar).id
        book.offersWorkouts = true
        return (book, id)
    }

    @Test func aWalkInHealthIsOfferedAndCountsOnlyWithAYes() throws {
        var (book, id) = try Self.offering()
        let offer = try #require(book.offer(to: Self.sam.id, workouts: [Self.workout(.walking, 0)], now: Self.now, calendar: Self.calendar))
        #expect(offer.question(now: Self.now, calendar: Self.calendar) == "You logged a walk today. Count it?")
        #expect(book.aim(id)?.total == 0)
        let earlier = try #require(book.offer(to: Self.sam.id, workouts: [Self.workout(.walking, -3)], now: Self.now, calendar: Self.calendar))
        #expect(earlier.question(now: Self.now, calendar: Self.calendar) == "You logged a walk on Tuesday 12 January. Count it?")
        book.tick(offer.aim, on: offer.day, now: Self.now, calendar: Self.calendar)
        #expect(book.aim(id)?.days == [Self.today])
    }

    @Test func aWalkTickedByHandAndFoundInHealthCountsOnce() throws {
        var (book, id) = try Self.offering()
        book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        let walks = [Self.workout(.walking, 0), Self.workout(.walking, 0, hour: -3)]
        #expect(book.offer(to: Self.sam.id, workouts: walks, now: Self.now, calendar: Self.calendar) == nil)
        // An offer already on screen when the day was ticked by hand.
        let ticked = book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        #expect(!ticked && book.aim(id)?.total == 1)
    }

    @Test func aNoIsNotAskedAgain() throws {
        var (book, id) = try Self.offering()
        let walks = [Self.workout(.walking, 0), Self.workout(.walking, -1)]
        book.pass(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        #expect(book.offer(to: Self.sam.id, workouts: walks, now: Self.now, calendar: Self.calendar)?.day == "2027-01-14")
        book.pass(id, on: "2027-01-14", now: Self.now, calendar: Self.calendar)
        #expect(book.offer(to: Self.sam.id, workouts: walks, now: Self.now, calendar: Self.calendar) == nil && book.passedCount == 2)
        // Kept only while it could be asked again.
        book.pass(id, on: "2027-01-25", now: Self.later(10), calendar: Self.calendar)
        #expect(book.passedCount == 1)
        #expect(book.aim(id)?.total == 0)
    }

    @Test func onlyYourOwnWorkoutsAndOnlyOnceItIsOn() throws {
        var (book, _) = try Self.offering()
        let walk = [Self.workout(.walking, 0)]
        func offer(_ owner: UUID?, _ workouts: [PlanWorkout]) -> AimOffer? { book.offer(to: owner, workouts: workouts, now: Self.now, calendar: Self.calendar) }
        // Not taking part, nobody marked as you, another kind of workout, one too long ago, and one still to come.
        #expect(offer(Self.ella.id, walk) == nil && offer(nil, walk) == nil)
        #expect(offer(Self.sam.id, [Self.workout(.swimming, 0)]) == nil)
        #expect(offer(Self.sam.id, [Self.workout(.walking, -8)]) == nil && offer(Self.sam.id, [Self.workout(.walking, 1)]) == nil)
        #expect(offer(Self.sam.id, walk) != nil && book.mayOffer(to: Self.sam.id, now: Self.now, calendar: Self.calendar))
        book.offersWorkouts = false
        #expect(offer(Self.sam.id, walk) == nil && !book.mayOffer(to: Self.sam.id, now: Self.now, calendar: Self.calendar))
    }

    @Test func anAimsOwnWordsSayWhichWorkoutsFit() {
        #expect(AimOffer.activities(in: "Family walks") == [.walking])
        #expect(AimOffer.activities(in: "Walk or cycle to school") == [.walking, .cycling])
        #expect(AimOffer.activities(in: "Bike rides together") == [.cycling])
        #expect(AimOffer.activities(in: "Try a new vegetable").isEmpty)
        for kind in ActivityKind.allCases { #expect(!AimOffer.noun(kind).isEmpty) }
    }

    /// The tick after a yes is the one made by hand, byte for byte, and nothing read is kept.
    @Test func nothingFromHealthIsKept() throws {
        let (book, id) = try Self.offering()
        var byHand = book, fromHealth = book
        byHand.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        let offer = try #require(fromHealth.offer(to: Self.sam.id, workouts: [Self.workout(.walking, 0)], now: Self.now, calendar: Self.calendar))
        fromHealth.tick(offer.aim, on: offer.day, now: Self.now, calendar: Self.calendar)
        #expect(byHand == fromHealth)
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        #expect(try encoder.encode(byHand) == encoder.encode(fromHealth))
        let json = String(decoding: try encoder.encode(fromHealth), as: UTF8.self).lowercased()
        for word in ["health\"", "workout\"", "walking", "minutes", "source", "activity"] { #expect(!json.contains(word), "\(word)") }
        // The fields there are, so a new one is looked at.
        let object = try #require(JSONSerialization.jsonObject(with: encoder.encode(fromHealth)) as? [String: Any])
        #expect(Set(object.keys) == ["aims", "onBoard", "offersWorkouts", "passed"])
        let aim = try #require((object["aims"] as? [[String: Any]])?.first)
        #expect(Set(aim.keys) == ["id", "title", "people", "times", "starts", "ends", "givesStars", "at", "days"])
        #expect((aim["days"] as? [String: Any])?.keys.sorted() == [Self.today])
    }

    // MARK: One person against another

    @Test func nothingSaysWhoDidItOrWhoDidnt() throws {
        var vault = Self.vault()
        let id = try Self.walks(in: &vault.aims)
        vault.aims.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        let aim = try #require(vault.aims.aim(id))
        let words = ["2027-01-15", "2027-02-01"].map { AimWords.line(aim, today: $0, calendar: Self.calendar) }
            + [AimWords.board([aim]) ?? "", AimWords.total(aim), AimWords.celebration]
        for line in words {
            for name in ["Sam", "Ella", "Percy"] { #expect(!line.contains(name), "\(line)") }
            for word in ["only", "missed", "behind", "failed", "streak", "yet", "should", "best", "most"] { #expect(!line.lowercased().contains(word), "\(line)") }
        }
        // The names are said together, and never with a number.
        let people = try #require(AimWords.people(aim, in: vault.profiles))
        #expect(people == "Sam, Ella and Percy" && people.rangeOfCharacter(from: .decimalDigits) == nil)
        // A day holds no name, so there is nothing to work a person's own total out from.
        let days = Mirror(reflecting: aim).children.first { $0.label == "days" }?.value
        #expect(days is Set<String>)
    }

    @Test func someoneDeletedComesOffAndTheTotalStays() throws {
        var book = AimBook()
        let id = try Self.walks(in: &book)
        book.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        book.forget(person: Self.ella.id)
        #expect(book.aim(id)?.people == [Self.sam.id, Self.percy.id] && book.aim(id)?.total == 1)
    }

    // MARK: A child's star

    @Test func aChildsStarIsAPersonsTapOnceADay() throws {
        var vault = Self.vault()
        let id = try Self.walks(in: &vault.aims, stars: true)
        func children(_ day: String = FamilyAimsTests.today) -> [String] {
            vault.aims.childrenForStars(id, on: day, profiles: vault.profiles, stars: vault.stars).map(\.name)
        }
        // Not before it is ticked, never an adult, and nothing given by the tick itself.
        #expect(children().isEmpty)
        vault.aims.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        #expect(children() == ["Percy"] && vault.stars.total(for: "Percy") == 0)
        let key = AimBook.starKey(id, child: Self.percy.id)
        vault.stars.award(for: key, person: "Percy", on: Self.now, calendar: Self.calendar)
        vault.stars.award(for: key, person: "Percy", on: Self.now, calendar: Self.calendar)
        #expect(children().isEmpty && vault.stars.total(for: "Percy") == 1)
        #expect(vault.aims.starTitle(key) == "Family walks" && vault.aims.starTitle("a-reminder") == nil)
        vault.aims.delete(id)
        #expect(vault.aims.starTitle(key) == "A family aim")
    }

    @Test func noStarUnlessTheAimAndTheChildHaveThem() throws {
        var vault = Self.vault()
        let id = try Self.walks(in: &vault.aims)
        vault.aims.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        #expect(vault.aims.childrenForStars(id, on: Self.today, profiles: vault.profiles, stars: vault.stars).isEmpty)
        try vault.aims.change(id, title: "Family walks", people: [Self.sam.id, Self.percy.id], times: 5, ends: "2027-01-31", givesStars: true,
                              now: Self.now, calendar: Self.calendar)
        #expect(vault.aims.childrenForStars(id, on: Self.today, profiles: vault.profiles, stars: vault.stars).count == 1)
        #expect(vault.aims.childrenForStars(id, on: Self.today, profiles: vault.profiles, stars: .off).isEmpty)
    }

    // MARK: The vault, and another device

    @Test func anOlderVaultOpensWithNone() throws {
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(Self.vault())) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        json["aims"] = nil
        #expect(try opened().aims == .empty)
        #expect(try opened().profiles.people.count == 3)
        json["aims"] = "later"
        #expect(try opened().aims == .empty)
        // One that can't be read is left out, noticed, and the rest are kept.
        var book = AimBook()
        try Self.walks(in: &book)
        var whole = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(book)) as? [String: Any])
        whole["aims"] = (whole["aims"] as? [Any] ?? []) + [["title": "No id"]]
        json["aims"] = whole
        #expect(try opened().aims.aims.map(\.title) == ["Family walks"])
        #expect(VaultLoss.sections["aims"] != nil)
    }

    @Test func itIsSealedCopiedAndThisDevicesChoicesStay() throws {
        var vault = Self.vault()
        let id = try Self.walks(in: &vault.aims)
        vault.aims.tick(id, on: Self.today, now: Self.now, calendar: Self.calendar)
        vault.aims.onBoard = true
        vault.aims.offersWorkouts = true
        vault.aims.pass(id, on: "2027-01-14", now: Self.now, calendar: Self.calendar)
        let key = VaultCrypto.newKey()
        #expect(try VaultCrypto.open(VaultCrypto.seal(vault, key: key), key: key).aims == vault.aims)
        let copy = vault.forAnotherDevice()
        #expect(copy.aims.aims == vault.aims.aims && !copy.aims.onBoard && !copy.aims.offersWorkouts && copy.aims.passedCount == 0)
        #expect(vault.restoring(copy).aims == vault.aims)
        // Nothing outside the lock, whatever the briefing says.
        vault.briefing = BriefingSettings(level: .details)
        #expect(!String(decoding: try JSONEncoder().encode(vault.lockScreenSettings), as: UTF8.self).contains("Family walks"))
    }

    @Test func ticksOnTwoOfOnePersonsDevicesAreBothKept() async throws {
        let zone = FakePrivateZone(account: "sam")
        var vault = OwnDevicesTests.samsVault()
        let id = try Self.walks(in: &vault.aims)
        vault.aims.onBoard = true
        var (phone, pad) = try await OwnDevicesTests.inStep(zone, phone: vault)
        #expect(pad.vault.aims.aims == phone.vault.aims.aims && !pad.vault.aims.onBoard)
        let calendar = Self.calendar, tomorrow = Self.later(1), dayAfter = Self.later(2)
        try await OwnDeviceCombineTests.apart(zone, &phone, &pad) { phone, pad in
            phone.aims.tick(id, on: "2027-01-15", now: dayAfter, calendar: calendar)
            phone.aims.tick(id, on: "2027-01-16", now: dayAfter, calendar: calendar)
            pad.aims.tick(id, on: "2027-01-16", now: tomorrow, calendar: calendar)
            pad.aims.tick(id, on: "2027-01-17", now: dayAfter, calendar: calendar)
            pad.aims.offersWorkouts = true
        }
        #expect(phone.vault.aims.aim(id)?.days == ["2027-01-15", "2027-01-16", "2027-01-17"])
        #expect(pad.vault.aims.aims == phone.vault.aims.aims)
        #expect(phone.vault.aims.onBoard && !phone.vault.aims.offersWorkouts && pad.vault.aims.offersWorkouts && !pad.vault.aims.onBoard)
    }

    @Test func noBrainIsShownOne() throws {
        var vault = Self.vault()
        try vault.aims.add(title: "CANARY picnics", people: [Self.sam.id], times: 5, ends: "2027-01-31", now: Self.now, calendar: Self.calendar)
        for connector in ConnectorID.allCases { vault.policy.set(Grant(access: .readWrite, cloudVisibility: .full), for: connector) }
        let told = PromptBuilder.system(policy: vault.policy, people: vault.people, now: Self.now, timeZone: Self.calendar.timeZone)
        #expect(told.contains(AimBuild.tool) && !told.contains("CANARY"))
        let shown = ProfileBrief.items(vault.profiles, policy: vault.policy, leavesDevice: false, yourKey: true, now: Self.now, calendar: Self.calendar)
        #expect(!shown.contains { "\($0.title) \($0.detail ?? "")".contains("CANARY") })
    }

    // MARK: One a brain suggests

    static func build(_ arguments: [String: String], book: AimBook = .empty) throws -> AimBuild {
        try AimBuild(from: arguments, book: book, profiles: vault().profiles, now: now, calendar: calendar)
    }

    @Test func aSuggestionNamesEverythingAndWaitsForATap() throws {
        let action = ProposedAction(tool: AimBuild.tool, arguments: ["title": "Family walks", "times": "5", "due": "2027-01-31", "person": "Sam, Percy"])
        var policy = AccessPolicy()
        #expect(ActionValidator.decide(action, policy: policy, from: .onDeviceBrain) != .needsConfirmation)
        policy.set(Grant(access: .readWrite, approvals: [AimBuild.tool: .allowAndTell], cloudMayAct: true), for: .profiles)
        for proposer in [Proposer.onDeviceBrain, .cloudBrain, .skill, .macApp, .pastedAnswer] {
            #expect(ActionValidator.decide(action, policy: policy, from: proposer) == .needsConfirmation)
        }
        let build = try Self.build(action.arguments)
        #expect(build.sentence(calendar: Self.calendar) == "Start a family aim: Family walks, 5 times by Sunday 31 January, with Sam and Percy.")
        var book = AimBook()
        try build.apply(to: &book, now: Self.now, calendar: Self.calendar)
        #expect(book.aims.first?.people == [Self.sam.id, Self.percy.id] && book.aims.first?.total == 0 && book.aims.first?.givesStars == false)
        #expect(book.aims.count == 1 && !book.onBoard && !book.offersWorkouts)
    }

    @Test func whoIsTakingPartIsReadFromNamesAndLabels() throws {
        #expect(try Self.build(["title": "Walks", "times": "3"]).people.map(\.name) == ["Sam", "Ella", "Percy"])
        #expect(try Self.build(["title": "Walks", "times": "3", "person": "the whole family"]).people.count == 3)
        #expect(try Self.build(["title": "Walks", "times": "3", "person": "Sam and Ella"]).people.map(\.name) == ["Sam", "Ella"])
        #expect(try Self.build(["title": "Walks", "times": "3", "person": "Sam, Ella and Percy"]).people.count == 3)
        let label = try #require(Self.vault().profiles.labels.label(for: Self.percy.id))
        #expect(try Self.build(["title": "Walks", "times": "3", "person": label]).people.map(\.name) == ["Percy"])
        #expect(try Self.build(["title": "Walks", "times": "3"]).ends == "2027-01-31")
    }

    @Test func aSuggestionThatWontDoIsRefusedWithAReason() throws {
        #expect(throws: AimBuild.Problem.noTitle) { try Self.build(["times": "5"]) }
        #expect(throws: AimBuild.Problem.noPerson("Jo")) { try Self.build(["title": "Walks", "times": "5", "person": "Jo"]) }
        #expect(throws: AimBuild.Problem.badTimes("")) { try Self.build(["title": "Walks"]) }
        #expect(throws: AimBuild.Problem.badTimes("lots")) { try Self.build(["title": "Walks", "times": "lots"]) }
        #expect(throws: AimBuild.Problem.badDay("Sunday")) { try Self.build(["title": "Walks", "times": "5", "due": "Sunday"]) }
        #expect(throws: AimBuild.Problem.badDay("2027-01-01")) { try Self.build(["title": "Walks", "times": "5", "due": "2027-01-01"]) }
        #expect(throws: AimBuild.Problem.cannot(.refused(.weightOrFood))) { try Self.build(["title": "Eat less together", "times": "5"]) }
        var book = AimBook()
        try Self.walks(in: &book)
        #expect(throws: AimBuild.Problem.already) { try Self.build(["title": "family walks", "times": "5"], book: book) }
        for problem in [AimBuild.Problem.noTitle, .noPerson(""), .noPerson("Jo"), .badTimes(""), .badTimes("x"), .badDay("x"), .already,
                        .cannot(.refused(.health)), .cannot(.full), .cannot(.noOne)] {
            #expect(!problem.reason.isEmpty)
        }
        let prompt = try #require(AskToBuild.aim.prompt("something outdoors"))
        #expect(prompt.contains(AimBuild.tool) && prompt.contains("something outdoors") && AskToBuild.aim.connector == .profiles)
    }

    /// The Board has the line and not the feature: it names no person, no workout and no plan.
    @Test func theWidgetSiriAndNotificationsNeverNameThem() throws {
        for file in try RepositoryRulesTests.swiftFiles(in: ["Widget", "Shared/Briefing", "Shared/Intents", "ShareExtension", "Sources/InglenookCore/Briefing"]) {
            for word in ["AimBook", "FamilyAim", "vault.aims"] { #expect(!file.source.contains(word), "\(file.path) mentions \(word)") }
        }
    }
}
