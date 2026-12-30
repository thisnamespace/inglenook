import Foundation

// "What shall we eat?" (asked for by Michael, 30 Dec 2026: "the most annoying bit is making the decisions"). Three
// dinners at most with a reason each, or one picked, or the week. Read and answered by plain code from the family's
// own recipes and favourites, with no brain. The ranking is `DinnerPlanner`'s: there is no second planner here.

/// The last thing on in an evening, to say why a quick dinner was chosen. Read live and never kept.
public struct EveningEnd: Sendable, Hashable {
    public var title: String
    public var end: Date

    public init(title: String, end: Date) {
        self.title = title
        self.end = end
    }

    /// "Swimming ends at 18:00".
    func words(_ calendar: Calendar) -> String { "\(title) ends at \(BriefingBuilder.time(end, calendar))" }
}

extension EveningRules {
    /// A longer title says less than "a busy evening" does.
    static let longestTitle = 32

    /// The last thing on in the part of each day dinner is made and eaten in, where its end says something about dinner.
    /// - Parameter events: only those that may be named on the screen and out loud.
    public static func ends(days: [String], events: [FamilyEvent], calendar: Calendar) -> [String: EveningEnd] {
        var ends: [String: EveningEnd] = [:]
        for day in days {
            guard let start = MealDay.date(day, calendar: calendar),
                  let opens = calendar.date(bySettingHour: from.hour, minute: from.minute, second: 0, of: start),
                  let closes = calendar.date(bySettingHour: until.hour, minute: until.minute, second: 0, of: start) else { continue }
            let last = events.filter { !$0.isAllDay && $0.takesTime && $0.start < closes && $0.end > opens && $0.end <= closes }
                .max { ($0.end, $0.title) < ($1.end, $1.title) }
            guard let last else { continue }
            let title = MealText.oneLine(last.title)
            if !title.isEmpty, title.count <= longestTitle { ends[day] = EveningEnd(title: title, end: last.end) }
        }
        return ends
    }
}

/// A question about what to have, taken only when every word of it is understood.
public enum EatQuestion: Hashable, Sendable {
    /// Three to choose from. Nil is the next evening with no dinner.
    case choose(on: Date?)
    /// "Just pick one".
    case pickOne(on: Date?)
    /// "Pick the week".
    case pickWeek
    /// Three more, in place of the ones just offered.
    case somethingElse

    private static let slots: Set<String> = ["tea", "dinner", "supper"]
    private static let days: Set<String> = ["today", "tonight", "tomorrow", "night", "monday", "tuesday", "wednesday", "thursday", "friday", "saturday",
                                            "sunday"]
    private static let filler: Set<String> = ["on", "for", "the", "our", "a", "something", "one", "us", "me"]
    /// These say it is about food by themselves.
    private static let asking = ["what shall we eat", "what should we eat", "what can we eat", "what could we eat", "what shall i cook", "what should i cook",
                                 "what can i cook", "what could i cook", "what shall we cook", "what should we cook", "what can we cook",
                                 "help me decide what to eat", "help me decide what to cook", "i do not know what to cook", "i do not know what to eat"]
    /// And these need "for tea" or a day after them.
    private static let askingForAMeal = ["what shall we have", "what should we have", "what can we have", "what could we have", "what shall i make",
                                         "what should i make", "what can i make", "what could i make", "what shall we make", "what do we fancy",
                                         "any ideas", "give me ideas", "give me some ideas", "ideas", "help me choose", "help me decide"]
    private static let picking = ["just pick", "just choose", "pick", "choose", "decide", "decide on", "you pick", "you choose"]
    private static let week: Set<String> = [
        "pick the week", "plan the week", "just pick the week", "pick the week for us", "pick the whole week", "plan the whole week", "pick our week",
        "pick the weeks dinners", "pick the weeks meals", "plan the weeks dinners", "plan the weeks meals", "choose the weeks dinners",
        "pick this weeks dinners", "pick this weeks meals", "plan this weeks dinners", "plan this weeks meals", "pick dinners for the week",
        "plan dinners for the week", "pick meals for the week", "plan meals for the week", "what shall we eat this week", "what should we eat this week",
        "what shall we have this week", "what shall we have for dinner this week", "what shall we have for tea this week"
    ]
    /// Only as an answer to dinners just offered: said on their own they could be about anything.
    private static let pickAfter: Set<String> = [
        "just pick one", "pick one", "pick one for me", "pick one for us", "you pick", "you pick one", "you choose", "you choose one", "just choose one",
        "choose one", "choose for me", "choose for us", "surprise me", "surprise us", "you decide", "decide for me", "decide for us", "any of them",
        "any of those", "i do not mind", "whatever", "just pick"
    ]
    private static let moreAfter: Set<String> = [
        "something else", "anything else", "what else", "none of those", "none of them", "none of these", "not those", "not any of those", "three more",
        "give me three more", "some more", "other ideas", "any other ideas", "any others", "different ones", "something different", "more ideas"
    ]

    /// - Parameter afterOffer: dinners were the last thing offered, so "something else" and "you choose" are about them.
    public static func read(_ text: String, afterOffer: Bool, now: Date, calendar: Calendar) -> EatQuestion? {
        guard text.count <= 100 else { return nil }
        let words = text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil).lowercased()
            .replacingOccurrences(of: "\u{2019}", with: "'").replacingOccurrences(of: "don't", with: "do not")
            .replacingOccurrences(of: "dunno", with: "do not know").replacingOccurrences(of: "'", with: "")
            .split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { $0 != "please" }
        let line = words.joined(separator: " ")
        if week.contains(line) { return .pickWeek }
        if afterOffer {
            if pickAfter.contains(line) { return .pickOne(on: nil) }
            if moreAfter.contains(line) { return .somethingElse }
        }
        /// What follows an opening: whether it names a meal, and the day. Nil when it says anything more.
        func rest(after opening: String) -> (hasMeal: Bool, day: Date?)? {
            guard line == opening || line.hasPrefix(opening + " ") else { return nil }
            var left = line.dropFirst(opening.count).split(separator: " ").map(String.init)
            let hasMeal = left.contains(where: slots.contains)
            left.removeAll { slots.contains($0) || filler.contains($0) }
            if left.isEmpty { return (hasMeal, nil) }
            guard left.allSatisfy(days.contains) else { return nil }
            let found = AskDates.ranges(in: left.joined(separator: " "), now: now, calendar: calendar)
            guard found.count == 1, let day = found.first, day.end > now else { return nil }
            return (hasMeal, day.start)
        }
        for opening in asking {
            if let found = rest(after: opening) { return .choose(on: found.day) }
        }
        for opening in askingForAMeal {
            if let found = rest(after: opening), found.hasMeal || (found.day != nil && opening.hasPrefix("what")) { return .choose(on: found.day) }
        }
        // "Pick something for tea", "Choose dinner for Friday".
        for opening in picking {
            if let found = rest(after: opening), found.hasMeal { return .pickOne(on: found.day) }
        }
        return nil
    }
}

/// What is written and said about dinners offered and chosen. The first is said with its reason and the rest by name
/// alone: a list of three read out in full is hard to hold on to.
public enum EatWords {
    /// "tonight", "tomorrow", "on Friday".
    public static func when(_ day: String, now: Date, calendar: Calendar) -> String {
        guard let date = MealDay.date(day, calendar: calendar) else { return "then" }
        let name = DiaryAnswer.dayName(date, now: now, calendar: calendar)
        return name == "today" ? "tonight" : name == "tomorrow" ? name : "on " + name
    }

    /// "Tonight, how about Fish pie? Not had since 4 December. Or Leek pasta, or Chilli."
    /// - Parameter planned: tonight's dinner, when there is one and the offer is for a later day.
    public static func offer(_ ideas: [DinnerIdea], instead planned: String? = nil, now: Date, calendar: Calendar) -> String {
        guard let first = ideas.first else { return "" }
        let when = Self.when(first.day, now: now, calendar: calendar)
        var words = planned.map { "Tonight is \($0). " } ?? ""
        words += when.prefix(1).uppercased() + when.dropFirst() + ", how about \(first.dish.title)?"
        if let reason = first.reason { words += " \(reason)." }
        if first.isUnchecked { words += " " + DinnerIdea.uncheckedWords }
        let others = ideas.dropFirst().map(\.dish.title)
        if !others.isEmpty { words += " Or " + others.joined(separator: ", or ") + "." }
        return words
    }

    /// "Monday, Fish pie. Tuesday, Chilli. Shall I put them on the plan?"
    public static func week(_ ideas: [DinnerIdea]) -> String {
        let days = ideas.map { "\(MealDay.weekday($0.day) ?? $0.day), \($0.dish.title)" }
        return days.joined(separator: ". ") + ". Shall I put \(ideas.count == 1 ? "it" : "them") on the plan?"
    }

    /// "Fish pie is on the plan for tonight.", "4 dinners are on the plan."
    public static func chosen(_ ideas: [DinnerIdea], now: Date, calendar: Calendar) -> String {
        guard let first = ideas.first else { return "Nothing was put on the plan." }
        guard ideas.count == 1 else { return "\(ideas.count) dinners are on the plan." }
        let when = Self.when(first.day, now: now, calendar: calendar)
        return "\(first.dish.title) is on the plan for \(when.hasPrefix("on ") ? String(when.dropFirst(3)) : when)."
    }

    /// "Shall I add 5 things to the shopping list?" Nil when there is nothing to add.
    public static func askToShop(_ count: Int) -> String? {
        count == 0 ? nil : "Shall I add \(things(count)) to the shopping list?"
    }

    public static func things(_ count: Int) -> String { count == 1 ? "1 thing" : "\(count) things" }

    public static let nothingSaved = "There is nothing saved to choose from yet. Add your favourites in Meals: you can paste the whole list."
    public static let nothingFits = "Nothing saved fits that evening. Check who is eating and their allergies, or add more favourites in Meals."
    public static let noMore = "That's everything saved that fits. Ask again to start from the top."
    public static let needsChecking = "I haven't picked one: those left have no recipe to check for an allergy. Choose one yourself, or add its recipe."
    /// Said after a dinner is chosen for someone with an allergy, when nothing was found in it.
    public static let readLabels = "Read the labels for allergies."
    public static let left = "OK, dinner is left as it is."
    public static let which = "Which one? Say its name, or the first one."
    public static let undone = "Taken off the plan again."
    public static let needsTyping = "It has no recipe, so say what to buy for it if you want it on the list."

    /// "Undo", "take it off", said straight after a dinner was chosen.
    public static func asksToUndo(_ text: String) -> Bool {
        let line = text.lowercased().split { !$0.isLetter }.filter { $0 != "please" }.joined(separator: " ")
        return ["undo", "undo that", "undo it", "take it off", "take that off", "take it off the plan", "take that off the plan", "take them off",
                "take them off the plan"].contains(line)
    }
}

/// Dinners just put on the plan, with what was added to the shopping list for them, so one Undo takes it all back. In
/// memory only.
public struct ChosenDinners: Sendable, Equatable {
    public struct Planned: Sendable, Hashable, Identifiable {
        public var id: UUID
        public var title: String
        public var day: String

        public init(id: UUID, title: String, day: String) {
            self.id = id
            self.title = title
            self.day = day
        }
    }

    public internal(set) var dinners: [Planned]
    /// The shopping list before and after what they need went on it. Nil until it has.
    var list: (before: GroceryList, after: GroceryList)?
    /// The recipe made from what someone typed for a dinner that was only a name.
    var recipe: UUID?

    /// None yet, for one about to be made by `MealBook.choose`.
    public init(dinners: [Planned] = []) { self.dinners = dinners }

    public var hasShopped: Bool { list != nil }
    public var days: [String] { Array(Set(dinners.map(\.day))).sorted() }

    public static func == (one: ChosenDinners, other: ChosenDinners) -> Bool {
        one.dinners == other.dinners && one.recipe == other.recipe && one.list?.before == other.list?.before && one.list?.after == other.list?.after
    }
}

extension MealBook {
    /// The next evening with no dinner, today until 9 at night, within a week. Nil when every one has one.
    public func nextDinnerToPlan(now: Date, calendar: Calendar) -> String? {
        let first = calendar.component(.hour, from: now) < 21 ? 0 : 1
        for offset in first..<(first + 7) {
            guard let date = calendar.date(byAdding: .day, value: offset, to: now) else { continue }
            let day = MealDay.stamp(date, calendar: calendar)
            if plan.meal(on: day, at: .dinner)?.dishes.isEmpty ?? true { return day }
        }
        return nil
    }

    /// Whether there is anything to choose a dinner from.
    public var hasDinners: Bool { !recipes.isEmpty || !favourites.isEmpty }

    /// Puts dinners on the plan, on evenings that still have none, and says which went on.
    public mutating func choose(_ ideas: [DinnerIdea]) -> ChosenDinners {
        putOnThePlan(ideas)
        let planned = ideas.filter { plan.dish($0.dish.id) != nil }
        return ChosenDinners(dinners: planned.map { ChosenDinners.Planned(id: $0.dish.id, title: $0.dish.title, day: $0.day) })
    }

    /// The first of them that is only a name, so what it needs has to be asked.
    public func needsShoppingTyped(_ chosen: ChosenDinners) -> ChosenDinners.Planned? {
        chosen.dinners.first { dinner in
            guard let dish = plan.dish(dinner.id) else { return false }
            return dish.recipeID == nil && !dish.isFromLeftovers
        }
    }

    /// Favourites planned on some days that are still only a name, so nothing is bought for them. Not a note such as
    /// "Takeaway", which is meant to buy nothing.
    public func namesOnly(on days: [String]) -> [ChosenDinners.Planned] {
        plan.meals.filter { days.contains($0.day) }.flatMap { meal in
            meal.dishes.filter { $0.recipeID == nil && !$0.isFromLeftovers && favourite(named: $0.title) != nil }
                .map { ChosenDinners.Planned(id: $0.id, title: $0.title, day: meal.day) }
        }
    }

    /// The days to add up so that nothing on the list for another meal is bought short: these, and the days of the
    /// meals the list is already for.
    public func shoppingDays(with days: [String], today: String) -> [String] {
        let already = list.items.filter { $0.fromPlan && !$0.ticked }.flatMap(\.reasons).compactMap { reason -> String? in
            guard case .meal(let day, _, _) = reason else { return nil }
            return day
        }
        return Set(already + days).filter { $0 >= today }.sorted()
    }

    /// What to add to the list for the meals on some days. It only ever adds, or makes an amount bigger: what is on the
    /// list for something else stays (`proposal` says what the plan no longer needs, on its own screen).
    /// - Parameter days: from `shoppingDays`.
    public func toAdd(for days: [String], people: [FamilyProfile], visitors: VisitorBook = .empty, now: Date, calendar: Calendar) -> GroceryProposal {
        var found = proposal(for: days, people: people, visitors: visitors, now: now, calendar: calendar)
        found.diff.remove = []
        return found
    }

    /// Adds it, and remembers how the list was.
    public mutating func shop(_ diff: GroceryDiff, for chosen: inout ChosenDinners, at now: Date = Date()) {
        let before = chosen.list?.before ?? list
        list.apply(diff, at: now)
        chosen.list = (before, list)
    }

    /// What a dinner with only a name needs, as someone typed it: kept as its recipe, so it is asked once. Amounts are
    /// for the people having it, rounded so that nobody goes short.
    public mutating func setShopping(_ text: String, for dinner: ChosenDinners.Planned, chosen: inout ChosenDinners, people: [FamilyProfile],
                                     now: Date = Date()) throws {
        let lines = text.split { $0 == "," || $0 == ";" || $0.isNewline }.joined(separator: "\n")
        guard let dish = plan.dish(dinner.id), let place = plan.place(of: dinner.id) else { return }
        let sizes = portionSizes(people: people)
        let portions = Set(dish.eaters).reduce(0) { $0 + sizes.size(for: $1, at: dish) }
        let recipe = try save(Recipe(title: dish.title, serves: dish.eaters.isEmpty ? 4 : max(1, Int(portions)),
                                     ingredients: IngredientParser.ingredients(from: lines), createdAt: now))
        var cooked = dish
        cooked.recipeID = recipe.id
        plan.set(place.dishes.map { $0.id == dish.id ? cooked : $0 }, on: place.day, at: place.slot)
        chosen.recipe = recipe.id
    }

    /// Undo: the dinners come off the plan and the list goes back, but for anything changed or ticked off since.
    public mutating func takeBack(_ chosen: ChosenDinners) {
        for dinner in chosen.dinners { plan.remove(dish: dinner.id) }
        if let recipe = chosen.recipe { deleteRecipe(recipe) }
        guard let (before, after) = chosen.list else { return }
        let was = Dictionary(before.items.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for item in after.items {
            guard let index = list.items.firstIndex(where: { $0.id == item.id }), list.items[index] == item else { continue }
            if let old = was[item.id] { list.items[index] = old } else { list.items.remove(at: index) }
        }
    }
}

// MARK: The week's shopping, for one shop

extension MealBook {
    /// Puts what the week needs on the list and sends it to one shop, on a tap. A thing the family's rules send
    /// somewhere else, such as meat to the butcher, still goes there: only what has no place of its own, or goes by the
    /// rule for everything else, is moved, and for this shop only.
    public mutating func putTogether(_ diff: GroceryDiff, for shop: ShopID, now: Date = Date()) {
        list.apply(diff, at: now)
        shops.setUsed(shop, true)
        for index in list.items.indices where !list.items[index].ticked && list.items[index].missed == nil {
            let placed = shops.placement(for: list.items[index], prices: prices, at: now)
            let rule = shops.rules.first { $0.id == placed.ruleID }
            guard placed.shop != shop, placed.shop == nil || rule?.subject == .everythingElse else { continue }
            list.items[index].buyAt = shop
        }
    }

    /// The shop to put a week together for: the one most of it goes to already, or the first the family uses.
    public var usualShop: ShopID? {
        if let shop = shops.rule(.everythingElse)?.shops.first(where: shops.shops.contains) { return shop }
        return shops.shops.first
    }
}
