import InglenookCore
import SwiftUI

// Use what we have (Michael, 29 Dec 2026): what is in, leftovers and the freezer list, "Any left?" after dinner, and the
// lines about them on the week, the shopping list and in What Inglenook knows. Everything is said or ticked,
// never counted, and all of it can be changed or deleted here (rule 6).

/// Meals, Recipes and choices, Use what we have.
struct WhatWeHaveView: View {
    @Environment(AppModel.self) private var model
    @State private var typed = ""
    /// What was said back to the last thing typed, and whether it was understood.
    @State private var said: (words: String, isRead: Bool)?
    @State private var editing: PantryItem?
    @State private var confirmingDelete = false

    static func count(_ pantry: Pantry) -> String {
        let count = pantry.items.count + pantry.leftovers.count
        return count == 0 ? "Nothing yet" : count == 1 ? "1 thing" : "\(count) things"
    }

    var body: some View {
        let pantry = model.meals.pantry
        Form {
            Section {
                Toggle("Use what we have", isOn: Binding(get: { model.meals.pantry.isOn }, set: { model.setUsesWhatWeHave($0) }))
                    .accessibilityIdentifier("pantry-on")
            } footer: {
                FooterText(pantry.isOn
                    ? "What you tick off the shopping list is probably in, and cooking a planned dinner takes its ingredients off. What isn't sure is bought."
                    : "Plans dinners and lunches from leftovers and what is in, and leaves it off the shopping list. There is no stock to count. Off, meals work as they always have.")
            }
            .lookRows()

            if pantry.isOn {
                Section {
                    AddRow("Such as half a cabbage, some mince", text: $typed, addLabel: "Add what is in", wraps: true, fieldLabel: "What is in", add: add)
                    FridgePhotoButton { said = ($0, true) }
                    if let said { NoticeRow(said.words, kind: said.isRead ? .done : .warning) }
                } header: {
                    SectionHeader("What we have in")
                } footer: {
                    FooterText("Add when it was bought or its use by, such as mince bought today, or chicken use by Friday. You can say it in the conversation too: \u{201C}We've got half a cabbage and some mince\u{201D}.")
                }
                .lookRows()
                Section {
                    NavigationLink("Plan dinners and lunches from it") { PlanDinnersView(days: PlanDinnersView.week(from: Date()), rooms: [:]) }
                }
                .lookRows()
            }

            if pantry.isOn, !pantry.knowsSomething {
                Section {
                    EmptyState(title: "Nothing noted yet", systemImage: "refrigerator",
                               message: "Type a few things above, or tick things off the shopping list as you buy them.")
                }
                .lookRows()
            }
            PantryItemSections(editing: $editing)
            LeftoverSections()

            if pantry.isOn {
                Section {
                    Stepper("At most \(pantry.leftoversAWeek) a week", value: Binding(
                        get: { model.meals.pantry.leftoversAWeek },
                        set: { most in model.setMeals { $0.pantry.setLeftoversAWeek(most) } }), in: Pantry.leftoverChoices)
                } header: {
                    SectionHeader("Dinners of leftovers")
                } footer: {
                    FooterText("Leftovers in the fridge are eaten within 2 days or frozen, and rice within 1. They are reheated once, so a dish made from them is never kept.")
                }
                .lookRows()
                LunchSettingsSection()
                FridgePhotosSection()
            }

            if pantry.knowsSomething || pantry.lunches.knowsSomething {
                Section {
                    Button("Delete all of it", role: .destructive) { confirmingDelete = true }
                        .confirmationDialog("Delete everything noted here?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                            Button("Delete all of it", role: .destructive) { model.setMeals { $0.pantry.clear() } }
                        } message: {
                            Text("What is in, the leftovers, the freezer list and where each lunch is eaten. Recipes, meals and the shopping list stay.")
                        }
                }
                .lookRows()
            }

            Section {
                HowThisWorksLink(paragraphs: [
                    "In is what you've said lately. Probably in is what you ticked off, or said a while ago. Not sure is anything older: it is bought again, so nothing runs short. Salt, oil and the like are taken as in.",
                    "A photo of the fridge, cupboard or freezer is drawn again with nothing of where or when it was taken, and Apple's model on this device names the foods. Each counts only once you tap It's in, and a use by is only ever what you give. The photos are held in memory, never kept, and go when you tap Done or Cancel, or Inglenook locks. None is sent anywhere unless you switch Fridge photos on, and then one goes to Claude only when you look at it and tap Send.",
                    "Nothing past its use by is ever planned. Best before is only about quality. Fresh food is planned for a child only once Inglenook knows when it was bought or its use by. Whole fresh vegetables and fruit, such as carrots or apples, don't wait for that. Cut fruit does, and so does anything sliced, cooked or sold as salad.",
                    "Leftovers for lunch follow the Food Standards Agency: eaten within 2 days, and cold only if they went in the fridge within 2 hours of cooking and stay cold until they are eaten. Rice is eaten within 1 day, as the NHS says, and here always hot.",
                    "Allergies come first. Leftovers keep the allergens of the dish they came from, whatever happens to the recipe. A help, not a promise: read the label.",
                    "A child's portion is never made smaller to save money or to stretch a dish. A dish with leftovers in the plan is cooked bigger.",
                    "All of it is kept in Inglenook's vault and worked out on this device. No AI sees it, unless you ask for a dish for odd bits. Then it is told the names of the foods on the screen and nothing else."
                ])
            }
            .lookRows()
        }
        .pushedTitle("Use what we have")
        .scrollDismissesKeyboard(.immediately)
        .lookPage()
        .task { model.takeOffCookedDinners() }
        .sheet(item: $editing) { item in
            NavigationStack { PantryItemEditor(item: item) }.talksInFront()
        }
    }

    private func add() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let answer = model.noteFoods(text)
        said = answer
        // Left to put right when it wasn't understood.
        if answer.isRead { typed = "" }
    }
}

/// A day in a few words: "today", "Friday", "14 January".
enum PantryDays {
    static func words(_ stamp: String) -> String {
        let calendar = Calendar.current
        guard let days = MealDay.days(from: MealDay.stamp(Date(), calendar: calendar), to: stamp), let date = MealDay.date(stamp, calendar: calendar) else { return stamp }
        switch days {
        case 0: return "today"
        case 1: return "tomorrow"
        case -1: return "yesterday"
        case 2...6: return date.formatted(.dateTime.weekday(.wide))
        default: return date.formatted(.dateTime.day().month(.wide))
        }
    }
}

/// The foods, what needs using first and then by how sure each is. A tap opens one to change or delete.
private struct PantryItemSections: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: PantryItem?

    var body: some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        let items = model.meals.pantry.listed(on: today)
        let titles = ["Needs using"] + PantryItem.Sure.allCases.map(\.label)
        ForEach(titles.filter { title in items.contains { self.title(of: $0, on: today) == title } }, id: \.self) { title in
            Section {
                ForEach(items.filter { self.title(of: $0, on: today) == title }) { item in
                    Button { editing = item } label: { PantryItemRow(item: item, today: today) }
                        .tint(.primary)
                        .accessibilityHint("Changes or deletes it")
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.setMeals { $0.pantry.remove(item.id) } }
                        }
                }
            } header: {
                SectionHeader(title)
            } footer: {
                if title == PantryItem.Sure.notSure.label { FooterText("The shopping list buys these when a meal needs them. Tap one if it is there after all.") }
            }
            .lookRows()
        }
    }
}

extension PantryItemSections {
    /// The heading a food goes under.
    private func title(of item: PantryItem, on day: String) -> String {
        item.wantsUsing(on: day) ? "Needs using" : item.sure(on: day).label
    }
}

/// "Mince", over "500 g. Use by Friday."
private struct PantryItemRow: View {
    @Environment(AppModel.self) private var model
    let item: PantryItem
    let today: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(item.name)
            if !notes.isEmpty {
                Text(notes.joined(separator: ". "))
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private var notes: [String] {
        var notes: [String] = []
        if let howMuch = item.howMuch { notes.append(howMuch.prefix(1).uppercased() + howMuch.dropFirst()) }
        if item.isFrozen { notes.append("In the freezer") }
        if item.origin == .photo { notes.append("From a photo, confirmed by you") }
        if item.isPastUseBy(on: today) {
            notes.append("Past its use by, so throw it away")
        } else if let useBy = item.useBy {
            notes.append("Use by \(PantryDays.words(useBy))")
        } else if let bestBefore = item.bestBefore {
            notes.append(bestBefore < today ? "Past its best before, which is only about quality" : "Best before \(PantryDays.words(bestBefore))")
        } else if let boughtOn = item.boughtOn {
            notes.append("Bought \(PantryDays.words(boughtOn))")
        }
        if item.needsAgeForAChild, model.mealPeople.contains(where: { $0.stage == .child }) { notes.append("Not for children until you say when it was bought") }
        return notes
    }
}

/// Changes one food, or deletes it. Saving says how it is now.
private struct PantryItemEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    private let item: PantryItem
    @State private var name: String
    @State private var amount: String
    @State private var knowsBought: Bool
    @State private var bought: Date
    @State private var hasUseBy: Bool
    @State private var useBy: Date
    @State private var hasBestBefore: Bool
    @State private var bestBefore: Date
    @State private var isFrozen: Bool
    @State private var needsUsing: Bool
    @State private var isThere: Bool
    @State private var problem: String?

    init(item: PantryItem) {
        self.item = item
        let today = Date(), calendar = Calendar.current
        func date(_ stamp: String?) -> Date { stamp.flatMap { MealDay.date($0, calendar: calendar) } ?? today }
        _name = State(initialValue: item.name)
        _amount = State(initialValue: item.howMuch ?? "")
        _knowsBought = State(initialValue: item.boughtOn != nil)
        _bought = State(initialValue: date(item.boughtOn))
        _hasUseBy = State(initialValue: item.useBy != nil)
        _useBy = State(initialValue: date(item.useBy))
        _hasBestBefore = State(initialValue: item.bestBefore != nil)
        _bestBefore = State(initialValue: date(item.bestBefore))
        _isFrozen = State(initialValue: item.isFrozen)
        _needsUsing = State(initialValue: item.needsUsing)
        _isThere = State(initialValue: item.sure(on: MealDay.stamp(today, calendar: calendar)) != .notSure)
    }

    /// Every box on the form, kept across a lock and put back (`KeptTyped`).
    private struct Typed: Codable, Equatable {
        var name: String
        var amount: String
        var isThere: Bool
        var needsUsing: Bool
        var isFrozen: Bool
        var knowsBought: Bool
        var bought: Date
        var hasUseBy: Bool
        var useBy: Date
        var hasBestBefore: Bool
        var bestBefore: Date
    }

    private var typed: Typed {
        get { Typed(name: name, amount: amount, isThere: isThere, needsUsing: needsUsing, isFrozen: isFrozen, knowsBought: knowsBought, bought: bought, hasUseBy: hasUseBy, useBy: useBy, hasBestBefore: hasBestBefore, bestBefore: bestBefore) }
        nonmutating set {
            name = newValue.name
            amount = newValue.amount
            isThere = newValue.isThere
            needsUsing = newValue.needsUsing
            isFrozen = newValue.isFrozen
            knowsBought = newValue.knowsBought
            bought = newValue.bought
            hasUseBy = newValue.hasUseBy
            useBy = newValue.useBy
            hasBestBefore = newValue.hasBestBefore
            bestBefore = newValue.bestBefore
        }
    }

    var body: some View {
        Form {
            if let problem {
                Section { NoticeRow(problem, kind: .problem) }
                    .lookRows()
            }
            Section {
                TextField("Food", text: $name)
                    .accessibilityLabel("Food")
                TextField("How much, if you know", text: $amount)
                    .accessibilityLabel("How much")
            } footer: {
                FooterText("Such as 500 g, 2 tins or half.")
            }
            .lookRows()
            Section {
                Toggle("It's there", isOn: $isThere)
                Toggle("Needs using up", isOn: $needsUsing)
                Toggle("In the freezer", isOn: $isFrozen)
            } footer: {
                FooterText("With It's there off, the shopping list buys it when a meal needs it.")
            }
            .lookRows()
            Section {
                Toggle("Know when it was bought", isOn: $knowsBought)
                if knowsBought { DatePicker("Bought", selection: $bought, in: ...Date(), displayedComponents: .date) }
                Toggle("Has a use by", isOn: $hasUseBy)
                if hasUseBy { DatePicker("Use by", selection: $useBy, displayedComponents: .date) }
                Toggle("Has a best before", isOn: $hasBestBefore)
                if hasBestBefore { DatePicker("Best before", selection: $bestBefore, displayedComponents: .date) }
            } footer: {
                FooterText("Nothing is planned after its use by. Best before is only about quality.")
            }
            .lookRows()
            Section {
                Button("Delete", role: .destructive) {
                    model.setMeals { $0.pantry.remove(item.id) }
                    dismiss()
                }
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle("What is in")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        .wayOut(keeping: Binding(get: { typed }, set: { typed = $0 }), as: .pantry, of: item.id.uuidString) { $0.name }
        .saveButton(missing: WhatIsMissing.words(name, says: "Say what the food is."), action: save)
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 480)
        #endif
    }

    private func save() {
        guard let size = PantryItem.amount(typed: amount, of: name) else {
            problem = "That amount couldn't be read. Try 500 g, 2 tins or half, or leave it empty."
            return
        }
        func stamp(_ date: Date) -> String { MealDay.stamp(date, calendar: .current) }
        // Found by photo and still with no date, its age is as unknown as it was.
        let isDated = knowsBought || hasUseBy || hasBestBefore
        let changed = PantryItem(id: item.id, name: name, amount: size, origin: item.origin == .photo && !isDated ? .photo : .said, seenOn: stamp(Date()), boughtOn: knowsBought ? stamp(bought) : nil,
                                 useBy: hasUseBy ? stamp(useBy) : nil, bestBefore: hasBestBefore ? stamp(bestBefore) : nil, isFrozen: isFrozen,
                                 needsUsing: needsUsing, isDoubtful: !isThere, listItem: item.listItem)
        model.setMeals { $0.pantry.change(changed) }
        dismiss()
    }
}

/// The leftovers in the fridge, the freezer list, and the last two days' meals to add some from.
private struct LeftoverSections: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pantry = model.meals.pantry
        let fridge = pantry.leftovers.filter { $0.frozenOn == nil }, freezer = pantry.leftovers.filter { $0.frozenOn != nil }
        let meals = pantry.isOn ? model.meals.couldHaveLeft(now: Date(), calendar: .current) : []
        if !fridge.isEmpty || !meals.isEmpty {
            Section {
                ForEach(fridge) { LeftoverRows(leftover: $0) }
                ForEach(meals) { eaten in
                    Menu("Add some of \(PantryDays.words(eaten.day))'s \(eaten.name)") {
                        ForEach([AnyLeft.some, .enough], id: \.self) { much in
                            Button(much.label) { _ = model.answerAnyLeft(much, for: eaten) }
                        }
                    }
                }
            } header: {
                SectionHeader("Leftovers in the fridge")
            }
            .lookRows()
        }
        if !freezer.isEmpty {
            Section {
                ForEach(freezer) { LeftoverRows(leftover: $0) }
            } header: {
                SectionHeader("Freezer")
            }
            .lookRows()
        }
    }
}

/// One leftover: what it is, how long it has, and what to do with it.
private struct LeftoverRows: View {
    @Environment(AppModel.self) private var model
    let leftover: KeptLeftover

    var body: some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        VStack(alignment: .leading, spacing: 2) {
            Text(leftover.title)
            Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
            Text(leftover.note(today: today)).font(.footnote).foregroundStyle(Brand.inkMuted)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        if leftover.mayBeFrozen(on: today) {
            Button("Freeze it") { model.setMeals { $0.pantry.freeze(leftover.id, today: today) } }
                .accessibilityLabel("Freeze the \(leftover.title)")
        }
        Button("It's gone", role: .destructive) { model.setMeals { $0.pantry.removeLeftover(leftover.id) } }
            .accessibilityLabel("The \(leftover.title) is gone")
    }

    /// "Enough for another meal, cooked yesterday", "Some, frozen 4 January".
    private var line: String {
        let much = leftover.much == .enough ? "Enough for another meal" : "Some"
        if let frozenOn = leftover.frozenOn { return "\(much), frozen \(PantryDays.words(frozenOn))" }
        return "\(much), cooked \(PantryDays.words(leftover.day))"
    }
}

// MARK: After dinner

/// Home, after dinner: "Any left of the cottage pie?" One tap, or none: it goes at noon the next day by itself.
struct AfterDinnerSection: View {
    @Environment(AppModel.self) private var model
    /// What was just put down, while Freeze it is offered.
    @State private var kept: UUID?
    /// Dinners that will be cooked afresh, since there wasn't enough left.
    @State private var changed: [String] = []

    var body: some View {
        let today = MealDay.stamp(Date(), calendar: .current)
        if !changed.isEmpty {
            Section {
                Text("\(changed.formatted(.list(type: .and))) will be cooked afresh. Add what the meals need to the shopping list to buy for it.")
                    .fixedSize(horizontal: false, vertical: true)
                Button("OK") { changed = [] }
            } header: {
                SectionHeader("Not enough left")
            }
            .lookRows()
        } else if let kept, let leftover = model.meals.pantry.leftover(of: kept) {
            Section {
                Text(leftover.note(today: today)).fixedSize(horizontal: false, vertical: true)
                if leftover.frozenOn == nil { LeftoverUseRows(leftover: leftover) }
                if model.meals.plannedUse(of: kept) == nil, leftover.mayBeFrozen(on: today) {
                    Button("Freeze it") { model.setMeals { $0.pantry.freeze(kept, today: today) } }
                }
                Button("Done") { self.kept = nil }
            } header: {
                SectionHeader(leftover.frozenOn == nil ? "In the fridge" : "On the freezer list")
            }
            .lookRows()
        } else if let eaten = model.dinnerToAsk() {
            Section {
                ForEach(AnyLeft.allCases, id: \.self) { left in
                    Button(left.label) { answer(left, for: eaten) }
                        .accessibilityIdentifier("any-left-\(left.rawValue)")
                }
                Button("Skip") { model.setMeals { $0.skipAsking(about: eaten) } }
                    .accessibilityHint("It isn't asked again")
            } header: {
                SectionHeader("Any left of the \(eaten.name)?")
            } footer: {
                FooterText("So it is eaten or frozen in time, and not cooked twice.")
            }
            .lookRows()
        }
    }

    private func answer(_ left: AnyLeft, for eaten: EatenDish) {
        changed = model.answerAnyLeft(left, for: eaten)
        kept = left == .none ? nil : eaten.id
    }
}

// MARK: On the week, a meal, the shopping list and What Inglenook knows

/// The week of meals: the way to plan it from what is in. Only with Use what we have on.
struct WhatWeHaveWeekSection: View {
    @Environment(AppModel.self) private var model
    let days: [String]
    let rooms: [String: EveningRoom]

    var body: some View {
        if model.meals.pantry.isOn {
            Section {
                if !days.isEmpty { NavigationLink("Plan dinners and lunches from what we have") { PlanDinnersView(days: days, rooms: rooms) } }
                NavigationLink { WhatWeHaveView() } label: { ValueRow("What we have in", value: WhatWeHaveView.count(model.meals.pantry)) }
            }
            .lookRows()
        }
    }
}

/// In a meal: how much more to cook, because a later one is planned from it.
struct CookMoreSection: View {
    @Environment(AppModel.self) private var model
    let day: String
    let dishes: [Dish]

    var body: some View {
        let lines = day >= MealDay.stamp(Date(), calendar: .current) ? dishes.flatMap { model.meals.cookMore(for: $0, people: model.mealPeople) } : []
        if !lines.isEmpty {
            Section {
                ForEach(lines, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            } header: {
                SectionHeader("Cook more")
            } footer: {
                FooterText("The shopping list allows for it. Everyone's portion tonight stays as it is.")
            }
            .lookRows()
        }
    }
}

/// What the meals need that is in already, before the list is changed. Anything that isn't there is one tap to buy.
struct HaveInSection: View {
    @Environment(AppModel.self) private var model
    let covers: [PantryCover]

    var body: some View {
        if !covers.isEmpty {
            Section {
                ForEach(covers) { cover in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(cover.line).fixedSize(horizontal: false, vertical: true)
                        Button("It isn't there") { model.setMeals { book in for id in cover.items { book.pantry.remove(id) } } }
                            .font(.footnote)
                            .buttonStyle(.borderless)
                            .frame(minHeight: 44)
                            .accessibilityLabel("The \(cover.name) isn't there")
                            .accessibilityHint("Buys it")
                    }
                }
            } header: {
                SectionHeader("In already")
            } footer: {
                FooterText("From what you ticked off or said, so it isn't bought again.")
            }
            .lookRows()
        }
    }
}

/// What Inglenook knows, What we have in: the count, and the way to change or delete each or all of it (rule 6).
struct PantryKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let pantry = model.meals.pantry
        if pantry.isOn || pantry.knowsSomething || pantry.lunches.knowsSomething {
            Section {
                NavigationLink { WhatWeHaveView() } label: { ValueRow("What we have in", value: WhatWeHaveView.count(pantry)) }
            } footer: {
                FooterText("Food you said or ticked off, leftovers, the freezer list and where each person has lunch, for Use what we have in Meals. Change or delete any of it there, or all of it.")
            }
            .lookRows()
        }
    }
}
