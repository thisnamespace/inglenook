import Foundation
import InglenookCore

// The house (30 Dec 2026): what runs out, what needs replacing, the washing and whose turn a chore is. Plain code on
// what the vault holds (`HouseBook`). Nothing of it goes to a brain, the widget, a notification, Siri, the family or
// another device.
extension AppModel {
    /// Changes the house and nothing else. Returns why not, in words for the screen, or nil.
    @discardableResult
    func changeHouse(_ change: (inout HouseBook) throws -> Void) -> String? {
        guard state == .unlocked else { return nil }
        var book = vault.house
        do { try change(&book) } catch { return error.localizedDescription }
        guard book != vault.house else { return nil }
        update { $0.house = book }
        return nil
    }

    /// What the house card on home says now.
    func houseNow(now: Date = Date()) -> HouseNow {
        vault.house.now(list: vault.meals.list, visitors: vault.visitors, weather: houseWeather, learning: vault.policy.learning,
                        profiles: vault.profiles, now: now, calendar: .current)
    }

    /// The forecast already here, or none with Weather off. Nothing new is asked for.
    private var houseWeather: [WeatherDay] { weatherOn ? weatherDays : [] }

    var washingAnswer: String {
        LaundryAdvice.answer(vault.house.laundry, visitors: vault.visitors, weather: houseWeather, now: Date(), calendar: .current)
    }

    private var countsBuys: Bool { vault.policy.learning.mode(for: .house) != .off }

    /// Puts these on the shopping list, as added by hand. Says which were on it already.
    @discardableResult
    func addToShoppingList(_ names: [String]) -> [String] {
        var already: [String] = []
        setMeals { already = $0.list.add(names, reason: .added(by: nil)).already }
        return already
    }

    /// Just bought some: ticked off the list if it was on it, and the next date counts from today.
    func boughtForHouse(_ names: [String]) {
        let keys = Set(names.map { GroceryBuilder.key(for: $0) })
        setMeals { book in
            for item in book.list.items where !item.ticked && keys.contains(item.key) { book.list.tick(item.id) }
        }
        let counting = countsBuys
        changeHouse { book in
            for name in names {
                guard let item = book.runningItem(named: name) else { continue }
                book.bought(item.id, counting: counting, now: Date(), calendar: .current)
            }
        }
    }

    // MARK: In the conversation

    /// "We're low on nappies", "Just bought nappies", "We changed the water filter" and "When should I do the
    /// washing?", in the person's own words, typed or said. False for anything not wholly understood, which goes on as
    /// before. The answer may name a visitor, so it is no history for a brain.
    func answerHouse(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked.
        if isUITest, UITestBrain.mode == .scripted { return false }
        #endif
        guard let said = HouseWords.read(text, book: vault.house, list: vault.meals.list) else {
            return answerClothes(text, exchange: id, spoken: spoken)
        }
        let now = Date(), calendar = Calendar.current
        let words: String
        switch said {
        case .low(let names, let isOut):
            // With Use what we have on, a food that has run out is taken off what is in, as it always was.
            if isOut, meals.pantry.isOn, names.allSatisfy(meals.pantry.holds) { return false }
            let already = addToShoppingList(names.map { $0.prefix(1).uppercased() + $0.dropFirst() })
            let before = Set(already.map { GroceryBuilder.key(for: $0) })
            words = HouseSays.added(names.filter { !before.contains(GroceryBuilder.key(for: $0)) }, already: already)
        case .tell(let name, let days):
            let problem = changeHouse { try $0.tell(about: name, everyDays: days, now: now, calendar: calendar) }
            words = problem ?? vault.house.runningItem(named: name).map { HouseSays.telling($0, calendar: calendar) } ?? "That couldn't be kept."
        case .bought(let names):
            boughtForHouse(names)
            words = HouseSays.bought(names.compactMap(vault.house.runningItem(named:)), names: names, calendar: calendar)
        case .done(let itemID):
            changeHouse { $0.done(itemID, now: now, calendar: calendar) }
            guard let done = vault.house.replaceItem(itemID) else { return false }
            words = HouseSays.done(done, calendar: calendar)
        case .whenDue(let itemID):
            guard let item = vault.house.replaceItem(itemID) else { return false }
            words = HouseSays.answer(item, now: now, calendar: calendar)
        case .washing:
            words = washingAnswer
        }
        answer(id, reply: words, web: nil, plainly: true)
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice) }
        return true
    }

    // MARK: Taking turns at a chore

    /// The turns of the reminder with this id on this device, or nil when it isn't shared out.
    func choreTurns(_ id: String) -> ChoreTurns? {
        guard let key = reminders.first(where: { $0.id == id })?.noteKey else { return vault.house.turns[id] }
        return vault.house.turns[key] ?? vault.house.turns[id]
    }

    /// The person's own entry from the form, with who takes turns at it, if anyone. Without turns it is saved as it
    /// always was.
    func saveReminder(_ draft: ReminderDraft, from original: ReminderDraft?, listID: String?, id: String?, turns: ChoreTurns?) throws {
        let shared = draft.repeats == .never ? nil : turns.flatMap { $0.isShared ? $0 : nil }
        if let id {
            let before = choreTurns(id), key = reminders.first { $0.id == id }?.noteKey ?? id
            _ = try saveReminder(draft, from: original, listID: listID, id: id)
            guard before != shared else { return }
            changeHouse { book in
                book.setTurns(nil, for: id)
                book.setTurns(shared, for: key)
            }
        } else if let shared {
            guard canWriteReminders else { throw DeviceSourceError.remindersReadOnly }
            let made = try sources.addDraftedReminder(draft, listID: listID)
            changeHouse { $0.setTurns(shared, for: made.noteKey) }
        } else {
            _ = try saveReminder(draft, from: original, listID: listID, id: id)
            return
        }
        Task { await refreshReminders() }
    }

    func stopTurns(_ key: String) {
        changeHouse { $0.setTurns(nil, for: key) }
        Task { await refreshReminders() }
    }

    /// The reminders just read, each shared chore under whoever's turn it is. Turns go a week after their chore does.
    func sharedOut(_ read: [FamilyReminder]) -> [FamilyReminder] {
        guard !vault.house.turns.isEmpty else { return read }
        let here = Set(read.flatMap { [$0.id, $0.noteKey] })
        changeHouse { $0.forgetGoneTurns(here: here, now: Date(), calendar: .current) }
        return vault.house.sharedOut(read, now: Date(), calendar: .current)
    }

    /// Bins, as one chore for the evening before or two that take weeks in turn. On a list that is no one's where there
    /// is one, so they are under a name only when it is that person's turn.
    func addBins(_ days: BinDays, turns: ChoreTurns?) throws {
        let usual = sources.reminderListID(forPerson: nil, personTags: [:])
        let listID = whoMatcher(for: reminderFormLists).calendar(for: .everyone, current: usual ?? "") ?? usual
        for draft in days.chores(now: Date(), calendar: .current) {
            try saveReminder(draft, from: nil, listID: listID, id: nil, turns: turns)
        }
    }
}

#if DEBUG
/// "-InglenookSeedHouse" beside "-InglenookSeedBoard": nappies running low, a water filter due, wash days with Gran
/// coming to stay in the room it dries in, and a chore two people take turns at. All invented, and only in the
/// throwaway vault a UI test runs with (rule 7). "-InglenookOpenSettings" opens `house`, `laundry`, `replace` (the
/// form), `bins` (its form) or `taketurns` (that chore's form), and without the seed `house` is the empty screen.
enum HouseSeed {
    static let isOn = BoardSeed.isOn && ProcessInfo.processInfo.arguments.contains("-InglenookSeedHouse")

    static func vault(_ fresh: Vault, now: Date) -> Vault {
        var vault = fresh
        let calendar = Calendar.current
        func day(_ days: Int) -> Date { calendar.date(byAdding: .day, value: days, to: now) ?? now }
        func stamp(_ days: Int) -> String { MealDay.stamp(day(days), calendar: calendar) }
        var house = HouseBook.empty
        if let nappies = try? house.tell(about: "Nappies", everyDays: 10, now: day(-24), calendar: calendar) {
            for back in [24, 17, 10] { house.bought(nappies.id, now: day(-back), calendar: calendar) }
        }
        _ = try? house.tell(about: "Dishwasher tablets", everyDays: 40, now: now, calendar: calendar)
        _ = try? house.keep(name: ReplaceIdea.waterFilter.name, every: HouseEvery(4, .weeks), by: nil, lastDone: stamp(-28), note: "Harbour Hardware, the small one",
                            now: now, calendar: calendar)
        _ = try? house.keep(name: ReplaceIdea.toothbrushes.name, every: ReplaceIdea.toothbrushes.every, by: nil, lastDone: stamp(-20), now: now, calendar: calendar)
        house.setLaundry(LaundryPlan(weekdays: Set(1...7), places: [DryingPlace(name: "Spare room", loads: 2, guestsUse: true), DryingPlace(name: "Bathroom")]))
        house.setTurns(ChoreTurns(people: ["Sam", "Ella"], now: now, calendar: calendar), for: "seed-bins")
        seedClothes(&house, in: &vault, now: day(-30), calendar: calendar)
        vault.house = house
        if let gran = try? vault.visitors.add(named: "Gran", kind: .grandparent, family: vault.familyNames) {
            _ = try? vault.visitors.coming(gran.id, on: stamp(4), until: stamp(6), now: now, calendar: calendar)
        }
        return vault
    }

    /// Juno, and Robin who is younger: sizes, something needed, a box for Robin, and what Juno has moved on from.
    private static func seedClothes(_ house: inout HouseBook, in vault: inout Vault, now: Date, calendar: Calendar) {
        let year = calendar.component(.year, from: now)
        let juno = FamilyProfile(name: "Juno", stage: .child, birthMonth: 3, birthYear: year - 7)
        let robin = FamilyProfile(name: "Robin", stage: .child, birthMonth: 5, birthYear: year - 4)
        vault.profiles.people += [juno, robin]
        house.changeClothes { book in
            book.note("age 5 to 6", what: WornSize.clothes, for: juno.id, now: now, calendar: calendar)
            book.note("age 6 to 7", what: WornSize.clothes, for: juno.id, now: now, calendar: calendar)
            book.note("11", what: WornSize.shoes, for: juno.id, now: now, calendar: calendar)
            book.need("Pyjamas", sizeUp: true, for: juno.id)
            book.mark(.tops, .fine, for: juno.id, now: now, calendar: calendar)
            book.note("age 3 to 4", what: WornSize.clothes, for: robin.id, now: now, calendar: calendar)
            _ = try? book.keep(what: "", size: "4-5", isShoes: false, forWhom: robin.id, place: "Box in the loft")
        }
    }
}
#endif
