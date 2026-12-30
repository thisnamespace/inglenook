import Foundation

// Lunches from leftovers (Michael, 30 Dec 2026), by the rules leftovers have always had (`Leftovers.swift`): two days
// in the fridge, rice within one, reheated once, allergens carried, a child's portion never cut. Plain code offers
// and a person chooses. They don't count towards the most dinners of leftovers in a week.

/// A lunch offered for one day.
public struct LunchIdea: Sendable, Hashable, Identifiable {
    public var day: String
    public var dish: Dish
    /// "Uses Monday's cottage pie".
    public var uses: String?
    public var notes: [LunchNote]
    /// Its dinner is still to be cooked, so that one is cooked bigger for it.
    public var cooksMore: Bool

    /// The same each time it is worked out: one still to cook is the only one that day, and its dish may be new.
    public var id: String { "\(day)-\(cooksMore ? dish.title : dish.leftoverOf?.uuidString ?? "")" }
}

public enum LunchPlanner {
    /// The lunches for these days that leftovers would make, and the next person to ask "Can lunch be heated there?"
    /// - Parameters:
    ///   - dinners: dinners offered beside them and not on the plan yet. They have first call on what is left.
    ///   - only: one leftover to find a lunch for, and nothing still to be cooked.
    public static func plan(for days: [String], in book: MealBook, people: [FamilyProfile], beside dinners: [DinnerIdea] = [], only: UUID? = nil,
                            now: Date, calendar: Calendar) -> (ideas: [LunchIdea], ask: FamilyProfile?) {
        guard book.pantry.isOn, book.pantry.lunches.isOn else { return ([], nil) }
        let today = MealDay.stamp(now, calendar: calendar), hour = calendar.component(.hour, from: now)
        var working = book, ideas: [LunchIdea] = [], ask: [FamilyProfile] = []
        working.putOnThePlan(dinners)

        func offer(_ source: UUID, title: String, holdsRice: Bool, onlyOne: Bool, cooksMore: Bool, on day: String) {
            let found = working.lunchEaters(of: source, title: title, holdsRice: holdsRice, onlyOne: onlyOne, on: day, people: people, calendar: calendar)
            for person in found.ask where !ask.contains(where: { $0.id == person.id }) { ask.append(person) }
            guard let eaters = found.eaters else { return }
            let dish = Dish(title: title, eaters: eaters, leftoverOf: source)
            working.plan.add(dish, on: day, at: .lunch)
            ideas.append(LunchIdea(day: day, dish: dish, uses: working.usesLine(for: dish, on: day, today: today, people: people),
                                   notes: working.lunchNotes(for: dish, on: day, at: .lunch, people: people, calendar: calendar), cooksMore: cooksMore))
        }

        for day in days.sorted() where day > today || day == today && hour < LeftoverRules.hour(.lunch) {
            // From the fridge, the first cooked first. The freezer can wait.
            let kept = working.pantry.leftovers.filter { $0.frozenOn == nil && (only == nil || $0.id == only) }.sorted { ($0.day, $0.title) < ($1.day, $1.title) }
            for leftover in kept where !working.isSpokenFor(leftover.id) && leftover.mayBeEaten(on: day, at: .lunch) {
                offer(leftover.id, title: leftover.title, holdsRice: leftover.holdsRice, onlyOne: leftover.much == .some, cooksMore: false, on: day)
            }
            guard only == nil, !ideas.contains(where: { $0.day == day }) else { continue }
            // The dinner of the day before, cooked bigger, where it is still to cook.
            let before = working.plan.meals.first { meal in
                meal.slot == .dinner && MealDay.days(from: meal.day, to: day) == 1
                    && (meal.day > today || meal.day == today && hour < LeftoverRules.hour(.dinner) - 2)
            }
            guard let before, let source = before.dishes.first(where: { dish in
                dish.recipeID != nil && !working.isSpokenFor(dish.id)
                    && LeftoverRules.allows(dish, cookedOn: before.day, at: .dinner, eatenOn: day, at: .lunch, in: working)
            }) else { continue }
            let holdsRice = LeftoverRules.holdsRice(title: source.title, ingredients: working.everything(in: source))
            offer(source.id, title: source.title, holdsRice: holdsRice, onlyOne: false, cooksMore: true, on: day)
        }
        return (ideas, ask.first)
    }
}

/// A use for what was just left over, offered after dinner.
public struct LeftoverUse: Sendable, Hashable, Identifiable {
    public var day: String
    public var slot: MealSlot
    public var dish: Dish
    public var notes: [LunchNote]

    public var id: String { "\(day)/\(slot.rawValue)" }
    /// "Tuesday's lunch".
    public var when: String { "\(MealDay.weekday(day) ?? "The next day")'s \(slot.label.lowercased())" }
}

extension MealBook {
    /// Whether a meal on the plan is to be made from a dish's leftovers. They only ever do for one.
    func isSpokenFor(_ dish: UUID) -> Bool { plan.meals.contains { $0.dishes.contains { $0.leftoverOf == dish || $0.madeFrom == dish } } }

    /// Who a leftover could be lunch for: nobody down for another lunch, nobody who mustn't have it, and nobody who
    /// couldn't eat it safely where they are. When nobody has said how one of them eats it, they are in `ask`.
    /// - Parameter onlyOne: there is some and not a meal for everyone. It goes to one adult, since it can't be told
    ///   that it is a child's whole portion.
    func lunchEaters(of source: UUID, title: String, holdsRice: Bool, onlyOne: Bool, on day: String, people: [FamilyProfile],
                     calendar: Calendar) -> (eaters: [UUID]?, ask: [FamilyProfile]) {
        let planned = plan.meal(on: day, at: .lunch)
        // With no profiles yet there is nobody to name, and lunch is at home.
        if people.isEmpty { return (planned == nil ? [UUID]() : nil, []) }
        // A dish with nobody named is everyone's lunch.
        if planned?.dishes.contains(where: \.eaters.isEmpty) == true { return (nil, []) }
        var eaters: [UUID] = [], ask: [FamilyProfile] = []
        for person in people where planned?.eaters.contains(person.id) != true && !(onlyOne && person.stage == .child) {
            let theirs = Dish(title: title, eaters: [person.id], leftoverOf: source)
            guard !MealCheck.warnings(for: theirs, in: self, people: people).contains(where: { $0.kind != .notKnown }) else { continue }
            if let place = lunchPlace(of: person.id, on: day, calendar: calendar) {
                if place.way(holdsRice: holdsRice, isFrozen: false) != nil { eaters.append(person.id) }
            } else if !pantry.lunches.isSkipped(person.id) {
                ask.append(person)
            }
        }
        if onlyOne, let first = eaters.first { return ([first], []) }
        return (eaters.isEmpty ? nil : eaters, ask)
    }

    /// Puts the lunches someone kept on the plan, where what they are made from is still there and not used.
    public mutating func putLunchesOnThePlan(_ ideas: [LunchIdea]) {
        for idea in ideas { putOnThePlan(idea.dish, on: idea.day, at: .lunch) }
    }

    /// Puts what was left on the plan for the meal chosen.
    public mutating func use(_ chosen: LeftoverUse) { putOnThePlan(chosen.dish, on: chosen.day, at: chosen.slot) }

    private mutating func putOnThePlan(_ dish: Dish, on day: String, at slot: MealSlot) {
        guard let source = dish.leftoverOf, !isSpokenFor(source), plan.dish(source) != nil || pantry.leftover(of: source) != nil else { return }
        let planned = plan.meal(on: day, at: slot)
        var dish = dish
        if dish.eaters.isEmpty {
            guard planned == nil else { return }
        } else {
            // Someone given another dish meanwhile keeps that one.
            dish.eaters.removeAll { planned?.eaters.contains($0) == true }
            guard !dish.eaters.isEmpty else { return }
        }
        plan.add(dish, on: day, at: slot)
    }

    /// What a leftover in the fridge could be: a lunch first, and a dinner too when there is enough for one, a free
    /// evening, and the week hasn't had its most.
    public func nextUses(of leftover: UUID, people: [FamilyProfile], now: Date, calendar: Calendar) -> (uses: [LeftoverUse], ask: FamilyProfile?) {
        guard pantry.isOn, let kept = pantry.leftover(of: leftover), kept.frozenOn == nil, !isSpokenFor(leftover) else { return ([], nil) }
        let today = MealDay.stamp(now, calendar: calendar), hour = calendar.component(.hour, from: now)
        let days = (0...2).compactMap { ahead in calendar.date(byAdding: .day, value: ahead, to: now).map { MealDay.stamp($0, calendar: calendar) } }
        let lunches = LunchPlanner.plan(for: days, in: self, people: people, only: leftover, now: now, calendar: calendar)
        var uses = lunches.ideas.map { LeftoverUse(day: $0.day, slot: .lunch, dish: $0.dish, notes: $0.notes) }
        guard kept.much == .enough else { return (uses, lunches.ask) }
        for day in days where day > today || hour < LeftoverRules.hour(.dinner) {
            guard plan.meal(on: day, at: .dinner)?.dishes.isEmpty ?? true, kept.mayBeEaten(on: day, at: .dinner),
                  DinnerPlanner.leftoverDinners(inTheWeekOf: day, plan, calendar: calendar) < pantry.leftoversAWeek else { continue }
            let eaters = usualEaters(on: day, at: .dinner, people: people.map(\.id), calendar: calendar)
            let dish = Dish(title: kept.title, eaters: eaters, leftoverOf: leftover)
            guard people.isEmpty || !eaters.isEmpty, DinnerPlanner.isSafe(dish, in: self, people: people) else { continue }
            uses.append(LeftoverUse(day: day, slot: .dinner, dish: dish, notes: []))
            break
        }
        return (uses, lunches.ask)
    }

    /// The meal a leftover is down for, or nil.
    public func plannedUse(of leftover: UUID) -> LeftoverUse? {
        for meal in plan.meals {
            if let dish = meal.dishes.first(where: { $0.leftoverOf == leftover || $0.madeFrom == leftover }) {
                return LeftoverUse(day: meal.day, slot: meal.slot, dish: dish, notes: [])
            }
        }
        return nil
    }

    /// The one adult's lunch that "Some" still covers, so it isn't cooked afresh: the first planned from the dish.
    func lunchStillCovered(by source: UUID, from day: String, people: [FamilyProfile]) -> UUID? {
        let adults = Set(people.filter { $0.stage != .child }.map(\.id))
        for meal in plan.meals where meal.slot == .lunch && meal.day >= day {
            if let dish = meal.dishes.first(where: { $0.leftoverOf == source }) {
                return dish.eaters.count == 1 && adults.isSuperset(of: dish.eaters) ? dish.id : nil
            }
        }
        return nil
    }
}
