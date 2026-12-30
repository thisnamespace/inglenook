import InglenookCore
import SwiftUI

// The first recipe and today's first planned dish, opened by name for a shot (`SettingsScreen`).

struct FirstRecipeScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let recipe = model.meals.recipesByTitle.first { RecipeEditor(recipeID: recipe.id) }
    }
}

struct FirstDishScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        let day = MealDay.stamp(Date(), calendar: .current)
        if let meal = model.meals.plan.meals(on: day).first(where: { $0.dishes.contains { $0.recipeID != nil } }),
           let dish = meal.dishes.first(where: { $0.recipeID != nil }) {
            DishEditor(day: day, slot: meal.slot, dishID: dish.id)
        }
    }
}
