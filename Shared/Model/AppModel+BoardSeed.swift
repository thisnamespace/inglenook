#if DEBUG
import Foundation
import InglenookCore

/// An invented family's day for looking at the Board: "-InglenookSeedBoard" beside
/// "-InglenookUITestMode". Only in the throwaway vault a UI test runs with, which is never written
/// to disk, and only in a debug build (rule 7). The events and reminders stand in for the
/// calendar and Reminders, which are not read while it is on.
enum BoardSeed {
    static let isOn = ProcessInfo.processInfo.arguments.contains("-InglenookUITestMode")
        && ProcessInfo.processInfo.arguments.contains("-InglenookSeedBoard")
    /// "-InglenookSeedOnlyMe" puts Sam's call to the plumber, which clashes with the dentist, in a
    /// calendar marked Only me, to see that the Board names no clash with it.
    static let onlyMeCall = isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedOnlyMe")

    /// "-InglenookSeedQuiet" beside it is a day with nothing on, one late to-do, no meals and no weather:
    /// the short screens a full day never shows (Michael's own home, 29 Dec 2026).
    static let isQuiet = isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedQuiet")

    /// "-InglenookBoardShow tomorrow" opens the Board scrolled to that part: today, tomorrow, meals or people. "week" opens the week.
    static var partToShow: String? {
        let arguments = ProcessInfo.processInfo.arguments
        guard isOn, let flag = arguments.firstIndex(of: "-InglenookBoardShow"), flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
    }

    private static let sam = FamilyProfile(name: "Sam")
    private static let ella = FamilyProfile(name: "Ella")
    private static let percy = FamilyProfile(name: "Percy", stage: .child)

    /// Calendars and Reminders on, three people, today's meals, Percy's stars and the week's name.
    static func vault(_ fresh: Vault, now: Date = HomeClock.now, withEverything: Bool = false) -> Vault {
        var vault = fresh
        vault.personTags = ["seed-sam": "Sam", "seed-ella": "Ella", "seed-percy": "Percy"]
        vault.policy.set(Grant(access: .read), for: .calendar)
        vault.policy.set(Grant(access: .read), for: .reminders)
        if onlyMeCall { vault.onlyMe.calendars.insert("seed-private") }
        vault.profiles.people = [sam, ella, percy]
        let everyone = [sam.id, ella.id, percy.id]
        let day = MealDay.stamp(now, calendar: .current)
        vault.meals.plan.set([Dish(title: "Porridge", eaters: [ella.id, percy.id])], on: day, at: .breakfast)
        vault.meals.plan.set([Dish(title: "Packed lunch", eaters: [percy.id])], on: day, at: .lunch)
        vault.meals.plan.set([Dish(title: "Cottage pie", eaters: everyone)], on: day, at: .dinner)
        vault.stars = StarBook(on: true, people: ["Percy"])
        vault.stars.setValue(3, for: "seed-fish")
        vault.stars.setValue(4, for: "seed-room")
        for (back, chore) in [(1, "seed-fish"), (1, "seed-room"), (2, "seed-fish"), (2, "seed-room"), (3, "seed-fish")] {
            if let then = Calendar.current.date(byAdding: .day, value: -back, to: now) {
                vault.stars.award(for: chore, person: "Percy", on: then, calendar: .current)
            }
        }
        let trip = StarReward(name: "Cinema trip", stars: 20)
        for reward in [StarReward(name: "Choose the film", stars: 5), StarReward(name: "Later bedtime", stars: 10, person: "Percy"), trip] {
            vault.stars.setReward(reward)
        }
        vault.stars.save("Percy", for: trip)
        vault.weekCycle.on = true
        if hasBills || withEverything { vault.due = billNotes }
        if MoneyMonthsSeed.isOn { MoneyMonthsSeed.add(to: &vault, now: now) }
        if hasExtras || withEverything { vault = extras(vault, now: now) }
        if ShoppingSeed.isOn { vault = ShoppingSeed.vault(vault, now: now) }
        if DayOutSeed.isOn { vault = DayOutSeed.vault(vault, now: now) }
        if isQuiet {
            vault.meals = .empty
            vault.stars = StarBook()
            vault.weekCycle.on = false
        }
        if ProcessInfo.processInfo.arguments.contains("-InglenookSeedHomeEdited") { vault.homeLayout = editedHome }
        if StickerSeed.isOn { vault = StickerSeed.vault(vault, now: now) }
        if HouseSeed.isOn { vault = HouseSeed.vault(vault, now: now) }
        if AimSeed.isOn { vault = AimSeed.vault(vault, now: now) }
        if CollectionJobSeed.isOn { vault = CollectionJobSeed.vault(vault, now: now) }
        if StepsSeed.isOn { vault = StepsSeed.vault(vault, now: now) }
        if FamilyKeySeed.isOn { vault = FamilyKeySeed.vault(vault, now: now) }
        // "-InglenookSeedSetup choose" or "finish": Your devices, with a setup to choose or to finish.
        if let flag = ProcessInfo.processInfo.arguments.firstIndex(of: "-InglenookSeedSetup") {
            MultiDevice.debugOverride = true
            vault.seedSharedSetup(choosing: ProcessInfo.processInfo.arguments.dropFirst(flag + 1).first != "finish", now: now)
        }
        if FirstsSeed.isOn { vault = FirstsSeed.vault(vault, now: now) }
        if BooksSeed.isOn { vault = BooksSeed.vault(vault, now: now) }
        if StorySeed.isOn { vault = StorySeed.vault(vault, now: now) }
        if JustMeSeed.isOn { vault = JustMeSeed.vault(vault) }
        if FamilyChatSeed.isOn { vault = FamilyChatSeed.vault(vault, now: now) }
        if WaysSeed.isOn { vault = WaysSeed.vault(vault) }
        if NextWeekSeed.isOn { vault = NextWeekSeed.vault(vault, now: now) }
        if DeletedEventsSeed.isOn { vault = DeletedEventsSeed.vault(vault, now: now) }
        if HomeDaySeed.isOn || HomeDaySeed.hasLearned { vault = HomeDaySeed.vault(vault, now: now) }
        // "-InglenookSeedNextThing": the house matters most, nothing is set up in it, and Inglenook has been here three days.
        // Nothing new is offered on a day that is hard already, as the board's is.
        if ProcessInfo.processInfo.arguments.contains("-InglenookSeedNextThing") {
            vault.extraSupport = .off
            vault.house = .empty
            vault.homeLayout.togglePick(.house)
            vault.nextThings.clear(now: now.addingTimeInterval(-3 * 86_400))
        }
        return vault
    }

    /// "-InglenookSeedHomeEdited" beside the seed: Home as someone chose it. Days out always there, though there are none,
    /// more of the shopping list, less of presents, and never steps or the to-dos.
    private static var editedHome: HomeLayout {
        var home = HomeLayout.standard
        home.choose(.always, for: .part(.daysOut))
        home.choose(.more, for: .part(.shopping))
        home.choose(.less, for: .aside(.gifts))
        for part in [HomePart.movement, .toDos] { home.choose(.never, for: .part(part)) }
        return home
    }

    /// "-InglenookSeedExtras" beside the seed: gift ideas, a collection and days out, all invented.
    static var hasExtras: Bool { ProcessInfo.processInfo.arguments.contains("-InglenookSeedExtras") }

    /// With a picture, which a UI test draws (`AppModel.drawnPicture`).
    private static func pictured(_ item: CollectionItem) -> CollectionItem {
        var item = item
        item.picture = ItemPicture(from: .yourPhoto, added: Date())
        return item
    }

    private static func extras(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        vault.pictureKey = SealedPicture.newKey()
        // "-InglenookSeedTable" beside the extras shows collections as a table, on an iPad or a Mac.
        if ProcessInfo.processInfo.arguments.contains("-InglenookSeedTable") { vault.app.collectionLayout = .table }
        let gran = GiftPerson(name: "Gran")
        let percyGifts = GiftPerson(name: "Percy", profileID: percy.id)
        vault.gifts = GiftBook(people: [percyGifts, gran], ideas: [
            GiftIdea(personID: percyGifts.id, what: "Dinosaur torch", pricePence: 1_299, occasion: .birthday),
            GiftIdea(personID: percyGifts.id, what: "Swimming goggles", colour: "Blue"),
            GiftIdea(personID: gran.id, what: "Bird feeder", occasion: .christmas),
        ])
        var spare = pictured(CollectionItem(name: "Station lamp", code: ProductCode("4538"), pricePence: 450, state: .have))
        spare.count = 2
        vault.collections = CollectionBook(collections: [
            ItemCollection(name: "Train set", owner: "Percy", profileID: percy.id, items: [
                pictured(CollectionItem(name: "Goods wagon", code: ProductCode("4531"), pricePence: 1_400, state: .have)),
                pictured(CollectionItem(name: "Signal box", code: ProductCode("4532"), pricePence: 1_850)),
                CollectionItem(name: "Tunnel"),
                pictured(CollectionItem(name: "Tank engine", code: ProductCode("4534"), pricePence: 3_200, state: .have)),
                pictured(CollectionItem(name: "Footbridge", code: ProductCode("4535"), pricePence: 2_400, state: .want)),
                CollectionItem(name: "Level crossing", code: ProductCode("4536"), pricePence: 1_600, state: .have),
                spare,
                CollectionItem(name: "Water tower", code: ProductCode("4539"), pricePence: 1_250),
            ]),
            ItemCollection(name: "Bug stickers", owner: "Ella", profileID: ella.id, items: (1...12).map { number in
                let item = CollectionItem(name: "Sticker \(number)", code: ProductCode(printed: "\(number)"), state: [4, 9, 11].contains(number) ? .missing : .have)
                return number % 3 == 1 ? pictured(item) : item
            }),
            ItemCollection(name: "Beach finds", owner: "Ella", profileID: ella.id, items: [
                pictured(CollectionItem(name: "Limpet shell", state: .have)), CollectionItem(name: "Sea glass", state: .have),
            ]),
        ])
        let calendar = Calendar.current
        func day(_ back: Int) -> String {
            let date = calendar.date(byAdding: .day, value: -back, to: now) ?? now
            let parts = calendar.dateComponents([.year, .month, .day], from: date)
            return String(format: "%04d-%02d-%02d", parts.year ?? 2026, parts.month ?? 1, parts.day ?? 1)
        }
        var castle = Outing(place: OutingPlace(name: "Hilltop Castle", kind: .castle), day: day(9), who: [sam.id, ella.id, percy.id],
                            goAgain: true, asked: true)
        castle.rate(.loved, for: percy.id)
        castle.rate(.fine, for: sam.id)
        vault.outings.set(castle)
        vault.outings.set(Outing(place: OutingPlace(name: "Riverside Farm", kind: .farm), day: day(2), who: [ella.id, percy.id]))
        let ottilie = Visitor(name: "Auntie Ottilie", kind: .regular, allergies: [ProfileTag(text: "nuts")], haveIn: [ProfileTag(text: "Oat milk"), ProfileTag(text: "Ginger beer")],
                          room: "Spare room", warmth: 20.5)
        vault.visitors = VisitorBook(people: [ottilie], visits: [Visit(visitorID: ottilie.id, day: day(-1), arrives: 14 * 60)])
        return vault
    }

    /// One thing on now, a clash for Sam within the hour, more this evening and tomorrow. With "-InglenookHomeCalm" each is
    /// at its own time instead, so the same day is seen from the morning to the night: a clash at two, swimming at four
    /// and choir in the evening.
    static func events(now: Date = HomeClock.now) -> [FamilyEvent] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: today) ?? today
        // On the quarter hour, so the times read as a calendar's do.
        let quarter = now.addingTimeInterval(-now.timeIntervalSince(today).truncatingRemainder(dividingBy: 900))
        func soon(_ minutes: Int, or hour: Int, _ minute: Int = 0) -> Date {
            guard HomeShot.time != nil else { return quarter.addingTimeInterval(TimeInterval(minutes * 60)) }
            return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: today) ?? today
        }
        func next(_ hour: Int, _ minute: Int = 0) -> Date {
            calendar.date(bySettingHour: hour, minute: minute, second: 0, of: tomorrow) ?? tomorrow
        }
        func event(_ id: String, _ title: String, _ start: Date, minutes: Int, who: String?, allDay: Bool = false,
                   place: String? = nil) -> FamilyEvent {
            FamilyEvent(id: "seed-\(id)", title: title, start: start, end: start.addingTimeInterval(TimeInterval(minutes * 60)),
                        isAllDay: allDay, calendarID: who.map { "seed-\($0.lowercased())" } ?? "seed-family",
                        calendarTitle: who ?? "Home", location: place, person: who)
        }
        if HomeDaySeed.isOn { return HomeDaySeed.events(now: now) }
        if isQuiet {
            return [event("market", "Farmers' market", tomorrow, minutes: 24 * 60, who: nil, allDay: true),
                    event("meter", "Meter reading", next(8), minutes: 60, who: nil)]
        }
        return [
            event("bins", "Recycling goes out", today, minutes: 24 * 60, who: nil, allDay: true),
            event("swim", "Swimming lesson", soon(-15, or: 16), minutes: 60, who: "Percy", place: "Leisure centre"),
            event("dentist", "Dentist", soon(45, or: 14), minutes: 30, who: "Sam", place: "High Street"),
            onlyMeCall
                ? FamilyEvent(id: "seed-call", title: "Call the plumber", start: soon(60, or: 14, 15), end: soon(90, or: 14, 45), isAllDay: false,
                              calendarID: "seed-private", calendarTitle: "Private", location: nil, person: "Sam")
                : event("call", "Call the plumber", soon(60, or: 14, 15), minutes: 30, who: "Sam"),
            event("choir", "Choir practice", soon(90, or: 19, 30), minutes: 90, who: "Ella", place: "Village hall"),
            event("film", "Film night", soon(180, or: 19, 45), minutes: 120, who: nil),
            event("run", "Park run", next(9), minutes: 60, who: "Ella"),
            event("party", "Robin's party", next(14), minutes: 120, who: "Percy", place: "Soft play"),
            event("market", "Farmers' market", tomorrow, minutes: 24 * 60, who: nil, allDay: true),
        ].sorted { $0.start < $1.start } + FirstsSeed.events(now: now)
    }

    /// Chores and one-off reminders, some with a person.
    static func reminders(now: Date = HomeClock.now, withBills: Bool = hasBills) -> [FamilyReminder] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        func item(_ id: String, _ title: String, who: String?, days: Int? = 0, repeats: ReminderRepeat = .never) -> FamilyReminder {
            FamilyReminder(id: "seed-\(id)", title: title, due: days.flatMap { calendar.date(byAdding: .day, value: $0, to: today) },
                           listID: who.map { "seed-\($0.lowercased())" } ?? "seed-family", listTitle: who ?? "Home",
                           person: who, repeats: repeats)
        }
        if HomeDaySeed.isOn { return HomeDaySeed.reminders(now: now) + (withBills ? bills(today: today, calendar: calendar) : []) }
        if isQuiet { return [item("form", "Sign the school trip form", who: "Ella", days: -20)] }
        return [
            item("fish", "Feed the fish", who: "Percy", repeats: .daily),
            item("room", "Tidy your room", who: "Percy", repeats: .weekly),
            item("bins", "Put the bins out", who: "Sam", repeats: .weekly),
            item("form", "Sign the school trip form", who: "Ella", days: -1),
            item("milk", "Order the milk", who: nil),
            item("boiler", "Book the boiler service", who: nil, days: nil),
        ] + (withBills ? bills(today: today, calendar: calendar) : [])
    }

    /// "-InglenookSeedBills" beside the seed: two bills, an MOT and a passport, all invented.
    static var hasBills: Bool { ProcessInfo.processInfo.arguments.contains("-InglenookSeedBills") }

    private static func bills(today: Date, calendar: Calendar) -> [FamilyReminder] {
        func bill(_ id: String, _ title: String, days: Int, repeats: ReminderRepeat = .never) -> FamilyReminder {
            FamilyReminder(id: "seed-\(id)", title: title, due: calendar.date(byAdding: .day, value: days, to: today),
                           listID: "seed-bills", listTitle: DueList.renewals.title, repeats: repeats)
        }
        return [bill("tax", "Council tax", days: 2, repeats: .monthly), bill("films", "Film service", days: 12, repeats: .monthly),
                bill("mot", "MOT", days: 25, repeats: .yearly), bill("passport", "Percy's passport", days: 80)]
    }

    /// What Inglenook adds to them: the kind and, for some, a price.
    private static let billNotes: [String: DueExtras] = [
        "seed-tax": DueExtras(kind: .bill, price: Price(pence: 18_250, period: .monthly)),
        "seed-films": DueExtras(kind: .subscription, price: Price(pence: 1_099, period: .monthly), service: "Film service",
                                was: Price(pence: 999, period: .monthly)),
        "seed-mot": DueExtras(kind: .mot),
        "seed-passport": DueExtras(kind: .passport, people: [percy.id]),
    ]
}
#endif
