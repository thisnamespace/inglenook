import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md, section 7). Step 5: the one list that
// holds everything. It is built from the meal plan on a tap, anyone can add to it by hand, and the
// plan never changes or removes what a person added. Plain code, no brain (rule 12).

/// The shopping list: what is left to buy by aisle, then what has been bought.
struct GroceryListView: View {
    @Environment(AppModel.self) private var model
    @State private var newItem = ""

    var body: some View {
        let list = model.meals.list
        Form {
            Section {
                NavigationLink("Add what the meals need") { GroceryBuildView() }
                TextField("Add an item, such as loo roll", text: $newItem)
                    .accessibilityLabel("Item to add")
                    .onSubmit(add)
                Button("Add to the list", action: add)
                    .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }

            if list.items.isEmpty {
                Section {
                    Text("Nothing on the list")
                }
            }

            // Only when a sync went wrong: the list carries on with its own copy.
            let problems = model.meals.outsideLists.filter { $0.access != .off }
                .compactMap { model.outsideListNotes[$0.kind.rawValue] }.filter { !$0.hasPrefix("In step") }
            if !problems.isEmpty {
                Section {
                    ForEach(problems, id: \.self) { Text($0) }
                }
            }

            ShopListsSection()

            ForEach(list.toBuyByAisle, id: \.aisle) { group in
                Section(group.aisle.label) {
                    ForEach(group.items) { item in
                        GroceryRow(item: item)
                    }
                    .onDelete { offsets in
                        for index in offsets where group.items.indices.contains(index) {
                            let id = group.items[index].id
                            model.setMeals { $0.list.remove(id) }
                        }
                    }
                }
            }

            let bought = list.bought
            if !bought.isEmpty {
                Section {
                    ForEach(bought) { item in
                        GroceryRow(item: item)
                    }
                    Button("Clear what's bought", role: .destructive) {
                        model.setMeals { $0.list.removeTicked() }
                    }
                } header: {
                    Text("Bought")
                }
            }

            Section {
                NavigationLink {
                    CupboardView()
                } label: {
                    ValueRow("In the cupboard", value: model.meals.cupboard.isEmpty ? "Nothing" : String(model.meals.cupboard.count))
                }
            } footer: {
                FooterText("Staples you always keep, such as salt and oil. The meals never put them on the list.")
            }
        }
        .navigationTitle("Shopping list")
        .scrollDismissesKeyboard(.immediately)
        // Kept in step with the outside lists that are on: when the list opens, on a pull, and
        // after each change here.
        .task { await model.syncOutsideLists() }
        .refreshable { await model.syncOutsideLists() }
        .onChange(of: model.meals.list) { Task { await model.syncOutsideLists() } }
    }

    private func add() {
        let name = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        model.setMeals { $0.list.add(name, reason: .added(by: nil)) }
        newItem = ""
    }
}

/// One item: tap to tick it off, or to put it back.
private struct GroceryRow: View {
    @Environment(AppModel.self) private var model
    let item: GroceryItem

    var body: some View {
        let why = item.why(calendar: .current)
        Button {
            model.setMeals { $0.list.tick(item.id, !item.ticked) }
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Image(systemName: item.ticked ? "checkmark.circle.fill" : "circle")
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.line)
                        .strikethrough(item.ticked)
                    if !why.isEmpty {
                        Text(why)
                            .font(.footnote)
                    }
                }
                Spacer(minLength: 0)
            }
            .foregroundStyle(Color.primary)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(why.isEmpty ? item.line : "\(item.line). \(why)")
        .accessibilityValue(item.ticked ? "Bought" : "To buy")
        .accessibilityHint(item.ticked ? "Puts it back on the list" : "Ticks it off")
        .accessibilityAddTraits(.isButton)
    }
}

/// What the planned meals would change on the list, shown before anything is changed. One tap
/// applies all of it.
struct GroceryBuildView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var span = Span.thisWeek

    enum Span: String, CaseIterable {
        case thisWeek, nextWeek, bothWeeks

        var label: String {
            switch self {
            case .thisWeek: "The rest of this week"
            case .nextWeek: "Next week"
            case .bothWeeks: "This week and next"
            }
        }

        /// The days to shop for. Days already gone are left out: their meals have been eaten.
        func days(from now: Date, calendar: Calendar) -> [String] {
            let today = MealDay.stamp(now, calendar: calendar)
            let this = MealDay.week(of: now, calendar: calendar).filter { $0 >= today }
            let next = MealDay.week(of: now, offset: 1, calendar: calendar)
            switch self {
            case .thisWeek: return this
            case .nextWeek: return next
            case .bothWeeks: return this + next
            }
        }
    }

    var body: some View {
        let proposal = model.meals.proposal(for: span.days(from: Date(), calendar: .current), people: model.mealPeople)
        let diff = proposal.diff
        Form {
            Section {
                Picker("Meals for", selection: $span) {
                    ForEach(Span.allCases, id: \.self) { Text($0.label).tag($0) }
                }
            }

            if diff.isEmpty {
                Section {
                    Text(proposal.needs.toBuy.isEmpty ? "No meals from recipes on those days" : "The list already has everything those meals need")
                }
            }

            if !diff.add.isEmpty {
                Section("To add") {
                    ForEach(diff.add) { need in
                        Text(need.amount.text.isEmpty ? need.name : "\(need.name), \(need.amount.text)")
                    }
                }
            }
            if !diff.change.isEmpty {
                Section("To change") {
                    ForEach(diff.change) { item in
                        Text(item.line)
                    }
                }
            }
            if !diff.remove.isEmpty {
                Section {
                    ForEach(diff.remove) { item in
                        Text(item.line)
                    }
                } header: {
                    Text("To remove")
                } footer: {
                    FooterText("No longer needed by the meals on those days. Anything you added yourself stays.")
                }
            }

            if !proposal.needs.inCupboard.isEmpty {
                Section("Already in the cupboard") {
                    ForEach(proposal.needs.inCupboard) { need in
                        Text(need.name)
                    }
                }
            }
            if !proposal.needs.notCounted.isEmpty {
                Section {
                    ForEach(proposal.needs.notCounted, id: \.self) { Text($0) }
                } header: {
                    Text("Not counted")
                } footer: {
                    FooterText("These meals' recipes have been deleted, so there is nothing to buy for them.")
                }
            }

            if !diff.isEmpty {
                Section {
                    Button(diff.summary) {
                        model.setMeals { $0.list.apply(diff) }
                        dismiss()
                    }
                } footer: {
                    FooterText("Nothing changes until you tap.")
                }
            }
        }
        .navigationTitle("From the meals")
    }
}

/// Staples the family always keeps, which the meals never put on the list.
struct CupboardView: View {
    @Environment(AppModel.self) private var model
    @State private var newItem = ""

    var body: some View {
        let cupboard = model.meals.cupboard
        Form {
            Section {
                TextField("Add a staple, such as olive oil", text: $newItem)
                    .accessibilityLabel("Staple to add")
                    .onSubmit(add)
                Button("Add to the cupboard", action: add)
                    .disabled(newItem.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            Section {
                if cupboard.isEmpty {
                    Text("Nothing yet")
                }
                ForEach(cupboard, id: \.self) { Text($0) }
                    .onDelete { offsets in
                        for index in offsets where cupboard.indices.contains(index) {
                            let name = cupboard[index]
                            model.setMeals { $0.removeFromCupboard(name) }
                        }
                    }
            } footer: {
                FooterText("Swipe a staple to remove it.")
            }
        }
        .navigationTitle("In the cupboard")
    }

    private func add() {
        let name = newItem
        model.setMeals { $0.addToCupboard(name) }
        newItem = ""
    }
}

/// Settings, Meals: how much each person eats.
struct PortionsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let people = model.mealPeople
        if !people.isEmpty {
            let sizes = model.meals.portionSizes(people: people)
            Section {
                ForEach(people) { person in
                    Picker(person.name, selection: Binding(
                        get: { PortionChoice.nearest(to: sizes.size(for: person.id)) },
                        set: { choice in model.setMeals { $0.portions.set(choice.rawValue, for: person.id) } })) {
                        ForEach(PortionChoice.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
            } header: {
                Text("Portions")
            } footer: {
                FooterText("How much of a recipe's adult portion each person eats. It sets how much the meals put on the list.")
            }
        }
    }
}
