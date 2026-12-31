import Foundation
import InglenookCore

// "What shall we eat?" (asked for by Michael, 30 Dec 2026), from Home, Meals and the conversation. Plain code chooses
// from the family's own recipes and favourites (`DinnerPlanner`) and no brain is asked. Choosing puts a dinner on the
// plan and offers its shopping in the same step, and one Undo takes both back.

/// What a turn in the conversation offers, or what was chosen in it. In memory only.
struct EatTurn {
    /// The evening they are for. Nil for a week.
    var day: String?
    var ideas: [DinnerIdea]
    /// What has been passed over with "Something else".
    var passed: Set<String> = []
    var chosen: ChosenDinners?
    /// Chosen with a tap under this turn, so its words don't say so.
    var wasTapped = false
    /// Answered in a later turn, or taken back: there is nothing left to tap here.
    var isDone = false

    var isWeek: Bool { day == nil }
    var isOpen: Bool { chosen == nil && !isDone && !ideas.isEmpty }
}

extension AppModel {
    // MARK: What to offer

    /// How much room each evening has, and the last thing on in it. Read live and kept nowhere. Nothing marked Only me
    /// is named: this is said out loud.
    func evenings(_ days: [String]) -> (rooms: [String: EveningRoom], ends: [String: EveningEnd]) {
        let calendar = Calendar.current
        guard vault.policy.allows(.read, on: .calendar), !systemRefusesCalendars, let start = days.min().flatMap({ MealDay.date($0, calendar: calendar) }),
              let last = days.max().flatMap({ MealDay.date($0, calendar: calendar) }), let end = calendar.date(byAdding: .day, value: 1, to: last) else { return ([:], [:]) }
        let found = events(from: start, to: end)
        return (EveningRules.rooms(days: days, events: found, calendar: calendar),
                EveningRules.ends(days: days, events: found.filter { !vault.onlyMe.isPrivate($0) }, calendar: calendar))
    }

    /// The best dinners for one evening, up to three.
    /// - Parameter instead: the dinner one of these would take the place of, which is left out of the plan as they are chosen.
    func dinners(for day: String, instead old: Dish? = nil, passed: Set<String> = [], most: Int = 3) -> [DinnerIdea] {
        let evening = evenings([day])
        return DinnerPlanner.choices(for: day, most: most, in: old.map { meals.without($0) } ?? meals, people: mealPeople, room: evening.rooms[day], end: evening.ends[day],
                                     guests: vault.visitors, passed: passed, now: HomeClock.now, calendar: .current)
    }

    /// One dinner to put on without asking which: never one nobody could check for an allergy.
    func dinnerToPick(for day: String, instead old: Dish? = nil, passed: Set<String> = []) -> DinnerIdea? {
        dinners(for: day, instead: old, passed: passed, most: 50).first { !$0.isUnchecked }
    }

    /// The next evening to choose for.
    var nextDinner: String? {
        #if DEBUG
        // Whatever time a test runs, tonight's dinner is still to choose.
        if EatSeed.isOn { return meals.nextDinnerToPlan(now: Calendar.current.startOfDay(for: HomeClock.now), calendar: .current) }
        #endif
        return meals.nextDinnerToPlan(now: HomeClock.now, calendar: .current)
    }

    /// Home's one button, while tonight has no dinner and there is something to choose from.
    var offersDinnerTonight: Bool { meals.hasDinners && nextDinner == MealDay.stamp(HomeClock.now, calendar: .current) }

    // MARK: Choosing

    func chooseDinners(_ ideas: [DinnerIdea]) -> ChosenDinners {
        var chosen = ChosenDinners(dinners: [])
        setMeals { chosen = $0.choose(ideas) }
        return chosen
    }

    /// What is still to put on the list for some days, in with whatever the list is already for.
    func shopping(on days: [String]) -> GroceryProposal {
        let calendar = Calendar.current, now = Date()
        let days = meals.shoppingDays(with: days, today: MealDay.stamp(now, calendar: calendar))
        // Each plate as it is planned here (`HealthPlates`), as the list is built anywhere else.
        return fittedMeals(on: days).toAdd(for: days, people: mealPeople, visitors: vault.visitors, now: now, calendar: calendar)
    }

    func shopping(for chosen: ChosenDinners) -> GroceryDiff { shopping(on: chosen.days).diff }

    func shop(for chosen: ChosenDinners) -> ChosenDinners {
        let diff = shopping(for: chosen)
        var chosen = chosen
        setMeals { $0.shop(diff, for: &chosen) }
        return chosen
    }

    /// What someone typed for a dinner that is only a name. Returns what to say when it can't be read.
    func setShopping(_ text: String, for dinner: ChosenDinners.Planned, in chosen: inout ChosenDinners) -> String? {
        var changed = chosen, book = meals
        do {
            try book.setShopping(text, for: dinner, chosen: &changed, people: mealPeople)
        } catch let error as MealBook.BookError {
            return error.message
        } catch {
            return "Type at least one thing to buy, such as mince."
        }
        setMeals { $0 = book }
        chosen = changed
        return nil
    }

    func takeBack(_ chosen: ChosenDinners) {
        setMeals { $0.takeBack(chosen) }
    }

    /// "Fish pie is on the plan for tonight.", with what to check for anyone with an allergy.
    func wordsForPlan(_ ideas: [DinnerIdea]) -> String {
        let words = EatWords.chosen(ideas, now: Date(), calendar: .current)
        return MealCheck.allergyMatters(for: ideas.map(\.dish), people: mealPeople) ? words + " " + EatWords.readLabels : words
    }

    /// Said after choosing: where it is, why, what to check and whether to shop for it.
    /// - Parameter shoppingAsked: true when the words end by offering the shopping.
    func wordsForChosen(_ ideas: [DinnerIdea], _ chosen: ChosenDinners, givingReason: Bool = false) -> (words: String, shoppingAsked: Bool) {
        var words = [wordsForPlan(ideas)]
        if givingReason, ideas.count == 1, let reason = ideas.first?.reason { words.append(reason + ".") }
        if ideas.count == 1, meals.needsShoppingTyped(chosen) != nil { return ((words + [EatWords.needsTyping]).joined(separator: " "), false) }
        let diff = shopping(for: chosen)
        let ask = EatWords.askToShop(diff.add.count + diff.change.count)
        return ((words + [ask].compactMap { $0 }).joined(separator: " "), ask != nil)
    }

    // MARK: In the conversation

    /// "What shall we eat?", "Just pick one", "Pick the week", "Something else". False for anything else, and where there
    /// is nothing saved to choose from and a brain could have ideas.
    func answerWhatToEat(_ text: String, exchange id: Exchange.ID, spoken: Bool) -> Bool {
        #if DEBUG
        // A UI test's scripted brain is there to be asked, but for the one about this.
        if isUITest, UITestBrain.mode == .scripted, !EatSeed.isOn { return false }
        #endif
        let index = exchanges.firstIndex { $0.id == id } ?? 0
        let before = index > 0 ? exchanges[index - 1].eat : nil, beforeID = index > 0 ? exchanges[index - 1].id : nil
        let now = Date(), calendar = Calendar.current
        if let chosen = before?.chosen, let beforeID, EatWords.asksToUndo(text) {
            takeBack(chosen)
            setEat(EatTurn(day: before?.day, ideas: [], isDone: true), for: beforeID)
            tellEat(EatWords.undone, to: id, spoken: spoken)
            return true
        }
        guard let question = EatQuestion.read(text, afterOffer: before?.isOpen ?? false, now: now, calendar: calendar) else { return false }
        guard meals.hasDinners else {
            guard !brainAvailable(for: .ask) else { return false }
            tellEat(EatWords.nothingSaved, to: id, spoken: spoken)
            return true
        }
        /// The evening meant, or nil once it has been said that it has a dinner.
        func evening(_ date: Date?) -> String? {
            if let date {
                let day = MealDay.stamp(date, calendar: calendar)
                guard let planned = meals.plan.meal(on: day, at: .dinner)?.dishes.first else { return day }
                let when = EatWords.when(day, now: now, calendar: calendar)
                tellEat("\(planned.title) is the dinner \(when) already. Take it off in Meals to choose again.", to: id, spoken: spoken)
                return nil
            }
            if let day = nextDinner { return day }
            tellEat("Every evening this week has a dinner.", to: id, spoken: spoken)
            return nil
        }
        switch question {
        case .choose(let date):
            if let day = evening(date) { offerDinners(for: day, passed: [], isAsked: date != nil, to: id, spoken: spoken) }
        case .somethingElse:
            guard let before else { return false }
            if let day = before.day {
                offerDinners(for: day, passed: before.passed.union(before.ideas.map(\.pick)), isAsked: true, to: id, spoken: spoken)
            } else {
                tellEat("Say an evening, such as What shall we eat on Friday, or change them in Meals.", to: id, spoken: spoken)
            }
        case .pickOne(let date):
            let offered = date == nil ? before.flatMap { $0.isOpen ? $0 : nil } : nil
            guard let day = offered?.day ?? evening(date) else { return true }
            guard let idea = dinnerToPick(for: day, passed: offered?.passed ?? []) else {
                tellEat(dinners(for: day).isEmpty ? EatWords.nothingFits : EatWords.needsChecking, to: id, spoken: spoken)
                return true
            }
            let chosen = chooseDinners([idea]), said = wordsForChosen([idea], chosen, givingReason: true)
            tellEat(said.words, to: id, EatTurn(day: day, ideas: [idea], chosen: chosen), spoken: spoken)
            if said.shoppingAsked { offerShopping(for: chosen, after: id) }
        case .pickWeek:
            offerWeek(to: id, spoken: spoken)
        }
        return true
    }

    private func offerDinners(for day: String, passed: Set<String>, isAsked: Bool, to id: Exchange.ID, spoken: Bool) {
        let now = Date(), calendar = Calendar.current
        let ideas = dinners(for: day, passed: passed)
        guard !ideas.isEmpty else {
            tellEat(passed.isEmpty ? EatWords.nothingFits : EatWords.noMore, to: id, spoken: spoken)
            return
        }
        // Asked with no day, and tonight has one: what it is comes first.
        let today = MealDay.stamp(now, calendar: calendar)
        let tonight = isAsked || day == today ? nil : meals.plan.meal(on: today, at: .dinner)?.dishes.first?.title
        tellEat(EatWords.offer(ideas, instead: tonight, now: now, calendar: calendar), to: id, EatTurn(day: day, ideas: ideas, passed: passed), spoken: spoken)
        offer(SpokenOffer(.planDinner, choices: ideas.map { SpokenOffer.Choice(id: $0.pick, name: $0.dish.title) }), after: id, wasAsked: true) { _ in
            EatWords.left
        } accept: { model, picks, _ in
            guard let idea = ideas.first(where: { picks.contains($0.pick) }) else { return .done }
            return model.take([idea], offeredIn: id)
        }
    }

    private func offerWeek(to id: Exchange.ID, spoken: Bool) {
        let ideas = weekOfDinners()
        guard !ideas.isEmpty else {
            tellEat(nextDinner == nil ? "Every evening this week has a dinner." : EatWords.nothingFits, to: id, spoken: spoken)
            return
        }
        tellEat(EatWords.week(ideas), to: id, EatTurn(ideas: ideas), spoken: spoken)
        offer(SpokenOffer(.planDinner), after: id, wasAsked: true) { _ in EatWords.left } accept: { model, _, _ in
            model.take(ideas, offeredIn: id)
        }
    }

    /// A dinner for each evening of the next seven days that has none.
    func weekOfDinners() -> [DinnerIdea] {
        let now = Date(), calendar = Calendar.current
        let days = (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: now).map { MealDay.stamp($0, calendar: calendar) } }
        let busy = evenings(days)
        return DinnerPlanner.ideas(for: days, in: meals, people: mealPeople, rooms: busy.rooms, ends: busy.ends, guests: vault.visitors,
                                   now: now, calendar: calendar)
    }

    /// Takes up an offer in words: the turn it was in is done with, and the shopping is offered under the new one.
    private func take(_ ideas: [DinnerIdea], offeredIn turn: Exchange.ID) -> OfferOutcome {
        let chosen = chooseDinners(ideas)
        guard !chosen.dinners.isEmpty else { return .say("That evening has a dinner already.") }
        let said = wordsForChosen(ideas, chosen)
        setEat(EatTurn(day: ideas.count == 1 ? ideas[0].day : nil, ideas: [], isDone: true), for: turn)
        return .sayThen(said.words) { model, new in
            model.setEat(EatTurn(day: ideas.count == 1 ? ideas[0].day : nil, ideas: ideas, chosen: chosen), for: new)
            if said.shoppingAsked { model.offerShopping(for: chosen, after: new) }
        }
    }

    /// "Shall I add 5 things to the shopping list?": Inglenook's own list, and the same Undo takes them back.
    func offerShopping(for chosen: ChosenDinners, after id: Exchange.ID) {
        offer(SpokenOffer(.shopForDinner), after: id, wasAsked: true) { _ in "OK, the shopping list is left as it is." } accept: { model, _, _ in
            let diff = model.shopping(for: chosen), count = diff.add.count + diff.change.count
            let shopped = model.shop(for: chosen)
            guard let turn = model.exchanges.first(where: { $0.id == id })?.eat else { return .done }
            var closed = turn
            closed.chosen = nil
            closed.isDone = true
            model.setEat(closed, for: id)
            return .sayThen("Added \(EatWords.things(count)) to the shopping list.") { model, new in
                var now = turn
                now.chosen = shopped
                now.wasTapped = false
                model.setEat(now, for: new)
            }
        }
    }

    // MARK: Tapped under a turn

    /// Chosen with a tap, under the turn that offered it. What was offered in words is answered with it.
    func choose(_ ideas: [DinnerIdea], in id: Exchange.ID) {
        guard var turn = exchanges.first(where: { $0.id == id })?.eat, turn.isOpen else { return }
        let chosen = chooseDinners(ideas)
        guard !chosen.dinners.isEmpty else { return }
        liveOffer = nil
        turn.ideas = ideas
        turn.chosen = chosen
        turn.wasTapped = true
        setEat(turn, for: id)
        if meals.needsShoppingTyped(chosen) == nil, !shopping(for: chosen).isEmpty { offerShopping(for: chosen, after: id) }
    }

    func setChosen(_ chosen: ChosenDinners, in id: Exchange.ID) {
        guard var turn = exchanges.first(where: { $0.id == id })?.eat else { return }
        if chosen.hasShopped { liveOffer = nil }
        turn.chosen = chosen
        setEat(turn, for: id)
    }

    func undoEat(in id: Exchange.ID) {
        guard var turn = exchanges.first(where: { $0.id == id })?.eat, let chosen = turn.chosen else { return }
        liveOffer = nil
        takeBack(chosen)
        turn.chosen = nil
        turn.isDone = true
        setEat(turn, for: id)
    }

    private func tellEat(_ words: String, to id: Exchange.ID, _ turn: EatTurn? = nil, spoken: Bool) {
        answer(id, reply: words, web: nil, plainly: true)
        if let turn { setEat(turn, for: id) }
        if spoken || vault.readAnswersAloud { AnswerSpeaker.shared.speak(words, voice: vault.voice, plainly: true) }
    }
}
