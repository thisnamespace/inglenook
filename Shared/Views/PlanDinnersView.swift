import InglenookCore
import SwiftUI

/// A dinner for each empty evening, from the family's own recipes, favourites and what is in (`DinnerPlanner`), and the lunches
/// leftovers would make (`LunchPlanner`). Plain code offers and
/// the person chooses: nothing is on the plan until the tap at the end.
struct PlanDinnersView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let days: [String]
    /// How much room each evening has, from the calendar, as the week has it.
    let rooms: [String: EveningRoom]

    @State private var ideas: [DinnerIdea] = []
    @State private var worked = false
    /// Evenings whose dinner was switched off here.
    @State private var left: Set<String> = []
    /// What was passed over for each evening, by "Something else".
    @State private var passed: [String: Set<String>] = [:]
    /// Lunches leftovers would make, and who has to be asked about theirs first.
    @State private var lunches: [LunchIdea] = []
    @State private var lunchAsk: FamilyProfile?
    /// Lunches switched on or off here.
    @State private var lunchChoices: [LunchIdea.ID: Bool] = [:]
    /// The foods a brain would be told, if one is asked for a dish for them.
    @State private var oddBits: [String] = []
    @State private var typed = ""
    @State private var said: (words: String, isRead: Bool)?
    /// The shopping for what was just put on the plan.
    @State private var isShopping = false

    /// Today and the six days after.
    static func week(from now: Date) -> [String] {
        let calendar = Calendar.current
        return (0..<7).compactMap { calendar.date(byAdding: .day, value: $0, to: now).map { MealDay.stamp($0, calendar: calendar) } }
    }

    private var week: String { MealDay.week(of: Date(), calendar: .current).first ?? "" }
    private var chosen: [DinnerIdea] { ideas.filter { !left.contains($0.day) } }
    private var chosenLunches: [LunchIdea] { lunches.filter { lunchChoices[$0.id] ?? !$0.cooksMore } }

    var body: some View {
        Form {
            if model.meals.asksToUseUp(week: week) || said != nil { question }

            if worked, ideas.isEmpty {
                Section {
                    if days.allSatisfy({ model.meals.plan.meal(on: $0, at: .dinner)?.dishes.isEmpty == false }) {
                        NoticeRow("Every evening here has a dinner")
                    } else {
                        NoticeRow("No saved recipe fits the evenings left. Add more recipes, and check who is eating and their allergies.")
                        NavigationLink("Recipes") { RecipesView() }
                    }
                }
                .lookRows()
            }

            ForEach(ideas) { idea in row(idea) }
            LunchIdeasSections(ideas: lunches, ask: lunchAsk, chosen: $lunchChoices)

            if !chosen.isEmpty || !chosenLunches.isEmpty {
                Section {
                    Button(addTitle) {
                        let ideas = chosen, lunches = chosenLunches
                        model.setMeals { book in
                            book.putOnThePlan(ideas)
                            book.putLunchesOnThePlan(lunches)
                        }
                        // The week's shopping is the next step, unless there is nothing to buy.
                        if model.shopping(on: days).diff.isEmpty { dismiss() } else { isShopping = true }
                    }
                    .accessibilityIdentifier("plan-dinners-add")
                } footer: {
                    FooterText("Nothing changes until you tap. Then the shopping for them is one more.")
                }
                .lookRows()
            }

            OddBitsSection(foods: oddBits)

            Section {
                HowThisWorksLink("How these are chosen", paragraphs: [
                    "Allergies and safety come first: a dish someone eating mustn't have is never offered. Then what the evening allows, busy or free. Then what needs using, what you like, and last what there is to buy.",
                    "They are all your own recipes and favourites, and no AI chooses them. A dish isn't offered twice in a week. A favourite with only a name isn't chosen here for someone with an allergy, since there is nothing to check.",
                    "Leftovers are at most as many dinners a week as you chose in Use what we have, and lunches don't count towards it. Nobody's portion is changed.",
                    "Leftovers for lunch go to whoever can eat them safely where they are. When there is some and not a whole meal, that is one adult. A lunch that has its dinner cooked bigger starts switched off."
                ])
            }
            .lookRows()
        }
        .pushedTitle("Plan dinners")
        .scrollDismissesKeyboard(.immediately)
        .lookPage()
        .task { model.takeOffCookedDinners() }
        .navigationDestination(isPresented: $isShopping) { WeekShopView(days: days) }
        .onChange(of: model.meals, initial: true) { _, _ in work() }
        // A dinner left out may leave something for lunch.
        .onChange(of: left) { _, _ in workOutLunches() }
    }

    /// Asked once before a week is planned, and easy to pass by.
    private var question: some View {
        Section {
            AddRow("Such as half a cabbage, some mince", text: $typed, addLabel: "Add what needs using", wraps: true, fieldLabel: "What needs using up", add: note)
            FridgePhotoButton(needUsing: true) { words in
                said = (words, true)
                answered()
            }
            if let said { NoticeRow(said.words, kind: said.isRead ? .done : .warning) }
            if model.meals.asksToUseUp(week: week) {
                Button("Skip") { answered() }
                    .accessibilityHint("It isn't asked again this week")
            }
        } header: {
            SectionHeader("Anything that needs using up?")
        }
        .lookRows()
    }

    private func row(_ idea: DinnerIdea) -> some View {
        Section {
            Toggle(isOn: Binding(get: { !left.contains(idea.day) }, set: { on in if on { left.remove(idea.day) } else { left.insert(idea.day) } })) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(idea.dish.title)
                    ForEach([idea.reason, idea.shopping, idea.saving].compactMap { $0 }, id: \.self) { line in
                        Text(line).font(.footnote).foregroundStyle(Brand.inkMuted)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .accessibilityIdentifier("dinner-idea-\(idea.day)")
            // Said for anyone with an allergy even when nothing was found, as everywhere else.
            if let caution = MealCheck.summary(for: idea.dish, in: planned, people: model.mealPeople) {
                Text(caution)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Button("Something else") {
                passed[idea.day, default: []].insert(idea.pick)
                work()
            }
            .accessibilityHint("Offers another dinner for \(MealWeekView.dayTitle(idea.day))")
        } header: {
            SectionHeader(MealWeekView.dayTitle(idea.day))
        }
        .lookRows()
    }

    /// The meals as they would be, so that a dish made from one offered here is checked with what is in that one.
    private var planned: MealBook {
        var book = model.meals
        book.putOnThePlan(ideas)
        return book
    }

    private func work() {
        ideas = DinnerPlanner.ideas(for: days, in: model.meals, people: model.mealPeople, rooms: rooms, ends: model.evenings(days).ends,
                                    guests: model.vault.visitors, passed: passed, now: Date(), calendar: .current)
        left.formIntersection(ideas.map(\.day))
        workOutLunches()
        oddBits = model.oddBits
        worked = true
    }

    private func workOutLunches() {
        let found = LunchPlanner.plan(for: days, in: model.meals, people: model.mealPeople, beside: chosen, now: Date(), calendar: .current)
        lunches = found.ideas
        lunchAsk = found.ask
    }

    /// "Add 2 dinners to the plan", or "Add 3 meals to the plan" with a lunch among them.
    private var addTitle: String {
        let count = chosen.count + chosenLunches.count
        let what = chosenLunches.isEmpty ? "dinner" : chosen.isEmpty ? "lunch" : "meal"
        return "Add \(count) \(count == 1 ? what : what == "lunch" ? "lunches" : what + "s") to the plan"
    }

    private func note() {
        let text = typed.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let answer = model.noteFoods(text, needUsing: true)
        said = answer
        guard answer.isRead else { return }
        typed = ""
        answered()
    }

    private func answered() {
        let week = week
        model.setMeals { $0.pantry.answeredUseUp(week: week) }
    }
}

/// A dish for odd bits, from the brain chosen for meal ideas. The names it would be told are on the screen before the
/// tap, and nothing else goes. What comes back is checked for allergies here, and saved only on a tap.
private struct OddBitsSection: View {
    @Environment(AppModel.self) private var model
    let foods: [String]
    @State private var isAsking = false
    @State private var answer: OddBits.Answer?

    var body: some View {
        // Only with Meals shared with brains in Connections, as Ask for meal ideas is.
        let kind = model.brain(for: .mealIdeas).kind
        let isOffered = model.meals.pantry.isOn && model.vault.policy.allows(.read, on: .meals) && (model.isUITest || model.brainAvailable(for: .mealIdeas))
        if isOffered, !foods.isEmpty || answer != nil {
            Section {
                if let problem = OddBits.problem(kind: kind, policy: model.vault.policy) {
                    NoticeRow(problem)
                } else {
                    if !foods.isEmpty {
                        Text("It would be told: \(foods.joined(separator: ", ")).").fixedSize(horizontal: false, vertical: true)
                        Button("Ask for a dish for these") { ask() }
                            .disabled(isAsking)
                            .accessibilityIdentifier("odd-bits-ask")
                            .cloudConsentSheet(for: .inPlace, model: model, when: isAsking)
                    }
                    if isAsking { ThinkingRow() }
                    reply
                }
            } header: {
                SectionHeader("Odd bits")
            } footer: {
                FooterText("Asks \(kind.noun). It gets these names and nothing else: not who is eating, what you spend or where you shop.")
            }
            .lookRows()
        }
    }

    @ViewBuilder private var reply: some View {
        switch answer {
        case .problem(let why)?:
            NoticeRow(why, kind: .warning)
        case .dish(let recipe)?:
            VStack(alignment: .leading, spacing: 4) {
                Text(recipe.title).font(.headline)
                ForEach(recipe.ingredients) { Text($0.line).font(.footnote) }
                ForEach(Array(recipe.steps.enumerated()), id: \.offset) { step in Text("\(step.offset + 1). \(step.element)").font(.footnote) }
            }
            .fixedSize(horizontal: false, vertical: true)
            NoticeRow(MealCheck.caution, kind: .note)
            Button("Save the recipe") {
                if let why = model.saveRecipe(recipe) { answer = .problem(why) } else { answer = nil }
            }
        case nil:
            EmptyView()
        }
    }

    private func ask() {
        isAsking = true
        answer = nil
        Task {
            let found = await model.askForADish(using: foods)
            isAsking = false
            guard model.state == .unlocked else { return }
            answer = found
        }
    }
}
