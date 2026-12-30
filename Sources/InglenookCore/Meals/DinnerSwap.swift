import Foundation

// Another dinner in place of tonight's, on one tap on Home, with Undo (30 Dec 2026). The dinner comes from
// `DinnerPlanner`, as "What shall we eat?" does: there is no second planner here.

/// A dinner put in another's place, so one Undo puts it back.
public struct DinnerSwap: Sendable, Equatable {
    public let day: String
    public let old: String
    public let new: String
    let before: MealPlan
    let after: MealPlan
}

extension MealBook {
    /// The one dish everyone is having for dinner, which is what can be swapped with a tap. Nil where some have
    /// something else, or a later meal is made from what it leaves.
    public func swappableDinner(on day: String) -> Dish? {
        guard let dishes = plan.meal(on: day, at: .dinner)?.dishes, dishes.count == 1, let dish = dishes.first, dish.swaps.isEmpty,
              !plan.meals.contains(where: { $0.dishes.contains { $0.leftoverOf == dish.id || $0.madeFrom == dish.id } }) else { return nil }
        return dish
    }

    /// What `DinnerPlanner` would offer it as, to pass over it.
    public func picks(of dish: Dish) -> Set<String> {
        var picks = Set([dish.recipeID?.uuidString, favourite(named: dish.title)?.id.uuidString].compactMap { $0 })
        for recipe in recipes where recipe.title == dish.title { picks.insert(recipe.id.uuidString) }
        return picks
    }

    /// As it would be with this dish not planned, so that whoever was having it needs a dinner, and what it uses is in
    /// again.
    public func without(_ dish: Dish) -> MealBook {
        var book = self
        book.plan.remove(dish: dish.id)
        return book
    }

    /// Puts another dinner in its place. Nil, and nothing changed, where it can't be.
    public mutating func swapDinner(for idea: DinnerIdea) -> DinnerSwap? {
        guard let old = swappableDinner(on: idea.day) else { return nil }
        var book = self
        book.plan.remove(dish: old.id)
        book.putOnThePlan([idea])
        guard book.plan.dish(idea.dish.id) != nil else { return nil }
        let swap = DinnerSwap(day: idea.day, old: old.title, new: idea.dish.title, before: plan, after: book.plan)
        self = book
        return swap
    }

    /// Undo: the old dinner is back. Anything else changed on the plan since stays.
    public mutating func takeBack(_ swap: DinnerSwap) {
        if plan == swap.after {
            plan = swap.before
        } else {
            plan.set(swap.before.meal(on: swap.day, at: .dinner)?.dishes ?? [], on: swap.day, at: .dinner)
        }
    }

    /// Tonight's dinner as Home shows it, or nil with none planned.
    /// - Parameter isMorning: there is still time to take something out of the freezer.
    public func homeDinner(on day: String, people: [FamilyProfile], isMorning: Bool) -> HomeDinner? {
        guard let first = plan.meal(on: day, at: .dinner)?.dishes.first else { return nil }
        let uses = usesLine(for: first, on: day, today: day, people: people)
        return HomeDinner(title: first.title, note: uses == "From the freezer" && isMorning ? "Out of the freezer by lunch" : uses, canSwap: swappableDinner(on: day) != nil)
    }
}
