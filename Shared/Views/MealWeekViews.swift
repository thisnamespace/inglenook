import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md). Step 3: the week of meals. Every slot
// holds one or more dishes and each dish has its own eaters, so a slot can be a family meal, a
// family meal with a swap for someone, or separate meals. Plain code, no brain (rule 12).

/// One meal as a line: its name, the shared mark, and who it is with.
struct MealLineLabel: View {
    let line: MealLine

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(line.title)
                if line.shared {
                    // The mark Michael asked for (22 Dec 2026): two people, for a meal others are having too.
                    Image(systemName: "person.2.fill")
                        .accessibilityHidden(true)
                }
            }
            if let with = line.with {
                Text(with)
                    .font(.footnote)
            }
        }
    }
}

/// Today's Meals section: this person's meals, or everyone's when the device has no person set.
/// Absent until the family has a recipe or a planned meal, so it adds nothing for anyone not using it.
struct MealsTodaySection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let book = model.meals
        if !book.recipes.isEmpty || !book.plan.meals.isEmpty {
            let lines = model.mealLines(on: Date())
            Section("Meals") {
                ForEach(lines) { line in
                    VStack(alignment: .leading, spacing: 2) {
                        Text(line.slot.label)
                            .font(.footnote)
                        MealLineLabel(line: line)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(line.spoken)
                }
                NavigationLink(lines.isEmpty ? "Plan this week's meals" : "This week's meals") { MealWeekView() }
                NavigationLink {
                    GroceryListView()
                } label: {
                    ValueRow("Shopping list", value: book.list.summary)
                }
            }
        }
    }
}

/// A week of meals, a day to a section and a row for each slot.
struct MealWeekView: View {
    @Environment(AppModel.self) private var model
    @State private var offset: Int
    @State private var confirmingRepeat = false
    /// After a lock: the slot that was open, opened again with the dish and swap in it.
    @State private var reopening: KeptMealSlot?
    private let reopenDish: KeptDish?

    /// `resuming` is the place kept when Inglenook locked: the week, and the slot and dish open in it.
    init(resuming: MealWeekPlace? = nil) {
        _offset = State(initialValue: resuming?.offset(from: Date(), calendar: .current) ?? 0)
        _reopening = State(initialValue: resuming?.slot)
        reopenDish = resuming?.dish
    }

    private var days: [String] { MealDay.week(of: Date(), offset: offset, calendar: .current) }

    var body: some View {
        let days = days
        let book = model.meals
        // Dishes with an allergy warning, or that can't be checked for one (step 7).
        let marked = MealCheck.seriousDishes(on: days, in: book, people: model.mealPeople)
        Form {
            Section {
                Button("Previous week") { offset -= 1 }
                if offset != 0 {
                    Button("This week") { offset = 0 }
                }
                Button("Next week") { offset += 1 }
            } header: {
                Text(weekTitle(days))
            }

            ForEach(days, id: \.self) { day in
                Section(Self.dayTitle(day)) {
                    ForEach(MealSlot.allCases, id: \.self) { slot in
                        NavigationLink {
                            MealSlotEditor(day: day, slot: slot)
                        } label: {
                            let lines = book.lines(on: day, for: nil, people: model.mealPeople).filter { $0.slot == slot }
                            MealSlotRow(slot: slot, lines: lines, flagged: lines.contains { marked.contains($0.dishID) })
                        }
                        .accessibilityIdentifier("meal-\(day)-\(slot.rawValue)")
                    }
                }
            }

            // Only with Meals shared with brains in Connections, and a brain that runs here.
            if model.vault.policy.allows(.read, on: .meals), model.brainAvailable(for: .mealIdeas),
               let prompt = MealIdeas.prompt(days: days) {
                Section {
                    Button("Ask for meal ideas") {
                        IntentInbox.shared.pendingAsk = HandedAsk(prompt, for: .mealIdeas)
                    }
                } footer: {
                    FooterText("Asks \(model.brain(for: .mealIdeas).kind.name) in Ask for dinners on the empty days. Each one waits for your Confirm.")
                }
            }

            Section {
                NavigationLink("Add what these meals need to the list") { GroceryBuildView() }
                // Only once someone has switched tracking on, and only for the people this device shows.
                if !model.trackedPeople.isEmpty {
                    NavigationLink("Tracking for this week") { TrackingWeekView(days: days) }
                }
            }

            Section {
                Button("Repeat the week before") {
                    if days.contains(where: { !book.plan.meals(on: $0).isEmpty }) {
                        confirmingRepeat = true
                    } else {
                        repeatWeek()
                    }
                }
                .disabled(MealDay.week(of: Date(), offset: offset - 1, calendar: .current).allSatisfy { book.plan.meals(on: $0).isEmpty })
            } footer: {
                FooterText("Copies the week before onto this one, day for day.")
            }
        }
        .navigationTitle("Meals")
        .confirmationDialog("Replace this week's meals with the week before?", isPresented: $confirmingRepeat, titleVisibility: .visible) {
            Button("Replace this week", role: .destructive) { repeatWeek() }
        }
        .navigationDestination(item: $reopening) { open in
            MealSlotEditor(day: open.day, slot: open.slot, resuming: reopenDish)
        }
        // A lock keeps the week on screen, to open again after Face ID (Michael's decision, 23 Dec 2026).
        .keepsPlaceOnLock { place in
            if let first = self.days.first { place.mealWeek = MealWeekPlace(week: first) }
        }
    }

    private func repeatWeek() {
        let from = MealDay.week(of: Date(), offset: offset - 1, calendar: .current)
        let onto = days
        model.setMeals { $0.repeatWeek(from: from, onto: onto) }
    }

    private func weekTitle(_ days: [String]) -> String {
        guard let first = days.first, let date = MealDay.date(first, calendar: .current) else { return "Week" }
        return "Week of \(date.formatted(.dateTime.day().month(.wide)))"
    }

    /// "Monday 4 January".
    static func dayTitle(_ day: String) -> String {
        guard let date = MealDay.date(day, calendar: .current) else { return day }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// One slot in the week: its name, and each dish with its shared mark and who it is for.
private struct MealSlotRow: View {
    let slot: MealSlot
    let lines: [MealLine]
    /// True when a dish here has an allergy warning, or couldn't be checked for one.
    var flagged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(slot.label)
                .font(.footnote)
            if lines.isEmpty {
                Text("Nothing planned")
            }
            ForEach(lines) { line in
                MealLineLabel(line: line)
            }
            if flagged {
                // Words as well as the mark, so it doesn't rest on a symbol or a colour.
                Label("Check for allergies", systemImage: "exclamationmark.triangle.fill")
                    .font(.footnote)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel((lines.isEmpty ? "\(slot.label): nothing planned" : lines.map(\.spoken).joined(separator: ". "))
            + (flagged ? ". Check for allergies" : ""))
    }
}

/// What the allergy and diet checks found for a dish or a slot, allergies first. Plain code read
/// the ingredient names against each eater's profile, so it always says to read the label too.
struct MealWarningsSection: View {
    let warnings: [MealWarning]

    var body: some View {
        if !warnings.isEmpty {
            Section {
                ForEach(warnings) { warning in
                    if warning.isSerious {
                        Label(warning.text, systemImage: "exclamationmark.triangle.fill")
                    } else {
                        Text(warning.text)
                    }
                }
            } header: {
                Text("Worth a look")
            } footer: {
                FooterText(MealCheck.caution)
            }
        }
    }
}

/// The dishes in one slot, with a way to add another.
struct MealSlotEditor: View {
    @Environment(AppModel.self) private var model
    let day: String
    let slot: MealSlot
    /// After a lock: the dish form that was open, opened again as it was left.
    @State private var reopening: KeptDish?

    init(day: String, slot: MealSlot, resuming: KeptDish? = nil) {
        self.day = day
        self.slot = slot
        _reopening = State(initialValue: resuming)
    }

    var body: some View {
        let meal = model.meals.plan.meal(on: day, at: slot)
        let dishes = meal?.dishes ?? []
        let names = Dictionary(model.mealPeople.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
        let twice = (meal?.doubleBooked ?? []).compactMap { names[$0] }.sorted()
        Form {
            Section {
                if dishes.isEmpty {
                    Text("Nothing planned")
                }
                ForEach(dishes) { dish in
                    NavigationLink {
                        DishEditor(day: day, slot: slot, dishID: dish.id)
                    } label: {
                        if let line = model.meals.lines(on: day, for: nil, people: model.mealPeople).first(where: { $0.dishID == dish.id }) {
                            MealLineLabel(line: line)
                                .accessibilityElement(children: .ignore)
                                .accessibilityLabel(line.spoken)
                        } else {
                            Text(dish.title)
                        }
                    }
                }
                .onDelete { offsets in
                    for index in offsets where dishes.indices.contains(index) {
                        let id = dishes[index].id
                        model.setMeals { $0.plan.remove(dish: id) }
                    }
                }
                NavigationLink(dishes.isEmpty ? "Add a dish" : "Add another dish") {
                    DishEditor(day: day, slot: slot, dishID: nil)
                }
            } footer: {
                FooterText("One dish for a meal everyone shares. Add another when someone is having something different.")
            }

            MealWarningsSection(warnings: dishes.flatMap { MealCheck.warnings(for: $0, in: model.meals, people: model.mealPeople) })

            if !twice.isEmpty {
                Section {
                    Text("\(twice.formatted(.list(type: .and))) \(twice.count == 1 ? "is" : "are") down for more than one dish here.")
                }
            }
        }
        .navigationTitle("\(slot.label), \(MealWeekView.dayTitle(day))")
        .navigationDestination(item: $reopening) { dish in
            DishEditor(day: day, slot: slot, dishID: dish.dishID, resuming: dish)
        }
        .keepsPlaceOnLock { place in
            place.mealWeek = MealWeekPlace(week: day, slot: KeptMealSlot(day: day, slot: slot))
        }
    }
}

/// Adds a dish to a slot, or changes or removes one: what it is, who is eating it, whether it is
/// leftovers, and any swaps.
struct DishEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let day: String
    let slot: MealSlot
    let dishID: UUID?
    /// The form as it was left when Inglenook locked, to carry on from.
    var resuming: KeptDish?

    @State private var loaded = false
    @State private var draft = Dish(title: "", eaters: [])
    @State private var error: String?
    /// After a lock: the swap form that was open, opened again as it was left.
    @State private var reopeningSwap: KeptSwap?

    private var saved: Dish? { dishID.flatMap { model.meals.plan.dish($0) } }

    var body: some View {
        let people = model.mealPeople
        let recipes = model.meals.recipesByTitle
        let earlier = earlierDishes
        Form {
            Section {
                Picker("Recipe", selection: Binding(
                    get: { draft.recipeID },
                    set: { id in
                        draft.recipeID = id
                        if let recipe = id.flatMap({ model.meals.recipe($0) }) { draft.title = recipe.title }
                    })) {
                    Text("None, just a note").tag(UUID?.none)
                    ForEach(recipes) { recipe in
                        Text(recipe.title).tag(UUID?.some(recipe.id))
                    }
                }
                TextField("Name, such as Takeaway", text: $draft.title)
                    .accessibilityLabel("Dish name")
            } footer: {
                FooterText(recipes.isEmpty
                    ? "A note buys nothing. Add recipes in Settings, Meals, Recipes to have their ingredients put on the list."
                    : "A dish from a recipe puts its ingredients on the list. A note, such as Takeaway, buys nothing.")
            }

            Section {
                if people.isEmpty {
                    Text("Nobody to choose yet")
                }
                ForEach(people) { person in
                    Toggle(person.name, isOn: Binding(
                        get: { draft.eaters.contains(person.id) },
                        set: { on in
                            draft.eaters.removeAll { $0 == person.id }
                            if on { draft.eaters.append(person.id) }
                        }))
                }
                if people.count > 1, Set(draft.eaters) != Set(people.map(\.id)) {
                    Button("Everyone") { draft.eaters = people.map(\.id) }
                }
            } header: {
                Text("Who's eating")
            } footer: {
                FooterText(people.isEmpty
                    ? "Add the family in Settings, People to say who is eating. Until then a recipe is bought as it stands."
                    : "Leave someone off when they're out. A child counts as half a portion.")
            }

            if !earlier.isEmpty || draft.leftoverOf != nil {
                Section {
                    Picker("Leftovers of", selection: $draft.leftoverOf) {
                        Text("Not leftovers").tag(UUID?.none)
                        ForEach(earlier, id: \.dish.id) { item in
                            Text(item.label).tag(UUID?.some(item.dish.id))
                        }
                    }
                } footer: {
                    FooterText("Leftovers buy nothing of their own. The earlier dish is cooked bigger to cover them.")
                }
            }

            Section {
                ForEach(draft.swaps) { swap in
                    NavigationLink {
                        SwapEditor(dish: $draft, swapID: swap.id, keep: { kept(swap: $0) })
                    } label: {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(swap.title)
                            Text("For \(names(swap.eaters))")
                                .font(.footnote)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .onDelete { draft.swaps.remove(atOffsets: $0) }
                if !draft.eaters.isEmpty {
                    NavigationLink("Add a swap") { SwapEditor(dish: $draft, swapID: nil, keep: { kept(swap: $0) }) }
                }
            } header: {
                Text("Swaps")
            } footer: {
                FooterText("For someone having a different version, such as veggie sausages with the same mash.")
            }

            // Checked as it is edited, so a swap or a change of eaters shows at once.
            MealWarningsSection(warnings: MealCheck.warnings(for: checked, in: model.meals, people: people))

            Section {
                Button(dishID == nil ? "Add to the plan" : "Save dish") { save() }
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                if let error {
                    Text(error)
                }
            }

            if saved != nil {
                Section {
                    Button("Take off the plan", role: .destructive) {
                        if let dishID { model.setMeals { $0.plan.remove(dish: dishID) } }
                        dismiss()
                    }
                }
            }
        }
        .navigationTitle(dishID == nil ? "New dish" : "Dish")
        .onAppear(perform: load)
        .navigationDestination(item: $reopeningSwap) { swap in
            SwapEditor(dish: $draft, swapID: swap.swapID, keep: { kept(swap: $0) }, resuming: swap)
        }
        .keepsPlaceOnLock { place in
            place.mealWeek = kept(swap: nil)
        }
    }

    /// Where you were, for keeping across a lock: this form as it stands, with the swap form on top
    /// of it, if any.
    private func kept(swap: KeptSwap?) -> MealWeekPlace {
        MealWeekPlace(week: day, slot: KeptMealSlot(day: day, slot: slot),
                      dish: KeptDish(dishID: dishID, draft: draft, swap: swap))
    }

    /// The draft as the checks should read it. An unnamed new dish has nothing to check yet.
    private var checked: Dish {
        var dish = draft
        if dish.recipeID == nil, dish.leftoverOf == nil, dish.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            dish.eaters = []
        }
        return dish
    }

    /// Dishes cooked from a recipe earlier in the same week, which this one could be the leftovers of.
    private var earlierDishes: [(dish: Dish, label: String)] {
        guard let date = MealDay.date(day, calendar: .current) else { return [] }
        let week = MealDay.week(of: date, calendar: .current)
        return model.meals.plan.meals
            .filter { week.contains($0.day) && ($0.day, $0.slot) < (day, slot) }
            .flatMap { meal in
                meal.dishes.filter { $0.recipeID != nil && $0.leftoverOf == nil && $0.id != dishID }.map { dish in
                    let weekday = MealDay.date(meal.day, calendar: .current)?.formatted(.dateTime.weekday(.wide)) ?? meal.day
                    return (dish, "\(dish.title), \(weekday) \(meal.slot.label.lowercased())")
                }
            }
    }

    private func names(_ ids: [UUID]) -> String {
        let known = ids.compactMap { id in model.mealPeople.first { $0.id == id }?.name }
        return known.isEmpty ? "nobody" : known.formatted(.list(type: .and))
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let resuming {
            draft = resuming.draft
            reopeningSwap = resuming.swap
        } else if let saved {
            draft = saved
        } else {
            // A new dish starts with everyone who isn't already eating something else here.
            let taken = model.meals.plan.meal(on: day, at: slot)?.eaters ?? []
            draft.eaters = model.mealPeople.map(\.id).filter { !taken.contains($0) }
        }
    }

    private func save() {
        var dish = draft
        dish.title = String(dish.title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Dish.maxTitleLength))
        guard !dish.title.isEmpty else { return }
        // A swap is only for people eating the dish, and leftovers have no recipe of their own.
        dish.swaps = dish.swaps.compactMap { swap in
            var kept = swap
            kept.eaters.removeAll { !dish.eaters.contains($0) }
            return kept.eaters.isEmpty ? nil : kept
        }
        if dish.leftoverOf != nil { dish.recipeID = nil }
        model.setMeals { book in
            var dishes = book.plan.meal(on: day, at: slot)?.dishes ?? []
            if let index = dishes.firstIndex(where: { $0.id == dish.id }) {
                dishes[index] = dish
            } else {
                dishes.append(dish)
            }
            book.plan.set(dishes, on: day, at: slot)
        }
        dismiss()
    }
}

/// A different version of a dish for some of its eaters.
struct SwapEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Binding var dish: Dish
    let swapID: UUID?
    /// The dish form's place with this swap form on top, for keeping across a lock.
    let keep: (KeptSwap) -> MealWeekPlace
    /// The form as it was left when Inglenook locked, to carry on from.
    var resuming: KeptSwap?

    @State private var loaded = false
    @State private var title = ""
    @State private var eaters: [UUID] = []
    @State private var without = ""
    @State private var with = ""

    var body: some View {
        let people = model.mealPeople.filter { dish.eaters.contains($0.id) }
        Form {
            Section {
                TextField("What they have, such as Veggie sausages and mash", text: $title)
                    .accessibilityLabel("What they have instead")
            }

            Section {
                ForEach(people) { person in
                    Toggle(person.name, isOn: Binding(
                        get: { eaters.contains(person.id) },
                        set: { on in
                            eaters.removeAll { $0 == person.id }
                            if on { eaters.append(person.id) }
                        }))
                }
            } header: {
                Text("Who has the swap")
            }

            Section {
                TextField("Leaves out, such as sausages", text: $without)
                    .accessibilityLabel("Ingredients they leave out, separated by commas")
            } footer: {
                FooterText("Ingredients of the recipe they don't have, separated by commas, so less is bought.")
            }

            Section {
                TextEditor(text: $with)
                    .frame(minHeight: 100)
                    .accessibilityLabel("What they have in its place, one on each line")
            } header: {
                Text("Has instead")
            } footer: {
                FooterText("One on each line, for one portion, such as \"2 veggie sausages\".")
            }

            Section {
                Button("Save swap") { save() }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || eaters.isEmpty)
            }
        }
        .navigationTitle(swapID == nil ? "New swap" : "Swap")
        .scrollDismissesKeyboard(.immediately)
        .onAppear(perform: load)
        // A lock keeps the swap form as typed, with the dish form under it (Michael's decision, 23 Dec 2026).
        .keepsPlaceOnLock { place in
            place.mealWeek = keep(KeptSwap(swapID: swapID, title: title, eaters: eaters, without: without, with: with))
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let resuming {
            title = resuming.title
            eaters = resuming.eaters
            without = resuming.without
            with = resuming.with
            return
        }
        guard let swap = dish.swaps.first(where: { $0.id == swapID }) else { return }
        title = swap.title
        eaters = swap.eaters
        without = swap.without.joined(separator: ", ")
        with = swap.with.map(\.line).joined(separator: "\n")
    }

    private func save() {
        var swap = dish.swaps.first { $0.id == swapID } ?? DishSwap(eaters: [], title: "")
        swap.title = String(title.trimmingCharacters(in: .whitespacesAndNewlines).prefix(Dish.maxTitleLength))
        swap.eaters = eaters
        swap.without = without.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        swap.with = IngredientParser.ingredients(from: with)
        // One swap each: anyone on this one comes off the others.
        var others: [DishSwap] = dish.swaps.filter { $0.id != swap.id }.compactMap { other in
            var kept = other
            kept.eaters.removeAll { eaters.contains($0) }
            return kept.eaters.isEmpty ? nil : kept
        }
        others.append(swap)
        dish.swaps = others
        dismiss()
    }
}
