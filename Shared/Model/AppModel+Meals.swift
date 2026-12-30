import Foundation
import InglenookCore
#if os(iOS)
import WidgetKit
#endif

// Meals and groceries (roadmap 2.14): the recipe book, kept in the vault. Plain code, no brain.
extension AppModel {
    var meals: MealBook { vault.meals }

    /// Saves a recipe to the book. Returns what to tell the user when it can't be saved, or nil.
    @discardableResult
    func saveRecipe(_ recipe: Recipe) -> String? {
        var book = vault.meals
        do {
            try book.save(recipe)
        } catch let error as RecipeError {
            return error.message
        } catch let error as MealBook.BookError {
            return error.message
        } catch {
            return "That recipe couldn't be saved."
        }
        update { $0.meals = book }
        return nil
    }

    /// Deletes a recipe on the user's own tap. Meals planned from it stay as notes.
    func deleteRecipe(_ id: UUID) {
        update { $0.meals.deleteRecipe(id) }
    }

    /// The family, as the meal plan knows them: the profiles in Settings, People and invites.
    var mealPeople: [FamilyProfile] { vault.profiles.people }

    /// Changes the meal book and saves it, if anything changed.
    func setMeals(_ change: (inout MealBook) -> Void) {
        var book = vault.meals
        change(&book)
        // What was just ticked off the list is probably in, with Use what we have on.
        book.noticeBought(since: vault.meals.list, now: Date(), calendar: .current)
        guard book != vault.meals else { return }
        update { $0.takeMeals(book, now: Date(), calendar: .current) }
        syncMealsOutside()
    }

    /// Brings the widget's copy of the next few days' meals in line with the plan. The copy holds
    /// meals only at Titles, times and names, and nothing with the briefing off (rule 10).
    func syncMealsOutside() {
        syncLockScreenFile()
    }

    /// The day's meals for Today: this device's person's, or everyone's when none is set.
    func mealLines(on date: Date) -> [MealLine] {
        let person = vault.meals.thisPerson.flatMap { id in mealPeople.contains { $0.id == id } ? id : nil }
        return vault.meals.lines(on: MealDay.stamp(date, calendar: .current), for: person, people: mealPeople)
    }
}

// MARK: - A brain's meal proposals (step 10). Reached only after `ActionValidator` (rule 4).

extension AppModel {
    /// The card for a meal proposal, or why it can't be shown. A planned dish is checked against
    /// the eaters' allergies by plain code, and the card says what that found.
    func mealProposal(_ action: ProposedAction, askedBy who: String) -> Result<String, PastedRefusal> {
        do {
            if action.tool == MealProposal.shopTool {
                return .success(MealProposal.shoppingSentence(try MealProposal.shopping(from: action.arguments)))
            }
            if action.tool == MealProposal.planTool {
                let plan = try MealProposal.plan(from: action.arguments, book: vault.meals, profiles: vault.profiles,
                                                 now: Date(), calendar: .current)
                return .success(MealProposal.sentence(for: plan, profiles: vault.profiles, calendar: .current) + mealWarning(plan.dish))
            }
            let recipe = try MealProposal.recipe(from: action.arguments, by: nil)
            let count = recipe.ingredients.count
            return .success("Save recipe: \(ProposalSentence.clean(recipe.title)), with \(count) \(count == 1 ? "ingredient" : "ingredients")")
        } catch let problem as MealProposal.Problem {
            return .failure(PastedRefusal("\(who) \(problem.reason)"))
        } catch {
            return .failure(PastedRefusal("\(who) sent a meal Inglenook can't read"))
        }
    }

    /// What the allergy check found for a dish, to follow its sentence. Empty only when no one
    /// eating it has an allergy: otherwise it says what was found, or that nothing found isn't safe.
    private func mealWarning(_ dish: Dish) -> String {
        MealCheck.summary(for: dish, in: vault.meals, people: mealPeople).map { ". " + $0 } ?? ""
    }

    /// Puts a proposed dish on the plan, saves a proposed recipe, or adds to the shopping list.
    func performMeal(_ action: ProposedAction, by: String?) throws -> (message: String, undo: UndoStep?) {
        // A meal shared with the family waits for the user's tap before the family sees a brain's change.
        let before = vault.meals
        defer { holdFamilyMeals(from: before) }
        do {
            if action.tool == MealProposal.shopTool {
                let names = try MealProposal.shopping(from: action.arguments)
                var outcome: (added: [UUID], already: [String]) = ([], [])
                setMeals { outcome = $0.list.add(names, reason: .ask) }
                return (ShoppingWords.done(added: outcome.added.count, already: outcome.already),
                        outcome.added.isEmpty ? nil : .removeGroceryItems(ids: outcome.added))
            }
            if action.tool == MealProposal.planTool {
                let plan = try MealProposal.plan(from: action.arguments, book: vault.meals, profiles: vault.profiles,
                                                 now: Date(), calendar: .current)
                setMeals { $0.plan.add(plan.dish, on: plan.day, at: plan.slot) }
                let sentence = MealProposal.sentence(for: plan, profiles: vault.profiles, calendar: .current)
                return ("Planned" + sentence.dropFirst(4) + mealWarning(plan.dish), .removeDish(id: plan.dish.id))
            }
            let recipe = try MealProposal.recipe(from: action.arguments, by: by)
            if let problem = saveRecipe(recipe) { throw DeviceSourceError.invalid(problem) }
            return ("Saved the recipe \(recipe.title)", .deleteRecipe(id: recipe.id))
        } catch let problem as MealProposal.Problem {
            throw DeviceSourceError.invalid("The brain \(problem.reason).")
        }
    }
}
