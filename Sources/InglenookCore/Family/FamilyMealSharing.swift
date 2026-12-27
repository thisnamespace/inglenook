import Foundation

// Shared meals in the app (stage 3, D2, switched off in this build): one meal week and one recipe
// book with the family, once both adults switch it on (`FamilySharingChoices.meals`).
//
// Each sync, the app:
// 1. shares what changed on this phone since the last sync (`shareMealChanges`), except what a brain
//    changed under "Allow and tell me", which waits for the user's tap (`mealsHeld`, rule 4);
// 2. syncs (`FamilyState.sync`);
// 3. takes in what the other phones changed (`receiveMeals`), leaving alone what is held and what
//    was changed here while the sync was out, which goes next time.
//
// People travel as family members, never as profiles, so no allergy, portion or note is in any
// record (`FamilyMealPeople`). Each phone checks a dish against the allergies it knows
// (`MealCheck`), as it does for its own dishes.

extension FamilyState {
    /// The parts of a meal book the family shares: recipes, the week and who eats elsewhere. The
    /// baseline keeps only these, so the shopping list, prices and tracking aren't copied again.
    static func shareablePart(of book: MealBook) -> MealBook {
        var part = MealBook(recipes: book.recipes, plan: book.plan)
        part.eatsElsewhere = book.eatsElsewhere
        return part
    }

    /// Record names whose shared form differs between two meal books.
    static func changedMealNames(from old: MealBook, to new: MealBook, people: FamilyMealPeople) -> Set<String> {
        let before = people.items(of: old), after = people.items(of: new)
        return Set(before.keys).union(after.keys).filter { before[$0] != after[$0] }
    }

    /// Before a sync: shares what changed on this phone since the last one, or everything not yet
    /// in the family the first time. Returns why anything was kept back, to be shown.
    @discardableResult
    public mutating func shareMealChanges(_ book: MealBook, people: FamilyMealPeople, now: Date = Date()) -> [String] {
        guard sharing.meals, var replica, replica.phase == .member else { return [] }
        let refused = if let mealsBaseline {
            replica.shareMeals(from: mealsBaseline, to: book, people: people, choices: sharing, except: mealsHeld, now: now)
        } else {
            replica.startSharingMeals(book, people: people, choices: sharing, now: now)
        }
        self.replica = replica
        return refused
    }

    /// After a sync: takes in what the other phones changed.
    /// - Parameters:
    ///   - book: this phone's meal book now.
    ///   - snapshot: the meal book as it was when `shareMealChanges` read it. Anything changed here
    ///     since is left as it is and shared at the next sync.
    public mutating func receiveMeals(into book: inout MealBook, sharedFrom snapshot: MealBook, people: FamilyMealPeople,
                                      now: Date = Date()) {
        guard sharing.meals, let replica, replica.phase == .member else { return }
        let changedMeanwhile = Self.changedMealNames(from: snapshot, to: book, people: people)
        book.receive(from: replica, people: people, keeping: mealsHeld.union(changedMeanwhile), now: now)
        var base = snapshot
        base.receive(from: replica, people: people, keeping: mealsHeld, now: now)
        mealsBaseline = Self.shareablePart(of: base)
    }

    /// A brain changed the meals under "Allow and tell me": what changed waits for the user's tap
    /// before the family sees it (rule 4). Nothing is held while meals aren't shared.
    public mutating func holdMealChanges(from old: MealBook, to new: MealBook, people: FamilyMealPeople) {
        guard sharing.meals, replica?.phase == .member else { return }
        mealsHeld.formUnion(Self.changedMealNames(from: old, to: new, people: people))
    }

    /// How many meals and recipes wait for the user's tap.
    public var heldMealCount: Int { sharing.meals ? mealsHeld.count : 0 }

    /// The user taps Share: what was held goes at the next sync, as it is on this phone now.
    @discardableResult
    public mutating func shareHeldMeals(_ book: MealBook, people: FamilyMealPeople, now: Date = Date()) -> [String] {
        guard sharing.meals, var replica, replica.phase == .member, !mealsHeld.isEmpty else { return [] }
        let refused = replica.shareMeals(named: mealsHeld, from: book, people: people, choices: sharing, now: now)
        self.replica = replica
        mealsHeld = []
        return refused
    }

    /// Switches sharing meals on or off on this phone. Off keeps what the family already has, and
    /// shares nothing more. On again starts afresh: the family's meals are taken as they are, and
    /// this phone's others are added.
    public mutating func setSharingMeals(_ on: Bool) {
        sharing.meals = on
        mealsBaseline = nil
        mealsHeld = []
    }
}
