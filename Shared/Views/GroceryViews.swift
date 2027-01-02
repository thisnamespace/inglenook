import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md, section 7). Step 5: the one list that
// holds everything. It is built from the meal plan on a tap, anyone can add to it by hand, and the
// plan never changes or removes what a person added. Plain code, no brain (rule 12).

/// A field that adds what is typed on Return, with a plus button beside it once there is something
/// to add. The field keeps the keyboard afterwards, so several things can be typed one after another.
private struct InlineAddRow: View {
    let prompt: String
    let fieldLabel: String
    let buttonLabel: String
    @Binding var text: String
    let add: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 8) {
            // Upright, so the prompt wraps at large text instead of being cut off.
            TextField(prompt, text: $text, axis: .vertical)
                .accessibilityLabel(fieldLabel)
                .focused($focused)
                .onSubmit(submit)
                // It takes Return as a new line, so one typed at the end adds instead, as in `AddRow`.
                .onChange(of: text) { _, new in
                    guard new.last?.isNewline == true, !new.dropLast().contains(where: \.isNewline) else { return }
                    text = String(new.dropLast())
                    submit()
                }
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Button(action: submit) {
                    Image(systemName: "plus.circle.fill")
                        .imageScale(.large)
                        .frame(minWidth: 44, minHeight: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .accessibilityLabel(buttonLabel)
            }
        }
    }

    private func submit() {
        guard !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        add()
        focused = true
    }
}

extension View {
    /// The shopping list, whole or one shop's, opens again after a lock, for two hours: in a shop the phone sleeps and wakes
    /// all the time. It is the one place kept with nothing unsaved in it (Michael's decision, 30 Dec 2026), and all that is
    /// kept is when it was in front.
    func comesBackInTheShop() -> some View {
        modifier(ComesBackInTheShop())
    }
}

/// Coming back doesn't start the two hours again, or the list would be there after every lock for good. Ticking or
/// adding something does, as you are still shopping, and so does opening the list yourself.
private struct ComesBackInTheShop: ViewModifier {
    @Environment(AppModel.self) private var model

    func body(content: Content) -> some View {
        content
            .keepsPlaceOnLock { place in place.shoppingAt = model.shoppingSince ?? Date() }
            .onChange(of: model.meals.list) { model.shoppingSince = nil }
            // Going while locked is the lock itself.
            .onDisappear { if model.state == .unlocked { model.shoppingSince = nil } }
    }
}

/// The shopping list: what is left to buy by aisle, then what has been bought.
struct GroceryListView: View {
    @Environment(AppModel.self) private var model
    @State private var newItem = ""

    var body: some View {
        let list = model.meals.list, left = list.items.filter { !$0.ticked }.count
        Form {
            Section {
                InlineAddRow(prompt: "Add an item, such as loo roll", fieldLabel: "Item to add",
                       buttonLabel: "Add to the list", text: $newItem, add: add)
                NavigationLink("Add what the meals need") { GroceryBuildView() }
            }
            .lookRows()

            UsualBuysSection()

            if list.items.isEmpty {
                Section {
                    EmptyState(title: "Nothing on the list", systemImage: "cart",
                               message: "Type an item above, or add what this week's meals need.")
                }
                .lookRows()
            }

            // Only when a sync went wrong: the list carries on with its own copy.
            let problems = model.meals.outsideLists.filter { $0.access != .off }
                .compactMap { model.outsideListNotes[$0.kind.rawValue] }.filter { !$0.hasPrefix("In step") }
            if !problems.isEmpty {
                Section {
                    ForEach(problems, id: \.self) { NoticeRow($0, kind: .warning) }
                }
                .lookRows()
            }

            ShopListsSection()

            ForEach(list.toFindByAisle(), id: \.aisle) { group in
                Section {
                    ForEach(group.items) { item in
                        GroceryRow(item: item)
                    }
                } header: {
                    SectionHeader(group.aisle.label)
                }
                .lookRows()
            }

            let later = list.forNextShop()
            if !later.isEmpty {
                Section {
                    ForEach(later) { item in
                        GroceryRow(item: item)
                    }
                } header: {
                    SectionHeader("For the next shop")
                }
                .lookRows()
            }

            let bought = list.bought
            if !bought.isEmpty {
                Section {
                    ForEach(bought) { item in
                        GroceryRow(item: item)
                    }
                    DangerButton("Clear what's bought") {
                        model.setMeals { $0.list.finishShop() }
                    }
                } header: {
                    SectionHeader("Bought")
                }
                .lookRows()
            }

            Section {
                NavigationLink {
                    CupboardView()
                } label: {
                    ValueRow("In the cupboard", value: model.meals.cupboard.isEmpty ? "Nothing" : String(model.meals.cupboard.count))
                }
                UsualBuysLink()
            } footer: {
                FooterText("Staples you always keep, such as salt and oil, are never put on the list by the meals.")
            }
            .lookRows()

            ShoppingChoicesSection()

            if model.meals.pantry.isOn {
                Section {
                    NavigationLink { WhatWeHaveView() } label: { ValueRow("Use what we have", value: WhatWeHaveView.count(model.meals.pantry)) }
                } footer: {
                    TipText("What you tick off is taken to be in, so the meals leave it off.")
                }
                .lookRows()
            }
        }
        .saysWhatHappened()
        .pushedTitle("Shopping list")
        .navigationSubtitle(left == 0 ? "" : "\(left) to get")
        .scrollDismissesKeyboard(.immediately)
        // A tap for an item ticked off, not for one put back or cleared.
        .sensoryFeedback(trigger: list.bought.count) { before, after in after > before ? .success : nil }
        // Kept in step with the outside lists that are on: when the list opens, on a pull, and
        // after each change here.
        .task { await model.syncOutsideLists() }
        .refreshable { await model.syncOutsideLists() }
        .onChange(of: model.meals.list) { Task { await model.syncOutsideLists() } }
        .comesBackInTheShop()
        .lookPage()
    }

    private func add() {
        let name = newItem.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        model.setMeals { $0.list.add(name, reason: .added(by: nil)) }
        newItem = ""
    }
}

/// The list's own choices, at its foot: where you shop, lists joined to it, and what is in a packet.
private struct ShoppingChoicesSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let joined = model.meals.outsideLists.filter { $0.access != .off }, labels = model.meals.labels.count
        Section {
            NavigationLink { ShopsSettingsView() } label: {
                ValueRow("Shops", value: model.meals.shops.shops.isEmpty ? "None" : String(model.meals.shops.shops.count))
            }
            .accessibilityIdentifier("shopping-shops")
            NavigationLink { OutsideListsView() } label: {
                ValueRow("Add by voice", value: joined.isEmpty ? "Off" : joined.map(\.kind.label).joined(separator: ", "))
            }
            .accessibilityIdentifier("shopping-by-voice")
            NavigationLink { FoodLabelsView() } label: { ValueRow("Food labels", value: labels > 0 ? String(labels) : model.foodLabelsOn ? "On" : "Off") }
                .accessibilityIdentifier("shopping-labels")
        }
        .lookRows()
    }
}

/// One item: tap to tick it off, or to put it back. Swipe it, or press and hold, to delete it.
private struct GroceryRow: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let item: GroceryItem
    @State private var missing = false

    var body: some View {
        let why = [item.missedNote(), item.why(calendar: .current)].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
        Button(action: tick) {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                // The accent, as the circle in To do.
                Image(systemName: item.ticked ? "checkmark.circle.fill" : "circle")
                    .imageScale(.large)
                    .foregroundStyle(Color.accentColor)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.line)
                        .strikethrough(item.ticked)
                        .foregroundStyle(item.ticked ? Brand.inkMuted : Color.primary)
                    if !why.isEmpty {
                        Text(why)
                            .font(.footnote)
                            .foregroundStyle(Brand.inkMuted)
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .swipeActions(edge: .trailing) {
            Button("Delete", role: .destructive, action: remove)
            if !item.ticked { Button("Didn't have it") { missing = true } }
        }
        .contextMenu {
            Button(item.ticked ? "Put back on the list" : "Tick off", action: tick)
            if !item.ticked { Button("Didn't have it") { missing = true } }
            UsualBuyButton(name: item.name)
            Button("Delete", role: .destructive, action: remove)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(why.isEmpty ? item.line : "\(item.line). \(why)")
        .accessibilityValue(item.ticked ? "Bought" : "To buy")
        .accessibilityHint(item.ticked ? "Puts it back on the list" : "Ticks it off")
        .accessibilityAddTraits(.isButton)
        .asksAboutMissing(item, isPresented: $missing)
    }

    /// The move to Bought, or back, is animated unless Reduce Motion is on.
    private func tick() {
        withAnimation(reduceMotion ? nil : .default) {
            model.setMeals { $0.list.tick(item.id, !item.ticked) }
        }
    }

    private func remove() {
        withAnimation(reduceMotion ? nil : .default) {
            model.setMeals { $0.list.remove(item.id) }
        }
        let gone = item
        ResultDesk.shared.say("Deleted \(gone.name)", undo: { model.setMeals { $0.list.putBack(gone) } })
    }
}

/// What the planned meals would change on the list, shown before anything is changed. One tap
/// applies all of it.
struct GroceryBuildView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var span = Span.thisWeek
    @Environment(\.dynamicTypeSize) private var textSize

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
        // Each plate as it is planned here (`HealthPlates`): the same as the meals with no health plan.
        let days = span.days(from: Date(), calendar: .current)
        let proposal = model.fittedMeals(on: days).proposal(for: days, people: model.mealPeople,
                                              visitors: model.vault.visitors)
        let diff = proposal.diff
        Form {
            Section {
                // A menu cut its choice to "The res…is week" at the largest text sizes on an
                // iPhone (26 Dec 2026). There the choices are rows of their own, which wrap.
                if textSize.isAccessibilitySize {
                    Picker("Meals for", selection: $span) {
                        ForEach(Span.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                } else {
                    Picker("Meals for", selection: $span) {
                        ForEach(Span.allCases, id: \.self) { Text($0.label).tag($0) }
                    }
                }
            } header: {
                // The inline picker's own label is cut short at these sizes, so the section says it.
                if textSize.isAccessibilitySize { SectionHeader("Meals for") }
            }
            .lookRows()

            UsualBuysSection()

            if diff.isEmpty {
                Section {
                    NoticeRow(!proposal.needs.haveIn.isEmpty ? "Everything those meals need is in, or on the list"
                        : proposal.needs.toBuy.isEmpty ? "No meals from recipes on those days" : "The list already has everything those meals need")
                }
                .lookRows()
            }

            if !diff.add.isEmpty {
                Section {
                    ForEach(diff.add) { need in
                        Text(need.amount.text.isEmpty ? need.name : "\(need.name), \(need.amount.text)")
                    }
                } header: {
                    SectionHeader("To add")
                }
                .lookRows()
            }
            if !diff.change.isEmpty {
                Section {
                    ForEach(diff.change) { item in
                        Text(item.line)
                    }
                } header: {
                    SectionHeader("To change")
                }
                .lookRows()
            }
            if !diff.remove.isEmpty {
                Section {
                    ForEach(diff.remove) { item in
                        Text(item.line)
                    }
                } header: {
                    SectionHeader("To remove")
                } footer: {
                    FooterText("Anything you added yourself stays.")
                }
                .lookRows()
            }

            HaveInSection(covers: proposal.needs.haveIn)

            if !proposal.needs.inCupboard.isEmpty {
                Section {
                    ForEach(proposal.needs.inCupboard) { need in
                        Text(need.name)
                    }
                } header: {
                    SectionHeader("Already in the cupboard")
                }
                .lookRows()
            }
            if !proposal.needs.notCounted.isEmpty {
                Section {
                    ForEach(proposal.needs.notCounted, id: \.self) { Text($0) }
                } header: {
                    SectionHeader("Not counted")
                } footer: {
                    FooterText("Their recipes have been deleted, so there is nothing to buy.")
                }
                .lookRows()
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
                .lookRows()
            }
        }
        .pushedTitle("Add what the meals need")
        .lookPage()
        .task { await model.readHealthPlan() }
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
                InlineAddRow(prompt: "Add a staple, such as olive oil", fieldLabel: "Staple to add",
                       buttonLabel: "Add to the cupboard", text: $newItem, add: add)
                FamilySettingNote(.cupboard)
            }
            .lookRows()
            Section {
                if cupboard.isEmpty {
                    Text("Nothing yet")
                        .foregroundStyle(Brand.inkMuted)
                }
                ForEach(cupboard, id: \.self) { Text($0) }
                    .onDelete { offsets in
                        for index in offsets where cupboard.indices.contains(index) {
                            let name = cupboard[index]
                            model.setMeals { $0.removeFromCupboard(name) }
                        }
                    }
            } footer: {
                TipText("Swipe a staple to remove it.")
            }
            .lookRows()
        }
        .pushedTitle("In the cupboard")
        .lookPage()
    }

    private func add() {
        let name = newItem
        model.setMeals { $0.addToCupboard(name) }
        newItem = ""
    }
}

/// Meals, Recipes and choices: how much each person eats.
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
                SectionHeader("Portions")
            } footer: {
                TipText("How much of an adult's portion each person eats.")
            }
            .lookRows()
        }
    }
}
