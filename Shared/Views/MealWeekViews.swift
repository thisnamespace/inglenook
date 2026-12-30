import InglenookCore
import SwiftUI

// Meals and groceries (roadmap 2.14, docs/plans/meals.md). Step 3: the week of meals. Every slot
// holds one or more dishes and each dish has its own eaters, so a slot can be a family meal, a
// family meal with a swap for someone, or separate meals. Plain code, no brain (rule 12).

/// One meal as a line: its name, the shared mark, and who it is with.
struct MealLineLabel: View {
    @Environment(AppModel.self) private var model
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
                    .foregroundStyle(Brand.inkMuted)
            }
            if let uses = line.uses {
                Text(uses)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if line.checkAllergies { AllergyMark() }
            if let made = model.vault.madeByAI.made(line.dishID) { AIMark(item: made) }
        }
    }
}

/// "Check for allergies", under a dish with an allergy warning or with no recipe to check for one
/// of the 14: on Today, the Board and the week. Words as well as the mark, so it doesn't rest on a
/// symbol or a colour. VoiceOver hears it in the line's `spoken`.
struct AllergyMark: View {
    var body: some View {
        Label {
            Text("Check for allergies").fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: "exclamationmark.triangle").foregroundStyle(Brand.emberInk)
        }
        .font(.footnote)
    }
}

/// Today's Meals section: this person's meals, or everyone's when the device has no person set,
/// then the way to the week and to the shopping list. Always there, since meals are the family's
/// own entries and no source has to be on for them: with nothing planned it is two rows.
struct MealsTodaySection: View {
    @Environment(AppModel.self) private var model
    /// The day picked in Today's week strip. Nil for today.
    var day: Date?

    var body: some View {
        let book = model.meals
        let lines = model.mealLines(on: day ?? Date())
        Section {
            ForEach(lines) { line in
                VStack(alignment: .leading, spacing: 2) {
                    Text(line.slot.label)
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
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
        } header: {
            SectionHeader("Meals")
        }
        .lookRows()
    }
}

/// A slot being given a new dish, for the sheet that adds it.
private struct NewDishPlace: Identifiable {
    let day: String
    let slot: MealSlot
    var id: String { "\(day)-\(slot.rawValue)" }
}

/// The week on show, with a step to the week before and the week after. The title goes above the
/// arrows at the largest text sizes, where the three side by side would break it mid-word.
struct WeekStepper: View {
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.horizontalSizeClass) private var widthClass
    let title: String
    @Binding var offset: Int

    var body: some View {
        Group {
            // Stacked only where the row is narrow, an iPhone, as `ValueRow` is.
            if typeSize.isAccessibilitySize, widthClass == .compact {
                VStack(spacing: 4) {
                    titleText
                    HStack {
                        previous
                        Spacer(minLength: 16)
                        next
                    }
                }
            } else {
                HStack(spacing: 8) {
                    previous
                    titleText
                    next
                }
            }
        }
        // Borderless, so each arrow takes its own tap in the row.
        .buttonStyle(.borderless)
    }

    private var titleText: some View {
        Text(title)
            .fixedSize(horizontal: false, vertical: true)
            .font(.headline)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .accessibilityAddTraits(.isHeader)
    }

    private var previous: some View {
        Button { offset -= 1 } label: { arrow("chevron.backward") }
            .accessibilityLabel("Previous week")
    }

    private var next: some View {
        Button { offset += 1 } label: { arrow("chevron.forward") }
            .accessibilityLabel("Next week")
    }

    private func arrow(_ name: String) -> some View {
        Image(systemName: name)
            .font(.body.weight(.semibold))
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// A week of meals, a day to a section: a row for each meal planned, and one to add a meal.
struct MealWeekView: View {
    @Environment(AppModel.self) private var model
    @State private var offset: Int
    @State private var confirmingRepeat = false
    @State private var mealIdeas = InlineAsk()
    /// The sheet for "Use my goal in meal plans", when the brain or the words have changed.
    @State private var askingGoal = false
    /// After a lock: the slot that was open, opened again with the dish and swap in it.
    @State private var reopening: KeptMealSlot?
    /// The slot a new dish is being added to, in a sheet.
    @State private var adding: NewDishPlace?
    /// How much room each evening of the week on show has, from the calendar. Read as the week is
    /// shown and kept nowhere.
    @State private var rooms: [String: EveningRoom] = [:]
    /// "Earlier this week", closed until it is opened.
    @State private var showsEarlier = false
    private let reopenDish: KeptDish?

    /// `resuming` is the place kept when Inglenook locked: the week, and the slot and dish open in it.
    init(resuming: MealWeekPlace? = nil) {
        _offset = State(initialValue: resuming?.offset(from: Date(), calendar: .current) ?? 0)
        _reopening = State(initialValue: resuming?.slot)
        reopenDish = resuming?.dish
    }

    private var days: [String] { MealDay.week(of: Date(), offset: offset, calendar: .current) }
    /// The week in the order it is shown: today on, the days gone, and next week's start.
    private var order: WeekFromToday { WeekFromToday.of(Date(), offset: offset, calendar: .current) }
    /// Every day on show, for the evenings read from the calendar.
    private var shownDays: [String] { stamps(order.allDays) }

    private func stamps(_ dates: [Date]) -> [String] { dates.map { MealDay.stamp($0, calendar: .current) } }

    var body: some View {
        let days = days
        let order = self.order
        let book = model.meals
        let today = MealDay.stamp(Date(), calendar: .current)
        Form {
            Section {
                WeekStepper(title: weekTitle(days), offset: $offset)
            }
            .lookRows()

            FamilyHeldMealsSection()
            if offset >= 0 { WhatToEatSection() }
            WhatWeHaveWeekSection(days: shownDays.filter { $0 >= today }, rooms: rooms)

            // This week starts with today (design pass, 26 Dec 2026, `WeekFromToday`): the days gone
            // wait closed at the end, and with fewer than three days left next week's start follows.
            // Any other week is whole.
            ForEach(stamps(order.ahead), id: \.self) { day in
                Section {
                    dayRows(day, today: today)
                } header: {
                    if day == today {
                        // Bold, so today stands out from the other days in the same colour.
                        SectionHeader("Today, \(Self.dayTitle(day))")
                            .fontWeight(.semibold)
                    } else {
                        SectionHeader(Self.dayTitle(day))
                    }
                }
                .lookRows()
            }

            if !order.earlier.isEmpty {
                Section {
                    // "Add a meal" on a day gone by is only in here.
                    DisclosureGroup("Earlier this week", isExpanded: $showsEarlier) {
                        ForEach(stamps(order.earlier), id: \.self) { day in
                            Text(Self.dayTitle(day))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(Brand.inkMuted)
                                .accessibilityAddTraits(.isHeader)
                            dayRows(day, today: today)
                        }
                    }
                    .accessibilityIdentifier("meal-earlier")
                }
                .lookRows()
            }

            let nextWeek = stamps(order.nextWeek)
            ForEach(nextWeek, id: \.self) { day in
                Section {
                    dayRows(day, today: today)
                } header: {
                    if day == nextWeek.first {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Next week")
                                .font(.headline)
                                .foregroundStyle(Color.primary)
                                .accessibilityAddTraits(.isHeader)
                            SectionHeader(Self.dayTitle(day))
                        }
                    } else {
                        SectionHeader(Self.dayTitle(day))
                    }
                }
                .lookRows()
            }

            AskToBuildSection(build: .mealWeek(days: days.filter { $0 >= today }), feature: .mealIdeas)

            // Only with Meals shared with brains in Connections, and a brain that runs here.
            if model.vault.policy.allows(.read, on: .meals), model.brainAvailable(for: .mealIdeas),
               let prompt = MealIdeas.prompt(days: days.filter { $0 >= today }, evenings: eveningsToSay) {
                Section {
                    Button("Ask for meal ideas") {
                        // A goal goes with it only once this company has been agreed to in these words.
                        if model.mealGoalNeedsAsking { askingGoal = true } else { mealIdeas.start(prompt, for: .mealIdeas, withMealGoal: true, model: model) }
                    }
                        .disabled(mealIdeas.isWorking)
                        .hosts(mealIdeas, model: model)
                        .mealGoalSheet($askingGoal) { mealIdeas.start(prompt, for: .mealIdeas, withMealGoal: true, model: model) }
                    InlineAskRows(ask: mealIdeas)
                } footer: {
                    FooterText("Asks \(model.brain(for: .mealIdeas).kind.noun) for dinners on the empty days. "
                        + (eveningsToSay.isEmpty ? "" : "It is told only whether each evening is busy or free, never what is on. ")
                        + (model.mealGoalGoes ? "Your goal and portion size go with it, as you chose in your health plan. " : "")
                        + "Each one waits for your Confirm.")
                }
                .lookRows()
            }

            Section {
                if days.contains(where: { $0 >= today }) { NavigationLink("Put the week's shopping together") { WeekShopView(days: days.filter { $0 >= today }) } }
                NavigationLink("Add what these meals need to the list") { GroceryBuildView() }
                // Only once someone has switched tracking on, and only for the people this device shows.
                if !model.trackedPeople.isEmpty {
                    NavigationLink("Tracking for this week") { TrackingWeekView(days: days) }
                }
                if model.foodPhotosOn { NavigationLink("Log a meal from a photo") { FoodPhotosView() } }
            }
            .lookRows()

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
                TipText("Copies the week before onto this one, day for day.")
            }
            .lookRows()
        }
        .navigationTitle("Meals")
        // Again for another week, and when the calendar changes.
        .onChange(of: shownDays, initial: true) { _, days in readEvenings(days) }
        .onChange(of: model.events) { _, _ in readEvenings(shownDays) }
        // So what would be said of a goal is known before it is asked about.
        .task { await model.readHealthPlan() }
        .toolbar {
            if offset != 0 {
                ToolbarItem(placement: .primaryAction) {
                    Button("This week") { offset = 0 }
                }
            }
        }
        .sheet(item: $adding) { new in
            NavigationStack {
                DishEditor(day: new.day, slot: new.slot, dishID: nil, inSheet: true)
            }
            .talksInFront()
        }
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
        .lookPage()
    }

    private func readEvenings(_ days: [String]) {
        let calendar = Calendar.current
        guard model.vault.policy.allows(.read, on: .calendar), !model.systemRefusesCalendars,
              let start = days.first.flatMap({ MealDay.date($0, calendar: calendar) }),
              let last = days.last.flatMap({ MealDay.date($0, calendar: calendar) }),
              let end = calendar.date(byAdding: .day, value: 1, to: last) else { return rooms = [:] }
        rooms = EveningRules.rooms(days: days, events: model.events(from: start, to: end), calendar: calendar)
    }

    /// A day's rows: the evening from today on, each meal planned, and Add a meal. Only the meals
    /// that are planned: an empty day is one row, not one for each slot.
    @ViewBuilder private func dayRows(_ day: String, today: String) -> some View {
        let book = model.meals
        let lines = book.lines(on: day, for: nil, people: model.mealPeople)
        if day >= today { EveningRow(day: day, worked: rooms[day]) }
        ForEach(book.elsewhereLines(on: day, people: model.mealPeople, calendar: .current)) { line in
            Text(line.text)
                .font(.subheadline)
                .foregroundStyle(Brand.inkMuted)
                .accessibilityIdentifier("meal-elsewhere-\(day)-\(line.slot.rawValue)")
        }
        VisitorDayRows(day: day)
        ForEach(MealSlot.allCases.filter { book.plan.meal(on: day, at: $0)?.dishes.isEmpty == false }, id: \.self) { slot in
            NavigationLink {
                MealSlotEditor(day: day, slot: slot)
            } label: {
                // Each line carries its own "Check for allergies" (step 7).
                MealSlotRow(slot: slot, lines: lines.filter { $0.slot == slot })
            }
            .accessibilityIdentifier("meal-\(day)-\(slot.rawValue)")
        }
        Menu {
            ForEach(MealSlot.allCases, id: \.self) { slot in
                Button(slot.label) { adding = NewDishPlace(day: day, slot: slot) }
            }
        } label: {
            // The whole row opens the menu, not only the words.
            Text("Add a meal")
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
        }
        .accessibilityIdentifier("meal-add-\(day)")
    }

    /// The words the question may carry: the family's own, and Inglenook's only where the brain
    /// that will be asked may see something of the calendar they came from.
    private var eveningsToSay: [String: EveningRoom] {
        let brain = model.brain(for: .mealIdeas).kind
        let mayKnow = !brain.leavesDevice || model.vault.policy.cloudVisibility(for: .calendar, yourKey: brain.usesYourKey) > .none
        return (mayKnow ? rooms : [:]).merging(model.meals.evenings) { _, said in said }
    }

    private func repeatWeek() {
        let from = MealDay.week(of: Date(), offset: offset - 1, calendar: .current)
        let onto = days
        model.setMeals { $0.repeatWeek(from: from, onto: onto) }
    }

    /// "This week", or the days it runs between: "21 to 27 December", "28 December to 3 January".
    private func weekTitle(_ days: [String]) -> String {
        if offset == 0 { return "This week" }
        let calendar = Calendar.current
        guard let first = days.first.flatMap({ MealDay.date($0, calendar: calendar) }),
              let last = days.last.flatMap({ MealDay.date($0, calendar: calendar) }) else { return "Week" }
        let sameMonth = calendar.component(.month, from: first) == calendar.component(.month, from: last)
        let from = sameMonth ? first.formatted(.dateTime.day()) : first.formatted(.dateTime.day().month(.wide))
        return "\(from) to \(last.formatted(.dateTime.day().month(.wide)))"
    }

    /// "Monday 4 January".
    static func dayTitle(_ day: String) -> String {
        guard let date = MealDay.date(day, calendar: .current) else { return day }
        return date.formatted(.dateTime.weekday(.wide).day().month(.wide))
    }
}

/// "Evening: Busy", from the calendar or as the family said it, with a menu to change it. Not there
/// when Calendars are off and nobody has said.
private struct EveningRow: View {
    @Environment(AppModel.self) private var model
    let day: String
    /// Inglenook's own word, from the calendar.
    let worked: EveningRoom?

    var body: some View {
        let said = model.meals.evenings[day]
        if let room = said ?? worked {
            Menu {
                Picker("Evening", selection: Binding(
                    get: { room },
                    set: { new in
                        model.setMeals { book in
                            book.evenings = EveningRules.kept(book.evenings, now: Date(), calendar: .current)
                            // The same as Inglenook's own word is nothing to keep.
                            book.evenings[day] = new == worked ? nil : new
                        }
                    })) {
                    ForEach(EveningRoom.allCases) { Text($0.label).tag($0) }
                }
            } label: {
                ValueRow("Evening", value: room.label)
                    .contentShape(Rectangle())
            }
            // In the row's own ink: as a button its words would take the tint.
            .tint(.primary)
            .accessibilityHint("Changes how busy it is, for meal ideas")
            .accessibilityIdentifier("meal-evening-\(day)")
        }
    }
}

/// One slot in the week: its name, and each dish with its shared mark and who it is for.
private struct MealSlotRow: View {
    let slot: MealSlot
    let lines: [MealLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(slot.label)
                .font(.footnote)
                .foregroundStyle(Brand.inkMuted)
            ForEach(lines) { line in
                MealLineLabel(line: line)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(lines.isEmpty ? slot.label : lines.map(\.spoken).joined(separator: ". "))
    }
}

/// What the allergy and diet checks found for a dish or a slot, allergies first. Plain code read
/// the ingredient names against each eater's profile, so it always says to read the label too.
struct MealWarningsSection: View {
    let warnings: [MealWarning]
    /// True when someone eating it has an allergy. Then the section always shows, and says so when
    /// nothing was found: saying nothing would read as an all-clear.
    var allergyMatters = false

    var body: some View {
        if !warnings.isEmpty || allergyMatters {
            Section {
                if allergyMatters, !warnings.contains(where: \.isSerious) {
                    NoticeRow(MealCheck.nothingFound, kind: .note)
                }
                ForEach(warnings) { warning in
                    NoticeRow(warning.text, kind: warning.isSerious ? .warning : .note)
                }
            } header: {
                SectionHeader("Worth a look")
            } footer: {
                FooterText(MealCheck.caution)
            }
            .lookRows()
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
    @State private var adding = false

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
                        .foregroundStyle(Brand.inkMuted)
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
                Button(dishes.isEmpty ? "Add a dish" : "Add another dish") { adding = true }
            } footer: {
                TipText("One dish for a meal everyone shares. Add another when someone is having something different, and choose who.")
            }
            .lookRows()

            MealWarningsSection(warnings: dishes.flatMap { MealCheck.warnings(for: $0, in: model.meals, people: model.mealPeople) },
                                allergyMatters: MealCheck.allergyMatters(for: dishes, people: model.mealPeople))
            VisitorMealSection(day: day, slot: slot)
            HealthPlatesSection(dishes: dishes)
            CookMoreSection(day: day, dishes: dishes)
            LunchNotesSection(day: day, slot: slot, dishes: dishes)

            if !twice.isEmpty {
                Section {
                    NoticeRow("\(twice.formatted(.list(type: .and))) \(twice.count == 1 ? "is" : "are") down for more than one dish here.", kind: .warning)
                }
                .lookRows()
            }
        }
        .pushedTitle("\(slot.label), \(MealWeekView.dayTitle(day))")
        .sheet(isPresented: $adding) {
            NavigationStack {
                DishEditor(day: day, slot: slot, dishID: nil, inSheet: true)
            }
            .talksInFront()
        }
        .navigationDestination(item: $reopening) { dish in
            DishEditor(day: day, slot: slot, dishID: dish.dishID, resuming: dish)
        }
        .keepsPlaceOnLock { place in
            place.mealWeek = MealWeekPlace(week: day, slot: KeptMealSlot(day: day, slot: slot))
        }
        // Whether a plate should differ at all may turn on how weight has been going.
        .task { await model.readHealthPlan() }
        .lookPage()
    }
}

/// Adds a dish to a slot, or changes or removes one: what it is, who is eating it, whether it is
/// leftovers, and any swaps. A new dish is a sheet; one being changed is a pushed screen, which
/// swaps its back button for Cancel once something differs, so a change is never dropped unseen.
struct DishEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var textSize
    let day: String
    let slot: MealSlot
    let dishID: UUID?
    /// The form as it was left when Inglenook locked, to carry on from.
    var resuming: KeptDish?
    /// True when it is the root of a sheet, which always offers Cancel.
    var inSheet = false

    @State private var loaded = false
    @State private var draft = Dish(title: "", eaters: [])
    /// The dish as it was when the form opened, to tell whether anything has changed.
    @State private var original: Dish?
    @State private var confirmingDiscard = false
    /// The "Instead of" switch, once it has been touched. Until then `insteadOfOthers` decides.
    @State private var instead: Bool?
    /// After a lock: the swap form that was open, opened again as it was left.
    @State private var reopeningSwap: KeptSwap?

    private var saved: Dish? { dishID.flatMap { model.meals.plan.dish($0) } }
    private var changed: Bool { original.map { $0 != draft } ?? false || instead != nil }
    /// A new dish for some of the table is instead of what they were down for. One for everybody, such
    /// as garlic bread, goes with it.
    private var insteadOfOthers: Bool {
        instead ?? (dishID == nil && model.meals.plan.looksDifferent(draft, on: day, at: slot))
    }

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
                        // Another dish may have no use for what was left.
                        draft.madeFrom = nil
                    })) {
                    Text("None, just a note").tag(UUID?.none)
                    ForEach(recipes) { recipe in
                        Text(recipe.title).tag(UUID?.some(recipe.id))
                    }
                }
                // Grows downwards for what is typed. iOS still cuts a long hint at the largest
                // text sizes ("Name, such as Ta…" on an iPhone, 26 Dec 2026), so there it is short.
                TextField(textSize.isAccessibilitySize ? "Name" : "Name, such as Takeaway", text: $draft.title, axis: .vertical)
                    .accessibilityLabel("Dish name")
            } footer: {
                FooterText(recipes.isEmpty
                    ? "A note buys nothing. Add recipes in Settings, Meals, Recipes to have their ingredients put on the list."
                    : "A dish from a recipe puts its ingredients on the list. A note, such as Takeaway, buys nothing.")
            }
            .lookRows()

            Section {
                if people.isEmpty {
                    Text("Nobody to choose yet")
                        .foregroundStyle(Brand.inkMuted)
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
                SectionHeader("Who's eating")
            } footer: {
                FooterText(people.isEmpty
                    ? "Add the family in Settings, People to say who is eating. Until then a recipe is bought as it stands."
                    : "Leave someone off when they're out. For the same days each week, such as nursery, use Eats elsewhere in Settings, Meals. A child counts as half a portion.")
            }
            .lookRows()

            DishPortionsSection(dish: $draft)

            let others = model.meals.plan.others(than: draft, on: day, at: slot)
            if !others.isEmpty {
                Section {
                    Toggle("Instead of \(others.map(\.title).formatted(.list(type: .and)))",
                           isOn: Binding(get: { insteadOfOthers }, set: { instead = $0 }))
                        .accessibilityIdentifier("dish-instead")
                } footer: {
                    FooterText("On when they're having this and not the other. Off when it goes with it, such as a side or a pudding.")
                }
                .lookRows()
            }

            if !earlier.isEmpty || draft.leftoverOf != nil {
                Section {
                    Picker("Leftovers of", selection: $draft.leftoverOf) {
                        Text("Not leftovers").tag(UUID?.none)
                        ForEach(earlier, id: \.dish.id) { item in
                            Text(item.label).tag(UUID?.some(item.dish.id))
                        }
                        // One from the freezer is from longer ago than this week.
                        if let source = draft.leftoverOf, !earlier.contains(where: { $0.dish.id == source }) {
                            Text(model.meals.pantry.leftover(of: source)?.title ?? "An earlier meal").tag(UUID?.some(source))
                        }
                    }
                } footer: {
                    TipText("Leftovers buy nothing of their own. The earlier dish is cooked bigger to cover them.")
                }
                .lookRows()
                LunchNotesSection(day: day, slot: slot, dishes: [draft])
            }

            if let source = draft.madeFrom {
                Section {
                    Text("Made with what is left of \(model.meals.plan.dish(source)?.title ?? "an earlier meal")")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Cook it afresh instead") { draft.madeFrom = nil }
                } footer: {
                    FooterText("The earlier dish is cooked bigger for it, and that part isn't bought again.")
                }
                .lookRows()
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
                                .foregroundStyle(Brand.inkMuted)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
                .onDelete { draft.swaps.remove(atOffsets: $0) }
                if !draft.eaters.isEmpty {
                    NavigationLink("Add a swap") { SwapEditor(dish: $draft, swapID: nil, keep: { kept(swap: $0) }) }
                }
            } header: {
                SectionHeader("Swaps")
            } footer: {
                TipText("For someone having a different version, such as veggie sausages with the same mash.")
            }
            .lookRows()

            // Checked as it is edited, so a swap or a change of eaters shows at once.
            MealWarningsSection(warnings: MealCheck.warnings(for: checked, in: model.meals, people: people),
                                allergyMatters: MealCheck.allergyMatters(for: [checked], people: people))

            if saved != nil {
                Section {
                    Button("Take off the plan", role: .destructive) {
                        if let dishID { model.setMeals { $0.plan.remove(dish: dishID) } }
                        dismiss()
                    }
                }
                .lookRows()
            }
        }
        .lookPage()
        .navigationTitle(dishID == nil ? "New dish" : "Dish")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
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
                Button(dishID == nil ? "Add" : "Save") { save() }
                    .disabled(draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .confirmationDialog("Discard what you changed?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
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
                meal.dishes.filter { dish in
                    guard dish.recipeID != nil, !dish.isFromLeftovers, dish.id != dishID else { return false }
                    // With Use what we have on, only one that would still be good to eat by then.
                    return !model.meals.pantry.isOn || dish.id == draft.leftoverOf
                        || model.meals.mayBeLeftovers(of: dish, cookedOn: meal.day, at: meal.slot, eatenOn: day, at: slot)
                }.map { dish in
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
        if let saved {
            draft = saved
        } else {
            // A new dish starts with everyone who isn't already eating something else here.
            // Someone who usually has this meal somewhere else, such as nursery, starts off it.
            draft.eaters = model.meals.usualEaters(on: day, at: slot, people: model.mealPeople.map(\.id), calendar: .current)
        }
        original = draft
        // A form kept across a lock carries on as it was left, and counts as changed.
        if let resuming {
            draft = resuming.draft
            reopeningSwap = resuming.swap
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
        let eaters = dish.eaters
        dish.portions = dish.portions.filter { eaters.contains($0.key) }
        if dish.leftoverOf != nil {
            dish.recipeID = nil
            dish.madeFrom = nil
        }
        let instead = insteadOfOthers
        model.setMeals { $0.plan.put(dish, on: day, at: slot, instead: instead) }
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
    /// The form as it was when it opened, to tell whether anything has changed.
    @State private var original: KeptSwap?
    @State private var confirmingDiscard = false
    @ScaledMetric(relativeTo: .body) private var boxHeight: CGFloat = 100

    private var current: KeptSwap { KeptSwap(swapID: swapID, title: title, eaters: eaters, without: without, with: with) }
    private var changed: Bool { original.map { $0 != current } ?? false }

    var body: some View {
        let people = model.mealPeople.filter { dish.eaters.contains($0.id) }
        Form {
            Section {
                TextField("What they have, such as Veggie sausages and mash", text: $title)
                    .accessibilityLabel("What they have instead")
            }
            .lookRows()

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
                SectionHeader("Who has the swap")
            }
            .lookRows()

            Section {
                TextField("Leaves out, such as sausages", text: $without)
                    .accessibilityLabel("Ingredients they leave out, separated by commas")
            } footer: {
                TipText("Ingredients of the recipe they don't have, separated by commas, so less is bought.")
            }
            .lookRows()

            Section {
                TextEditor(text: $with)
                    .frame(minHeight: boxHeight)
                    .accessibilityLabel("What they have in its place, one on each line")
            } header: {
                SectionHeader("Has instead")
            } footer: {
                TipText("One on each line, for one portion, such as \"2 veggie sausages\".")
            }
            .lookRows()
        }
        .lookPage()
        .navigationTitle(swapID == nil ? "New swap" : "Swap")
        #if os(iOS)
        .navigationBarTitleDisplayMode(.inline)
        #endif
        // Back would drop what was typed without a word, so once something differs it is Cancel.
        .navigationBarBackButtonHidden(changed)
        .interactiveDismissDisabled(changed)
        .toolbar {
            if changed {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { confirmingDiscard = true }
                }
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(swapID == nil ? "Add" : "Save") { save() }
                    .disabled(title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || eaters.isEmpty)
            }
        }
        .confirmationDialog("Discard what you changed?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard changes", role: .destructive) { dismiss() }
            Button("Keep editing", role: .cancel) {}
        }
        .scrollDismissesKeyboard(.immediately)
        .onAppear(perform: load)
        // A lock keeps the swap form as typed, with the dish form under it (Michael's decision, 23 Dec 2026).
        .keepsPlaceOnLock { place in
            place.mealWeek = keep(current)
        }
    }

    private func load() {
        guard !loaded else { return }
        loaded = true
        if let swap = dish.swaps.first(where: { $0.id == swapID }) {
            title = swap.title
            eaters = swap.eaters
            without = swap.without.joined(separator: ", ")
            with = swap.with.map(\.line).joined(separator: "\n")
        }
        original = current
        // A form kept across a lock carries on as it was left, and counts as changed.
        if let resuming {
            title = resuming.title
            eaters = resuming.eaters
            without = resuming.without
            with = resuming.with
        }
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
