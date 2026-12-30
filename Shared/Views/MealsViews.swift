import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md). Step 2: the recipe book. Recipes are
// the family's own entries, kept in the vault and listed here and in What Inglenook knows (rule 6).
// Built function first (Michael, 22 Dec 2026), then given the design pass of 23 Dec 2026: a
// sentence under each row with the rest behind "How this works", and forms with Cancel and Save.

/// Settings, Meals.
struct MealsSettingsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let people = model.mealPeople
        Form {
            Section {
                NavigationLink {
                    MealWeekView()
                } label: {
                    SettingsRow("This week's meals", systemImage: "calendar", tint: .accentColor)
                }
            } footer: {
                TipText("Who is eating what, for every meal of the week.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    GroceryListView()
                } label: {
                    SettingsRow("Shopping list", value: model.meals.list.summary, systemImage: "cart", tint: .accentColor)
                }
                NavigationLink {
                    OutsideListsView()
                } label: {
                    let on = model.meals.outsideLists.filter { $0.access != .off }
                    SettingsRow("Add by voice", value: on.isEmpty ? "Off" : on.map(\.kind.label).joined(separator: ", "),
                                systemImage: "mic", tint: .accentColor)
                }
            } footer: {
                TipText("One list for what the meals need and anything you add.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    WhatWeHaveView()
                } label: {
                    SettingsRow("Use what we have", value: model.meals.pantry.isOn ? "On" : "Off", systemImage: "refrigerator", tint: .accentColor)
                }
            } footer: {
                FooterText("Off until switched on. Dinners from leftovers and what is in, and less to buy.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    RecipesView()
                } label: {
                    SettingsRow("Recipes", value: RecipesView.count(model.meals.recipes.count), systemImage: "book", tint: .accentColor)
                }
            } footer: {
                FooterText("What the family cooks, kept in Inglenook's vault.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    FavouritesView()
                } label: {
                    SettingsRow("Favourites", value: FavouritesView.count(model.meals.favourites.count), systemImage: "heart", tint: .accentColor)
                }
            } footer: {
                TipText("The dinners you come back to. \u{201C}What shall we eat?\u{201D} chooses from them.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    TrackingSettingsView()
                } label: {
                    let on = model.mealPeople.filter { !model.meals.tracking.tracking(for: $0).isOff }.count
                    SettingsRow("Tracking", value: on == 0 ? "Off" : on == 1 ? "1 person" : "\(on) people",
                                systemImage: "chart.bar", tint: .accentColor)
                }
            } footer: {
                FooterText("Off for everyone until switched on.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    FoodLabelsView()
                } label: {
                    let count = model.meals.labels.count
                    SettingsRow("Food labels", value: count > 0 ? String(count) : model.foodLabelsOn ? "On" : "Off",
                                systemImage: "barcode", tint: .accentColor)
                }
            } footer: {
                FooterText("Off until switched on, then looks a packet up by its barcode at Open Food Facts.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    FoodPhotosView()
                } label: {
                    SettingsRow("Food photos", value: model.foodPhotosOn ? "On" : "Off", systemImage: "camera", tint: .accentColor)
                }
            } footer: {
                FooterText("Off until switched on. For your own meals: what is on your plate, from a photo.")
            }
            .lookRows()

            Section {
                NavigationLink {
                    ShopsSettingsView()
                } label: {
                    SettingsRow("Shops", value: model.meals.shops.shops.isEmpty ? "None" : String(model.meals.shops.shops.count),
                                systemImage: "storefront", tint: .accentColor)
                }
            } footer: {
                TipText("Where you shop, so the list splits into one for each shop.")
            }
            .lookRows()

            PortionsSection()

            if !people.isEmpty {
                Section {
                    NavigationLink {
                        EatsElsewhereView()
                    } label: {
                        let count = model.meals.eatsElsewhere.count
                        SettingsRow("Eats elsewhere", value: count == 0 ? "No one" : String(count), systemImage: "building.2", tint: .accentColor)
                    }
                } footer: {
                    TipText("Meals someone has at nursery, school or work each week. The family meal is planned without them.")
                }
                .lookRows()

                Section {
                    Picker("Meals to show", selection: Binding(
                        get: { model.meals.thisPerson.flatMap { id in people.contains { $0.id == id } ? id : nil } },
                        set: { person in model.setMeals { $0.thisPerson = person } })) {
                        Text("Everyone's").tag(UUID?.none)
                        ForEach(people) { person in
                            Text("\(person.name)'s").tag(UUID?.some(person.id))
                        }
                    }
                } footer: {
                    TipText("Whose meals you see when you look at a day.")
                }
                .lookRows()
            }

            // The longer account of each row, with every privacy fact in full.
            Section {
                HowThisWorksLink(paragraphs: [
                    "This week's meals: who is eating what, for every meal of the week. Home shows tonight's, and opens the week and the shopping list.",
                    "Shopping list: one list for everything, what the meals need and anything you add. Add by voice keeps it in step with a Reminders list, for Siri, or with Alexa's list through Home Assistant.",
                    "Use what we have: off until switched on. What you tick off the shopping list is probably in, cooking a planned dinner takes its ingredients off, and you can say the rest, such as \u{201C}We've got half a cabbage\u{201D}. After dinner, home asks whether any is left. Kept in the vault, listed in What Inglenook knows, and worked out on this device.",
                    "Recipes: what the family cooks. Kept in Inglenook's vault on this device, and in an encrypted copy if you make one.",
                    "Favourites: dinners you like, some of them only a name. Ask \u{201C}What shall we eat?\u{201D} on Home, in Meals or in the conversation. Which to offer, and when you last had each, is worked out on this device from your own meals. No AI sees the favourites.",
                    "Tracking: off for everyone until switched on. Variety, good sources of vitamins and minerals, or figures such as fibre and calories, for each person who wants them.",
                    "Food labels: what is on a packet, by its barcode, from Open Food Facts: its figures, allergens and brand. Off until switched on. A lookup sends the barcode's digits and nothing else, and each one is in the Sent log.",
                    "Food photos: for an adult's own meals. Names the foods in a photo and gives a rough range of calories, on this device. Off until switched on. A picture goes to Claude only if you tap Ask Claude, look at it and tap Send.",
                    "Eats elsewhere: who has which meals somewhere else, such as nursery, on the same days each week. They start off the family's dishes, so portions and shopping leave them out, and the week says where they are. Kept in the vault, and shown to no brain.",
                    "Shops: where you shop, and which kinds of item come from where. The list then splits into a list for each shop.",
                    "Meals to show: this person's, with a mark beside the ones they share. Everyone's shows every dish.",
                ])
            }
            .lookRows()
        }
        .navigationTitle("Meals")
        .lookPage()
    }
}

/// The recipe book: every recipe by name, with a way to add one.
struct RecipesView: View {
    @Environment(AppModel.self) private var model
    @State private var adding = false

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
            AskToBuildSection(build: .recipe)
            Section {
                Button("Add a recipe") { adding = true }
                RecipePagesButton()
            }
            .lookRows()
            if recipes.isEmpty {
                Section {
                    EmptyState(title: "No recipes yet", systemImage: "book",
                               message: "Add what the family cooks. A meal planned from a recipe puts its ingredients on the shopping list.")
                }
                .lookRows()
            } else {
                Section {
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
                    SectionHeader("Recipes")
                } footer: {
                    TipText("Tap a recipe to change or delete it.")
                }
                .lookRows()
            }
        }
        .navigationTitle("Recipes")
        .sheet(isPresented: $adding) {
            NavigationStack {
                RecipeEditor(recipeID: nil, inSheet: true)
            }
            .talksInFront()
        }
        .lookPage()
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
                .foregroundStyle(Brand.inkMuted)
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
/// line, and plain code reads each ingredient's amount, unit and food. A new recipe is a sheet; one
/// being changed is a pushed screen, which swaps its back button for Cancel once something differs.
struct RecipeEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let recipeID: UUID?
    /// The form as it was left when Inglenook locked, to carry on from.
    var resuming: KeptRecipe?
    /// True when it is the root of a sheet, which always offers Cancel.
    var inSheet = false
    /// A new recipe with something in it already, such as one read from a cookery book.
    var prefill: RecipePrefill?
    /// Told once a new recipe is saved.
    var onSaved: (Recipe.ID) -> Void = { _ in }

    @State private var loaded = false
    /// The cookery book and its page, for one read from its photos.
    @State private var book: String?
    @State private var title = ""
    @State private var serves = 4
    @State private var minutes = ""
    @State private var ingredients = ""
    @State private var steps = ""
    @State private var tags = ""
    @State private var error: String?
    @State private var confirmingDelete = false
    /// The form as it was when it opened, to tell whether anything has changed.
    @State private var original: KeptRecipe?
    @State private var confirmingDiscard = false
    /// Grows with the text size, so the boxes keep about five lines.
    @ScaledMetric(relativeTo: .body) private var boxHeight: CGFloat = 140

    private var saved: Recipe? { recipeID.flatMap { model.meals.recipe($0) } }
    private var read: [Ingredient] { IngredientParser.ingredients(from: ingredients) }
    private var current: KeptRecipe {
        KeptRecipe(recipeID: recipeID, title: title, serves: serves, minutes: minutes,
                   ingredients: ingredients, steps: steps, tags: tags, book: book)
    }
    private var changed: Bool { original.map { $0 != current } ?? false }

    var body: some View {
        let read = read
        Form {
            if let error {
                Section {
                    NoticeRow(error, kind: .problem)
                }
                .lookRows()
            }

            if let prefill, !prefill.doubts.isEmpty || !prefill.unsure.isEmpty { RecipeDoubtsSection(prefill: prefill) }

            Section {
                TextField("Name", text: $title)
                    .accessibilityLabel("Recipe name")
                Stepper("Serves \(serves)", value: $serves, in: 1...Recipe.maxServes)
                TextField("Minutes to make", text: $minutes)
                    #if os(iOS)
                    .keyboardType(.numberPad)
                    .numberPadDone()
                    #endif
            } footer: {
                TipText("Serves is in adult portions. A child's portion counts as half.")
            }
            .lookRows()

            Section {
                TextEditor(text: $ingredients)
                    .frame(minHeight: boxHeight)
                    .accessibilityLabel("Ingredients, one on each line")
            } header: {
                SectionHeader("Ingredients")
            } footer: {
                TipText("One on each line, such as \"400 g mince\" or \"2 onions, chopped\". You can paste a whole list.")
            }
            .lookRows()

            if !read.isEmpty {
                Section {
                    ForEach(read) { ingredient in
                        if prefill?.isUnsure(ingredient.line) == true {
                            NoticeRow(ingredient.line + ". Check this one.", kind: .warning)
                        } else {
                            Text(ingredient.line)
                        }
                    }
                } header: {
                    SectionHeader(read.count == 1 ? "Read as 1 ingredient" : "Read as \(read.count) ingredients")
                } footer: {
                    TipText("How Inglenook read each line. Change a line above if one is wrong.")
                }
                .lookRows()
            }

            RecipeFiguresSection(ingredients: read, serves: serves)

            Section {
                TextEditor(text: $steps)
                    .frame(minHeight: boxHeight)
                    .accessibilityLabel("Steps, one on each line")
            } header: {
                SectionHeader("Steps")
            } footer: {
                TipText("One step on each line. Leave it empty if you know the recipe.")
            }
            .lookRows()

            Section {
                TextField("Tags, such as quick, vegetarian", text: $tags)
                    .accessibilityLabel("Tags, separated by commas")
            } footer: {
                if let saved {
                    FooterText("\(saved.cameFrom). \(saved.createdAt.formatted(date: .long, time: .omitted)).")
                } else if let book, !book.isEmpty {
                    FooterText("From \(book). Kept with the recipe.")
                }
            }
            .lookRows()

            if let saved { RecipeFavouriteSection(recipe: saved.id) }

            if saved != nil {
                Section {
                    Button("Delete recipe", role: .destructive) { confirmingDelete = true }
                } footer: {
                    FooterText("Meals planned from it stay on the plan, with nothing to buy.")
                }
                .lookRows()
            }
        }
        .lookPage()
        // The ingredients and steps boxes take Return as a new line, so scrolling puts the keyboard away.
        .scrollDismissesKeyboard(.immediately)
        .navigationTitle(recipeID == nil ? "New recipe" : "Recipe")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Back would drop what was typed without a word, so once something differs it is Cancel.
        .navigationBarBackButtonHidden(changed)
        .interactiveDismissDisabled(changed)
        .toolbar {
            if inSheet || changed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if changed { confirmingDiscard = true } else { dismiss() }
                    }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { save() }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || read.isEmpty)
            }
        }
        .confirmationDialog("Discard what you changed?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .onAppear(perform: load)
        // A lock keeps the form as typed, to open again after Face ID (Michael's decision, 23 Dec 2026).
        .keepsPlaceOnLock { place in
            place.form = .recipe(current)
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
        if let saved {
            title = saved.title
            serves = saved.serves
            minutes = saved.minutes.map(String.init) ?? ""
            ingredients = saved.ingredients.map(\.line).joined(separator: "\n")
            steps = saved.steps.joined(separator: "\n")
            tags = saved.tags.joined(separator: ", ")
        } else if let prefill {
            title = prefill.title
            serves = prefill.serves
            minutes = prefill.minutes.map(String.init) ?? ""
            ingredients = prefill.ingredients.joined(separator: "\n")
            steps = prefill.steps.joined(separator: "\n")
            book = prefill.book
        }
        original = current
        // A form kept across a lock carries on as it was left, and counts as changed.
        if let resuming {
            title = resuming.title
            serves = resuming.serves
            minutes = resuming.minutes
            ingredients = resuming.ingredients
            steps = resuming.steps
            tags = resuming.tags
            book = resuming.book
        }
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
        var recipe = saved ?? Recipe(title: title, source: book == nil ? .you : .book, sourceNote: book)
        recipe.title = title
        recipe.serves = serves
        recipe.minutes = Int(minutes.trimmingCharacters(in: .whitespaces))
        recipe.ingredients = lines
        recipe.steps = steps.split(whereSeparator: \.isNewline).map(String.init)
        recipe.tags = tags.split(separator: ",").map(String.init)
        if let message = model.saveRecipe(recipe) {
            error = message
        } else {
            if recipeID == nil { onSaved(recipe.id) }
            dismiss()
        }
    }
}
