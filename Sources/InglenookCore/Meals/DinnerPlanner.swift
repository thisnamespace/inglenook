import Foundation

// Dinners from what we have (Michael, 29 Dec 2026): plain code ranks the family's own saved recipes for each empty
// evening, and nothing goes on the plan without a tap. In this order: allergies and safety, which rule a dish
// out; what the evening allows; what needs using; what the family likes, a favourite and one not had in a while
// among them; and last what it costs. No portion is ever set, so a child's is what it always was.
//
// "What shall we eat?" (30 Dec 2026) takes its three from the same ranking, with Use what we have on or off. A
// favourite may be only a name. Then nobody can read what is in it, so for someone with an allergy it comes after
// every dish that was checked, says so, and is never picked for them.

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
    /// Why this one, in a few words: "Not had since 4 December", "Uses the leeks".
    public var reason: String?
    /// Only a name, and someone eating has an allergy or a diet: there is no recipe to check.
    public var isUnchecked = false

    /// Said under one that isn't checked.
    public static let uncheckedWords = "No recipe, so it isn't checked for allergies."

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
        /// Minutes to the table, when known.
        var minutes: Int?
        /// A food in its name that needs using, for a favourite with no recipe.
        var named: String?
        var isFavourite = false
        var isUnchecked = false
    }

    /// A dinner for each of these days with none planned, in order, each allowing for the ones before it. Only dishes
    /// that could be checked: these are picked for the family, so nothing with an allergy left unread.
    /// - Parameters:
    ///   - rooms: how much room each evening has, worked out from the calendar. What the family said comes first.
    ///   - ends: the last thing on in each evening, to say why a quick one was chosen.
    ///   - guests: anyone visiting over dinner, whose allergies count as the family's do.
    ///   - passed: picks not to offer again, by day.
    public static func ideas(for days: [String], in book: MealBook, people: [FamilyProfile], rooms: [String: EveningRoom] = [:],
                             ends: [String: EveningEnd] = [:], guests: VisitorBook = .empty, passed: [String: Set<String>] = [:],
                             now: Date, calendar: Calendar) -> [DinnerIdea] {
        let today = MealDay.stamp(now, calendar: calendar)
        let history = DishHistory(book.plan, before: today)
        var working = settingAsidePlanned(book, people: people, today: today)
        var ideas: [DinnerIdea] = []
        for day in days.sorted() where day >= today && working.plan.meal(on: day, at: .dinner)?.dishes.isEmpty ?? true {
            guard let found = candidates(on: day, in: working, people: people, room: book.evenings[day] ?? rooms[day], guests: guests,
                                         history: history, now: now, calendar: calendar),
                  let best = found.filter({ !$0.isUnchecked && !(passed[day] ?? []).contains($0.pick) }).min(by: comesFirst) else { continue }
            var after = working
            after.plan.add(best.dish, on: day, at: .dinner)
            ideas.append(idea(best, on: day, in: after, people: people, room: book.evenings[day] ?? rooms[day], end: ends[day], history: history,
                              now: now, calendar: calendar))
            after.setAside(for: best.dish, people: people)
            working = after
        }
        return ideas
    }

    /// The best few dinners for one evening, the ones that could be checked first. Empty when nobody is eating here.
    public static func choices(for day: String, most: Int = 3, in book: MealBook, people: [FamilyProfile], room: EveningRoom? = nil,
                               end: EveningEnd? = nil, guests: VisitorBook = .empty, passed: Set<String> = [], now: Date,
                               calendar: Calendar) -> [DinnerIdea] {
        let today = MealDay.stamp(now, calendar: calendar)
        let history = DishHistory(book.plan, before: today), said = book.evenings[day] ?? room
        let working = settingAsidePlanned(book, people: people, today: today)
        guard day >= today, let found = candidates(on: day, in: working, people: people, room: said, guests: guests, history: history,
                                                   now: now, calendar: calendar) else { return [] }
        return found.filter { !passed.contains($0.pick) }.sorted(by: comesFirst).prefix(most).map { one -> DinnerIdea in
            var after = working
            after.plan.add(one.dish, on: day, at: .dinner)
            return idea(one, on: day, in: after, people: people, room: said, end: end, history: history, now: now, calendar: calendar)
        }
    }

    /// What is planned already has first call on what is in.
    private static func settingAsidePlanned(_ book: MealBook, people: [FamilyProfile], today: String) -> MealBook {
        var working = book
        for meal in book.plan.meals where meal.day >= today {
            for dish in meal.dishes where !book.pantry.isTakenOff(dish.id) { working.setAside(for: dish, people: people) }
        }
        return working
    }

    /// Every dinner that could go on one evening. Nil when everyone is somewhere else.
    private static func candidates(on day: String, in book: MealBook, people: [FamilyProfile], room: EveningRoom?, guests: VisitorBook,
                                   history: DishHistory, now: Date, calendar: Calendar) -> [Candidate]? {
        let eaters = book.usualEaters(on: day, at: .dinner, people: people.map(\.id), calendar: calendar)
        guard people.isEmpty || !eaters.isEmpty else { return nil }
        let today = MealDay.stamp(now, calendar: calendar), hour = calendar.component(.hour, from: now)
        var found = recipes(on: day, for: eaters, room: room, in: book, people: people, history: history, now: now)
        found += names(on: day, for: eaters, room: room, in: book, people: people, history: history)
        // Leftovers are for a family that has asked Inglenook to plan with them.
        if book.pantry.isOn, leftoverDinners(inTheWeekOf: day, book.plan, calendar: calendar) < book.pantry.leftoversAWeek {
            found += leftovers(on: day, for: eaters, room: room, in: book, people: people, history: history, today: today, hour: hour, now: now)
        }
        let visiting = guests.visits.filter { $0.covers(day, .dinner) }.compactMap { guests.visitor($0.visitorID) }
        guard !visiting.isEmpty else { return found }
        return found.compactMap { one -> Candidate? in
            var one = one
            for guest in visiting {
                let checked = VisitCheck.dish(one.dish, on: day, at: .dinner, for: guest, in: book)
                if !checked.avoids.isEmpty || checked.allergies.contains(where: { $0.kind == .allergy }) { return nil }
                if checked.allergies.contains(where: { $0.kind == .notChecked }) { one.isUnchecked = true }
            }
            return one
        }
    }

    /// - Parameter after: the book with the dish on the plan.
    private static func idea(_ one: Candidate, on day: String, in after: MealBook, people: [FamilyProfile], room: EveningRoom?, end: EveningEnd?,
                             history: DishHistory, now: Date, calendar: Calendar) -> DinnerIdea {
        let today = MealDay.stamp(now, calendar: calendar)
        let asked = after.shopping(for: one.dish, on: day, people: people, today: today, now: now)
        let uses = after.usesLine(for: one.dish, on: day, today: today, people: people) ?? one.named.map { "Uses the \($0)" }
        return DinnerIdea(day: day, dish: one.dish, pick: one.pick, uses: uses, shopping: asked.words, savingPence: asked.savingPence,
                          reason: uses ?? reason(for: one, room: room, end: end, history: history, today: today, calendar: calendar),
                          isUnchecked: one.isUnchecked)
    }

    /// One reason, the most useful one: a quick dish on a busy evening, then how long it is since it was had.
    private static func reason(for one: Candidate, room: EveningRoom?, end: EveningEnd?, history: DishHistory, today: String, calendar: Calendar) -> String {
        let isQuick = one.minutes.map { $0 <= quick } ?? false
        if isQuick, room == .busy { return end.map { "Quick: \($0.words(calendar))" } ?? "Quick, for a busy evening" }
        let last = history.lastHad(recipe: one.dish.recipeID, title: one.dish.title)
        if let last, (MealDay.days(from: last, to: today) ?? 0) >= MealBook.whileAway { return MealBook.lastHadLine(last, today: today, calendar: calendar) }
        if one.isFavourite { return "A favourite" }
        if isQuick, let minutes = one.minutes { return "Quick, \(minutes) minutes" }
        return MealBook.lastHadLine(last, today: today, calendar: calendar)
    }

    /// The order, after allergies and safety have ruled out what they rule out.
    private static func comesFirst(_ one: Candidate, _ other: Candidate) -> Bool {
        if one.isUnchecked != other.isUnchecked { return other.isUnchecked }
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

    /// The dishes on the plan within a week of a day, before it or after.
    private static func lately(_ day: String, in book: MealBook) -> [Dish] {
        book.plan.meals.filter { abs(MealDay.days(from: $0.day, to: day) ?? apart) < apart }.flatMap(\.dishes)
    }

    private static func recipes(on day: String, for eaters: [UUID], room: EveningRoom?, in book: MealBook, people: [FamilyProfile],
                                history: DishHistory, now: Date) -> [Candidate] {
        let lately = Set(Self.lately(day, in: book).compactMap(\.recipeID))
        return book.recipes.compactMap { recipe in
            guard !lately.contains(recipe.id) else { return nil }
            let dish = Dish(recipeID: recipe.id, title: recipe.title, eaters: eaters)
            guard isSafe(dish, in: book, people: people) else { return nil }
            return candidate(recipe, dish: dish, pick: recipe.id.uuidString, on: day, room: room, extra: 0, in: book, people: people,
                             history: history, now: now)
        }
    }

    /// The favourites with no recipe, only a name.
    private static func names(on day: String, for eaters: [UUID], room: EveningRoom?, in book: MealBook, people: [FamilyProfile],
                              history: DishHistory) -> [Candidate] {
        let named = book.favourites.filter { $0.recipeID == nil }
        guard !named.isEmpty else { return [] }
        let lately = Set(Self.lately(day, in: book).map { DishHistory.key($0.title) }), child = book.isForAChild(eaters, people: people)
        let wanted = book.countsWhatIsIn ? book.pantry.items.filter { $0.wantsUsing(on: day) && $0.mayBeUsed(on: day, byChild: child) } : []
        let table = people.filter { eaters.isEmpty || eaters.contains($0.id) }
        return named.compactMap { favourite -> Candidate? in
            let key = DishHistory.key(favourite.title)
            guard !lately.contains(key) else { return nil }
            let dish = Dish(title: favourite.title, eaters: eaters)
            guard let isUnchecked = unread(dish, in: book, table: table) else { return nil }
            let words = Set(key.split(separator: " ").map(String.init))
            func isIn(_ text: String) -> Bool {
                let all = GroceryBuilder.key(for: text).split(separator: " ").map(String.init)
                return !all.isEmpty && all.allSatisfy(words.contains)
            }
            let using = wanted.first { isIn($0.name) }
            let liked = table.flatMap(\.likes).filter { isIn($0.text) }.count * 2 - table.flatMap(\.dislikes).filter { isIn($0.text) }.count * 4
            // What it would take to buy isn't known, so it comes after one where it is.
            return Candidate(pick: favourite.id.uuidString, dish: dish, evening: fit(minutes: nil, to: room), using: using == nil ? 0 : 3,
                             liked: liked + favouriteScore + waited(history.lastHad(recipe: nil, title: favourite.title), on: day, isFavourite: true),
                             toBuy: Recipe.maxIngredients, pence: nil, named: using.map { PantryFood.inSentence($0.name) }, isFavourite: true,
                             isUnchecked: isUnchecked)
        }
    }

    /// Whether a dish with only a name is one nobody could check for the people eating it. Nil when its name alone says
    /// that someone mustn't have it.
    private static func unread(_ dish: Dish, in book: MealBook, table: [FamilyProfile]) -> Bool? {
        guard !MealCheck.warnings(for: dish, in: book, people: table).contains(where: { $0.kind == .allergy }) else { return nil }
        let words = Set(DishHistory.key(dish.title).split(separator: " ").map(String.init))
        var isUnread = false
        for person in table {
            let allergies = MealCheck.allergies(of: person), diets = Set(person.food.flatMap { Diet.named(by: $0.text) })
            if diets.contains(where: { $0.rulesOut(dish.title) }) { return nil }
            // One outside the 14, such as kiwi, by its own word.
            if allergies.contains(where: { allergy in
                let own = GroceryBuilder.key(for: allergy).split(separator: " ").map(String.init).filter { !allergyWords.contains($0) }
                return !own.isEmpty && own.allSatisfy(words.contains)
            }) { return nil }
            if !allergies.isEmpty || !diets.isEmpty { isUnread = true }
        }
        return isUnread
    }

    private static let allergyWords: Set<String> = ["allergy", "allergic", "to", "intolerance", "intolerant", "free", "no"]

    /// What being a favourite is worth beside a like, which is 2.
    static let favouriteScore = 3

    /// More for a dish the longer it is since it was had: two weeks, four and eight. A favourite that has never been on
    /// the plan counts as four, so a new list isn't left behind the few dishes with a history.
    static func waited(_ last: String?, on day: String, isFavourite: Bool) -> Int {
        guard let last, let days = MealDay.days(from: last, to: day) else { return isFavourite ? 2 : 0 }
        return days >= 56 ? 3 : days >= 28 ? 2 : days >= MealBook.whileAway ? 1 : 0
    }

    private static func candidate(_ recipe: Recipe, dish: Dish, pick: String, on day: String, room: EveningRoom?, extra: Int, in book: MealBook,
                                  people: [FamilyProfile], history: DishHistory, now: Date) -> Candidate {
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
        let isFavourite = book.isFavourite(recipe.id), last = history.lastHad(recipe: recipe.id, title: recipe.title)
        return Candidate(pick: pick, dish: dish, evening: fit(minutes: recipe.minutes, to: room), using: using,
                         liked: liked(recipe, dish: dish, in: book, people: people) + (isFavourite ? favouriteScore : 0)
                             + waited(last, on: day, isFavourite: isFavourite),
                         toBuy: toBuy, pence: pence, minutes: recipe.minutes, isFavourite: isFavourite)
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
                                  history: DishHistory, today: String, hour: Int, now: Date) -> [Candidate] {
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
                                           extra: kept == nil ? 4 : 9, in: book, people: people, history: history, now: now))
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
