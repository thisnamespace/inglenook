import InglenookCore
import SwiftUI

// Guided set-up (Pip's yes, 1 Jan 2027): one question to a screen, answered by tapping, then the whole set-up to look
// over and change, and Use this. What is asked and filled in is `SetupGuide.swift`, in InglenookCore. No AI is asked
// anything, and nothing is kept or switched on until Use this. The full form stays on its own page.

/// "Help me choose", wherever there is a form a guide can fill in. Its page shows the guide (`setupGuide`), since the
/// section this is in may go once a plan is on.
struct HelpMeChooseButton: View {
    let guide: SetupGuide
    @Binding var opens: SetupGuide?

    init(_ guide: SetupGuide, opens: Binding<SetupGuide?>) {
        self.guide = guide
        _opens = opens
    }

    var body: some View {
        Button("Help me choose", systemImage: "questionmark.bubble") { opens = guide }
            .accessibilityHint("A few questions, and Inglenook fills it in for you to check")
            .accessibilityIdentifier("guide-\(guide.name)")
    }
}

extension View {
    func setupGuide(_ guide: Binding<SetupGuide?>) -> some View {
        // On its own clear view: several sheets on one view open only the last.
        background { Color.clear.sheet(item: guide) { SetupGuideView(guide: $0).talksInFront() } }
    }
}

struct SetupGuideView: View {
    /// What is kept across a lock: what was tapped and which question it was on. The answer about health, a height and a
    /// weight never are, so those are asked again.
    private struct Typed: Codable, Equatable {
        var answers = GuideAnswers()
        /// Nil for the last page, where it is all looked over.
        var at: GuideQuestion.ID?
    }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.keptForm) private var before
    let guide: SetupGuide
    @State private var typed = Typed()
    @State private var hasBegun = false
    /// Nil until they answer.
    @State private var anyApply: Bool?
    @State private var hasAsked = false
    @State private var height = ""
    @State private var weight = ""
    @State private var goalWeight = ""
    /// What the answers came to, to change on the last page.
    @State private var targets = PlanTargets.none
    @State private var tracking = PersonTracking.off
    /// For an everyday guide: each thing it would put in place, ticked or not.
    @State private var items: [GuideItem] = []
    @State private var looksBack = false
    @State private var reminds = false
    @State private var problem: String?
    @State private var isSaving = false
    @State private var isDone = false
    @State private var supporting: DistressCardRequest?

    private var person: FamilyProfile? { guide.person.flatMap { id in model.mealPeople.first { $0.id == id } } }

    private var questions: [GuideQuestion] {
        switch guide {
        case .healthPlan: HealthGuide.questions(typed.answers)
        case .eatingWell: EatingGuide.questions(typed.answers, numbersHidden: model.numbersHidden)
        case .workouts: WorkoutGuide.questions(asksHealth: !model.vault.workouts.isOn, calendar: .current)
        case .everyday(let one): one.questions(typed.answers, in: model.guideWorld(for: one))
        }
    }

    /// The question on screen, or nil for the last page. One that has to be answered is never gone past.
    private var question: GuideQuestion? {
        let all = questions
        let place = typed.at.flatMap { at in all.firstIndex { $0.id == at } } ?? all.count
        if let check = all.firstIndex(where: { $0.kind == .healthCheck }), place > check, !mayGoOn { return all[check] }
        if let sizes = all.firstIndex(where: { $0.kind == .measures }), place > sizes, refusal != nil { return all[sizes] }
        return place < all.count ? all[place] : nil
    }

    private var mayGoOn: Bool { anyApply == false || anyApply == true && hasAsked }

    private var request: HealthPlanRequest {
        let goal = HealthGuide.filled(typed.answers).goal
        return HealthPlanRequest(goal: goal, height: HealthPlanSetUpView.number(height), weightNow: HealthPlanSetUpView.number(weight),
                                 goalWeight: HealthPlanSetUpView.number(goalWeight), anyApply: anyApply, hasAsked: hasAsked)
    }

    private var refusal: HealthPlanSafety.Refusal? {
        HealthPlanSafety.refusal(of: request, person: model.planPerson, now: Date(), calendar: .current)
    }

    var body: some View {
        let question = question
        NavigationStack {
            Form {
                if isDone {
                    finished
                } else if let question {
                    asked(question)
                } else {
                    lookOver
                }
            }
            // A new list for each, so it opens at the top.
            .id(isDone ? "done" : question?.id.rawValue ?? "check")
            .scrollDismissesKeyboard(.immediately)
            .disabled(isSaving)
            .lookPage()
            .navigationTitle(guide.title)
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .solidHeader()
            .coversMoneyIf(guide == .everyday(.bills))
            .wayOut(keeping: $typed, as: .setupGuide, of: guide.name, within: guide.person?.uuidString, isDone: isDone) { _ in guide.title }
        }
        .presentationSizing(.page)
        #if os(macOS)
        .frame(minWidth: 480, minHeight: 600)
        #endif
        .sheet(item: $supporting) { _ in DistressCardView(carryOn: nil, about: .eating) }
        .onAppear { begin() }
        // Put back after a lock on the last page, what the answers come to is worked out again.
        .onChange(of: typed) { if hasBegun, !isDone, question == nil { fillIn() } }
    }

    /// Opens on what there is already. Put back after a lock, it has its own answers.
    private func begin() {
        guard !hasBegun else { return }
        hasBegun = true
        looksBack = model.vault.healthPlan.reviewNudge
        reminds = model.vault.workouts.reminders.isOn
        if before?.kind != .setupGuide {
            typed.answers = switch guide {
            case .healthPlan: HealthGuide.start(from: model.vault.healthPlan)
            case .eatingWell: person.map { EatingGuide.start(from: model.meals.tracking.tracking(for: $0)) } ?? GuideAnswers()
            case .workouts: WorkoutGuide.start(from: model.vault.workouts)
            case .everyday(let one): one.start(in: model.guideWorld(for: one))
            }
            typed.at = questions.first?.id
        }
    }

    // MARK: The questions

    @ViewBuilder private func asked(_ question: GuideQuestion) -> some View {
        let all = questions, number = (all.firstIndex(of: question) ?? 0) + 1
        Section {
            GuideHeading(title: question.title, detail: question.detail, step: "Question \(number) of \(all.count)")
        }
        .listRowBackground(Color.clear)
        .lookRows()

        switch question.kind {
        case .one:
            Section {
                ForEach(question.choices) { choice in
                    ChoiceRow(title: choice.title, line: choice.line, selected: typed.answers.has(choice.id, for: question.id)) {
                        typed.answers.tap(choice, in: question)
                        goOn(from: question)
                    }
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("guide-choice-\(choice.id)")
                }
            }
            .lookRows()
        case .many:
            Section {
                ForEach(question.choices) { choice in
                    TickRow(title: choice.title, line: choice.line, isOn: typed.answers.has(choice.id, for: question.id)) {
                        typed.answers.tap(choice, in: question)
                    }
                    .accessibilityIdentifier("guide-choice-\(choice.id)")
                }
            }
            .lookRows()
        case .healthCheck: healthCheck
        case .measures: measures
        }

        if case .eatingWell = guide, question.id == .want { support }

        Section {
            if let problem { NoticeRow(problem, kind: .warning) }
            switch question.kind {
            case .one, .many:
                if typed.answers.hasPick(question.id) {
                    MainButton("Next") { goOn(from: question) }.accessibilityIdentifier("guide-next")
                } else {
                    Button("Skip this question") { goOn(from: question) }
                        .frame(maxWidth: .infinity)
                        .accessibilityHint("Inglenook picks the usual answer, or leaves what there is")
                        .accessibilityIdentifier("guide-skip")
                }
            case .healthCheck, .measures:
                MainButton("Next") { goOn(from: question) }.accessibilityIdentifier("guide-next")
            }
            if number > 1 { backButton(to: all[number - 2].id) }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .lookRows()
    }

    private func backButton(to id: GuideQuestion.ID?) -> some View {
        Button("Back") {
            problem = nil
            typed.at = id
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("guide-back")
    }

    private func goOn(from question: GuideQuestion) {
        problem = nil
        switch question.kind {
        case .healthCheck where !mayGoOn:
            return say(anyApply == nil ? "Answer the question above first." : HealthPlanSafety.askFirstWords)
        case .measures:
            if let refusal { return say(refusal.message) }
        case .one, .many, .healthCheck: break
        }
        // Read again: an answer can add a question after it.
        let all = questions
        let next = all.firstIndex { $0.id == question.id }.map { $0 + 1 } ?? all.count
        if next >= all.count { fillIn() }
        typed.at = next < all.count ? all[next].id : nil
    }

    private func say(_ words: String) {
        problem = words
        AccessibilityNotification.Announcement(words).post()
    }

    private func fillIn() {
        switch guide {
        case .healthPlan: targets = HealthGuide.filled(typed.answers, over: model.vault.healthPlan.targets).targets
        case .eatingWell:
            guard let person else { return }
            tracking = EatingGuide.filled(typed.answers, over: model.meals.tracking.tracking(for: person), numbersHidden: model.numbersHidden)
        case .workouts: break
        case .everyday(let one): items = one.items(typed.answers, in: model.guideWorld(for: one))
        }
    }

    @ViewBuilder private var healthCheck: some View {
        Section {
            ForEach(HealthPlanSafety.askFirst, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
        }
        .lookRows()
        Section {
            ChoiceRow(title: "No, none of these", line: "", selected: anyApply == false) {
                anyApply = false
                problem = nil
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("guide-health-no")
            ChoiceRow(title: "Yes, or I'm not sure", line: "", selected: anyApply == true) {
                anyApply = true
                problem = nil
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("guide-health-yes")
            if anyApply == true {
                NoticeRow(HealthPlanSafety.askFirstWords, kind: .warning)
                Toggle(HealthPlanSafety.hasAskedWords, isOn: $hasAsked)
                Button(EatingSupport.linkTitle) { supporting = DistressCardRequest() }
            }
        }
        .lookRows()
    }

    private var measures: some View {
        Section {
            field("Height in cm", text: $height)
            field("Weight now in kg", text: $weight)
            field("Weight to stop at in kg, if you like", text: $goalWeight)
        } footer: {
            FooterText("The NHS advises a steady 0.5 to 1 kg a week.")
        }
        .lookRows()
    }

    private func field(_ title: String, text: Binding<String>) -> some View {
        TextField(title, text: text)
            .accessibilityLabel(title)
            #if os(iOS)
            .keyboardType(.decimalPad)
            .numberPadDone()
            #endif
    }

    private var support: some View {
        Section { Button(EatingSupport.linkTitle) { supporting = DistressCardRequest() } }.lookRows()
    }

    // MARK: Looking it over

    @ViewBuilder private var lookOver: some View {
        Section {
            GuideHeading(title: "Look it over", detail: "Change anything you like. Nothing is on until you tap Use this.", step: nil)
        }
        .listRowBackground(Color.clear)
        .lookRows()
        switch guide {
        case .healthPlan: healthFilled
        case .eatingWell: eatingFilled
        case .workouts: workoutsFilled
        case .everyday(let one): everydayFilled(one)
        }
        Section {
            if let problem { NoticeRow(problem, kind: .warning) }
            if canUse { MainButton("Use this") { use() }.accessibilityIdentifier("guide-use") }
            if let last = questions.last { backButton(to: last.id) }
        } footer: {
            if !isEveryday { FooterText(HealthPlanSafety.notAdvice) }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
        .lookRows()
    }

    private var isEveryday: Bool { if case .everyday = guide { true } else { false } }

    private var canUse: Bool {
        switch guide {
        case .healthPlan, .workouts: true
        case .eatingWell: !tracking.isOff
        case .everyday: items.contains(where: \.isOn) && (model.canWriteReminders || !EverydayGuide.needsReminders(items))
        }
    }

    /// By its id, since a thing that is done leaves the list while its row is still on the screen.
    private func binding(_ item: GuideItem) -> Binding<GuideItem> {
        Binding(get: { items.first { $0.id == item.id } ?? item }, set: { new in
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = new }
        })
    }

    @ViewBuilder private func everydayFilled(_ one: EverydayGuide) -> some View {
        let world = model.guideWorld(for: one)
        if let note = one.note(items, in: world) { Section { NoticeRow(note) }.lookRows() }
        if one == .children, world.vault.profiles.people.allSatisfy({ $0.stage == .adult }) {
            Section { NavigationLink("Add who's in the family") { PeopleView() } }.lookRows()
        }
        let groups = items.map(\.group).reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        ForEach(groups, id: \.self) { group in
            Section {
                ForEach(items.filter { $0.group == group }) { GuideItemRows(item: binding($0)) }
            } header: {
                SectionHeader(group)
            }
            .lookRows()
        }
        // Chores, bins and bills are kept in Reminders, so it has to be let add to them.
        if EverydayGuide.needsReminders(items), !model.canWriteReminders { Section { AllowWritingRows(id: .reminders, always: true) }.lookRows() }
    }

    @ViewBuilder private var healthFilled: some View {
        let goal = HealthGuide.filled(typed.answers).goal
        Section {
            ValueRow("Goal", value: goal.label)
            if goal == .bulk { GuideFigureRow(figure: "How fast", value: gainRate.words.capitalisedFirst, why: "A slow gain, with strength work, is more likely to be muscle. You can change it on your plan.") }
        }
        .lookRows()
        target("Workouts", targets.workouts, PlanTargets.workoutRange, 1, 2, HealthGuide.workoutsWhy) {
            targets = PlanTargets(workouts: $0, minutes: targets.minutes, strengthDays: targets.strengthDays)
        }
        target("Active minutes", targets.minutes, PlanTargets.minuteRange, PlanTargets.minuteStep, 60, HealthGuide.minutesWhy) {
            targets = PlanTargets(workouts: targets.workouts, minutes: $0, strengthDays: targets.strengthDays)
        }
        target("Strength days", targets.strengthDays, PlanTargets.strengthRange, 1, 1, HealthGuide.strengthWhy) {
            targets = PlanTargets(workouts: targets.workouts, minutes: targets.minutes, strengthDays: $0)
        }
        Section {
            Toggle("A look back at the week", isOn: $looksBack)
        } footer: {
            FooterText("One notification a week, with nothing about health in it. You can change the day and time on your plan.")
        }
        .lookRows()
    }

    private var gainRate: GainRate { model.vault.healthPlan.gainRate ?? .start }

    private func target(_ title: String, _ value: Int?, _ range: ClosedRange<Int>, _ step: Int, _ first: Int, _ why: String,
                        set: @escaping (Int?) -> Void) -> some View {
        Section {
            TargetRow(title: title, value: value, range: range, step: step, first: first, set: set)
        } footer: {
            FooterText(why)
        }
        .lookRows()
    }

    @ViewBuilder private var eatingFilled: some View {
        if tracking.isOff {
            Section { NoticeRow("Nothing is picked yet. Go back and tick something you'd like, or Not sure.") }.lookRows()
        }
        ForEach(TrackPick.allCases.filter(tracking.picks.contains), id: \.self) { pick in
            Section {
                if let target = tracking.target(for: pick) {
                    // One they set themselves may be outside what a guide suggests, and it isn't pulled in.
                    let usual = EatingGuide.range(for: pick)
                    let range = min(usual.lowerBound, target.amount)...max(usual.upperBound, target.amount)
                    Stepper(value: Binding(get: { target.amount }, set: { tracking.targets[pick.rawValue] = TrackTarget(kind: target.kind, amount: $0) }),
                            in: range, step: EatingGuide.step(for: pick)) {
                        GuideFigureRow(figure: pick.label, value: "\(target.kind.label) \(pick.text(target.amount)) a day", why: nil)
                    }
                    .accessibilityLabel(pick.label)
                    .accessibilityValue("\(target.kind.label) \(pick.text(target.amount)) a day")
                } else {
                    GuideFigureRow(figure: pick.label, value: pick == .goodSources ? sources : pick.isCountsOnly ? "Counted over the week" : "Shown, with no target", why: nil)
                }
            } footer: {
                FooterText(EatingGuide.why(pick))
            }
            .lookRows()
        }
        if !tracking.figures.isEmpty { Section { NoticeRow(EatingGuide.countsPlans) }.lookRows() }
        support
    }

    private var sources: String { Recipients.list(GoodSource.allCases.filter(tracking.sources.contains).map(\.label)).capitalisedFirst }

    @ViewBuilder private var workoutsFilled: some View {
        let now = model.vault.workouts
        let book = WorkoutGuide.filled(typed.answers, over: now), days = WorkoutGuide.days(typed.answers)
        ForEach(WorkoutGuide.figures(book, days: days, calendar: .current)) { one in
            Section { GuideFigureRow(figure: one.title, value: one.value, why: nil) } footer: { FooterText(one.why) }.lookRows()
        }
        if let plan = try? WorkoutMaker.plan(for: book, now: Date()) {
            ForEach(plan.workouts) { workout in
                Section {
                    ForEach(workout.exercises) { one in GuideFigureRow(figure: one.known?.name ?? one.exercise, value: one.words, why: nil) }
                } header: {
                    SectionHeader(workout.name)
                }
                .lookRows()
            }
        }
        Section {
            if !days.isEmpty { Toggle("Remind me on those days", isOn: $reminds) }
            if now.isOn { NoticeRow("This takes the place of the plan you have. What you've recorded stays.") }
        } footer: {
            FooterText("You can swap any exercise once the plan is on.")
        }
        .lookRows()
    }

    private func use() {
        guard !isSaving else { return }
        problem = nil
        if let waiting = items.first(where: \.isMissingDay) {
            return say("Choose a day for \(waiting.title), or untick it.")
        }
        isSaving = true
        Task {
            var why: String?
            switch guide {
            case .healthPlan:
                why = await model.useHealthGuide(HealthGuide.Filled(goal: request.goal, targets: targets), request: request, looksBack: looksBack)
            case .eatingWell:
                if let person { model.setTracking(tracking, for: person) }
            case .workouts:
                why = await model.useWorkoutGuide(typed.answers, anyApply: anyApply, hasAsked: hasAsked, reminds: reminds)
            case .everyday: break
            }
            if isEveryday {
                let result = await model.useEverydayGuide(items)
                items.removeAll { result.done.contains($0.id) }
                why = result.problem
            }
            isSaving = false
            if let why { return say(why) }
            height = ""
            weight = ""
            goalWeight = ""
            isDone = true
        }
    }

    // MARK: The end

    @ViewBuilder private var finished: some View {
        Section {
            GuideHeading(title: "That's set up", detail: endWords, step: nil)
        }
        .listRowBackground(Color.clear)
        .lookRows()
        switch guide {
        case .healthPlan:
            if !model.activityOn {
                Section {
                    SourceSettingsLink(id: .healthActivity) { Text("Switch on Activity from Apple Health") }
                } footer: {
                    FooterText("Your week can't be filled in without it. It is read on this device only.")
                }
                .lookRows()
            }
        case .eatingWell: EmptyView()
        case .everyday(.meals): Section { NavigationLink("Put what they need on the shopping list") { GroceryBuildView() } }.lookRows()
        case .everyday(.children):
            if model.vault.stars.on { Section { NavigationLink("Chore stars and rewards") { StarsSettingsView() } }.lookRows() }
        case .everyday: EmptyView()
        case .workouts:
            Section {
                NavigationLink(model.vault.workouts.kit.contains(where: \.hasWeights) ? "Add my weights, or plan it with AI" : "Plan it with AI instead") { WorkoutSetUpView() }
            } footer: {
                FooterText("If you like. Your plan is ready as it is.")
            }
            .lookRows()
        }
        Section {
            MainButton("Done") { dismiss() }.accessibilityIdentifier("guide-done")
        }
        .listRowBackground(Color.clear)
        .lookRows()
    }

    private var endWords: String {
        switch guide {
        case .healthPlan: "It's in Everyday, Health plan. Change any of it there, or run this again with Help me choose."
        case .eatingWell: "Plan some meals and the week fills in. Change any of it in Everyday, Food tracking, \(TrackingSettingsView.title)."
        case .workouts: "Your first workout is in Everyday, Home workouts. Change any of it there, or run this again with Help me choose."
        case .everyday(let one): one.endWords
        }
    }
}

private extension View {
    /// Amounts of its own are covered once money locks itself. Which guide it is never changes while it is open.
    @ViewBuilder func coversMoneyIf(_ covers: Bool) -> some View {
        if covers { coversMoney(fromTheStart: false) } else { self }
    }
}

// MARK: Parts

/// One thing a guide would put in place: a tick, and its day or time to change while it is ticked.
private struct GuideItemRows: View {
    @Binding var item: GuideItem

    var body: some View {
        TickRow(title: item.title, line: item.line, isOn: item.isOn) { item.isOn.toggle() }
            .accessibilityIdentifier("guide-item-\(item.id)")
        if item.isOn, let time = item.time {
            DatePicker("At", selection: Binding(get: { CheckInEditor.date(time) }, set: { item.time = CheckInEditor.minutes($0) }), displayedComponents: .hourAndMinute)
                .accessibilityLabel("\(item.title), at")
        }
        if item.isOn, let day = item.day {
            DatePicker("Next due", selection: Binding(get: { day }, set: { item.day = $0 }), in: Calendar.current.startOfDay(for: Date())..., displayedComponents: .date)
                .accessibilityLabel("\(item.title), next due")
        } else if item.isMissingDay {
            Button("Choose when it is next due", systemImage: "calendar") { item.day = Calendar.current.startOfDay(for: Date()) }
                .accessibilityLabel("Choose when \(item.title) is next due")
                .accessibilityIdentifier("guide-day-\(item.id)")
        }
    }
}

/// How far along it is, the question, and a line on it.
private struct GuideHeading: View {
    let title: String
    let detail: String
    let step: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let step { Text(step).font(.footnote).foregroundStyle(Brand.inkMuted) }
            Text(title)
                .font(BrandLook.shared.display(.title, weight: .semibold))
                .foregroundStyle(Color.primary)
                .accessibilityAddTraits(.isHeader)
            if !detail.isEmpty { Text(detail).foregroundStyle(Brand.inkMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct GuideFigureRow: View {
    let figure: String
    let value: String
    let why: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(figure).foregroundStyle(Color.primary)
            Text(value).foregroundStyle(Brand.inkMuted)
            if let why { Text(why).font(.footnote).foregroundStyle(Brand.inkMuted) }
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}
