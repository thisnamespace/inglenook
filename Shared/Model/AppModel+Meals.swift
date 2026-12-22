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

    /// The family, as the meal plan knows them: the profiles in Settings, People.
    var mealPeople: [FamilyProfile] { vault.profiles.people }

    /// Changes the meal book and saves it, if anything changed.
    func setMeals(_ change: (inout MealBook) -> Void) {
        var book = vault.meals
        change(&book)
        guard book != vault.meals else { return }
        update { $0.meals = book }
        syncMealsOutside()
    }

    /// Brings the widget's copy of the next few days' meals in line with the plan. The copy holds
    /// meals only at Titles, times and names, and nothing with the briefing off (rule 10).
    func syncMealsOutside() {
        guard state == .unlocked, !isUITest else { return }
        let outside = lockScreenNow
        guard outside != LockScreenStore.load() else { return }
        LockScreenStore.save(outside)
        #if os(iOS)
        WidgetCenter.shared.reloadAllTimelines()
        #endif
    }

    /// The day's meals for Today: this device's person's, or everyone's when none is set.
    func mealLines(on date: Date) -> [MealLine] {
        let person = vault.meals.thisPerson.flatMap { id in mealPeople.contains { $0.id == id } ? id : nil }
        return vault.meals.lines(on: MealDay.stamp(date, calendar: .current), for: person, people: mealPeople)
    }
}
