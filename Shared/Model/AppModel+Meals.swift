import Foundation
import InglenookCore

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
}
