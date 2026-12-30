import Foundation

// Dinners from what we have (Michael, 29 Dec 2026): plain code ranks the family's own saved recipes for each empty
// evening, and nothing goes on the plan without a tap. In this order: allergies and safety, which rule a dish
// out; what the evening allows; what needs using; what the family likes; and last what it costs. No portion is
// ever set, so a child's is what it always was.

/// A dinner offered for one evening.
public struct DinnerIdea: Sendable, Hashable, Identifiable {
    public var day: String
    public var dish: Dish
    /// What it is, to pass over when "Something else" is asked for.
    public var pick: String
    /// "Uses Sunday's roast chicken", or nil.
    public var uses: String?
    /// "Everything is in", "3 things to buy". Nil when nothing is known about the kitchen.
    public var shopping: String?
    /// Pence not spent on what is in, from prices the family has checked. Nil with none.
    public var savingPence: Int?

    public var id: String { day }

    /// "About £3.50 less to buy. An estimate, from prices you've checked." Nil when there is no price to go by.
    public var saving: String? {
        guard let savingPence, savingPence > 0 else { return nil }
        return "About \(PriceSeen.pounds(savingPence)) less to buy. An estimate, from prices you've checked."
    }
}

public enum DinnerPlanner {
    /// On the table in this many minutes on a busy evening, and on one with some time.
    static let quick = 25, unhurried = 45
    /// A dish isn't offered again within this many days of the last time.
    static let apart = 7

    private struct Candidate {
        var pick: String
        var dish: Dish
        /// How badly it fits the evening: 0 fits.
        var evening: Int
        var using: Int
        var liked: Int
        var toBuy: Int
        var pence: Int?
    }

    /// A dinner for each of these days with none planned, in order, each allowing for the ones before it.
    /// - Parameters:
    ///   - rooms: how much room each evening has, worked out from the calendar. What the family said comes first.
    ///   - passed: picks not to offer again, by day.
    public static func ideas(for days: [String], in book: MealBook, people: [FamilyProfile], rooms: [String: EveningRoom] = [:],
                             passed: [String: Set<String>] = [:], now: Date, calendar: Calendar) -> [DinnerIdea] {
        let today = MealDay.stamp(now, calendar: calendar), hour = calendar.component(.hour, from: now)
        var working = book
        // What is planned already has first call on what is in.
        for meal in book.plan.meals where meal.day >= today {
            for dish in meal.dishes where !book.pantry.isTakenOff(dish.id) { working.setAside(for: dish, people: people) }
        }
        var ideas: [DinnerIdea] = []
        for day in days.sorted() where day >= today && working.plan.meal(on: day, at: .dinner)?.dishes.isEmpty ?? true {
            let eaters = working.usualEaters(on: day, at: .dinner, people: people.map(\.id), calendar: calendar)
            // Everyone is somewhere else.
            guard people.isEmpty || !eaters.isEmpty else { continue }
            let room = book.evenings[day] ?? rooms[day]
            var found = recipes(on: day, for: eaters, room: room, in: working, people: people, now: now)
            if leftoverDinners(inTheWeekOf: day, working.plan, calendar: calendar) < book.pantry.leftoversAWeek {
                found += leftovers(on: day, for: eaters, room: room, in: working, people: people, today: today, hour: hour, now: now)
            }
            let offered = found.filter { !(passed[day] ?? []).contains($0.pick) }
            guard let best = offered.min(by: comesFirst) else { continue }
            var after = working
            after.plan.add(best.dish, on: day, at: .dinner)
            let asked = after.shopping(for: best.dish, on: day, people: people, today: today, now: now)
            ideas.append(DinnerIdea(day: day, dish: best.dish, pick: best.pick, uses: after.usesLine(for: best.dish, on: day, today: today, people: people),
                                    shopping: asked.words, savingPence: asked.savingPence))
            after.setAside(for: best.dish, people: people)
            working = after
        }
        return ideas
    }

    /// The order, after allergies and safety have ruled out what they rule out.
    private static func comesFirst(_ one: Candidate, _ other: Candidate) -> Bool {
        if one.evening != other.evening { return one.evening < other.evening }
        if one.using != other.using { return one.using > other.using }
        if one.liked != other.liked { return one.liked > other.liked }
        if one.toBuy != other.toBuy { return one.toBuy < other.toBuy }
        if let first = one.pence, let second = other.pence, first != second { return first < second }
        return (one.dish.title, one.pick) < (other.dish.title, other.pick)
    }

    /// Nothing found in it that anyone eating mustn't have, and nothing left unchecked for someone with an allergy.
    static func isSafe(_ dish: Dish, in book: MealBook, people: [FamilyProfile]) -> Bool {
        !MealCheck.warnings(for: dish, in: book, people: people).contains { $0.isSerious || $0.kind == .diet }
    }

    /// How badly a dish fits an evening. One with no time given is taken to be slow only where it matters.
    static func fit(minutes: Int?, to room: EveningRoom?) -> Int {
        // Not a switch over the optional, where `.some` would mean any evening at all.
        guard let room else { return 0 }
        switch room {
        case .free: return 0
        case .some:
            guard let minutes else { return 1 }
            return minutes <= unhurried ? 0 : 2
        case .busy:
            guard let minutes else { return 2 }
            return minutes <= quick ? 0 : minutes <= unhurried ? 1 : 3
        }
    }

    private static func recipes(on day: String, for eaters: [UUID], room: EveningRoom?, in book: MealBook, people: [FamilyProfile], now: Date) -> [Candidate] {
        let lately = Set(book.plan.meals.filter { abs(MealDay.days(from: $0.day, to: day) ?? apart) < apart }.flatMap(\.dishes).compactMap(\.recipeID))
        return book.recipes.compactMap { recipe in
            guard !lately.contains(recipe.id) else { return nil }
            let dish = Dish(recipeID: recipe.id, title: recipe.title, eaters: eaters)
            guard isSafe(dish, in: book, people: people) else { return nil }
            return candidate(recipe, dish: dish, pick: recipe.id.uuidString, on: day, room: room, extra: 0, in: book, people: people, now: now)
        }
    }

    private static func candidate(_ recipe: Recipe, dish: Dish, pick: String, on day: String, room: EveningRoom?, extra: Int, in book: MealBook,
                                  people: [FamilyProfile], now: Date) -> Candidate {
        let child = book.isForAChild(dish.eaters, people: people)
        let stocked = Set(book.cupboard.map(PantryFood.key(for:))).union(PantryFood.assumed)
        let usable = book.countsWhatIsIn ? book.pantry.items.filter { $0.mayBeUsed(on: day, byChild: child) } : []
        var using = extra, toBuy = 0, seen = Set<String>()
        var pence: Int? = 0
        for ingredient in recipe.ingredients {
            let food = PantryFood.key(for: ingredient.name)
            guard seen.insert(food).inserted, !stocked.contains(food) else { continue }
            if let item = usable.first(where: { $0.food == food }) {
                using += item.wantsUsing(on: day) ? 3 : item.goesOff ? 1 : 0
            } else {
                toBuy += 1
                pence = pence.flatMap { sum in book.price(of: ingredient.name, now: now).map { sum + $0 } }
            }
        }
        return Candidate(pick: pick, dish: dish, evening: fit(minutes: recipe.minutes, to: room), using: using,
                         liked: liked(recipe, dish: dish, in: book, people: people), toBuy: toBuy, pence: pence)
    }

    /// How much the people eating like it: a like it names, less a dislike it has, and how often it is cooked.
    private static func liked(_ recipe: Recipe, dish: Dish, in book: MealBook, people: [FamilyProfile]) -> Int {
        let words = Set(GroceryBuilder.key(for: ([recipe.title] + recipe.tags + recipe.ingredients.map(\.name)).joined(separator: " ")).split(separator: " ").map(String.init))
        let likes = people.filter { dish.eaters.isEmpty || dish.eaters.contains($0.id) }.flatMap(\.likes).filter { tag in
            let wanted = GroceryBuilder.key(for: tag.text).split(separator: " ").map(String.init)
            return !wanted.isEmpty && wanted.allSatisfy(words.contains)
        }.count
        let dislikes = MealCheck.warnings(for: dish, in: book, people: people).filter { $0.kind == .dislike }.count
        let cooked = book.plan.meals.flatMap(\.dishes).filter { $0.recipeID == recipe.id }.count
        return likes * 2 - dislikes * 4 + min(cooked, 3)
    }

    // MARK: Leftovers

    /// The meals in a day's week that are leftovers already.
    static func leftoverDinners(inTheWeekOf day: String, _ plan: MealPlan, calendar: Calendar) -> Int {
        guard let date = MealDay.date(day, calendar: calendar) else { return 0 }
        let week = Set(MealDay.week(of: date, calendar: calendar))
        return plan.meals.filter { $0.slot == .dinner && week.contains($0.day) && $0.dishes.contains(where: \.isFromLeftovers) }.count
    }

    private static func leftovers(on day: String, for eaters: [UUID], room: EveningRoom?, in book: MealBook, people: [FamilyProfile],
                                  today: String, hour: Int, now: Date) -> [Candidate] {
        var found: [Candidate] = []
        // One dish is only ever the start of one other.
        let spoken = Set(book.plan.meals.flatMap(\.dishes).compactMap { $0.leftoverOf ?? $0.madeFrom })

        // A meal's worth in the fridge or the freezer.
        for kept in book.pantry.leftovers where kept.much == .enough && !spoken.contains(kept.id) && kept.mayBeEaten(on: day, at: .dinner) {
            let title = kept.frozenOn == nil ? kept.title : String(kept.title.prefix(Dish.maxTitleLength - 18)) + ", from the freezer"
            let dish = Dish(title: title, eaters: eaters, leftoverOf: kept.id)
            if isSafe(dish, in: book, people: people) {
                // The fridge can't wait, and the freezer can.
                found.append(Candidate(pick: "left-\(kept.id.uuidString)", dish: dish, evening: 0, using: kept.frozenOn == nil ? 8 : 1, liked: 0, toBuy: 0, pence: 0))
            }
        }

        // A dish in the last two days that can become this one, cooked bigger or with enough of it left.
        for meal in book.plan.meals where meal.day <= day && (meal.day, meal.slot) < (day, MealSlot.dinner) {
            for source in meal.dishes where !spoken.contains(source.id) && !source.isFromLeftovers {
                guard let cooked = source.recipeID.flatMap({ book.recipe($0) }),
                      LeftoverRules.allows(source, cookedOn: meal.day, at: meal.slot, eatenOn: day, at: .dinner, in: book) else { continue }
                let isStillToCook = meal.day > today || meal.day == today && hour < LeftoverRules.hour(meal.slot) - 2
                let kept = book.pantry.leftover(of: source.id)
                guard isStillToCook || kept?.much == .enough && kept?.frozenOn == nil else { continue }
                for recipe in book.recipes where LeftoverChain.shared(from: cooked, title: source.title, into: recipe) != nil {
                    let dish = Dish(recipeID: recipe.id, title: recipe.title, eaters: eaters, madeFrom: source.id)
                    guard isSafe(dish, in: book, people: people) else { continue }
                    found.append(candidate(recipe, dish: dish, pick: "made-\(source.id.uuidString)-\(recipe.id.uuidString)", on: day, room: room,
                                           extra: kept == nil ? 4 : 9, in: book, people: people, now: now))
                }
                // The same again is for an evening with no time to cook.
                if isStillToCook, room == .busy {
                    let dish = Dish(title: source.title, eaters: eaters, leftoverOf: source.id)
                    if isSafe(dish, in: book, people: people) {
                        found.append(Candidate(pick: "again-\(source.id.uuidString)", dish: dish, evening: 0, using: 2, liked: 0, toBuy: 0, pence: 0))
                    }
                }
            }
        }
        return found
    }
}

extension MealBook {
    /// The lowest price seen for a food in the last week. Nil when none has been.
    func price(of name: String, now: Date) -> Int? {
        let key = GroceryBuilder.key(for: name)
        return prices.filter { $0.itemKey == key && $0.isFresh(at: now) }.map(\.pence).min()
    }

    /// What one dish needs, less what is in.
    private func needs(of dish: Dish, people: [FamilyProfile]) -> [GroceryNeed] {
        guard let day = plan.place(of: dish.id)?.day else { return [] }
        let first = dish.madeFrom.flatMap { plan.place(of: $0)?.day } ?? day
        let days = Array(Set(plan.meals.map(\.day).filter { $0 >= min(first, day) })).sorted()
        return GroceryBuilder.needs(for: plan, days: days, recipes: recipes, portions: portionSizes(people: people), cupboard: Set(cupboard)).toBuy
            .compactMap { $0.only(dish.id) }
    }

    /// Takes what a dish will use off a working copy, so it isn't offered twice.
    mutating func setAside(for dish: Dish, people: [FamilyProfile]) {
        guard countsWhatIsIn, let day = plan.place(of: dish.id)?.day else { return }
        for need in needs(of: dish, people: people) { pantry.take(need.amount, of: PantryFood.key(for: need.name), on: day) }
    }

    /// What is left to buy for a dish on the plan, in a few words, and what isn't being spent.
    func shopping(for dish: Dish, on day: String, people: [FamilyProfile], today: String, now: Date) -> (words: String?, savingPence: Int?) {
        guard countsWhatIsIn, dish.recipeID != nil else { return (nil, nil) }
        var toBuy = 0, saving = 0
        for need in needs(of: dish, people: people) where !PantryFood.assumed.contains(need.key) {
            let split = pantry.covering(need, today: today) { isForAChild($0, people: people) }
            if split.buy != nil {
                toBuy += 1
            } else if split.cover?.needsLook == false {
                // Only a food that is all in saves a pack, and only one with a price is counted.
                saving += price(of: need.name, now: now) ?? 0
            }
        }
        return (toBuy == 0 ? "Everything is in" : toBuy == 1 ? "1 thing to buy" : "\(toBuy) things to buy", saving > 0 ? saving : nil)
    }

    /// Puts the ideas someone kept on the plan, on evenings that still have no dinner.
    public mutating func putOnThePlan(_ ideas: [DinnerIdea]) {
        for idea in ideas where plan.meal(on: idea.day, at: .dinner)?.dishes.isEmpty ?? true {
            // The dinner it is made from has to be there too, on the plan or in the kitchen.
            if let source = idea.dish.madeFrom ?? idea.dish.leftoverOf, plan.dish(source) == nil, pantry.leftover(of: source) == nil {
                var alone = idea.dish
                alone.madeFrom = nil
                guard alone.leftoverOf == nil else { continue }
                plan.add(alone, on: idea.day, at: .dinner)
            } else {
                plan.add(idea.dish, on: idea.day, at: .dinner)
            }
        }
    }

    /// The week's first day, to ask "Anything that needs using up?" once before it is planned.
    public func asksToUseUp(week: String) -> Bool { pantry.isOn && pantry.askedToUseUp != week }
}
