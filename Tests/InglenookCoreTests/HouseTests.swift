import Foundation
@testable import InglenookCore
import Testing

/// Running the house: what runs out, what needs replacing, the washing and taking turns. Everyone here is invented.
@Suite("The house") struct HouseTests {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Europe/London")!
        calendar.firstWeekday = 2
        return calendar
    }()
    var calendar: Calendar { Self.calendar }

    func at(_ day: String, _ hour: Int = 10) -> Date {
        calendar.date(bySettingHour: hour, minute: 0, second: 0, of: MealDay.date(day, calendar: calendar)!)!
    }
    /// Monday 4 January 2027.
    var monday: Date { at("2027-01-04") }

    // MARK: Running low

    func nappies(every days: Int = 10, from day: String = "2027-01-04") throws -> (book: HouseBook, id: RunningLow.ID) {
        var book = HouseBook.empty
        let item = try book.tell(about: "nappies", everyDays: days, now: at(day), calendar: calendar)
        return (book, item.id)
    }

    @Test func aFreshInstallKeepsNothingAndSaysNothing() {
        let vault = Vault.fresh
        #expect(vault.house == .empty && !vault.house.laundry.isSetUp && vault.house.listings(calendar: calendar).isEmpty)
        let now = vault.house.now(list: GroceryList(), visitors: .empty, weather: [], learning: .standard, now: monday, calendar: calendar)
        #expect(now.isEmpty)
    }

    @Test func somethingIsSaidOnItsDayAndNotOnceItIsOnTheList() throws {
        let (book, id) = try nappies()
        #expect(book.runningItem(id)?.name == "Nappies" && book.runningItem(id)?.next == "2027-01-14")
        #expect(book.lowNow(list: GroceryList(), now: at("2027-01-13"), calendar: calendar).isEmpty)
        #expect(book.lowNow(list: GroceryList(), now: at("2027-01-14"), calendar: calendar).map(\.id) == [id])
        var list = GroceryList()
        list.add("Nappy", reason: .added(by: nil))
        #expect(book.lowNow(list: list, now: at("2027-01-14"), calendar: calendar).isEmpty)
    }

    @Test func severalAreOneLine() throws {
        var book = try nappies().book
        for name in ["Wipes", "Washing powder", "Loo roll"] { try book.tell(about: name, everyDays: 10, now: monday, calendar: calendar) }
        let low = book.lowNow(list: GroceryList(), now: at("2027-01-20"), calendar: calendar)
        #expect(low.count == 4)
        #expect(HouseSays.low(low) == "Loo roll, Nappies and 2 more may be running low.")
        #expect(HouseSays.low(Array(low.prefix(2))) == "Loo roll and Nappies may be running low.")
        #expect(HouseSays.low([]) == nil)
    }

    @Test func justBoughtMovesTheNextDate() throws {
        var (book, id) = try nappies()
        book.bought(id, now: at("2027-01-12"), calendar: calendar)
        book.bought(id, now: at("2027-01-12", 18), calendar: calendar)
        #expect(book.runningItem(id)?.next == "2027-01-22" && book.runningItem(id)?.bought == ["2027-01-12"])
        book.notNow([id], now: at("2027-01-22"), calendar: calendar)
        #expect(book.lowNow(list: GroceryList(), now: at("2027-01-24"), calendar: calendar).isEmpty)
        #expect(book.lowNow(list: GroceryList(), now: at("2027-01-25"), calendar: calendar).count == 1)
    }

    @Test func tickingItOffTheListCountsAndPuttingItBackDoesNot() throws {
        var vault = Vault()
        let id = try vault.house.tell(about: "nappies", everyDays: 10, now: monday, calendar: calendar).id
        vault.meals.list.add("Nappies", reason: .added(by: nil))
        let line = try #require(vault.meals.list.items.first?.id)
        var ticked = vault.meals
        ticked.list.tick(line)
        vault.takeMeals(ticked, now: at("2027-01-08"), calendar: calendar)
        #expect(vault.meals.list.items.first?.ticked == true)
        #expect(vault.house.runningItem(id)?.bought == ["2027-01-08"] && vault.house.runningItem(id)?.next == "2027-01-18")
        var back = vault.meals
        back.list.tick(line, false)
        vault.takeMeals(back, now: at("2027-01-08"), calendar: calendar)
        #expect(vault.house.runningItem(id)?.bought.isEmpty == true && vault.house.runningItem(id)?.next == "2027-01-08")
    }

    @Test func aBetterGapIsOnlyEverOffered() throws {
        var (book, id) = try nappies()
        for day in ["2027-01-04", "2027-01-11"] { book.bought(id, now: at(day), calendar: calendar) }
        // One gap is chance.
        #expect(book.gapOffers(learning: .standard, calendar: calendar).isEmpty)
        book.bought(id, now: at("2027-01-18"), calendar: calendar)
        let offer = try #require(book.gapOffers(learning: .standard, calendar: calendar).first)
        #expect(offer.from == 10 && offer.to == 7 && offer.buys == 3)
        #expect(book.runningItem(id)?.everyDays == 10)
        var kept = book
        kept.accept(offer, now: at("2027-01-18"), calendar: calendar)
        #expect(kept.runningItem(id)?.everyDays == 7 && kept.runningItem(id)?.next == "2027-01-25")
        #expect(kept.gapOffers(learning: .standard, calendar: calendar).isEmpty)
        book.decline(offer)
        #expect(book.gapOffers(learning: .standard, calendar: calendar).isEmpty && book.runningItem(id)?.everyDays == 10)
    }

    @Test func gapsEitherSideOrTooCloseAreNoOffer() throws {
        func offers(_ days: [String]) throws -> Int {
            var (book, id) = try nappies()
            for day in days { book.bought(id, now: at(day), calendar: calendar) }
            return book.gapOffers(learning: .standard, calendar: calendar).count
        }
        #expect(try offers(["2027-01-04", "2027-01-08", "2027-01-24"]) == 0)
        #expect(try offers(["2027-01-04", "2027-01-15", "2027-01-26"]) == 0)
        #expect(try offers(["2027-01-04", "2027-01-19", "2027-02-03"]) == 1)
    }

    @Test func withLearningOffNothingIsCountedOrOffered() throws {
        #expect(LearningSettings.standard.mode(for: .house) == .askMe && LearningSource.house.modes == [.off, .askMe])
        var vault = Vault()
        vault.policy.learning.set(.off, for: .house)
        let id = try vault.house.tell(about: "nappies", everyDays: 10, now: monday, calendar: calendar).id
        vault.meals.list.add("Nappies", reason: .added(by: nil))
        let line = try #require(vault.meals.list.items.first?.id)
        for (index, day) in ["2027-01-04", "2027-01-11", "2027-01-18"].enumerated() {
            var book = vault.meals
            if index > 0 {
                book.list.tick(line, false)
                vault.takeMeals(book, now: at(day, 8), calendar: calendar)
            }
            book.list.tick(line)
            vault.takeMeals(book, now: at(day), calendar: calendar)
        }
        #expect(vault.house.runningItem(id)?.bought == ["2027-01-18"])
        #expect(vault.house.gapOffers(learning: vault.policy.learning, calendar: calendar).isEmpty)
    }

    // MARK: Needs replacing

    @Test func itCountsFromTheDayItWasLastDone() throws {
        var book = HouseBook.empty
        let filter = try book.keep(name: "Water filter", every: HouseEvery(2, .months), by: nil, lastDone: "2026-11-06", now: monday, calendar: calendar)
        #expect(filter.due(calendar: calendar) == "2027-01-06")
        #expect(HouseSays.when(filter, now: monday, calendar: calendar) == "due Wednesday")
        #expect(book.dueNow(now: at("2027-01-02"), calendar: calendar).isEmpty)
        #expect(book.dueNow(now: at("2027-01-03"), calendar: calendar).count == 1)
        // A day that has passed isn't counted against anyone.
        #expect(HouseSays.due(book.replacing, now: at("2027-01-20"), calendar: calendar) == "Water filter: due now")
        book.inAWeek(filter.id, now: at("2027-01-06"), calendar: calendar)
        #expect(book.dueNow(now: at("2027-01-12"), calendar: calendar).isEmpty && book.dueNow(now: at("2027-01-13"), calendar: calendar).count == 1)
        book.done(filter.id, now: at("2027-01-13"), calendar: calendar)
        #expect(book.replaceItem(filter.id)?.due(calendar: calendar) == "2027-03-13")
        #expect(book.dueNow(now: at("2027-01-13"), calendar: calendar).isEmpty)
    }

    @Test func aSingleDateIsOverOnceItIsDone() throws {
        var book = HouseBook.empty
        let seat = try book.keep(name: "Car seat", every: nil, by: "2027-02-01", lastDone: nil, note: " Harbour\nCars ", now: monday, calendar: calendar)
        #expect(seat.due(calendar: calendar) == "2027-02-01" && seat.note == "Harbour Cars")
        book.done(seat.id, now: at("2027-01-30"), calendar: calendar)
        let done = try #require(book.replaceItem(seat.id))
        #expect(done.due(calendar: calendar) == nil && HouseSays.when(done, now: monday, calendar: calendar) == "done")
        #expect(book.dueNow(now: at("2028-01-01"), calendar: calendar).isEmpty)
    }

    @Test func whatCannotBeKeptSaysWhy() throws {
        var book = HouseBook.empty
        try book.keep(name: "Water filter", every: HouseEvery(2, .months), by: nil, lastDone: nil, now: monday, calendar: calendar)
        #expect(throws: HouseProblem.already("Water filter")) {
            try book.keep(name: "water filter", every: HouseEvery(1, .months), by: nil, lastDone: nil, now: monday, calendar: calendar)
        }
        #expect(throws: HouseProblem.noName) { try book.keep(name: " ", every: HouseEvery(1, .months), by: nil, lastDone: nil, now: monday, calendar: calendar) }
        #expect(throws: HouseProblem.noDate) { try book.keep(name: "Boiler", every: nil, by: nil, lastDone: nil, now: monday, calendar: calendar) }
        #expect(throws: HouseProblem.noName) { try book.tell(about: "!", everyDays: 10, now: monday, calendar: calendar) }
        // Saved again under its own name.
        let id = book.replacing[0].id
        try book.keep(id, name: "Water filter", every: HouseEvery(1, .months), by: nil, lastDone: "2027-01-01", now: monday, calendar: calendar)
        #expect(book.replacing.count == 1 && book.replacing[0].every?.words == "every month")
        for idea in ReplaceIdea.allCases { #expect(!idea.name.isEmpty && idea.every.count > 0) }
    }

    // MARK: The washing

    /// Wash days Monday, Wednesday and Saturday, drying in the spare room and the bathroom, with Gran to stay.
    func washing(from: String = "2027-01-08", until: String? = "2027-01-10", places: [DryingPlace]? = nil) throws -> (book: HouseBook, visitors: VisitorBook) {
        var book = HouseBook.empty
        book.setLaundry(LaundryPlan(weekdays: [2, 4, 7], places: places ?? [DryingPlace(name: "Spare room", loads: 2, guestsUse: true)]))
        var visitors = VisitorBook.empty
        let gran = try visitors.add(named: "Gran", kind: .grandparent)
        try visitors.coming(gran.id, on: from, until: until, now: monday, calendar: calendar)
        return (book, visitors)
    }

    func tip(_ book: HouseBook, _ visitors: VisitorBook, _ now: Date, weather: [WeatherDay] = []) -> LaundryTip? {
        LaundryAdvice.tip(book, visitors: visitors, weather: weather, now: now, calendar: calendar)
    }

    @Test func aGuestIsSaidWithTheLastWashBeforeThem() throws {
        var (book, visitors) = try washing()
        let said = try #require(tip(book, visitors, monday))
        #expect(said.text == "Gran arrives Friday and needs the spare room. Last wash there is Wednesday.")
        #expect(!said.key.contains("Gran"))
        // More than five days off, it can wait. OK puts it away for good.
        #expect(tip(book, visitors, at("2027-01-02")) == nil)
        book.putAway(said)
        #expect(tip(book, visitors, at("2027-01-05")) == nil)
    }

    @Test func thereIsAnswerWhenItIsTooLateToDryThere() throws {
        let (book, visitors) = try washing(places: [DryingPlace(name: "Spare room", guestsUse: true), DryingPlace(name: "Bathroom")])
        #expect(tip(book, visitors, at("2027-01-07"))?.text == "Gran arrives tomorrow and needs the spare room. Clear the washing first. Until Sunday, dry in the bathroom.")
        // While she is here, only when there is a wash.
        #expect(tip(book, visitors, at("2027-01-08"))?.text == "Gran is here until Sunday. Dry in the bathroom for now, 1 load at a time.")
        #expect(tip(book, visitors, at("2027-01-11")) == nil)
        let alone = try washing()
        #expect(tip(alone.book, alone.visitors, at("2027-01-09"))?.text == "Gran is here until tomorrow. The next wash to dry in the spare room is Monday.")
    }

    @Test func aVisitForTheDayNeedsNoRoom() throws {
        let day = try washing(until: nil)
        #expect(tip(day.book, day.visitors, monday) == nil)
        // Nor does someone staying where nothing dries, nor a plan that isn't set up.
        let elsewhere = try washing(places: [DryingPlace(name: "Bathroom")])
        #expect(tip(elsewhere.book, elsewhere.visitors, monday) == nil)
        #expect(tip(.empty, elsewhere.visitors, monday) == nil)
    }

    @Test func onlyTheirOwnRoomIsNeededWhenItIsNoted() {
        let plan = LaundryPlan(weekdays: [2], places: [DryingPlace(name: "Spare room airer", guestsUse: true), DryingPlace(name: "Study", guestsUse: true)])
        #expect(plan.places(neededBy: "Study").map(\.name) == ["Study"])
        #expect(plan.places(neededBy: "").count == 2 && plan.places(neededBy: "Loft").count == 2)
    }

    func weather(_ day: String, _ words: String, rain: Double, high: Double = 12) -> WeatherDay {
        WeatherDay(date: at(day, 0), symbol: "cloud", words: words, high: high, low: 3, rainChance: rain)
    }

    @Test func aDryDayIsSaidTheDayBeforeAndNotEveryDay() throws {
        var book = HouseBook.empty
        book.setLaundry(LaundryPlan(weekdays: [2, 4, 7], places: [DryingPlace(name: "Garden", isOutside: true)]))
        let wetThenDry = [weather("2027-01-04", "Rain", rain: 0.8), weather("2027-01-05", "Breezy", rain: 0.1)]
        #expect(tip(book, .empty, monday, weather: wetThenDry)?.text == "Dry and breezy tomorrow, good for bedding.")
        // In a dry week it is said only before a wash day.
        let dry = (4...8).map { weather("2027-01-0\($0)", "Mostly clear", rain: 0.05) }
        #expect(tip(book, .empty, monday, weather: dry) == nil)
        #expect(tip(book, .empty, at("2027-01-05"), weather: dry)?.text == "Dry tomorrow, good for bedding.")
        // Cold, foggy or likely to rain is no drying day, and with nowhere outside or no forecast there is nothing to say.
        for bad in [weather("2027-01-05", "Clear", rain: 0, high: 3), weather("2027-01-05", "Foggy", rain: 0), weather("2027-01-05", "Cloudy", rain: 0.4)] {
            #expect(tip(book, .empty, monday, weather: [bad]) == nil)
        }
        #expect(tip(book, .empty, monday) == nil)
        book.setLaundry(LaundryPlan(weekdays: [2], places: [DryingPlace(name: "Bathroom")]))
        #expect(tip(book, .empty, monday, weather: wetThenDry) == nil)
    }

    @Test func whenToDoTheWashing() throws {
        func answer(_ plan: LaundryPlan, _ visitors: VisitorBook = .empty, weather: [WeatherDay] = [], now: Date? = nil) -> String {
            LaundryAdvice.answer(plan, visitors: visitors, weather: weather, now: now ?? at("2027-01-05"), calendar: calendar)
        }
        #expect(answer(.none) == LaundryAdvice.notSetUp)
        let (book, visitors) = try washing()
        #expect(answer(book.laundry) == "Tomorrow, your next wash day. There's room to dry 2 loads.")
        #expect(answer(book.laundry, visitors) == "Tomorrow, your next wash day. Gran arrives Friday and needs the spare room. Last wash there is tomorrow.")
        // Today, while there is a morning left.
        #expect(answer(book.laundry, now: monday).hasPrefix("Today, your next wash day."))
        #expect(answer(book.laundry, now: at("2027-01-04", 15)).hasPrefix("Wednesday, your next wash day."))
        let outside = LaundryPlan(weekdays: [2], places: [DryingPlace(name: "Garden", isOutside: true)])
        #expect(answer(outside, weather: [weather("2027-01-07", "Windy", rain: 0)]) == "Thursday looks dry and breezy, so it can go outside.")
    }

    @Test func aPlaceIsNamedAsPeopleSayIt() {
        #expect(LaundryPlan.named(DryingPlace(name: "Spare room")) == "the spare room")
        #expect(LaundryPlan.named(DryingPlace(name: "Ella's room")) == "Ella's room")
        #expect(LaundryPlan.named(DryingPlace(name: "The landing")) == "the landing")
        #expect(DryingPlace.named("Spare room").guestsUse && DryingPlace.named("Washing line").isOutside && !DryingPlace.named("Bathroom").guestsUse)
        #expect(LaundryPlan(weekdays: [1, 2, 9]).weekdays == [1, 2])
        #expect(LaundryPlan(weekdays: [1, 2]).daysLine == "Monday and Sunday")
    }

    // MARK: Little jobs and bins

    @Test func aLittleJobIsReadyForItsNextMoment() {
        #expect(LittleJob.teeth.first(now: at("2027-01-04", 7), calendar: calendar) == at("2027-01-04", 8))
        #expect(LittleJob.teeth.first(now: at("2027-01-04", 9), calendar: calendar) == at("2027-01-05", 8))
        for job in LittleJob.allCases {
            let checkIn = job.checkIn(now: monday)
            #expect(checkIn.start == job.minutes && checkIn.lastAsk == job.minutes + 60 && !checkIn.keepAsking)
        }
    }

    @Test func theBinsAreForTheEveningBefore() {
        // Collected on Tuesday, asked on Monday at 10: this evening.
        let same = BinDays(collected: 3).chores(now: monday, calendar: calendar)
        #expect(same == [ReminderDraft(title: "Put the bins out", due: at("2027-01-04", 19), dueHasTime: true, repeats: .weekly)])
        // That evening has gone: next week's. A Sunday collection is Saturday's job.
        #expect(BinDays(collected: 3).nextEvening(now: at("2027-01-04", 20), calendar: calendar) == at("2027-01-11", 19))
        #expect(BinDays(collected: 1).nextEvening(now: monday, calendar: calendar) == at("2027-01-09", 19))
        #expect(BinDays(collected: 2).nextEvening(now: monday, calendar: calendar) == at("2027-01-10", 19))
        // Two that take weeks in turn are two chores, a week apart.
        let two = BinDays(collected: 3, bins: ["Recycling", "Garden waste"]).chores(now: monday, calendar: calendar)
        #expect(two.map(\.title) == ["Put out the recycling", "Put out the garden waste"])
        #expect(two.map(\.due) == [at("2027-01-04", 19), at("2027-01-11", 19)])
        let everyOther = two.allSatisfy { $0.repeats == .fortnightly && $0.problems.isEmpty }
        #expect(everyOther)
    }

    // MARK: Taking turns

    @Test func turnsGoRoundByTheWeek() {
        let turns = ChoreTurns(people: ["Sam", "Robin", "Ella"], now: monday, calendar: calendar)
        #expect(turns.who(on: at("2027-01-10"), calendar: calendar) == "Sam")
        #expect(turns.who(on: at("2027-01-11"), calendar: calendar) == "Robin")
        #expect(turns.who(on: at("2027-01-25"), calendar: calendar) == "Sam")
        // Before it started, and over the clocks changing.
        #expect(turns.who(on: at("2027-01-03"), calendar: calendar) == "Ella")
        #expect(turns.who(on: at("2027-03-29"), calendar: calendar) == "Sam")
        #expect(turns.words(now: monday, calendar: calendar) == "Sam this week, then Robin, then Ella")
        let robins = turns.starting(with: "Robin", now: monday, calendar: calendar)
        #expect(robins.who(on: monday, calendar: calendar) == "Robin" && robins.who(on: at("2027-01-11"), calendar: calendar) == "Ella")
        let two = robins.with(["Sam", "Robin"], now: monday, calendar: calendar)
        #expect(two.words(now: monday, calendar: calendar) == "Robin this week, Sam next")
        #expect(!turns.with(["Sam"], now: monday, calendar: calendar).isShared)
    }

    @Test func aSharedChoreIsUnderWhoseWeekItIsAndNothingElseChanges() {
        var book = HouseBook.empty
        func chore(_ id: String, due: String, repeats: ReminderRepeat = .weekly, done: Date? = nil) -> FamilyReminder {
            FamilyReminder(id: id, title: "Job", due: at(due, 19), listID: "home", person: "Ella", repeats: repeats, isDone: done != nil, completed: done, externalID: "x-\(id)")
        }
        let all = [chore("bins", due: "2027-01-04"), chore("next", due: "2027-01-12"), chore("late", due: "2026-12-30"), chore("other", due: "2027-01-04")]
        #expect(book.sharedOut(all, now: monday, calendar: calendar) == all)
        let turns = ChoreTurns(people: ["Sam", "Robin"], now: monday, calendar: calendar)
        for key in ["x-bins", "x-next", "x-late"] { book.setTurns(turns, for: key) }
        // One left from last week, which was Robin's, is under this week's name.
        #expect(book.sharedOut(all, now: monday, calendar: calendar).map(\.person) == ["Sam", "Robin", "Sam", "Ella"])
        let once = chore("bins", due: "2027-01-04", repeats: .never)
        #expect(book.sharedOut([once], now: monday, calendar: calendar) == [once])
        book.setTurns(ChoreTurns(people: ["Sam"], now: monday, calendar: calendar), for: "x-bins")
        #expect(book.turns["x-bins"] == nil)
    }

    @Test func turnsGoAWeekAfterTheirChore() {
        var book = HouseBook.empty
        book.setTurns(ChoreTurns(people: ["Sam", "Robin"], now: monday, calendar: calendar), for: "bins")
        let unread = book.forgetGoneTurns(here: [], now: monday, calendar: calendar)
        #expect(!unread && book.turns.count == 1)
        book.forgetGoneTurns(here: ["fish"], now: monday, calendar: calendar)
        book.forgetGoneTurns(here: ["fish"], now: at("2027-01-10"), calendar: calendar)
        #expect(book.turns.count == 1)
        // Back in time, as after signing in again.
        var back = book
        back.forgetGoneTurns(here: ["bins"], now: at("2027-01-10"), calendar: calendar)
        back.forgetGoneTurns(here: ["fish"], now: at("2027-01-12"), calendar: calendar)
        #expect(back.turns.count == 1)
        book.forgetGoneTurns(here: ["fish"], now: at("2027-01-11"), calendar: calendar)
        #expect(book.turns.isEmpty)
    }

    // MARK: Keeping it

    @Test func itIsKeptDeletedAndOpensAnOlderVault() throws {
        var vault = Vault()
        try vault.house.tell(about: "Nappies", everyDays: 10, now: monday, calendar: calendar)
        try vault.house.keep(name: "Water filter", every: HouseEvery(2, .months), by: nil, lastDone: "2027-01-01", note: "Small", now: monday, calendar: calendar)
        vault.house.setLaundry(try washing().book.laundry)
        vault.house.setTurns(ChoreTurns(people: ["Sam", "Robin"], now: monday, calendar: calendar), for: "bins")
        let written = try JSONEncoder().encode(vault)
        #expect(try JSONDecoder().decode(Vault.self, from: written).house == vault.house)
        // Listed where it can be seen, and in a copy, but not kept in step with other devices.
        #expect(vault.house.listings(calendar: calendar) == [
            "Nappies: About every 10 days, next around 14 January", "Water filter, every 2 months. Last done 1 January. Small",
            "Wash days: Monday, Wednesday and Saturday", "Drying: Spare room, 2 loads, needed when a guest stays"
        ])
        #expect(vault.forAnotherDevice().house == vault.house)
        #expect(!OwnDeviceSection.allCases.map(\.rawValue).contains("house"))
        #expect(VaultLoss.sections["house"] != nil)

        var json = try #require(JSONSerialization.jsonObject(with: written) as? [String: Any])
        func opened() throws -> Vault { try JSONDecoder().decode(Vault.self, from: JSONSerialization.data(withJSONObject: json)) }
        json["house"] = nil
        #expect(try opened().house == .empty)
        json["house"] = "later"
        #expect(try opened().house == .empty)
        // One thing that can't be read doesn't take the rest with it.
        json["house"] = ["replacing": [["name": "No id"], ["id": UUID().uuidString, "name": "Kettle", "added": "2027-01-01"]]]
        #expect(try opened().house.replacing.map(\.name) == ["Kettle"])
    }

    @Test func noBrainIsShownAnyOfIt() {
        #expect(!ConnectorID.allCases.map(\.rawValue).contains("house"))
    }

    @Test func aReminderFormKeptBeforeTurnsStillOpens() throws {
        let form = KeptReminder(existingID: nil, person: nil, title: "Bins", hasDue: true, hasTime: false, due: monday, repeats: .weekly, listID: "home",
                                turns: ChoreTurns(people: ["Sam", "Robin"], now: monday, calendar: calendar))
        #expect(try JSONDecoder().decode(KeptReminder.self, from: JSONEncoder().encode(form)) == form)
        var json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(form)) as? [String: Any])
        json["turns"] = nil
        #expect(try JSONDecoder().decode(KeptReminder.self, from: JSONSerialization.data(withJSONObject: json)).turns == nil)
    }
}

/// What is said about the house, and what is left for a brain.
@Suite("Said about the house") struct HouseWordsTests {
    let calendar = HouseTests.calendar
    var monday: Date { MealDay.date("2027-01-04", calendar: calendar)! }

    func book() throws -> HouseBook {
        var book = HouseBook.empty
        try book.tell(about: "Nappies", everyDays: 10, now: monday, calendar: calendar)
        try book.keep(name: "Water filter", every: HouseEvery(2, .months), by: nil, lastDone: "2026-12-01", now: monday, calendar: calendar)
        try book.keep(name: "Toothbrush heads", every: HouseEvery(3, .months), by: nil, lastDone: nil, now: monday, calendar: calendar)
        try book.keep(name: "Check shoe sizes", every: HouseEvery(3, .months), by: nil, lastDone: nil, now: monday, calendar: calendar)
        return book
    }

    func read(_ text: String, list: GroceryList = GroceryList()) throws -> HouseWords? { HouseWords.read(text, book: try book(), list: list) }

    @Test func whatIsLow() throws {
        #expect(try read("We're low on nappies") == .low(["nappies"], isOut: false))
        #expect(try read("we\u{2019}re running low on nappies, wipes and washing powder.") == .low(["nappies", "wipes", "washing powder"], isOut: false))
        #expect(try read("Nearly out of the bin bags") == .low(["bin bags"], isOut: false))
        #expect(try read("We've run out of milk") == .low(["milk"], isOut: true))
        #expect(try read("We're out of milk") == .low(["milk"], isOut: true))
    }

    @Test(arguments: ["We're running low on time", "We're out of touch", "Are we low on nappies?", "We're low on ideas for Saturday", "I'm out of office tomorrow",
                      "What's on tomorrow?", "Add paint to the list", "Tell me about football every week", "We need to leave every week", "Tell me about nappies every day",
                      "I bought a car", "We changed the plan", "Remind me to ring Gran every week", ""])
    func whatIsNotAboutTheHouseIsLeftAlone(_ text: String) throws {
        #expect(try read(text) == nil)
    }

    /// Asked for by name, it goes on the list as said, however it is asked.
    @Test func askedForByName() throws {
        #expect(try read("Add milk to the shopping list") == .low(["milk"], isOut: false))
        #expect(try read("Can you add milk, some eggs and washing powder to the shopping list please?") == .low(["milk", "eggs", "washing powder"], isOut: false))
        #expect(try read("Put 2 pints of milk on our shopping list.") == .low(["2 pints of milk"], isOut: false))
        #expect(try read("Pop bread on the shopping") == .low(["bread"], isOut: false))
        #expect(try read("Add to the shopping list milk and bread") == .low(["milk", "bread"], isOut: false))
        // "The list" could be any, so it has to be something bought in a shop, or something the family says it buys.
        #expect(try read("Add milk to the list") == .low(["milk"], isOut: false))
        #expect(try read("Add nappies to the list") == .low(["nappies"], isOut: false))
    }

    @Test(arguments: ["Add it to the shopping list", "Add the ingredients for fish pie to the shopping list", "Should I add milk to the shopping list?",
                      "Did you add milk to the shopping list?", "Remind me to add milk to the shopping list", "Don't add milk to the shopping list",
                      "Add milk to the shopping list and tell Gran", "Add milk to the shopping list on Friday", "Add everything for tonight to the shopping list",
                      "What's on the shopping list?", "Add the orchid to Ella's list", "Take milk off the shopping list"])
    func whatIsNotJustShoppingIsLeftAlone(_ text: String) throws {
        #expect(try read(text) == nil)
    }

    @Test func howOften() throws {
        #expect(try read("Tell me about nappies every 10 days") == .tell("nappies", everyDays: 10))
        #expect(try read("Tell me about nappies every ten days") == .tell("nappies", everyDays: 10))
        #expect(try read("We buy dishwasher tablets every month") == .tell("dishwasher tablets", everyDays: 30))
        #expect(try read("We buy wipes every other week") == .tell("wipes", everyDays: 14))
        #expect(try read("Remind me about loo roll every fortnight") == .tell("loo roll", everyDays: 14))
    }

    @Test func whatWasBoughtIsOnlyWhatIsKnown() throws {
        #expect(try read("Just bought some nappies") == .bought(["nappies"]))
        #expect(try read("I've just bought nappies today") == .bought(["nappies"]))
        #expect(try read("We bought bread") == nil)
        var list = GroceryList()
        list.add("Bread", reason: .added(by: nil))
        #expect(try read("We bought bread", list: list) == .bought(["bread"]))
    }

    @Test func whatWasDoneAndWhenItIsDue() throws {
        let kept = try book()
        let filter = try #require(kept.replacing.first { $0.name == "Water filter" }?.id), shoes = try #require(kept.replacing.first { $0.name == "Check shoe sizes" }?.id)
        func read(_ text: String) -> HouseWords? { HouseWords.read(text, book: kept, list: GroceryList()) }
        #expect(read("We changed the water filter") == .done(filter))
        #expect(read("Just replaced the filter today") == .done(filter))
        #expect(read("I've checked the shoe sizes") == .done(shoes))
        #expect(read("When did we last change the water filter?") == .whenDue(filter))
        #expect(read("When is the water filter due?") == .whenDue(filter))
        #expect(read("When does the filter need changing?") == .whenDue(filter))
        #expect(read("When is the MOT due?") == nil)
        #expect(read("Did we change the water filter?") == nil)
    }

    @Test(arguments: ["When should I do the washing?", "when should we do the laundry", "What day should I do the washing", "When's a good day to do the washing?"])
    func theWashing(_ text: String) throws {
        #expect(try read(text) == .washing)
    }

    @Test func whatIsSaidBack() throws {
        let kept = try book()
        let nappies = try #require(kept.running.first), filter = try #require(kept.replacing.first { $0.name == "Water filter" })
        #expect(HouseSays.added(["nappies"], already: ["Milk"]) == "Added nappies to the shopping list. Milk is on it already.")
        #expect(HouseSays.added([], already: ["Nappies"]) == "Nappies are on it already.")
        #expect(HouseSays.telling(nappies, calendar: calendar) == "OK. I'll say on Home when nappies may be running low, about every 10 days. The first is around 14 January.")
        #expect(HouseSays.bought([nappies], names: ["nappies"], calendar: calendar) == "Noted. I'll say again around 14 January.")
        #expect(HouseSays.bought([], names: ["bread"], calendar: calendar) == "Ticked bread off the shopping list.")
        #expect(HouseSays.answer(filter, now: monday, calendar: calendar) == "Water filter: last done 1 December, due Monday 1 February.")
        #expect(HouseSays.done(filter, calendar: calendar) == "Noted: water filter, done today. Next around 1 February.")
    }
}
