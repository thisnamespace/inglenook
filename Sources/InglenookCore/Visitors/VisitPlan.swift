import Foundation

// Getting ready for a visit: what to buy, what is planned that they can't have, and the meals they could be
// counted in for. Plain code, worked out each time from what the vault holds now, so a dish planned after the
// visit was said is checked too. Nothing changes until the family's tap (`Vault.getReady`).

/// One planned dish while someone is here, checked for them.
public struct VisitDish: Sendable, Hashable, Identifiable {
    public var day: String
    public var slot: MealSlot
    public var title: String
    /// `Dish.id`.
    public var id: UUID
    /// About their allergies, the serious ones first, from the same check the family's meals have (`MealCheck`).
    public var allergies: [MealWarning]
    /// "Gran doesn't have pork: bacon."
    public var avoids: [String]

    /// An allergy found, or a dish with no recipe to check for one of the 14.
    public var isSerious: Bool { allergies.contains(where: \.isSerious) }
}

/// A planned meal they could be counted in for.
public struct VisitMeal: Sendable, Hashable, Identifiable {
    /// `PlannedMeal.id`.
    public var id: String
    public var day: String
    public var slot: MealSlot
    public var title: String
    public var countedIn: Bool
}

public struct VisitPlan: Sendable, Hashable, Identifiable {
    public var visit: Visit
    public var visitor: Visitor
    /// Their things to have in that aren't on the shopping list or always in the cupboard.
    public var toAdd: [String]
    /// What they like that isn't either, to add as well if the family chooses.
    public var alsoLike: [String]
    /// Their things already on the list or bought for this visit, and in the cupboard.
    public var onTheList: [String]
    public var inTheCupboard: [String]
    /// The dishes with something to say about them, an allergy before anything else.
    public var dishes: [VisitDish]
    public var meals: [VisitMeal]

    public var id: Visit.ID { visit.id }

    public var serious: [VisitDish] { dishes.filter(\.isSerious) }

    /// They have an allergy, something is planned, and the check found nothing: said, so silence is never
    /// taken as an all-clear.
    public var nothingFound: Bool { visitor.allergyLine != nil && !meals.isEmpty && serious.isEmpty }

    /// The one warning on home's card: "Allergic to nuts", then the first dish on the plan that isn't safe for them, in
    /// the check's own words, and how many more there are. What is known to be in a dish comes before a dish nobody
    /// could check, whichever meal is sooner. Their page has each of them. Nil with nothing to say.
    public var warning: String? {
        let all = serious.flatMap { dish in dish.allergies.filter(\.isSerious).map { (known: $0.kind == .allergy, words: "\(dish.title). \($0.text)") } }
        let found = (all.filter(\.known) + all.filter { !$0.known }).map(\.words)
        var parts = visitor.allergyLine.map { [$0 + (found.isEmpty ? "" : ".")] } ?? []
        if let first = found.first { parts.append(first) }
        if found.count > 1 { parts.append("\(found.count - 1) more to look at.") }
        return parts.isEmpty ? nil : parts.joined(separator: " ")
    }

    /// What the card's button says it does: "Add oat milk and ginger beer", and past two a number. Nil once it is done,
    /// or with nothing to add.
    public var addWords: String? {
        guard !visit.isReady, let first = toAdd.first.map(PantryFood.inSentence) else { return nil }
        switch toAdd.count {
        case 1: return "Add \(first)"
        case 2: return "Add \(first) and \(PantryFood.inSentence(toAdd[1]))"
        default: return "Add \(first) and \(toAdd.count - 1) more"
        }
    }

    /// Whether there is anything to show for it.
    public var hasSomething: Bool { !toAdd.isEmpty || !dishes.isEmpty || !meals.isEmpty || visitor.allergyLine != nil }

    /// Whether the home day shows it: until it is made ready or put away, and again if a dish planned since
    /// has an allergy warning.
    public var wantsAttention: Bool {
        if !visit.isReady && !visit.isPutAway { return hasSomething }
        return serious.contains { !visit.seenDishes.contains($0.id) }
    }

    public init(visit: Visit, visitor: Visitor, book: MealBook) {
        self.visit = visit
        self.visitor = visitor
        // What was bought for this visit isn't asked for again once it is ticked off.
        let listed = Set(book.list.items.filter { !$0.ticked }.map(\.key) + visit.bought.map(GroceryBuilder.key(for:)))
        let stocked = Set(book.cupboard.map(GroceryBuilder.key(for:)))
        var seen = Set<String>()
        func sorted(_ tags: [ProfileTag]) -> (new: [String], listed: [String], stocked: [String]) {
            var out: (new: [String], listed: [String], stocked: [String]) = ([], [], [])
            for tag in tags {
                let key = GroceryBuilder.key(for: tag.text)
                guard !key.isEmpty, seen.insert(key).inserted else { continue }
                if listed.contains(key) { out.listed.append(tag.text) } else if stocked.contains(key) { out.stocked.append(tag.text) } else { out.new.append(tag.text) }
            }
            return out
        }
        let usual = sorted(visitor.haveIn)
        toAdd = usual.new
        onTheList = usual.listed
        inTheCupboard = usual.stocked
        alsoLike = sorted(visitor.likes).new

        let planned = book.plan.meals.filter { visit.covers($0.day, $0.slot) }
        meals = planned.map { meal in
            VisitMeal(id: meal.id, day: meal.day, slot: meal.slot, title: VisitWords.list(VisitorBook.shared(meal.dishes).map(\.title)),
                      countedIn: visit.eating.contains(meal.id))
        }
        let checked = planned.flatMap { meal in
            meal.dishes.map { VisitCheck.dish($0, on: meal.day, at: meal.slot, for: visitor, in: book) }
        }.filter { !$0.allergies.isEmpty || !$0.avoids.isEmpty }
        dishes = checked.filter(\.isSerious) + checked.filter { !$0.isSerious }
    }
}

/// A visitor's allergies and what they don't eat, against a dish.
enum VisitCheck {
    static func dish(_ dish: Dish, on day: String, at slot: MealSlot, for visitor: Visitor, in book: MealBook) -> VisitDish {
        // As if they were having it: the dish as it stands, and no one's swap.
        var theirs = dish
        theirs.eaters = [visitor.id]
        theirs.swaps = []
        // The family's own check, given their allergies and nothing else, so they are worded as strongly.
        let person = FamilyProfile(id: visitor.id, name: visitor.name, allergies: visitor.allergies)
        let allergies = MealCheck.warnings(for: theirs, in: book, people: [person])
        let ingredients = MealCheck.ingredients(for: visitor.id, at: theirs, in: book)
        let avoids = visitor.avoids.compactMap { tag in
            avoided(tag.text, title: dish.title, ingredients: ingredients?.map(MealCheck.text(of:)), name: visitor.name)
        }
        return VisitDish(day: day, slot: slot, title: dish.title, id: dish.id, allergies: allergies, avoids: avoids)
    }

    private static let filler: Set<String> = ["no", "not", "avoids", "avoid", "without", "any"]

    /// "Gran doesn't have pork: bacon.", for the first thing in the dish they don't have. Nil when nothing is.
    private static func avoided(_ tag: String, title: String, ingredients: [String]?, name: String) -> String? {
        let said = MealText.oneLine(tag).split(separator: " ").drop { filler.contains(MealText.folded(String($0))) }.joined(separator: " ")
        guard !said.isEmpty else { return nil }
        let ways = Diet.named(by: said)
        let wanted = GroceryBuilder.key(for: said).split(separator: " ").map(String.init)
        // "Meat" on its own is what a pescatarian doesn't have, whichever meat it is.
        let diets = ways.union(Diet.named(by: "no \(said)")).union(wanted == ["meat"] ? [.pescatarian] : [])
        let allergens = Allergen.named(by: said)

        func rulesOut(_ food: String, sure: Bool) -> Bool {
            if diets.contains(where: { $0.rulesOut(food) }) { return true }
            // "Vegan" names no one food, so only its own rule counts.
            guard ways.isEmpty else { return false }
            let least: Allergen.Certainty = sure ? .contains : .often
            if Allergen.found(in: food).contains(where: { allergens.contains($0.key) && $0.value >= least }) { return true }
            let words = Set(MealText.folded(food).split(whereSeparator: { !$0.isLetter }).flatMap { [String($0), MealText.singular(String($0))] })
            return wanted.allSatisfy(words.contains)
        }
        // With a recipe to read, the title counts only when it is the food itself.
        guard let food = ingredients?.first(where: { rulesOut($0, sure: false) }) ?? (rulesOut(title, sure: ingredients != nil) ? title : nil) else { return nil }
        return ways.isEmpty ? "\(name) doesn't have \(said): \(food)." : "\(name) is \(said): \(food)."
    }
}

/// What a visitor adds to a day of meals, for the week.
public struct VisitorDayLine: Sendable, Hashable, Identifiable {
    public var id: Visit.ID
    /// "Gran is coming, and is counted in for dinner".
    public var text: String
    public var checkAllergies: Bool
}

extension VisitorBook {
    /// The dishes at a meal that most of the table shares: what a visitor would have.
    static func shared(_ dishes: [Dish]) -> [Dish] {
        // A dish with nobody ticked is for everyone.
        func size(_ dish: Dish) -> Int { dish.eaters.isEmpty ? .max : Set(dish.eaters).count }
        guard let main = dishes.max(by: { size($0) < size($1) }) else { return [] }
        return dishes.filter { Set($0.eaters) == Set(main.eaters) }
    }

    /// The plan with each visitor counted in where the family said so, for adding up the shopping. Only for
    /// that: a visitor is never written into the plan, which is shared with the family and other devices.
    public func countedIn(_ plan: MealPlan, recipes: [Recipe]) -> MealPlan {
        var counted = plan
        for visit in visits where !visit.eating.isEmpty {
            for meal in plan.meals where visit.eating.contains(meal.id) && visit.covers(meal.day) {
                let theirs = Set(Self.shared(meal.dishes).map(\.id))
                let dishes = (counted.meal(on: meal.day, at: meal.slot)?.dishes ?? []).map { dish -> Dish in
                    guard theirs.contains(dish.id), !dish.eaters.contains(visit.visitorID) else { return dish }
                    var copy = dish
                    if dish.eaters.isEmpty {
                        // Cooked as the recipe stands for everyone, so it is that and one more.
                        let serves = dish.recipeID.flatMap { id in recipes.first { $0.id == id }?.serves } ?? 1
                        copy.portions[visit.visitorID] = Double(max(serves, 1)) + PortionSizes.adult
                    }
                    copy.eaters.append(visit.visitorID)
                    return copy
                }
                counted.set(dishes, on: meal.day, at: meal.slot)
            }
        }
        return counted
    }
}

/// The one thing about visitors for the home day.
public enum VisitCard: Sendable, Hashable {
    case ready(VisitPlan)
    case offer(VisitOffer)
}

extension Vault {
    /// How many days before someone comes the home day shows it.
    public static let visitCardDays = 3

    public func visitPlan(_ id: Visit.ID) -> VisitPlan? {
        guard let visit = visitors.visit(id), let visitor = visitors.visitor(visit.visitorID) else { return nil }
        return VisitPlan(visit: visit, visitor: visitor, book: meals)
    }

    /// One card, or none: a visit in the next few days with something to get ready, or else an event that may
    /// be one. An allergy warning goes before anything else.
    /// - Parameter events: the calendar as read now, or empty with Calendars off.
    public func visitCard(events: [FamilyEvent], now: Date, calendar: Calendar) -> VisitCard? {
        guard !visitors.people.isEmpty else { return nil }
        let soon = visitsToShow(now: now, calendar: calendar)
        if let plan = soon.first(where: { !$0.serious.isEmpty }) ?? soon.first { return .ready(plan) }
        return visitOffers(in: events, now: now, calendar: calendar).first.map(VisitCard.offer)
    }

    /// The card for a home without visitors on it: only one with an allergy warning, a dish they can't have
    /// before anything else. Never an offer.
    public func visitWarning(now: Date, calendar: Calendar) -> VisitCard? {
        let soon = visitsToShow(now: now, calendar: calendar).filter(\.hasAllergyWarning)
        return (soon.first { !$0.serious.isEmpty } ?? soon.first).map(VisitCard.ready)
    }

    /// The visits home may say something about, soonest first.
    private func visitsToShow(now: Date, calendar: Calendar) -> [VisitPlan] {
        let today = MealDay.stamp(now, calendar: calendar)
        let last = calendar.date(byAdding: .day, value: Self.visitCardDays, to: now).map { MealDay.stamp($0, calendar: calendar) } ?? today
        return visitors.upcoming(today: today).filter { $0.day <= last }.compactMap { visitPlan($0.id) }
            .filter { plan in
                // Once they are here there is nothing left to get ready, only what they can't have.
                plan.wantsAttention && (plan.visit.day >= today || !plan.serious.isEmpty)
            }
    }

    /// Events that may mean someone is coming, leaving out anything marked Only me.
    public func visitOffers(in events: [FamilyEvent], now: Date, calendar: Calendar) -> [VisitOffer] {
        visitors.offers(in: onlyMe.forOthers(events), family: familyNames, now: now, calendar: calendar)
    }

    /// What could be learned about someone, under the switch in What Inglenook knows.
    public func visitorSuggestions(for id: Visitor.ID, pastEvents: [FamilyEvent] = [], now: Date, calendar: Calendar) -> [VisitorSuggestion] {
        visitors.suggestions(for: id, pastEvents: onlyMe.forOthers(pastEvents), family: familyNames, learning: policy.learning,
                             now: now, calendar: calendar)
    }

    /// A day's line for each visitor in the week of meals. Empty for a day no one is coming.
    public func visitorLines(on day: String) -> [VisitorDayLine] {
        visitors.visits.filter { $0.covers(day) }.sorted { ($0.day, $0.addedAt) < ($1.day, $1.addedAt) }.compactMap { visit in
            guard let plan = visitPlan(visit.id) else { return nil }
            let eating = plan.meals.filter { $0.day == day && $0.countedIn }.sorted { $0.slot < $1.slot }.map { $0.slot.label.lowercased() }
            let what = visit.day == day ? "is coming" : "is here"
            return VisitorDayLine(id: visit.id,
                                  text: "\(plan.visitor.name) \(what)" + (eating.isEmpty ? "" : ", and is counted in for \(VisitWords.list(eating))"),
                                  checkAllergies: plan.serious.contains { $0.day == day })
        }
    }

    /// Every visitor's warnings about one meal, for its own screen.
    public func visitorDishes(on day: String, at slot: MealSlot) -> [VisitDish] {
        visitors.visits.filter { $0.covers(day, slot) }.flatMap { visitPlan($0.id)?.dishes ?? [] }.filter { $0.day == day && $0.slot == slot }
    }

    /// Gets ready for a visit, on the family's tap: the things they left ticked go on the shopping list, and
    /// the meals they chose count one more. What is on the list already is skipped, checked again here.
    ///
    /// The list says only that a thing was added by hand: it is kept in step with other devices and lists, and
    /// visitors stay on this one.
    @discardableResult
    public mutating func getReady(_ id: Visit.ID, adding names: [String], eating: Set<String>, now: Date = Date()) -> [String] {
        guard let plan = visitPlan(id) else { return [] }
        let before = Set(meals.list.items.filter { !$0.ticked }.map(\.key))
        var added: [String] = []
        for name in names {
            let item = GroceryItem(name: name)
            guard !item.name.isEmpty, !before.contains(item.key),
                  !added.contains(where: { GroceryBuilder.key(for: $0) == item.key }) else { continue }
            guard meals.list.add(item.name, reason: .added(by: nil), at: now) != nil else { continue }
            added.append(item.name)
        }
        let offered = Set(plan.meals.map(\.id))
        visitors.change(id) { visit in
            let had = Set(visit.bought.map(GroceryBuilder.key(for:)))
            visit.bought += added.filter { !had.contains(GroceryBuilder.key(for: $0)) }
            visit.eating = eating.intersection(offered)
            visit.isReady = true
            visit.isPutAway = false
            visit.seenDishes = Set(plan.serious.map(\.id))
        }
        return added
    }

    /// Not now: the card goes, and comes back only for an allergy warning about another dish.
    public mutating func putAwayVisit(_ id: Visit.ID) {
        let seen = Set(visitPlan(id)?.serious.map(\.id) ?? [])
        visitors.change(id) { visit in
            visit.isPutAway = true
            visit.seenDishes.formUnion(seen)
        }
    }

    /// Yes to "Is Gran coming on Saturday?".
    @discardableResult
    public mutating func accept(_ offer: VisitOffer, now: Date, calendar: Calendar) throws -> Visit {
        try visitors.coming(offer.visitorID, on: offer.day, until: offer.lastDay, arrives: offer.arrives, now: now, calendar: calendar)
    }
}
