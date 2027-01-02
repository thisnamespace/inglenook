import Foundation
import Testing
@testable import InglenookCore

/// The guides for everyday things, with invented people and made-up answers.
@Suite("Everyday guides")
struct EverydayGuideTests {
    private static var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        calendar.locale = Locale(identifier: "en_GB")
        return calendar
    }
    /// A Monday, at 9 in the morning.
    private let now = Self.calendar.date(from: DateComponents(year: 2027, month: 1, day: 4, hour: 9))!
    private let robin = FamilyProfile(name: "Robin", stage: .adult)
    private let percy = FamilyProfile(name: "Percy", stage: .child, birthMonth: 3, birthYear: 2019)
    private let dot = FamilyProfile(name: "Dot", stage: .child, birthMonth: 5, birthYear: 2014)

    private func world(_ people: [FamilyProfile] = [], titles: [String] = [], locked: Bool = false, _ change: (inout Vault) -> Void = { _ in }) -> GuideWorld {
        var vault = Vault()
        vault.profiles.people = people
        change(&vault)
        return GuideWorld(vault: vault, months: locked ? nil : vault.moneyMonths, titles: titles, now: now, calendar: Self.calendar)
    }

    /// Taps through a guide, and fails on a choice that isn't on the screen.
    private func answer(_ guide: EverydayGuide, in world: GuideWorld, _ picks: [(GuideQuestion.ID, [String])]) throws -> GuideAnswers {
        var answers = guide.start(in: world)
        for (id, ids) in picks {
            for one in ids {
                let question = try #require(guide.questions(answers, in: world).first { $0.id == id }, "\(id)")
                let choice = try #require(question.choices.first { $0.id == one }, "\(one)")
                answers.tap(choice, in: question)
            }
        }
        return answers
    }

    @Test("Every starter dinner is a whole recipe, with amounts to shop from")
    func dinnersAreWhole() throws {
        for dinner in StarterDinner.allCases {
            let recipe = try dinner.recipe(now: now).cleaned()
            #expect(recipe.ingredients.count >= 4 && recipe.steps.count >= 2, "\(dinner)")
            #expect(recipe.ingredients.allSatisfy { $0.amount != nil }, "\(dinner): \(recipe.ingredients.filter { $0.amount == nil }.map(\.name))")
        }
    }

    @Test("Dinners go on the nights picked, favourites first, and never over one already planned")
    func dinnersFillTheWeek() throws {
        let taken = Dish(title: "Gran's pie", eaters: [robin.id])
        let world = world([robin, percy]) { $0.meals.plan.add(taken, on: "2027-01-06", at: .dinner) }
        let answers = try answer(.meals, in: world, [(.days, ["2", "3", "4"]), (.minutes, ["30"]), (.liked, ["lentilSoup", "fajitas", "cottagePie"])])
        let items = EverydayGuide.meals.items(answers, in: world)
        let dinners = items.filter { $0.group == "Dinners" }
        // Lentil soup takes 35 minutes, so a 30-minute weeknight isn't for it.
        #expect(dinners.map(\.title).first == "Chicken fajitas" && dinners.count == 2)
        #expect(!dinners.contains { $0.title == "Lentil soup and bread" || $0.title == "Cottage pie" })
        #expect(dinners.allSatisfy { $0.value.hasSuffix("for 2 people") })

        var vault = world.vault
        var chosen = items
        chosen[1].isOn = false
        _ = vault.use(chosen, now: now, calendar: Self.calendar)
        #expect(vault.meals.plan.meal(on: "2027-01-04", at: .dinner)?.dishes.first?.title == "Chicken fajitas")
        #expect(vault.meals.plan.meal(on: "2027-01-05", at: .dinner) == nil)
        #expect(vault.meals.plan.meal(on: "2027-01-06", at: .dinner)?.dishes == [taken])
        #expect(vault.meals.favourites.count == 3 && vault.meals.recipes.count == 3)
    }

    @Test("A dinner with an allergy, a diet or a dislike of anyone eating is never offered")
    func dinnersSuitEveryone() throws {
        var careful = percy
        careful.allergies = [ProfileTag(text: "Milk")]
        careful.food = [ProfileTag(text: "Vegetarian")]
        let suits = DinnerGuide.suits([robin, careful], now: now)
        #expect(!suits.isEmpty && suits.allSatisfy { $0.kind == .veg })
        #expect(!suits.contains(.tomatoPasta) && !suits.contains(.jackets) && !suits.contains(.omelette))
        #expect(DinnerGuide.suits([robin], now: now).count == StarterDinner.allCases.count)
    }

    @Test("A check-in that mustn't be missed keeps asking, with Extra support to say yes to first")
    func checkIns() throws {
        let world = world([robin, percy])
        let answers = try answer(.checkIns, in: world, [(.want, ["medicine", "bag"]), (.who, [percy.id.uuidString]), (.matters, ["must"])])
        let items = EverydayGuide.checkIns.items(answers, in: world)
        let checkIns = items.compactMap { item -> CheckIn? in if case .checkIn(let one) = item.act { one } else { nil } }
        #expect(checkIns.count == 2 && checkIns.allSatisfy { $0.keepAsking && $0.person == "Percy" && $0.steps == [.banner, .voice, .voiceTwice] })
        #expect(checkIns.map(\.isMedication) == [true, false] && checkIns[1].weekdays == [1, 2, 3, 4, 5])
        #expect(items.last?.act == .support([.keepAsking, .ladder]))
        #expect(EverydayGuide.checkIns.note(items, in: world) == "Inglenook only asks and keeps the answer. It never says what to take.")
        // Moved to late in the evening, it still ends by midnight.
        #expect(checkIns[0].moved(to: 23 * 60).lastAsk == 24 * 60 - 1)

        let gentle = try answer(.checkIns, in: world, [(.want, ["water"]), (.matters, ["gentle"])])
        let once = EverydayGuide.checkIns.items(gentle, in: world)
        #expect(once.count == 1)
    }

    @Test("The house: what is there, its usual gaps, and bins that take turns")
    func house() throws {
        let world = world([robin, percy]) { vault in
            _ = try? vault.house.keep(name: "Test the smoke alarms", every: HouseEvery(1, .months), by: nil, lastDone: nil, now: self.now, calendar: Self.calendar)
        }
        var answers = try answer(.house, in: world, [(.home, ["flat"]), (.rents, ["rent"])])
        let have = try #require(EverydayGuide.house.questions(answers, in: world).first { $0.id == .have })
        #expect(!have.choices.contains { ["smoke", "gutters", "chimney"].contains($0.id) })
        answers = try answer(.house, in: world, [(.home, ["flat"]), (.rents, ["rent"]), (.have, ["boiler", "filter"]), (.binDay, ["5"]), (.bins, ["recycling"])])
        let items = EverydayGuide.house.items(answers, in: world)
        #expect(items.map(\.id) == ["boiler", "filter", "shoes", "carSeat", "bins"])
        #expect(items[0].value == "Every year" && items[0].why.hasPrefix("Your landlord"))
        #expect(items[4].value == "Every Wednesday evening, recycling first, then rubbish")
        #expect(EverydayGuide.needsReminders(items) && !EverydayGuide.needsReminders(Array(items.prefix(4))))

        var vault = world.vault
        let done = vault.use(items, now: now, calendar: Self.calendar)
        #expect(done == ["boiler", "filter", "shoes", "carSeat"])
        #expect(vault.house.replacing.first { $0.name == "Boiler service" }?.due(calendar: Self.calendar) == "2027-02-03")
    }

    @Test("Bills: a monthly one has a day to start from, and a yearly one waits to be told")
    func bills() throws {
        let world = world(titles: ["Water"])
        let answers = try answer(.bills, in: world, [(.bills, ["rent", "mot"]), (.billDays, ["1"]), (.takeHome, ["3000"])])
        #expect(!EverydayGuide.bills.questions(answers, in: world)[0].choices.contains { $0.id == "water" })
        let items = EverydayGuide.bills.items(answers, in: world)
        #expect(items[0].day == Self.calendar.date(from: DateComponents(year: 2027, month: 2, day: 1)) && !items[0].isMissingDay)
        #expect(items[1].title == "MOT" && items[1].isMissingDay)
        #expect(items[2].value == "£360" && items.count == 7)
        #expect(items.allSatisfy { if case .budget(let one, _) = $0.act { one.isSpending } else { true } })
    }

    @Test("Take-home pay is never kept, and with money locked no budget is asked about")
    func moneyStaysOut() throws {
        let answers = try answer(.bills, in: world(), [(.bills, ["rent"]), (.takeHome, ["3000"])])
        let data = try JSONEncoder().encode(answers)
        #expect(!String(decoding: data, as: UTF8.self).contains("3000"))
        let back = try JSONDecoder().decode(GuideAnswers.self, from: data)
        #expect(back.has("rent", for: .bills) && !back.isAnswered(.takeHome))

        let locked = world(locked: true)
        #expect(!EverydayGuide.bills.questions(answers, in: locked).contains { [.takeHome, .aim].contains($0.id) })
        #expect(!EverydayGuide.bills.items(answers, in: locked).contains { $0.id.hasPrefix("budget") })
    }

    @Test("Chores suit each child's age, a few at a time, and one they have isn't added again")
    func chores() throws {
        let world = world([robin, percy, dot], titles: [GuideWorld.key("Lay the table", for: "Percy")])
        let answers = try answer(.children, in: world, [(.want, ["own", "meals", "clothes", "house", "ready"]), (.stars, ["yes"])])
        let items = EverydayGuide.children.items(answers, in: world)
        let percys = items.filter { $0.group == "Percy" }.map(\.title), dots = items.filter { $0.group == "Dot" }.map(\.title)
        #expect(percys.contains("Make your bed") && !percys.contains("Lay the table") && !percys.contains("Empty the dishwasher"))
        #expect(dots.contains("Cook dinner with a grown-up"))
        #expect(items.filter { $0.group == "Dot" && $0.isOn }.count == 4)
        var vault = world.vault
        _ = vault.use(items, now: now, calendar: Self.calendar)
        #expect(vault.stars.on && vault.stars.people == ["Percy", "Dot"] && vault.stars.rewards.isEmpty)

        #expect(EverydayGuide.children.questions(GuideAnswers(), in: self.world([robin])).isEmpty)
        #expect(EverydayGuide.children.note([], in: self.world([robin]))?.hasPrefix("Add your children") == true)
    }

    @Test("Days out keep what was picked, and leave what was passed by")
    func daysOut() throws {
        let world = world { $0.profiles.travel = .twoHours }
        #expect(EverydayGuide.daysOut.start(in: world).has("twoHours", for: .howFar))
        let answers = try answer(.daysOut, in: world, [(.spend, ["20"]), (.homeBy, ["1020"])])
        var vault = world.vault
        _ = vault.use(EverydayGuide.daysOut.items(answers, in: world), now: now, calendar: Self.calendar)
        #expect(vault.outings.wishes == DayOutWishes(keepUnderPence: 2_000, teaAt: 17 * 60))
        #expect(vault.profiles.travel == .twoHours && vault.profiles.budget == .low)
    }

    @Test("Mornings: with nothing to show outside, nothing else about notifications is asked")
    func mornings() throws {
        let fresh = world()
        #expect(EverydayGuide.mornings.questions(GuideAnswers(), in: fresh).map(\.id) == [.shows, .quiet])
        let answers = try answer(.mornings, in: fresh, [(.shows, ["unsure"]), (.up, ["390"]), (.nudges, ["bills"]), (.tomorrow, ["yes"]), (.quiet, ["1260"])])
        let items = EverydayGuide.mornings.items(answers, in: fresh)
        #expect(items.map(\.act) == [.morning(.summary), .nudge(.bills), .tomorrow, .quiet])
        #expect(items.map(\.time) == [390, nil, EveningSettings.usualTomorrow, 1260])
        #expect(!EverydayGuide.mornings.questions(answers, in: fresh).flatMap(\.choices).contains { $0.id == "leaveBy" })
    }

    @Test("Skipping every question never fills in something that can't be used", arguments: EverydayGuide.allCases)
    func skipped(_ guide: EverydayGuide) {
        let world = world([robin, percy])
        let items = guide.items(guide.start(in: world), in: world)
        #expect(Set(items.map(\.id)).count == items.count)
        #expect(SetupGuide(name: guide.rawValue, person: nil) == .everyday(guide))
        for question in guide.questions(GuideAnswers(), in: world) { #expect(!question.choices.isEmpty) }
    }
}
