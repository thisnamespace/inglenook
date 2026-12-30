import InglenookCore
import SwiftUI

// A health plan (Michael's yes in principle, 28 Dec 2026): a goal, a few weekly targets and what Apple
// Health holds beside them, for the adult whose device this is. Off until they start one. Drawn from what
// Health answers as it opens. Never on the Board or a widget.

/// The way in, among the features in Settings. Apple Health is on iPhone and iPad, so it isn't there on a Mac.
struct HealthPlanSettingsRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        #if os(iOS)
        NavigationLink {
            HealthPlanView()
        } label: {
            SettingsRow("Health plan", value: !model.planOn ? "Off" : model.vault.healthPlan.paused ? "Paused" : "On",
                        systemImage: "heart.text.square", tint: .accentColor)
        }
        #else
        EmptyView()
        #endif
    }
}

/// The home day's card: the week in a line. Nothing with no plan, or while it is paused.
struct HomePlanCard: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.planOn, !model.vault.healthPlan.paused {
            NavigationLink {
                HealthPlanView()
            } label: {
                HStack(spacing: 14) {
                    Image(systemName: "heart.text.square")
                        .font(.title3)
                        .foregroundStyle(Brand.tileInk)
                        .frame(width: 40, height: 40)
                        .background(Brand.tileWash, in: .rect(cornerRadius: 12))
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Your week").font(.headline).foregroundStyle(Color.primary)
                        if model.activityOn, let review = model.currentPlanReview() {
                            Text(PlanWords.week(review.thisWeek, targets: model.vault.healthPlan.targets).capitalisedFirst)
                                .font(.subheadline)
                                .foregroundStyle(Brand.inkMuted)
                        }
                    }
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .homeCard(padding: 14)
                .contentShape(.rect(cornerRadius: 20))
                .accessibilityElement(children: .combine)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens your health plan")
            .accessibilityIdentifier("home-health-plan")
            .task(id: [model.activityOn, model.weightOn, model.numbersHidden]) { await model.readHealthPlan() }
        }
    }
}

/// The plan: this week and last, the weight trend, one suggestion, and everything chosen.
struct HealthPlanView: View {
    @Environment(AppModel.self) private var model
    @State private var supporting: DistressCardRequest?
    @State private var ending = false

    var body: some View {
        let settings = model.vault.healthPlan
        Form {
            if model.numbersHidden { outOfSight }
            if model.planPerson == nil {
                noOne
            } else if !settings.isOn {
                start
            } else {
                if !settings.numbersHidden {
                    week(settings)
                    weight(settings)
                    if !settings.paused, let rate = settings.gainRate { gaining(rate) }
                    if let suggestion = model.currentPlanReview()?.suggestion { suggested(suggestion) }
                    if !settings.paused {
                        targets(settings)
                        strength(settings)
                        lookBack(settings)
                        HealthPlanMealsSection()
                    }
                }
                plan(settings)
            }
            about
        }
        .pushedTitle("Health plan")
        .lookPage()
        .task(id: [model.activityOn, model.weightOn, model.stepsOn, model.numbersHidden, settings.isOn]) { await model.readHealthPlan() }
        .refreshable { await model.readHealthPlan() }
        .sheet(item: $supporting) { _ in DistressCardView(carryOn: nil, about: .eating) }
    }

    // MARK: Before there is one

    private var noOne: some View {
        Section {
            NoticeRow(HealthPlanSafety.Refusal.notAnAdult.message)
            WhoYouAreRows(adultsOnly: true)
        }
        .lookRows()
    }

    private var start: some View {
        Section {
            Text("Choose a goal and a few targets for the week. Inglenook sets what Apple Health holds beside them, in plain words.")
            NavigationLink("Start a plan") { HealthPlanSetUpView() }
        } footer: {
            FooterText("For you, on this device only.")
        }
        .lookRows()
    }

    private var outOfSight: some View {
        Section {
            NoticeRow("Your health numbers are out of sight: steps, standing, your plan and what you've eaten. Nothing here will suggest anything until you show them.")
            Button("Show my numbers") { Task { await model.setNumbersHidden(false) } }
        }
        .lookRows()
    }

    // MARK: How it is going

    @ViewBuilder private func week(_ settings: HealthPlanSettings) -> some View {
        Section {
            if !model.activityOn {
                SourceSettingsLink(id: .healthActivity) { Text("Activity is off. Switch it on to see your week") }
            } else if let review = model.currentPlanReview() {
                PlanWeekRow(title: "This week so far", words: PlanWords.week(review.thisWeek, targets: settings.paused ? .none : settings.targets))
                PlanWeekRow(title: "Last week", words: PlanWords.week(review.lastWeek, targets: settings.paused ? .none : settings.targets))
            }
        } header: {
            SectionHeader("Your week")
        } footer: {
            FooterText(model.activityOn && model.movement.plan?.hasActivity == false
                       ? "None recorded isn't the same as none done. " + MovementWords.howToCheck
                       : "Workouts from any app that logs to Apple Health, each counted once, and the exercise minutes an Apple Watch counts.")
        }
        .lookRows()
    }

    @ViewBuilder private func weight(_ settings: HealthPlanSettings) -> some View {
        Section {
            if !model.weightOn {
                SourceSettingsLink(id: .healthWeight) { Text("Weight is off. It's your choice whether to show it") }
            } else if let review = model.currentPlanReview() {
                if let hold = review.hold {
                    NoticeRow(hold.words, kind: hold == .reached ? .done : .warning)
                } else {
                    Text(PlanWords.weight(review.trend, goal: settings.paused ? nil : settings.goal))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        } header: {
            SectionHeader("Weight")
        } footer: {
            FooterText(PlanWords.weightNote)
        }
        .lookRows()
    }

    private func gaining(_ rate: GainRate) -> some View {
        Section {
            GainRateRows(rate: rate, weight: model.weightForGain) { new in Task { await model.setHealthPlan { $0.setGainRate(new) } } }
        } header: {
            SectionHeader("How fast to gain")
        } footer: {
            FooterText(GainRateRows.footer(weightOn: model.weightOn))
        }
        .lookRows()
    }

    private func suggested(_ suggestion: PlanSuggestion) -> some View {
        Section {
            Text(suggestion.words).fixedSize(horizontal: false, vertical: true)
            Button("Use these targets") { Task { await model.answerSuggestion(suggestion, taking: true) } }
            Button("Not this week") { Task { await model.answerSuggestion(suggestion, taking: false) } }
        } header: {
            SectionHeader("One thing to try")
        } footer: {
            FooterText("Nothing changes unless you choose it.")
        }
        .lookRows()
    }

    // MARK: What you choose

    private func targets(_ settings: HealthPlanSettings) -> some View {
        let targets = settings.targets
        return Section {
            TargetRow(title: "Workouts", value: targets.workouts, range: PlanTargets.workoutRange, step: 1, first: 2) { new in
                set(PlanTargets(workouts: new, minutes: targets.minutes, strengthDays: targets.strengthDays))
            }
            TargetRow(title: "Active minutes", value: targets.minutes, range: PlanTargets.minuteRange, step: PlanTargets.minuteStep, first: 60) { new in
                set(PlanTargets(workouts: targets.workouts, minutes: new, strengthDays: targets.strengthDays))
            }
            TargetRow(title: "Strength days", value: targets.strengthDays, range: PlanTargets.strengthRange, step: 1, first: 1) { new in
                set(PlanTargets(workouts: targets.workouts, minutes: targets.minutes, strengthDays: new))
            }
            NavigationLink("Steps, and a daily goal for them") { MovementView() }
        } header: {
            SectionHeader("Targets for a week")
        } footer: {
            FooterText("The NHS advises most adults to aim for 150 active minutes a week, with strength work on 2 days. Build up slowly: rest days are part of it.")
        }
        .lookRows()
    }

    private func set(_ targets: PlanTargets) { Task { await model.setHealthPlan { $0.targets = targets } } }

    private func strength(_ settings: HealthPlanSettings) -> some View {
        Section {
            NavigationLink {
                StrengthKindsView()
            } label: {
                ValueRow("Also counts as strength", value: settings.strengthKinds.isEmpty ? "None"
                         : ActivityKind.allCases.filter(settings.strengthKinds.contains).map(\.label).joined(separator: ", "))
            }
        } footer: {
            FooterText("Strength and core training always count. Say if anything else you do is strength work.")
        }
        .lookRows()
    }

    private func lookBack(_ settings: HealthPlanSettings) -> some View {
        Section {
            Toggle("A look back at the week", isOn: Binding(get: { settings.reviewNudge }, set: { on in Task { await model.setPlanNudge(on: on) } }))
            if settings.reviewNudge {
                Picker("On", selection: Binding(get: { settings.reviewDay }, set: { day in Task { await model.setHealthPlan { $0.setReviewDay(day) } } })) {
                    ForEach(CheckInEditor.weekdayOrder, id: \.self) { Text(Calendar.current.weekdaySymbols[$0 - 1]).tag($0) }
                }
                .tint(Brand.inkMuted)
                DatePicker("At", selection: Binding(get: { Self.date(settings.reviewAt) }, set: { date in
                    let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                    let chosen = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
                    Task { await model.setHealthPlan { $0.setReviewAt(chosen) } }
                }), in: Self.date(HealthPlanSettings.reviewRange.lowerBound)...Self.date(HealthPlanSettings.reviewRange.upperBound),
                    displayedComponents: .hourAndMinute)
                NudgeProblemRows()
            }
        } footer: {
            FooterText("\u{201C}A look back at your week?\u{201D}, once a week, and nothing about health in it.")
        }
        .lookRows()
    }

    private static func date(_ minutes: Int) -> Date {
        Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date()) ?? Date()
    }

    private func plan(_ settings: HealthPlanSettings) -> some View {
        Section {
            if let goal = settings.goal { ValueRow("Goal", value: goal.label) }
            NavigationLink("Change the goal") { HealthPlanSetUpView(goal: settings.goal ?? .maintain, gainRate: settings.gainRate ?? .start) }
            Toggle("Pause my plan", isOn: Binding(get: { settings.paused }, set: { on in Task { await model.setHealthPlan { $0.paused = on } } }))
            Button("End my plan", role: .destructive) { ending = true }
                .confirmationDialog("End your health plan?", isPresented: $ending, titleVisibility: .visible) {
                    Button("End it", role: .destructive) { Task { await model.setHealthPlan { $0.end() } } }
                } message: {
                    Text("Your goal and targets are deleted. Nothing in Apple Health changes.")
                }
        } header: {
            SectionHeader("Your plan")
        } footer: {
            FooterText("Pause for as long as you like: a holiday, an illness, or no reason at all.")
        }
        .lookRows()
    }

    private var about: some View {
        Section {
            if !model.numbersHidden, model.planOn { Button("Hide my health numbers") { Task { await model.setNumbersHidden(true) } } }
            Button(EatingSupport.linkTitle) { supporting = DistressCardRequest() }
            HowThisWorksLink(paragraphs: [
                "The figures come from Apple Health, on this device. They are read when you look and never kept, and they are never on the Board, a widget, the Lock Screen or anyone else's device.",
                "Your goal and targets are kept on this device only. They are listed in Settings, What Inglenook knows, where you can delete them.",
                "Weight is only ever a trend over at least two weeks. If it falls by more than 1 kg a week for two weeks, the plan stops encouraging you and suggests your GP.",
                "Inglenook doesn't show the calories you burned, or how many you have left. Both are rough guesses.",
                "Plain code works all of it out. When you ask in the conversation about something it can't answer, only Apple's on-device brain is shown the week's totals and the trend.",
                HealthPlanSafety.notAdvice
            ])
        }
        .lookRows()
    }
}

/// A week's words under its name.
private struct PlanWeekRow: View {
    let title: String
    let words: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).foregroundStyle(Brand.inkMuted)
            Text(words.capitalisedFirst).foregroundStyle(Color.primary).fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

/// One target: a switch, and a stepper while it is on.
private struct TargetRow: View {
    let title: String
    let value: Int?
    let range: ClosedRange<Int>
    let step: Int
    /// Where it starts when it is switched on, to change.
    let first: Int
    let set: (Int?) -> Void

    var body: some View {
        Toggle(title, isOn: Binding(get: { value != nil }, set: { set($0 ? first : nil) }))
        if let value {
            Stepper(value: Binding(get: { value }, set: { set($0) }), in: range, step: step) {
                Text("\(value) a week")
            }
            .accessibilityLabel(title)
            .accessibilityValue("\(value) a week")
        }
    }
}

/// How fast to gain, for Bulk: a percentage of their weight, and roughly what that is for them.
private struct GainRateRows: View {
    let rate: GainRate
    /// From Apple Health as the page opened. Nil with Weight off or nothing recorded.
    let weight: Double?
    let set: (GainRate) -> Void

    var body: some View {
        Stepper(value: Binding(get: { rate.hundredths }, set: { set(GainRate(hundredths: $0)) }), in: GainRate.range, step: GainRate.step) {
            Text(rate.words).fixedSize(horizontal: false, vertical: true)
        }
        .accessibilityLabel("How fast to gain")
        .accessibilityValue(rate.words)
        .accessibilityIdentifier("health-plan-gain")
        if let kilograms = rate.kilograms(at: weight) {
            Text(kilograms).foregroundStyle(Brand.inkMuted).fixedSize(horizontal: false, vertical: true)
        }
        if rate.isNearTheTop { NoticeRow(GainRate.fasterIsFat, kind: .note) }
    }

    static func footer(weightOn: Bool) -> String {
        "Yours to set. A slow gain, with strength work, is more likely to be muscle."
            + (weightOn ? " The kilograms are worked out from Apple Health when you look, and never kept." : " With Weight on, your plan shows roughly what that is in kg.")
    }
}

/// Which activities the person counts as strength work.
private struct StrengthKindsView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(ActivityKind.allCases.filter { !$0.isStrength }) { kind in
                    Toggle(kind.label, isOn: Binding(get: { model.vault.healthPlan.strengthKinds.contains(kind) },
                                                     set: { on in Task { await model.setHealthPlan { $0.setStrength(kind, on) } } }))
                }
            } footer: {
                FooterText("Strength work uses all your main muscles, such as lifting weights, resistance bands, press-ups or heavy gardening.")
            }
            .lookRows()
        }
        .pushedTitle("Counts as strength")
        .lookPage()
    }
}

/// Starting a plan, or changing its goal. What isn't safe is refused by `HealthPlanSafety`, whatever is typed here.
struct HealthPlanSetUpView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var goal: HealthGoal
    /// Nil until they answer.
    @State private var anyApply: Bool?
    @State private var hasAsked = false
    @State private var height = ""
    @State private var weight = ""
    @State private var goalWeight = ""
    @State private var gainRate: GainRate
    @State private var hasDay = false
    @State private var day = Calendar.current.date(byAdding: .month, value: 3, to: Date()) ?? Date()
    @State private var refusal: String?
    @State private var supporting: DistressCardRequest?

    init(goal: HealthGoal = .maintain, gainRate: GainRate = .start) {
        _goal = State(initialValue: goal)
        _gainRate = State(initialValue: gainRate)
    }

    private var request: HealthPlanRequest {
        HealthPlanRequest(goal: goal, height: Self.number(height), weightNow: Self.number(weight), goalWeight: Self.number(goalWeight),
                          by: hasDay && Self.number(goalWeight) != nil ? day : nil, anyApply: anyApply, hasAsked: hasAsked,
                          gainRate: goal == .bulk ? gainRate : nil)
    }

    var body: some View {
        Form {
            Section {
                Picker("Goal", selection: $goal) {
                    ForEach(HealthGoal.allCases) { Text($0.label).tag($0) }
                }
                .pickerStyle(.inline)
                .labelsHidden()
            } header: {
                SectionHeader("Your goal")
            } footer: {
                FooterText(HealthPlanSafety.notAdvice)
            }
            .lookRows()

            Section {
                ForEach(HealthPlanSafety.askFirst, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                Picker("Your answer", selection: $anyApply) {
                    Text("Choose").tag(Bool?.none)
                    Text("No, none of these").tag(Bool?.some(false))
                    Text("Yes, or I'm not sure").tag(Bool?.some(true))
                }
                .tint(Brand.inkMuted)
                if anyApply == true {
                    NoticeRow(HealthPlanSafety.askFirstWords, kind: .warning)
                    Toggle(HealthPlanSafety.hasAskedWords, isOn: $hasAsked)
                    Button(EatingSupport.linkTitle) { supporting = DistressCardRequest() }
                }
            } header: {
                SectionHeader(HealthPlanSafety.askFirstQuestion)
            } footer: {
                FooterText("Your answer isn't kept.")
            }
            .lookRows()

            if goal == .lose { losing }
            if goal == .bulk {
                Section {
                    GainRateRows(rate: gainRate, weight: model.weightForGain) { gainRate = $0 }
                } header: {
                    SectionHeader("How fast to gain")
                } footer: {
                    FooterText(GainRateRows.footer(weightOn: model.weightOn))
                }
                .lookRows()
            }

            Section {
                if let refusal { NoticeRow(refusal, kind: .warning) }
                Button(model.vault.healthPlan.isOn ? "Save this goal" : "Start my plan") {
                    Task {
                        refusal = await model.startHealthPlan(request)
                        if refusal == nil { dismiss() }
                    }
                }
                .accessibilityIdentifier("health-plan-start")
            }
            .lookRows()
        }
        .pushedTitle(model.vault.healthPlan.isOn ? "Change the goal" : "Start a plan")
        .scrollDismissesKeyboard(.immediately)
        .lookPage()
        // What was wrong before may not be now.
        .onChange(of: request) { refusal = nil }
        .sheet(item: $supporting) { _ in DistressCardView(carryOn: nil, about: .eating) }
    }

    private var losing: some View {
        Section {
            field("Height in cm", text: $height)
            field("Weight now in kg", text: $weight)
            field("Weight to stop at in kg, if you like", text: $goalWeight)
            if Self.number(goalWeight) != nil {
                Toggle("By a day", isOn: $hasDay)
                if hasDay { DatePicker("Day", selection: $day, in: Date()..., displayedComponents: .date) }
            }
        } header: {
            SectionHeader("Is losing weight safe for you?")
        } footer: {
            FooterText("Your height and your weight now are used once, to check, and aren't kept. The NHS advises a steady 0.5 to 1 kg a week.")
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

    private static func number(_ text: String) -> Double? {
        let typed = text.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        guard !typed.isEmpty else { return nil }
        // Something that isn't a number is no height or weight, and `HealthPlanSafety` says so.
        return Double(typed).flatMap { $0.isFinite ? $0 : nil } ?? -1
    }
}

/// Settings, Connections, Apple Health: activity or weight. Who it is for, what went wrong, and the plan.
struct HealthPlanSourceSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            if let person = model.planPerson {
                Text("For \(person.name), on this device")
            } else {
                NoticeRow(HealthPlanSafety.Refusal.notAnAdult.message, kind: .warning)
                WhoYouAreRows(adultsOnly: true)
            }
            if let note = model.movement.note { NoticeRow(note, kind: .warning) }
            NavigationLink("Health plan") { HealthPlanView() }
        } footer: {
            FooterText("Read only for a health plan, while you have one. Only Apple's on-device brain can be shown it, when you ask. No other brain ever sees it.")
        }
        .lookRows()
    }
}

/// What Inglenook knows: the goal, the targets and whether numbers are hidden, to change or delete (rule 6).
struct HealthPlanKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = model.vault.healthPlan
        if kept != .off {
            Section {
                ForEach(kept.listings + kept.adultListings(people: model.mealPeople), id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                if kept.listings.isEmpty { Text("Choices for a plan that has ended") }
                if kept.isOn {
                    NavigationLink("Change") { HealthPlanView() }
                    Button("Delete", role: .destructive) { Task { await model.setHealthPlan { $0.end() } } }
                        .accessibilityHint("Deletes the goal and the targets, and ends the plan")
                } else {
                    Button(kept.numbersHidden ? "Show my numbers" : "Delete") { Task { await model.setHealthPlan { $0 = .off } } }
                }
            } header: {
                SectionHeader("Health plan")
            } footer: {
                FooterText("What you chose, on this device only. Your workouts, exercise minutes and weight are read from Apple Health when you look, and never kept.")
            }
            .lookRows()
        }
    }
}
