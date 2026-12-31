import InglenookCore
import SwiftUI

// The first recipe and today's first planned dish, opened by name for a shot (`SettingsScreen`).

struct FirstRecipeScreen: View {
    @Environment(AppModel.self) private var model
    var body: some View {
        if let recipe = model.meals.recipesByTitle.first { RecipeEditor(recipeID: recipe.id) }
    }
}

/// The table a pasted list is looked over in, with an invented one.
struct PastedListScreen: View {
    /// A binding of its own, so the way out can close the sheet: a constant one kept it up for ever.
    @State private var shown = true

    var body: some View {
        Color.clear.sheet(isPresented: $shown) {
            DishListSheet(text: "Quick ones:\n- Tomato pasta\n\u{2713} Omelettes (Sam makes these)\nMon: Vegetable curry\n3. Shepherd's pie\nTry the new recipe that Gran sent us for the slow cooker one day") { _ in }
                .talksInFront()
        }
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
