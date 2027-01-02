import InglenookCore
import SwiftUI

/// What there is at home, what they want and what to leave out, then a plan from Inglenook or with an AI. What is
/// chosen here is kept as it is chosen. The answer about health isn't.
struct WorkoutSetUpView: View {
    @Environment(AppModel.self) private var model
    @State private var weights: [WorkoutKit: String] = [:]
    /// Nil until they answer.
    @State private var anyApply: Bool?
    @State private var hasAsked = false
    @State private var withDone = false
    @State private var draft: WorkoutPlan?
    @State private var asking = false
    @State private var problem: String?

    private var book: WorkoutBook { model.vault.workouts }
    private var mayGoOn: Bool { book.isOn || anyApply == false || anyApply == true && hasAsked }

    var body: some View {
        Form {
            kit
            wants
            leavingOut
            if !book.isOn { askFirst }
            making
        }
        .pushedTitle(book.isOn ? "Kit and plan" : "Set up workouts")
        .scrollDismissesKeyboard(.immediately)
        .lookPage()
        .onAppear { for one in WorkoutKit.allCases where one.hasWeights { weights[one] = typed(one) } }
        // Kept as they are typed, so a lock loses none.
        .onChange(of: weights) { keepWeights() }
        .navigationDestination(item: $draft) { WorkoutDraftView(plan: $0, anyApply: anyApply, hasAsked: hasAsked) }
        .navigationDestination(isPresented: $asking) { WorkoutAskView(anyApply: anyApply, hasAsked: hasAsked) }
    }

    private func typed(_ kit: WorkoutKit) -> String {
        (book.weights[kit] ?? []).map { WorkoutBook.kilograms($0).replacingOccurrences(of: " kg", with: "") }.joined(separator: ", ")
    }

    private func keepWeights() {
        guard model.state == .unlocked else { return }
        model.setWorkouts { book in for (kit, text) in weights { book.setWeights(WorkoutBook.weights(in: text), for: kit) } }
    }

    private var kit: some View {
        Section {
            ForEach(WorkoutKit.allCases) { one in
                Toggle(one.label, isOn: Binding(get: { book.kit.contains(one) }, set: { on in model.setWorkouts { $0.setKit(one, on) } }))
                if one.hasWeights, book.kit.contains(one) {
                    TextField("Weights in kg, such as 5, 7.5, 10", text: Binding(get: { weights[one] ?? "" }, set: { weights[one] = $0 }))
                        .accessibilityLabel("\(one.label), weights in kilograms")
                }
            }
        } header: {
            SectionHeader("What you have at home")
        } footer: {
            FooterText("With none ticked, every exercise uses only the floor and a wall.")
        }
        .lookRows()
    }

    private var wants: some View {
        Section {
            Picker("Goal", selection: Binding(get: { book.goal }, set: { new in model.setWorkouts { $0.goal = new } })) {
                ForEach(WorkoutGoal.allCases) { Text($0.label).tag($0) }
            }
            .tint(Brand.inkMuted)
            Picker("Days a week", selection: Binding(get: { book.days }, set: { new in model.setWorkouts { $0.setDays(new) } })) {
                ForEach(Array(WorkoutBook.daysRange), id: \.self) { Text("\($0)").tag($0) }
            }
            .tint(Brand.inkMuted)
            Picker("Minutes each time", selection: Binding(get: { book.minutes }, set: { new in model.setWorkouts { $0.setMinutes(new) } })) {
                ForEach(WorkoutBook.minuteChoices, id: \.self) { Text("\($0)").tag($0) }
            }
            .tint(Brand.inkMuted)
        } header: {
            SectionHeader("What you want")
        }
        .lookRows()
    }

    private var leavingOut: some View {
        Section {
            ForEach(WorkoutAvoid.allCases) { one in
                Toggle(one.label, isOn: Binding(get: { book.leaveOut.contains(one) }, set: { on in model.setWorkouts { $0.setLeaveOut(one, on) } }))
            }
        } header: {
            SectionHeader("Leave out")
        } footer: {
            FooterText("There's no need to say why.")
        }
        .lookRows()
    }

    private var askFirst: some View {
        Section {
            ForEach(HealthPlanSafety.askFirst, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            Picker("Your answer", selection: $anyApply) {
                Text("Choose").tag(Bool?.none)
                Text("No, none of these").tag(Bool?.some(false))
                Text("Yes, or I'm not sure").tag(Bool?.some(true))
            }
            .tint(Brand.inkMuted)
            .accessibilityIdentifier("workouts-ask-first")
            if anyApply == true {
                NoticeRow(HealthPlanSafety.askFirstWords, kind: .warning)
                Toggle(HealthPlanSafety.hasAskedWords, isOn: $hasAsked)
            }
        } header: {
            SectionHeader(HealthPlanSafety.askFirstQuestion)
        } footer: {
            FooterText("Your answer isn't kept, and no AI is told it.")
        }
        .lookRows()
    }

    private var making: some View {
        let brain = model.workoutBrain
        return Section {
            if let problem { NoticeRow(problem, kind: .warning) }
            if let brain {
                Button("Plan it with AI", systemImage: "sparkles") {
                    guard ready() else { return }
                    model.planWorkouts(withDone: withDone)
                    asking = true
                }
                .accessibilityIdentifier("workouts-plan-ai")
                if !book.done.isEmpty { Toggle("Tell it what I did lately", isOn: $withDone) }
                if brain.kind == .onDevice { Text("Apple's AI on this device asks, so nothing leaves it.").fixedSize(horizontal: false, vertical: true) }
            }
            Button("Make one without AI") {
                guard ready() else { return }
                switch model.makeWorkoutPlan() {
                case .success(let plan): draft = plan
                case .failure(let why): problem = why.localizedDescription
                }
            }
            .accessibilityIdentifier("workouts-plan-plain")
            SourceSettingsLink(id: .workoutPlans) { Text("Which AI, and what it is told") }
        } header: {
            SectionHeader(book.isOn ? "A new plan" : "Your plan")
        } footer: {
            FooterText("You see the whole plan before it starts. An AI asks up to five questions first, and you can skip any.")
        }
        .lookRows()
    }

    private func ready() -> Bool {
        keepWeights()
        problem = mayGoOn ? nil : (anyApply == nil ? "Answer the question above first." : HealthPlanSafety.askFirstWords)
        return mayGoOn
    }
}

/// The AI's questions, one at a time, then its plan.
struct WorkoutAskView: View {
    @Environment(AppModel.self) private var model
    let anyApply: Bool?
    let hasAsked: Bool
    @State private var typed = ""
    @State private var stays: String?

    private var desk: WorkoutDesk { model.workoutDesk }

    var body: some View {
        Form {
            if desk.isWorking {
                Section {
                    HStack(spacing: 12) {
                        ProgressView()
                        Text(desk.answers.isEmpty ? "Reading what you have" : "Thinking about your answer")
                    }
                    .accessibilityElement(children: .combine)
                }
                .lookRows()
            } else if let question = desk.question {
                asked(question)
            } else if let plan = desk.draft {
                Section {
                    NoticeRow("Your plan is ready to look over.", kind: .done)
                    if plan.draftedBy == nil { NoticeRow("The AI couldn't write one this time, so Inglenook made this from what you picked.", kind: .note) }
                    NavigationLink("Look it over") { WorkoutDraftView(plan: plan, anyApply: anyApply, hasAsked: hasAsked) }
                        .accessibilityIdentifier("workouts-look-over")
                }
                .lookRows()
            } else {
                Section {
                    if let problem = desk.problem { NoticeRow(problem, kind: .warning) }
                    Button("Try again") { model.askForWorkouts() }
                    // Never a dead end: Inglenook's own plan needs no AI.
                    Button("Make one without AI") {
                        model.planWorkoutsWithoutAI()
                    }
                    .accessibilityIdentifier("workouts-ask-plain")
                }
                .lookRows()
            }
        }
        .pushedTitle("Plan it with AI")
        .lookPage()
        .cloudConsentSheet(for: .inPlace, model: model, when: desk.isWorking)
        .background {
            Color.clear.sheet(item: Binding(get: { desk.going }, set: { if $0 == nil { desk.answer(false) } })) { WorkoutGoingSheet(going: $0).talksInFront() }
        }
    }

    private func asked(_ question: WorkoutAsk.Question) -> some View {
        Section {
            Text(question.text).fixedSize(horizontal: false, vertical: true)
            ForEach(question.choices, id: \.self) { choice in Button(choice) { send(choice) } }
            TextField("Or say it your way", text: $typed, axis: .vertical)
                .accessibilityIdentifier("workouts-answer")
            if let stays { NoticeRow(stays, kind: .warning) }
            if desk.keptSomethingHere {
                NoticeRow(WorkoutAsk.keptHere, kind: .note)
                // The list takes its place, and says nothing of why.
                ForEach(WorkoutAvoid.allCases) { one in
                    Toggle("Leave out \(one.label.lowercased())", isOn: Binding(
                        get: { model.vault.workouts.leaveOut.contains(one) }, set: { on in model.setWorkouts { $0.setLeaveOut(one, on) } }))
                }
            }
            if !typed.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { Button("Answer") { send(typed) } }
            Button("Skip this one") { send("") }
                .accessibilityIdentifier("workouts-skip")
        } header: {
            SectionHeader("Question \(desk.answers.count + 1)")
        } footer: {
            FooterText("Anything about your health stays on this device.")
        }
        .lookRows()
    }

    private func send(_ answer: String) {
        stays = model.answerWorkoutQuestion(answer)
        if stays == nil { typed = "" }
    }
}

/// The exact words, before they go to a company.
struct WorkoutGoingSheet: View {
    @Environment(AppModel.self) private var model
    let going: WorkoutDesk.Going

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(going.words)
                        .fixedSize(horizontal: false, vertical: true)
                        .textSelection(.enabled)
                        .accessibilityIdentifier("workouts-words")
                    if going.isOurCheck { OurCheckNotice() }
                } header: {
                    SectionHeader("What goes to \(going.recipient)")
                } footer: {
                    FooterText("With Inglenook's own list of exercises and its rules for a plan. Never your weight, height, age, health or anything from Apple Health.")
                }
                .lookRows()
                Section {
                    Button("Send", systemImage: "paperplane") { model.workoutDesk.answer(true) }
                        .accessibilityIdentifier("workouts-send")
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Before it goes")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .wayOut(.cancel(hasChanges: false)) { model.workoutDesk.answer(false) }
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 480)
        #endif
    }
}

/// A whole plan, whoever drafted it. Nothing starts until Start is tapped.
struct WorkoutDraftView: View {
    @Environment(AppModel.self) private var model
    @State private var plan: WorkoutPlan
    let anyApply: Bool?
    let hasAsked: Bool
    @State private var problem: String?
    @State private var hasStarted = false

    init(plan: WorkoutPlan, anyApply: Bool?, hasAsked: Bool) {
        _plan = State(initialValue: plan)
        self.anyApply = anyApply
        self.hasAsked = hasAsked
    }

    var body: some View {
        Form {
            if hasStarted {
                Section {
                    NoticeRow("Your plan has started. It's in Everyday, Home workouts.", kind: .done)
                    NavigationLink("Open it") { WorkoutsView() }
                }
                .lookRows()
            } else {
                ForEach(plan.workouts.indices, id: \.self) { index in
                    Section {
                        ForEach(plan.workouts[index].exercises) { one in row(one, in: index) }
                    } header: {
                        SectionHeader(plan.workouts[index].name)
                    }
                    .lookRows()
                }
                Section {
                    if let problem { NoticeRow(problem, kind: .warning) }
                    Button(model.vault.workouts.isOn ? "Start this plan in place of mine" : "Start this plan") {
                        problem = model.startWorkouts(plan, anyApply: anyApply, hasAsked: hasAsked)
                        hasStarted = problem == nil
                    }
                    .accessibilityIdentifier("workouts-start-plan")
                } footer: {
                    FooterText("Drafted by \(plan.draftedBy ?? "Inglenook"), from Inglenook's own exercises. \(HealthPlanSafety.notAdvice)")
                }
                .lookRows()
            }
        }
        .pushedTitle("Look it over")
        .lookPage()
    }

    private func row(_ one: PlannedExercise, in index: Int) -> some View {
        let others = model.vault.workouts.others(for: one.exercise, in: plan.workouts[index])
        return VStack(alignment: .leading, spacing: 4) {
            Text(one.known?.name ?? one.exercise)
            Text(one.words).font(.subheadline).foregroundStyle(Brand.inkMuted)
            if !others.isEmpty {
                Menu("Swap it") {
                    ForEach(others) { other in
                        Button(other.name) {
                            guard let place = plan.workouts[index].exercises.firstIndex(where: { $0.id == one.id }) else { return }
                            plan.workouts[index].exercises[place] = PlannedExercise(exercise: other.id, sets: one.sets, low: other.range.lowerBound, high: other.range.upperBound,
                                                                                    weight: model.vault.workouts.last(other.id)?.weight)
                        }
                    }
                }
                .accessibilityLabel("Swap \(one.known?.name ?? "it")")
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }
}

/// Settings, Connections, Workout plans.
struct WorkoutPlansSourceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let manifest = ConnectorManifest.manifest(for: .workoutPlans), kind = model.brain(for: .ask).kind
        Form {
            Section {
                Toggle("Let your AI plan workouts", isOn: Binding(
                    get: { model.vault.isOn(.workoutPlans) },
                    set: { on in Task { await model.setGrant(on ? Grant(access: .read, cloudVisibility: .full) : .off, for: .workoutPlans) } }))
                    .accessibilityIdentifier("workout-plans-switch")
                if !kind.usesYourKey {
                    NoticeRow("The AI you chose for questions is \(kind.noun). Only Claude, ChatGPT or Gemini on your own key may be told.", kind: .note)
                }
            } footer: {
                FooterText("Off until you switch it on. You see the exact words each time before they go. With it off, Apple's AI on this device can still plan, where there is one, or Inglenook makes a plan by itself.")
            }
            .lookRows()
            Section {
                fact("Reads", manifest.reads)
                fact("Writes", manifest.writes)
                fact("Sends to", kind.usesYourKey ? "\(kind.noun), on your own key, and only from Plan it with AI" : "Nothing. No AI you use now may be told")
                HowThisWorksLink("How home workouts work", paragraphs: WorkoutsView.how)
            } header: {
                SectionHeader("What it does")
            }
            .lookRows()
        }
        .pushedTitle("Workout plans")
        .lookPage()
    }

    private func fact(_ title: String, _ words: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.subheadline).foregroundStyle(Brand.inkMuted)
            Text(words)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}
