import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md). Step 2: the recipe book. Recipes are
// the family's own entries, kept in the vault and listed here and in What Inglenook knows (rule 6).
// Function first: these screens use the plainest patterns, and the design is reviewed once the
// rest is built (Michael, 22 Dec 2026).

/// Settings, Meals.
struct MealsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let people = model.mealPeople
        Form {
            Section {
                NavigationLink("This week's meals") { MealWeekView() }
            } footer: {
                FooterText("Who is eating what, for every meal of the week. Once there is a recipe or a meal, today's meals show on Today.")
            }

            Section {
                NavigationLink {
                    GroceryListView()
                } label: {
                    ValueRow("Shopping list", value: model.meals.list.summary)
                }
                NavigationLink {
                    OutsideListsView()
                } label: {
                    let on = model.meals.outsideLists.filter { $0.access != .off }
                    ValueRow("Add by voice", value: on.isEmpty ? "Off" : on.map(\.kind.label).joined(separator: ", "))
                }
            } footer: {
                FooterText("One list for everything: what the meals need, and anything you add. Add by voice keeps it in step with a Reminders list, for Siri, or with Alexa's list through Home Assistant.")
            }

            Section {
                NavigationLink {
                    RecipesView()
                } label: {
                    ValueRow("Recipes", value: RecipesView.count(model.meals.recipes.count))
                }
            } footer: {
                FooterText("What the family cooks. Kept in Inglenook's vault on this device, and in an encrypted copy if you make one.")
            }

            Section {
                NavigationLink {
                    TrackingSettingsView()
                } label: {
                    let on = model.mealPeople.filter { !model.meals.tracking.tracking(for: $0).isOff }.count
                    ValueRow("Tracking", value: on == 0 ? "Off" : on == 1 ? "1 person" : "\(on) people")
                }
            } footer: {
                FooterText("Off for everyone until switched on. Variety, good sources of vitamins and minerals, or figures such as fibre and calories, for each person who wants them.")
            }

            Section {
                NavigationLink {
                    FoodLabelsView()
                } label: {
                    let count = model.meals.labels.count
                    ValueRow("Food labels", value: count > 0 ? String(count) : model.foodLabelsOn ? "On" : "Off")
                }
            } footer: {
                FooterText("What is on a packet, by its barcode, from Open Food Facts: its figures, allergens and brand. Off until switched on.")
            }

            Section {
                NavigationLink {
                    ShopsSettingsView()
                } label: {
                    ValueRow("Shops", value: model.meals.shops.shops.isEmpty ? "None" : String(model.meals.shops.shops.count))
                }
            } footer: {
                FooterText("Where you shop, and which kinds of item come from where. The list then splits into a list for each shop.")
            }

            PortionsSection()

            if !people.isEmpty {
                Section {
                    Picker("This device is", selection: Binding(
                        get: { model.meals.thisPerson.flatMap { id in people.contains { $0.id == id } ? id : nil } },
                        set: { person in model.setMeals { $0.thisPerson = person } })) {
                        Text("Everyone's").tag(UUID?.none)
                        ForEach(people) { person in
                            Text("\(person.name)'s").tag(UUID?.some(person.id))
                        }
                    }
                } footer: {
                    FooterText("Today shows this person's meals, with a mark beside the ones they share. Everyone's shows every dish.")
                }
            }
        }
        .navigationTitle("Meals")
    }
}

/// The recipe book: every recipe by name, with a way to add one.
struct RecipesView: View {
    @Environment(AppModel.self) private var model

    static func count(_ recipes: Int) -> String {
        switch recipes {
        case 0: "None"
        case 1: "1 recipe"
        default: "\(recipes) recipes"
        }
    }

    var body: some View {
        let recipes = model.meals.recipesByTitle
        Form {
            Section {
                NavigationLink("Add a recipe") { RecipeEditor(recipeID: nil) }
            }
            Section {
                if recipes.isEmpty {
                    Text("No recipes yet")
                }
                ForEach(recipes) { recipe in
                    NavigationLink {
                        RecipeEditor(recipeID: recipe.id)
                    } label: {
                        RecipeRow(recipe: recipe)
                    }
                }
                .onDelete { offsets in
                    for index in offsets where recipes.indices.contains(index) { model.deleteRecipe(recipes[index].id) }
                }
            } header: {
                Text("Recipes")
            } footer: {
                FooterText("Tap a recipe to change or delete it.")
            }
        }
        .navigationTitle("Recipes")
    }
}

/// A recipe's name, with how many it serves and how long it takes.
struct RecipeRow: View {
    let recipe: Recipe

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(recipe.title)
            Text(summary)
                .font(.footnote)
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }

    private var summary: String {
        var parts = ["Serves \(recipe.serves)"]
        if let minutes = recipe.minutes { parts.append("\(minutes) minutes") }
        parts.append(recipe.ingredients.count == 1 ? "1 ingredient" : "\(recipe.ingredients.count) ingredients")
        return parts.joined(separator: ", ")
    }
}

/// Adds a recipe, or changes or deletes one. Ingredients and steps are typed or pasted one to a
/// line, and plain code reads each ingredient's amount, unit and food.
struct RecipeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let recipeID: UUID?
    /// The form as it was left when Inglenook locked, to carry on from.
    var resuming: KeptRecipe?

    @State private var loaded = false
    @State private var title = ""
    @State private var serves = 4
    @State private var minutes = ""
    @State private var ingredients = ""
    @State private var steps = ""
    @State private var tags = ""
    @State private var error: String?
    @State private var confirmingDelete = false

    private var saved: Recipe? { recipeID.flatMap { model.meals.recipe($0) } }
    private var read: [Ingredient] { IngredientParser.ingredients(from: ingredients) }

    var body: some View {
        let read = read
        Form {
            Section {
                TextField("Name", text: $title)
                    .accessibilityLabel("Recipe name")
                Stepper("Serves \(serves)", value: $serves, in: 1...Recipe.maxServes)
                TextField("Minutes to make", text: $minutes)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    #endif
            } footer: {
                FooterText("Serves is in adult portions. A child's portion counts as half.")
            }

            Section {
                TextEditor(text: $ingredients)
                    .frame(minHeight: 140)
                    .accessibilityLabel("Ingredients, one on each line")
            } header: {
                Text("Ingredients")
            } footer: {
                FooterText("One on each line, such as \"400 g mince\" or \"2 onions, chopped\". You can paste a whole list.")
            }

            if !read.isEmpty {
                Section {
                    ForEach(read) { ingredient in
                        Text(ingredient.line)
                    }
                } header: {
                    Text(read.count == 1 ? "Read as 1 ingredient" : "Read as \(read.count) ingredients")
                } footer: {
                    FooterText("How Inglenook read each line. Change a line above if one is wrong.")
                }
            }

            Section {
                TextEditor(text: $steps)
                    .frame(minHeight: 140)
                    .accessibilityLabel("Steps, one on each line")
            } header: {
                Text("Steps")
            } footer: {
                FooterText("One step on each line. Leave it empty if you know the recipe.")
            }

            Section {
                TextField("Tags, such as quick, vegetarian", text: $tags)
                    .accessibilityLabel("Tags, separated by commas")
            } footer: {
                if let saved {
                    FooterText("\(saved.source.label). \(saved.createdAt.formatted(date: .long, time: .omitted)).")
                }
            }

            Section {
                Button("Save recipe") { save() }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || read.isEmpty)
                if let error {
                    Text(error)
                }
            }

            if saved != nil {
                Section {
                    Button("Delete recipe", role: .destructive) { confirmingDelete = true }
                } footer: {
                    FooterText("Meals planned from it stay on the plan, with nothing to buy.")
                }
            }
        }
        // The ingredients and steps boxes take Return as a new line, so scrolling puts the keyboard away.
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(recipeID == nil ? "New recipe" : "Recipe")
        .onAppear(perform: load)
        // A lock keeps the form as typed, to open again after Face ID (Michael's decision, 23 Dec 2026).
        .keepsPlaceOnLock { place in
            place.form = .recipe(KeptRecipe(recipeID: recipeID, title: title, serves: serves, minutes: minutes,
                                            ingredients: ingredients, steps: steps, tags: tags))
        }
        .confirmationDialog("Delete this recipe?", isPresented: $confirmingDelete, titleVisibility: .visible) {
            Button("Delete recipe", role: .destructive) {
                if let recipeID { model.deleteRecipe(recipeID) }
                dismiss()
            }
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let resuming {
            title = resuming.title
            serves = resuming.serves
            minutes = resuming.minutes
            ingredients = resuming.ingredients
            steps = resuming.steps
            tags = resuming.tags
            return
        }
        guard let saved else { return }
        title = saved.title
        serves = saved.serves
        minutes = saved.minutes.map(String.init) ?? ""
        ingredients = saved.ingredients.map(\.line).joined(separator: "\n")
        steps = saved.steps.joined(separator: "\n")
        tags = saved.tags.joined(separator: ", ")
    }

    private func save() {
        // A line that reads as the same food as before keeps its id and brand.
        var before = Dictionary(grouping: saved?.ingredients ?? [], by: { GroceryBuilder.key(for: $0.name) })
        let lines = read.map { line in
            var ingredient = line
            let key = GroceryBuilder.key(for: line.name)
            if let old = before[key]?.first {
                ingredient.id = old.id
                ingredient.brand = old.brand
                before[key]?.removeFirst()
            }
            return ingredient
        }
        var recipe = saved ?? Recipe(title: title)
        recipe.title = title
        recipe.serves = serves
        recipe.minutes = Int(minutes.trimmingCharacters(in: .whitespaces))
        recipe.ingredients = lines
        recipe.steps = steps.split(whereSeparator: \.isNewline).map(String.init)
        recipe.tags = tags.split(separator: ",").map(String.init)
        if let message = model.saveRecipe(recipe) {
            error = message
        } else {
            dismiss()
        }
    }
}
