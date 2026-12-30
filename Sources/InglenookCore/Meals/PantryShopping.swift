import Foundation

// The shopping list with what is in taken into account (`Pantry`). What is in is left out, part-used packs are
// joined up and only the shortfall is bought, and what isn't sure is bought. A recipe is never cut to fit.

/// Something the meals need that is in already.
public struct PantryCover: Sendable, Hashable, Identifiable {
    public var name: String
    /// How much of it the meals need. Empty when no recipe says.
    public var amount: GroceryAmount
    /// Nobody said how much is in, so it is worth a look before the shop.
    public var needsLook: Bool
    /// The foods in the kitchen it is, to say "It isn't there" about.
    public var items: [PantryItem.ID]

    public var id: String { name }

    /// "Mince, 500 g", or "Mince, 500 g. Check there is enough."
    public var line: String {
        let words = amount.text.isEmpty ? name : "\(name), \(amount.text)"
        return needsLook ? "\(words). Check there is enough." : words
    }
}

extension MealBook {
    /// True once the shopping goes by what is in. With nothing known, it is as it always was.
    var countsWhatIsIn: Bool { pantry.isOn && pantry.knowsSomething }

    /// The needs less what is in on the day each is cooked.
    func leavingOutWhatIsIn(_ needs: GroceryNeeds, people: [FamilyProfile], today: String) -> GroceryNeeds {
        guard countsWhatIsIn else { return needs }
        var result = needs
        result.toBuy = []
        for asked in needs.toBuy {
            // A dinner that has been cooked needs nothing more, nor does one made from what it left.
            var need = asked
            need.uses.removeAll { pantry.isTakenOff($0.dishID) }
            guard !need.uses.isEmpty else { continue }
            need.amount = need.uses.reduce(into: GroceryAmount()) { $0.add($1.amount) }
            if PantryFood.assumed.contains(need.key) {
                result.inCupboard.append(need)
                continue
            }
            let split = pantry.covering(need, today: today) { isForAChild($0, people: people) }
            if let cover = split.cover { result.haveIn.append(cover) }
            if let buy = split.buy { result.toBuy.append(buy) }
        }
        return result
    }
}

extension Pantry {
    /// Sets one need against what is in, meal by meal, the first to go off first.
    /// - Parameter forChild: whether a child is among these eaters.
    func covering(_ need: GroceryNeed, today: String, forChild: ([UUID]) -> Bool) -> (cover: PantryCover?, buy: GroceryNeed?) {
        let food = PantryFood.key(for: need.name)
        var stock = items.filter { $0.food == food }.sorted { ($0.useBy ?? "9", $0.boughtOn ?? "0") < ($1.useBy ?? "9", $1.boughtOn ?? "0") }
        guard !stock.isEmpty else { return (nil, need) }
        var cover = PantryCover(name: need.name, amount: GroceryAmount(), needsLook: false, items: [])
        var buy = need
        buy.amount = GroceryAmount()
        buy.uses = []
        func note(_ item: PantryItem) {
            if !cover.items.contains(item.id) { cover.items.append(item.id) }
        }

        for use in need.uses.sorted(by: { $0.day < $1.day }) {
            let day = max(use.day, today), child = forChild(use.eaters)
            var left = use.amount, isCovered = false, isKnown = true
            for index in stock.indices where stock[index].mayBeUsed(on: day, byChild: child) && !isCovered {
                guard !use.amount.isEmpty else {
                    // "Cheese to serve": any will do.
                    isCovered = true
                    note(stock[index])
                    break
                }
                if stock[index].amount.isEmpty { continue }
                guard let after = stock[index].amount.taking(left) else {
                    isKnown = false
                    note(stock[index])
                    continue
                }
                guard after.left != stock[index].amount else { continue }
                note(stock[index])
                stock[index].amount = after.left
                // Used up: gone, and not of an amount nobody knows.
                if after.left.isEmpty { stock[index].isDoubtful = true }
                left = after.short
                isCovered = left.isEmpty
            }
            // Some with no amount said, or one that can't be compared, stands in for the rest and is worth a look.
            if !isCovered, !use.amount.isEmpty,
               let some = stock.first(where: { $0.mayBeUsed(on: day, byChild: child) && ($0.amount.isEmpty || !isKnown) }) {
                note(some)
                isCovered = true
                cover.needsLook = true
                // "Some mince" is one dinner's. A bag of rice is more than that.
                if some.goesOff, let index = stock.firstIndex(of: some) { stock[index].isDoubtful = true }
                left = GroceryAmount()
            }
            if isCovered {
                cover.amount.add(use.amount)
            } else if use.amount.isEmpty {
                buy.uses.append(use)
            } else {
                // Only the shortfall is bought.
                if let had = use.amount.taking(left)?.left { cover.amount.add(had) }
                var short = use
                short.amount = left
                buy.uses.append(short)
                buy.amount.add(left)
            }
        }
        return (cover.items.isEmpty ? nil : cover, buy.uses.isEmpty ? nil : buy)
    }
}

extension MealBook {
    // MARK: Switching it on, and what is noted along the way

    /// Switches Use what we have on. What was ticked off the list and not cleared is taken as probably in.
    public mutating func useWhatWeHave(now: Date, calendar: Calendar) {
        guard !pantry.isOn else { return }
        let today = MealDay.stamp(now, calendar: calendar)
        pantry.switchOn(today: today)
        for item in list.items where item.ticked { pantry.takeIn(item, today: today) }
    }

    /// Notes what was ticked off, or put back, since the list was as it was.
    public mutating func noticeBought(since before: GroceryList, now: Date, calendar: Calendar) {
        guard pantry.isOn, before != list else { return }
        pantry.noticeBought(from: before, to: list, today: MealDay.stamp(now, calendar: calendar))
    }

    /// Takes the ingredients of dinners that have been eaten off what is in, each once, and any leftovers they used.
    /// - Parameters:
    ///   - fitted: the book as this device plates it (`HealthPlates.fitted`), so what goes is what was cooked.
    ///   - visitors: anyone counted in was cooked for too.
    public mutating func takeOffCooked(fitted: MealBook, people: [FamilyProfile], visitors: VisitorBook = .empty, now: Date, calendar: Calendar) {
        guard pantry.isOn, let since = pantry.since else { return }
        let today = MealDay.stamp(now, calendar: calendar), hour = calendar.component(.hour, from: now)
        pantry.dropOld(today: today)
        func isEaten(_ meal: PlannedMeal) -> Bool {
            guard meal.day >= since, let gone = MealDay.days(from: meal.day, to: today), (0...Pantry.marksKept).contains(gone) else { return false }
            return gone > 0 || hour >= LeftoverRules.hour(meal.slot) + 2
        }
        let eaten = plan.meals.filter(isEaten)
        let dishes = eaten.flatMap { meal in meal.dishes.map { (dish: $0, day: meal.day) } }.filter { !pantry.isTakenOff($0.dish.id) }
        guard !dishes.isEmpty else { return }
        // With the days after, so a dish cooked bigger for a later one takes all it used.
        let first = eaten.map(\.day).min() ?? today
        let days = Array(Set(fitted.plan.meals.map(\.day).filter { $0 >= first })).sorted()
        let needs = GroceryBuilder.needs(for: visitors.countedIn(fitted.plan, recipes: recipes), days: days, recipes: recipes,
                                         portions: portionSizes(people: people)).toBuy
        for (dish, day) in dishes {
            for need in needs { for use in need.uses where use.dishID == dish.id { pantry.take(use.amount, of: PantryFood.key(for: need.name), on: day) } }
            if let source = dish.leftoverOf ?? dish.madeFrom { pantry.removeLeftover(source) }
            pantry.markTakenOff(dish.id, on: day)
        }
    }
}
