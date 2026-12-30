import InglenookCore
import SwiftUI

// "What shall we eat?" (asked for by Michael, 30 Dec 2026): the button on Home and in Meals, the few dinners it offers,
// and the rows under a turn in the conversation. One tap chooses, and the shopping for it is the next.

/// Home's one line for it, while tonight has no dinner.
struct WhatToEatButton: View {
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            Label {
                Text("What shall we eat?").font(.headline).foregroundStyle(Color.primary)
            } icon: {
                Image(systemName: "fork.knife").foregroundStyle(Brand.tileInk)
            }
            .frame(maxWidth: .infinity, minHeight: 32, alignment: .leading)
            .homeCard(padding: 14, fill: Brand.tileWash)
            .contentShape(.rect(cornerRadius: 20))
        }
        .buttonStyle(.plain)
        .accessibilityHint("Offers three dinners for tonight")
        .accessibilityIdentifier("home-what-to-eat")
    }
}

/// The same in Meals, for the week on show, with the favourites it chooses from.
struct WhatToEatSection: View {
    @Environment(AppModel.self) private var model
    @State private var choosing = false

    var body: some View {
        Section {
            Button("What shall we eat?") { choosing = true }
                .accessibilityIdentifier("meals-what-to-eat")
                .sheet(isPresented: $choosing) { WhatToEatSheet().environment(model).talksInFront() }
            NavigationLink { FavouritesView() } label: { ValueRow("Favourites", value: FavouritesView.count(model.meals.favourites.count)) }
        }
        .lookRows()
    }
}

struct WhatToEatSheet: View {
    var body: some View {
        NavigationStack {
            WhatToEatView().toolbar { CloseToolbarItem() }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 520)
        #endif
    }
}

/// Three dinners at most for one evening, with a reason each. Nothing is asked first, and nothing is on the plan until a tap.
struct WhatToEatView: View {
    @Environment(AppModel.self) private var model
    @State private var day: String?
    @State private var ideas: [DinnerIdea] = []
    @State private var passed: Set<String> = []
    @State private var chosen: ChosenDinners?
    /// What was said about the last tap.
    @State private var said: (words: String, isDone: Bool)?
    @State private var worked = false

    var body: some View {
        Form {
            if !model.meals.hasDinners {
                nothingYet
            } else if let chosen {
                Section {
                    if let said { NoticeRow(said.words, kind: .done) }
                    ChosenDinnerRows(chosen: chosen) { self.chosen = $0 } undo: {
                        model.takeBack(chosen)
                        self.chosen = nil
                        said = (EatWords.undone, true)
                        work()
                    }
                }
                .lookRows()
                Section {
                    NavigationLink("Put the week's shopping together") { WeekShopView(days: PlanDinnersView.week(from: Date())) }
                    if model.nextDinner != nil { Button("Choose another evening") { startAgain() } }
                }
                .lookRows()
            } else if worked, let day {
                offers(day)
            } else if worked {
                Section { NoticeRow("Every evening this week has a dinner") }
                    .lookRows()
            }
        }
        .pushedTitle("What shall we eat?")
        .lookPage()
        .onAppear { if !worked { startAgain() } }
        // After something is added to choose from, or a recipe is changed.
        .onChange(of: model.meals.favourites) { _, _ in if chosen == nil { work() } }
        .onChange(of: model.meals.recipes) { _, _ in if chosen == nil { work() } }
        .task { await model.readHealthPlan() }
    }

    @ViewBuilder private var nothingYet: some View {
        Section {
            EmptyState(title: "Nothing to choose from yet", systemImage: "fork.knife",
                       message: "Add a few dinners you like. A name is enough, and you can paste a whole list.")
            NavigationLink("Add favourites") { FavouritesView() }
            NavigationLink("Recipes") { RecipesView() }
        }
        .lookRows()
    }

    @ViewBuilder private func offers(_ day: String) -> some View {
        Section {
            if let said { NoticeRow(said.words, kind: said.isDone ? .done : .note) }
            ForEach(ideas, id: \.pick) { idea in
                Button { choose([idea]) } label: { DinnerIdeaLabel(idea: idea) }
                    .accessibilityHint("Puts it on the plan")
                    .accessibilityIdentifier("eat-idea-\(ideas.firstIndex(of: idea) ?? 0)")
            }
        } header: {
            SectionHeader(MealWeekView.dayTitle(day))
        } footer: {
            if MealCheck.allergyMatters(for: ideas.map(\.dish), people: model.mealPeople) { FooterText(MealCheck.nothingFound) }
        }
        .lookRows()

        Section {
            if !ideas.isEmpty { Button("Just pick one") { pickOne(day) }.accessibilityIdentifier("eat-pick-one") }
            Button(ideas.isEmpty && !passed.isEmpty ? "Start from the top" : "Something else") { somethingElse() }
                .accessibilityHint("Offers three more")
                .accessibilityIdentifier("eat-something-else")
            NavigationLink("Pick the week") {
                let week = PlanDinnersView.week(from: Date())
                PlanDinnersView(days: week, rooms: model.evenings(week).rooms)
            }
            .accessibilityIdentifier("eat-pick-week")
        }
        .lookRows()

        Section {
            Picker("Evening", selection: Binding(get: { day }, set: { new in
                self.day = new
                passed = []
                said = nil
                work()
            })) {
                ForEach(evenings, id: \.self) { Text(MealWeekView.dayTitle($0)).tag($0) }
            }
            .tint(Brand.inkMuted)
            NavigationLink { FavouritesView() } label: { ValueRow("Favourites", value: FavouritesView.count(model.meals.favourites.count)) }
            HowThisWorksLink("How these are chosen", paragraphs: [
                "They are your own recipes and favourites, and no AI chooses them. Allergies come first: a dish someone eating mustn't have is never offered. Then what the evening allows, busy or free, then what needs using, then what you like and haven't had in a while.",
                "A favourite with only a name has no ingredients to check. For someone with an allergy it comes last, says so, and is never picked for you.",
                "A dish isn't offered within a week of the last time. When you last had it comes from the meals you have planned here, and nothing else is kept."
            ])
        }
        .lookRows()
    }

    /// The evenings of the next week with no dinner, the one on show among them.
    private var evenings: [String] {
        PlanDinnersView.week(from: Date()).filter { $0 == day || model.meals.plan.meal(on: $0, at: .dinner)?.dishes.isEmpty ?? true }
    }

    private func startAgain() {
        chosen = nil
        said = nil
        passed = []
        day = model.nextDinner
        work()
    }

    private func work() {
        ideas = day.map { model.dinners(for: $0, passed: passed) } ?? []
        if ideas.isEmpty, day != nil, model.meals.hasDinners { said = (passed.isEmpty ? EatWords.nothingFits : EatWords.noMore, false) }
        worked = true
    }

    private func somethingElse() {
        said = nil
        if ideas.isEmpty { passed = [] } else { passed.formUnion(ideas.map(\.pick)) }
        work()
    }

    private func pickOne(_ day: String) {
        guard let idea = model.dinnerToPick(for: day, passed: passed) else { return said = (EatWords.needsChecking, false) }
        choose([idea])
    }

    private func choose(_ ideas: [DinnerIdea]) {
        let made = model.chooseDinners(ideas)
        guard !made.dinners.isEmpty else { return startAgain() }
        said = (model.wordsForPlan(ideas), true)
        chosen = made
    }
}

/// A dinner's name with the reason for it.
struct DinnerIdeaLabel: View {
    let idea: DinnerIdea

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(idea.dish.title).font(.headline).foregroundStyle(Color.primary)
            ForEach([idea.reason, idea.isUnchecked ? DinnerIdea.uncheckedWords : nil].compactMap { $0 }, id: \.self) { line in
                Text(line).font(.subheadline).foregroundStyle(Brand.inkMuted)
            }
        }
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// After a dinner is chosen: its shopping in one tap, asked for only when it has no recipe, and Undo for both.
struct ChosenDinnerRows: View {
    @Environment(AppModel.self) private var model
    let chosen: ChosenDinners
    let change: (ChosenDinners) -> Void
    let undo: () -> Void
    @State private var typingFor: ChosenDinners.Planned?

    var body: some View {
        let bare = model.meals.needsShoppingTyped(chosen)
        if let bare {
            Button("Say what to buy for \(bare.title)") { typingFor = bare }
                .accessibilityIdentifier("eat-type-shopping")
                .sheet(item: $typingFor) { dinner in
                    DinnerShoppingSheet(dinner: dinner, chosen: chosen, done: change).environment(model).talksInFront()
                }
        }
        if chosen.hasShopped {
            NavigationLink { GroceryListView() } label: { ValueRow("Shopping list", value: model.meals.list.summary) }
        } else {
            let diff = model.shopping(for: chosen), count = diff.add.count + diff.change.count
            if count > 0 {
                Button("Add \(EatWords.things(count)) to the shopping list") { change(model.shop(for: chosen)) }
                    .accessibilityIdentifier("eat-shop")
            } else if bare == nil {
                Text("Everything it needs is in, or on the list")
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        Button("Undo", action: undo)
            .accessibilityHint("Takes it off the plan, and off the list what was added for it")
            .accessibilityIdentifier("eat-undo")
    }
}

/// What a dinner that is only a name needs. Kept as its recipe, so it is asked once.
struct DinnerShoppingSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let dinner: ChosenDinners.Planned
    let chosen: ChosenDinners
    let done: (ChosenDinners) -> Void
    @State private var text = ""
    @State private var problem: String?

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Such as 500 g mince, potatoes, peas", text: $text, axis: .vertical)
                        .lineLimit(3...)
                        .accessibilityLabel("What to buy")
                    if let problem { NoticeRow(problem, kind: .warning) }
                } header: {
                    SectionHeader("What does \(dinner.title) need?")
                } footer: {
                    FooterText("With commas or a line each. It is kept as this dinner's recipe, so you are asked once. Amounts are for everyone having it.")
                }
                .lookRows()
                if let warnings {
                    MealWarningsSection(warnings: warnings, allergyMatters: true)
                }
            }
            .lookPage()
            .navigationTitle("What to buy")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: add).disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 420, minHeight: 360)
        #endif
    }

    /// The allergy check on what has been typed so far, for a family with someone to check for. Nothing is kept by it.
    private var warnings: [MealWarning]? {
        guard let dish = model.meals.plan.dish(dinner.id), MealCheck.allergyMatters(for: [dish], people: model.mealPeople) else { return nil }
        var book = model.meals, trying = chosen
        guard (try? book.setShopping(text, for: dinner, chosen: &trying, people: model.mealPeople)) != nil, let cooked = book.plan.dish(dinner.id) else { return nil }
        return MealCheck.warnings(for: cooked, in: book, people: model.mealPeople)
    }

    private func add() {
        var changed = chosen
        if let why = model.setShopping(text, for: dinner, in: &changed) { return problem = why }
        done(model.shop(for: changed))
        dismiss()
    }
}

/// Under a turn in the conversation that offered dinners, or where one was chosen.
struct EatTurnRows: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let turn: EatTurn
    var disabled = false

    var body: some View {
        // Only under the last turn: further up, the plan has moved on.
        if exchange.id == model.exchanges.last?.id {
            if let chosen = turn.chosen {
                // Chosen in words, the answer above says it.
                if turn.wasTapped { NoticeRow(model.wordsForPlan(turn.ideas), kind: .done) }
                ChosenDinnerRows(chosen: chosen) { model.setChosen($0, in: exchange.id) } undo: { model.undoEat(in: exchange.id) }
                    .disabled(disabled)
            } else if turn.isOpen {
                if turn.isWeek {
                    Button("Put them on the plan") { model.choose(turn.ideas, in: exchange.id) }
                        .disabled(disabled)
                } else {
                    ForEach(turn.ideas, id: \.pick) { idea in
                        Button { model.choose([idea], in: exchange.id) } label: { DinnerIdeaLabel(idea: idea) }
                            .accessibilityHint("Puts it on the plan")
                            .disabled(disabled)
                    }
                    ForEach(["Just pick one", "Something else", "Pick the week"], id: \.self) { words in
                        Button(words) { Task { await model.say(words) } }
                            .disabled(disabled)
                    }
                }
            }
        }
    }
}
