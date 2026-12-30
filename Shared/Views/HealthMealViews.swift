import InglenookCore
import SwiftUI

// Meals that fit a health plan (Michael's yes in principle, 28 Dec 2026): one family dish, plated
// differently for the adult with a goal. Shown on this device only, and worked out by plain code
// (`HealthPlates`). With no plan, or one that is paused, none of it is here and Meals is as it was.

/// Whose plate differs at a meal, how, and what to cook so that it all adds up.
struct HealthPlatesSection: View {
    @Environment(AppModel.self) private var model
    let dishes: [Dish]

    var body: some View {
        let fits = model.plateFits
        if !fits.isEmpty {
            ForEach(dishes) { dish in
                if let sheet = HealthPlates.sheet(for: dish, in: model.meals, to: fits, people: model.mealPeople) {
                    plated(dish, sheet.plates, sheet: sheet)
                } else {
                    let plates = HealthPlates.plates(for: dish, in: model.meals, to: fits, people: model.mealPeople)
                    if !plates.isEmpty { plated(dish, plates, sheet: nil) }
                }
            }
        }
    }

    private func plated(_ dish: Dish, _ plates: [HealthPlate], sheet: PlateSheet?) -> some View {
        Section {
            ForEach(plates) { plate in
                Text("\(owner(plate.person)): \(plate.words)").fixedSize(horizontal: false, vertical: true)
            }
            if let change = sheet?.change { Text(change).fixedSize(horizontal: false, vertical: true) }
            if let sheet, !sheet.cook.isEmpty {
                DisclosureGroup("What to cook") {
                    ForEach(sheet.cook, id: \.self) { Text($0) }
                }
            }
        } header: {
            SectionHeader("Plates for \(dish.title)")
        } footer: {
            FooterText("Everyone has the same dish, and children's portions never change. The shopping list allows for this, without saying why. Only this device shows it.")
        }
        .lookRows()
    }

    private func owner(_ person: UUID) -> String {
        if person == model.planPerson?.id { return "Your plate" }
        return (model.mealPeople.first { $0.id == person }?.name ?? "Someone") + "'s plate"
    }
}

/// The planned plate, to change before it is written to Apple Health.
struct AteThisRows: View {
    let entry: HealthEntry
    /// The share of the planned plate, or nil to leave it.
    let done: (Double?) -> Void
    @State private var share = 1.0

    private static let shares: [(share: Double, label: String)] = [
        (0.5, "Half of it"), (0.75, "Most of it"), (1, "As planned"), (1.25, "A little more"), (1.5, "Half as much again")
    ]

    var body: some View {
        Text("How much of \(entry.title) did you have?").font(.headline)
        Picker("How much", selection: $share) {
            ForEach(Self.shares, id: \.share) { Text($0.label).tag($0.share) }
        }
        .tint(Brand.inkMuted)
        Text(HealthNutrition.copyText(entry.times(share)))
            .foregroundStyle(Brand.inkMuted)
            .fixedSize(horizontal: false, vertical: true)
        Button("Write this to Apple Health") { done(share) }
        Button("Not now") { done(nil) }
    }
}

/// On the plan's page: the plates, the other adults, recipes that suit it, and what a brain may be told.
struct HealthPlanMealsSection: View {
    @Environment(AppModel.self) private var model
    @State private var asking = false

    var body: some View {
        let settings = model.vault.healthPlan
        let others = model.mealPeople.filter { $0.id != model.planPerson?.id && HealthPlanSafety.isAdult($0, now: Date(), calendar: .current) }
        Section {
            NavigationLink("Recipes that suit it") { FittingMealsView() }
            ForEach(others) { person in
                NavigationLink {
                    OtherAdultView(personID: person.id)
                } label: {
                    ValueRow(person.name, value: settings.adult(person.id)?.words?.capitalisedFirst ?? "Usual plate")
                }
            }
        } header: {
            SectionHeader("Meals")
        } footer: {
            FooterText("Everyone has the same dish. Only an adult's own plate changes, never a child's. You'll find it on each meal, on this device.")
        }
        .lookRows()

        Section {
            Toggle("Use my goal in meal plans", isOn: Binding(get: { settings.usesGoalInMealPlans }, set: { on in
                if !on {
                    Task { await model.setHealthPlan { $0.stopUsingGoalInMealPlans() } }
                } else if model.brain(for: .mealIdeas).kind.leavesDevice {
                    asking = true
                } else if let note = model.mealGoalPreview {
                    Task { await model.agreeToMealGoal(note, for: model.brain(for: .mealIdeas)) }
                }
            }))
            .disabled(!settings.usesGoalInMealPlans && model.mealGoalPreview == nil)
            .mealGoalSheet($asking)
            if model.mealGoalNeedsAsking {
                NoticeRow("Your goal isn't being sent: the brain for meal ideas, or what would be said, has changed since you agreed.", kind: .warning)
                Button("Look at what would go") { asking = true }
            }
        } footer: {
            FooterText(settings.usesGoalInMealPlans
                       ? "Ask for meal ideas tells \(model.brain(for: .mealIdeas).kind.noun) the goal and portion size of each adult who agreed, as Adult 1 and Adult 2. Never a name, a weight, steps or workouts."
                       : "Off, no brain is told that there is a goal. On, Ask for meal ideas may use it, after you've seen exactly what goes and who to.")
        }
        .lookRows()
    }
}

/// Another adult's goal or portion, typed in for them. Never their weight.
private struct OtherAdultView: View {
    @Environment(AppModel.self) private var model
    let personID: UUID

    var body: some View {
        let name = model.mealPeople.first { $0.id == personID }?.name ?? "Them"
        let adult = model.vault.healthPlan.adult(personID) ?? OtherAdult(id: personID)
        Form {
            Section {
                Picker("Their plate", selection: Binding(get: { adult.portion == nil ? adult.goal : nil }, set: { goal in
                    save(OtherAdult(id: personID, goal: goal == .maintain ? nil : goal, agreesToBrain: adult.agreesToBrain))
                })) {
                    Text("Usual, or a portion below").tag(HealthGoal?.none)
                    Text("Losing weight").tag(HealthGoal?.some(.lose))
                    Text("Bulking").tag(HealthGoal?.some(.bulk))
                }
                .tint(Brand.inkMuted)
                Picker("Or a portion", selection: Binding(get: { adult.portion.map { PortionChoice.nearest(to: $0) } }, set: { size in
                    save(OtherAdult(id: personID, goal: nil, portion: size?.rawValue, agreesToBrain: adult.agreesToBrain))
                })) {
                    Text("Not set").tag(PortionChoice?.none)
                    ForEach(PortionChoice.allCases, id: \.self) { Text($0.label).tag(PortionChoice?.some($0)) }
                }
                .tint(Brand.inkMuted)
            } footer: {
                FooterText("Only add this if they're happy for you to. It stays on this device, and there is nowhere to put their weight.")
            }
            .lookRows()

            if adult.words != nil {
                Section {
                    Toggle("\(name) agrees to a brain being told this", isOn: Binding(get: { adult.agreesToBrain }, set: { on in
                        var next = adult
                        next.agreesToBrain = on
                        save(next)
                    }))
                } footer: {
                    FooterText("Only while Use my goal in meal plans is on, and never by name. Leave it off if you haven't asked them.")
                }
                .lookRows()
            }
        }
        .pushedTitle(name)
        .lookPage()
    }

    private func save(_ adult: OtherAdult) { Task { await model.setHealthPlan { $0.setAdult(adult) } } }
}

/// Saved recipes in the order they suit the plan, with a way to plan one for yourself or for everyone.
private struct FittingMealsView: View {
    @Environment(AppModel.self) private var model
    @State private var forEveryone = false
    @State private var slot = MealSlot.lunch
    @State private var day = Date()
    @State private var added: String?

    var body: some View {
        let people = model.mealPeople
        let me = model.planPerson
        let eaters = forEveryone ? people : people.filter { $0.id == me?.id }
        let meals = Array(FittingMeal.ranked(model.meals, fit: me.flatMap { model.plateFits[$0.id] }, eaters: eaters).prefix(12))
        Form {
            Section {
                Picker("For", selection: $forEveryone) {
                    Text("Just me").tag(false)
                    Text("Everyone").tag(true)
                }
                .tint(Brand.inkMuted)
                Picker("Meal", selection: $slot) {
                    ForEach(MealSlot.allCases, id: \.self) { Text($0.label).tag($0) }
                }
                .tint(Brand.inkMuted)
                DatePicker("Day", selection: $day, in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
            } footer: {
                FooterText(forEveryone ? "The same dish for everyone, with your own plate worked out from it." : "Yours alone, in place of anything you were down for then. Nobody else's meal changes.")
            }
            .lookRows()

            Section {
                if meals.isEmpty { Text("No saved recipe suits everyone eating. Add some in Family, Meals, Recipes.").foregroundStyle(Brand.inkMuted) }
                if let added { NoticeRow(added, kind: .done) }
                ForEach(meals) { meal in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(meal.recipe.title).font(.headline)
                        if let why = meal.why { Text(why.capitalisedFirst).foregroundStyle(Brand.inkMuted) }
                        Button("Plan it") { plan(meal.recipe, for: eaters) }
                            .buttonStyle(.bordered)
                            .accessibilityLabel("Plan \(meal.recipe.title)")
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.vertical, 4)
                }
            } header: {
                SectionHeader("From your recipes")
            } footer: {
                FooterText("Any recipe with something in it that one of you can't have or doesn't like is left out. " + MealCheck.caution)
            }
            .lookRows()
        }
        .pushedTitle("Recipes that suit it")
        .lookPage()
        .task { await model.readHealthPlan() }
    }

    private func plan(_ recipe: Recipe, for people: [FamilyProfile]) {
        let stamp = MealDay.stamp(day, calendar: .current)
        // Someone who has this meal somewhere else, such as nursery, isn't put down for it.
        let eating = forEveryone ? model.meals.usualEaters(on: stamp, at: slot, people: people.map(\.id), calendar: .current) : people.map(\.id)
        guard !eating.isEmpty else { return added = "Everyone is down for something else then." }
        let dish = Dish(recipeID: recipe.id, title: recipe.title, eaters: eating)
        model.setMeals { $0.plan.put(dish, on: stamp, at: slot, instead: !forEveryone) }
        added = "Planned \(recipe.title) for \(slot.label.lowercased()) on \(day.formatted(.dateTime.weekday(.wide).day().month(.wide)))."
    }
}

/// Shown before a goal goes to a brain off the device, and again if the brain or the words change: which
/// company, exactly what goes and what it keeps. Apart from the sheet for everything else (`CloudConsentSheet`).
private struct MealGoalSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// What was chosen, for whoever opened it. Nil when it was closed without choosing.
    @Binding var agreed: Bool?

    var body: some View {
        let brain = model.brain(for: .mealIdeas)
        NavigationStack {
            List {
                if let note = model.mealGoalPreview {
                    Section {
                        Text("With each Ask for meal ideas, \(MealGoalNote.recipient(brain)) is sent this too, word for word:")
                        Text(note.text)
                            .fixedSize(horizontal: false, vertical: true)
                            .textSelection(.enabled)
                    } footer: {
                        FooterText("Never a name, a weight, steps, workouts or anything else from Apple Health. The first line tells \(MealGoalNote.recipient(brain)) something about your health, so it's your choice.")
                    }
                    .lookRows()
                    Section {
                        ForEach(MealGoalNote.keeps(brain), id: \.self) { Text($0) }
                    } header: {
                        SectionHeader("What \(MealGoalNote.recipient(brain)) keeps")
                    } footer: {
                        FooterText("Each send is in Settings, Privacy, Sent log. Switch this off at any time in your health plan. You'll be asked again if the brain changes, or what would be sent.")
                    }
                    .lookRows()
                    Section {
                        Button("Agree to send this") {
                            Task {
                                await model.agreeToMealGoal(note, for: brain)
                                agreed = true
                                dismiss()
                            }
                        }
                        Button("Leave my goal out") {
                            Task {
                                await model.setHealthPlan { $0.stopUsingGoalInMealPlans() }
                                agreed = false
                                dismiss()
                            }
                        }
                    }
                    .lookRows()
                } else {
                    Section { Text("There is nothing about a goal to send at the moment.") }
                        .lookRows()
                }
            }
            .lookPage()
            .navigationTitle("Send your goal to \(MealGoalNote.recipient(brain))?")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 440, minHeight: 440)
        #endif
    }
}

private struct ShowsMealGoalSheet: ViewModifier {
    @Environment(AppModel.self) private var model
    @Binding var isPresented: Bool
    let then: () -> Void
    @State private var agreed: Bool?

    func body(content: Content) -> some View {
        content.background {
            // A view of its own: two sheets on one view get in each other's way.
            Color.clear.sheet(isPresented: $isPresented) {
                // Once it has closed, since asking may open the sheet for everything else.
                if agreed != nil { then() }
                agreed = nil
            } content: {
                MealGoalSheet(agreed: $agreed).environment(model).talksInFront()
            }
        }
    }
}

extension View {
    /// The sheet for "Use my goal in meal plans". `then` runs once it closes, if they chose either way.
    func mealGoalSheet(_ isPresented: Binding<Bool>, then: @escaping () -> Void = {}) -> some View {
        modifier(ShowsMealGoalSheet(isPresented: isPresented, then: then))
    }
}
