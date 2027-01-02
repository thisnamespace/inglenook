import Charts
import InglenookCore
import SwiftUI

// Home workouts (agreed 1 Jan 2027), in Everyday: what comes next, the plan, how each exercise is going, the
// reminders, and what it is made from. Setting one up is in `WorkoutSetUpViews.swift`, and doing one in
// `WorkoutSessionView.swift`. For one adult, on this device only.

struct WorkoutsView: View {
    @Environment(AppModel.self) private var model
    @State private var doing = false
    @State private var ending = false
    @State private var guide: SetupGuide?

    private var book: WorkoutBook { model.vault.workouts }

    var body: some View {
        Form {
            if model.planPerson == nil {
                Section {
                    NoticeRow(WorkoutProblem.notAnAdult.localizedDescription)
                    WhoYouAreRows(adultsOnly: true)
                }
                .lookRows()
            } else if let next = book.next {
                if book.reminders.asksToChange { changeReminders }
                coming(next)
                if !book.exercisesDone.isEmpty { progress }
                plan
                WorkoutReminderSection()
                keeping
            } else {
                Section {
                    Text("Strength workouts at home, with the kit you have. Answer a few questions and Inglenook makes a plan, then asks for a little more as you get stronger.")
                        .fixedSize(horizontal: false, vertical: true)
                    HelpMeChooseButton(.workouts, opens: $guide)
                    NavigationLink("Fill it in myself, or plan it with AI") { WorkoutSetUpView() }
                        .accessibilityIdentifier("workouts-set-up")
                } footer: {
                    FooterText("For you, on this device only. \(HealthPlanSafety.notAdvice)")
                }
                .lookRows()
                if !book.exercisesDone.isEmpty { progress }
            }
            Section { HowThisWorksLink(paragraphs: Self.how) }.lookRows()
        }
        .pushedTitle("Home workouts")
        .lookPage()
        .background { Color.clear.sheet(isPresented: $doing) { WorkoutSessionView().talksInFront() } }
        .setupGuide($guide)
        .confirmationDialog("End your plan?", isPresented: $ending, titleVisibility: .visible) {
            Button("End it", role: .destructive) {
                model.setWorkouts { $0.end() }
                Task { await model.syncCheckIns() }
            }
        } message: {
            Text("What you've recorded stays until you delete it. Reminders stop.")
        }
    }

    static let how = [
        "Every workout is made from Inglenook's own list of exercises and the kit you ticked. You can swap any of them.",
        "When every set reaches the top of its range twice running, the next one asks for a little more. If sets fall short or feel hard twice, it asks for a little less. That is worked out on this device.",
        "If something hurts, tap It hurts. That exercise comes out of your plan and stays out unless you put it back.",
        "What you record is kept on this device only, and is listed in Settings, Privacy, What Inglenook knows. Nobody else in the family sees it.",
        "Plan it with AI is your choice. It shows you the exact words each time before they go, and never sends your weight, height, age, health or anything from Apple Health.",
        HealthPlanSafety.notAdvice
    ]

    private func coming(_ next: PlannedWorkout) -> some View {
        let workout = book.underWay?.workout ?? WorkoutProgress.today(next, after: book.done.map(\.start), now: Date()).workout
        return Section {
            ForEach(workout.exercises) { one in
                VStack(alignment: .leading, spacing: 2) {
                    Text(one.known?.name ?? one.exercise)
                    Text(one.words).font(.subheadline).foregroundStyle(Brand.inkMuted)
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            Button(book.underWay == nil ? "Start \(workout.name)" : "Carry on with \(workout.name)", systemImage: "play.fill") {
                model.setWorkouts { $0.begin(now: Date()) }
                doing = true
            }
            .accessibilityIdentifier("workout-start")
        } header: {
            SectionHeader(book.underWay == nil ? "Next: \(workout.name)" : "Part-way through")
        } footer: {
            FooterText("Warm up first with a few easy minutes of moving about.")
        }
        .lookRows()
    }

    private var changeReminders: some View {
        Section {
            Text("Your reminders have gone quiet. Would different days suit you better, or none?").fixedSize(horizontal: false, vertical: true)
            Button("Keep them as they are") { Task { await model.setWorkoutReminders { $0.answered() } } }
            Button("No reminders") { Task { await model.setWorkoutReminders { $0.isOn = false; $0.answered() } } }
        } footer: {
            FooterText("Or change the days below.")
        }
        .lookRows()
    }

    private var progress: some View {
        Section {
            ForEach(book.exercisesDone) { one in
                NavigationLink(one.name) { WorkoutProgressView(exercise: one) }
            }
            NavigationLink { WorkoutsDoneView() } label: { ValueRow("Recorded", value: PlanWords.count(book.done.count, "workout")) }
                .accessibilityIdentifier("workouts-done")
        } header: {
            SectionHeader("How it's going")
        }
        .lookRows()
    }

    private var plan: some View {
        Section {
            ForEach(book.plan?.workouts ?? []) { workout in
                NavigationLink { WorkoutChangeView(workout: workout.id) } label: { ValueRow(workout.name, value: PlanWords.count(workout.exercises.count, "exercise")) }
            }
            HelpMeChooseButton(.workouts, opens: $guide)
            NavigationLink("Change my kit, or make a new plan") { WorkoutSetUpView() }
                .accessibilityIdentifier("workouts-change")
            ForEach(WorkoutExercise.all.filter { book.out.contains($0.id) }) { one in
                Button("Put \(one.name.lowercased()) back on the list") { model.setWorkouts { $0.putBack(one.id) } }
            }
        } header: {
            SectionHeader("Your plan")
        } footer: {
            FooterText("Made by \(book.plan?.draftedBy ?? "Inglenook"). They take turns, whichever days you do them.")
        }
        .lookRows()
    }

    private var keeping: some View {
        Section {
            #if os(iOS)
            Toggle("Save workouts to Apple Health", isOn: Binding(get: { book.savesToHealth }, set: { on in Task { await model.setSavesWorkouts(on) } }))
            if let note = model.workoutDesk.note { NoticeRow(note, kind: .warning) }
            #endif
            DangerButton("End my plan") { ending = true }
        } footer: {
            FooterText("With it on, a finished workout's kind, start and end go to Apple Health, and nothing else. To take one out again, delete it in Health.")
        }
        .lookRows()
    }
}

/// The days, the time, and whether they may be firmer.
private struct WorkoutReminderSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let reminders = model.vault.workouts.reminders
        Section {
            Toggle("Remind me", isOn: Binding(get: { reminders.isOn }, set: { on in
                Task {
                    await model.setWorkoutReminders {
                        $0.isOn = on
                        $0.answered()
                        // Somewhere to start from: as many days as they said, spread out.
                        if on, $0.days.isEmpty { for day in [2, 4, 6, 7, 3, 5].prefix(model.vault.workouts.days) { $0.setDay(day, true) } }
                    }
                }
            }))
            .accessibilityIdentifier("workout-reminders")
            if reminders.isOn {
                ForEach([2, 3, 4, 5, 6, 7, 1], id: \.self) { day in
                    Toggle(Calendar.current.standaloneWeekdaySymbols[day - 1], isOn: Binding(
                        get: { reminders.days.contains(day) }, set: { on in Task { await model.setWorkoutReminders { $0.setDay(day, on) } } }))
                }
                DatePicker("Time", selection: Binding(
                    get: { Calendar.current.date(bySettingHour: reminders.at / 60, minute: reminders.at % 60, second: 0, of: Date()) ?? Date() },
                    set: { new in
                        let parts = Calendar.current.dateComponents([.hour, .minute], from: new)
                        Task { await model.setWorkoutReminders { $0.setAt((parts.hour ?? 18) * 60 + (parts.minute ?? 0)) } }
                    }), displayedComponents: .hourAndMinute)
                if model.extraSupport.has(.keepAsking) {
                    Toggle("Firmer reminders", isOn: Binding(get: { reminders.mayBeFirmer }, set: { on in Task { await model.setWorkoutReminders { $0.mayBeFirmer = on } } }))
                }
                if model.movement.notificationsRefused { NoticeRow("Notifications are off for Inglenook in iOS Settings, so none will come.", kind: .warning) }
                if model.vault.briefing.level == .off { NoticeRow("Nothing shows outside Inglenook while Notifications is Off in Settings.", kind: .warning) }
                if model.vault.healthPlan.isOn, model.vault.healthPlan.paused { NoticeRow("Your health plan is paused, so these are too.") }
            }
        } header: {
            SectionHeader("Reminders")
        } footer: {
            FooterText(model.extraSupport.has(.keepAsking) && reminders.mayBeFirmer
                ? "If you don't answer, it asks again after 15 minutes and once more after 30, then stops for the day. It never mentions one you missed."
                : "One a day at most, on the days you choose. It never mentions one you missed.")
        }
        .lookRows()
    }
}

/// One exercise over time: its best set each time, as a line and in words.
struct WorkoutProgressView: View {
    @Environment(AppModel.self) private var model
    let exercise: WorkoutExercise

    var body: some View {
        let book = model.vault.workouts, points = book.line(exercise.id)
        let isWeighed = book.last(exercise.id)?.weight != nil
        let sessions = book.done.reversed().filter { $0.lifts.contains { $0.exercise == exercise.id && !$0.sets.isEmpty } }
        Form {
            if points.count > 1 {
                Section {
                    Chart(points) { point in
                        LineMark(x: .value("Day", point.day), y: .value(isWeighed ? "Kilograms" : exercise.unit.capitalized, point.best))
                        PointMark(x: .value("Day", point.day), y: .value(isWeighed ? "Kilograms" : exercise.unit.capitalized, point.best))
                    }
                    .foregroundStyle(Brand.ember)
                    .frame(height: 180)
                    .accessibilityHidden(true)
                } header: {
                    SectionHeader(isWeighed ? "Weight, in kilograms" : "Best set, in \(exercise.unit)")
                }
                .lookRows()
            }
            Section {
                ForEach(sessions.prefix(30)) { session in
                    if let lift = session.lifts.first(where: { $0.exercise == exercise.id }) {
                        ValueRow(session.start.formatted(.dateTime.weekday(.abbreviated).day().month(.abbreviated)), value: WorkoutWords.sets(lift))
                    }
                }
            } header: {
                SectionHeader("Each time")
            }
            .lookRows()
        }
        .pushedTitle(exercise.name)
        .lookPage()
    }
}

enum WorkoutWords {
    /// "10, 10, 8 at 7.5 kg".
    static func sets(_ lift: WorkoutDone.Lift) -> String {
        lift.sets.map(String.init).joined(separator: ", ") + (lift.weight.map { " at \(WorkoutBook.kilograms($0))" } ?? "")
    }
}

/// Everything recorded, to look at or delete.
struct WorkoutsDoneView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            ForEach(model.vault.workouts.done.reversed().prefix(100)) { session in
                Section {
                    ForEach(session.lifts) { lift in
                        ValueRow(WorkoutExercise.named(lift.exercise)?.name ?? lift.exercise, value: lift.cameOut ? "Came out of the plan" : WorkoutWords.sets(lift))
                    }
                    ValueRow("It felt", value: session.feeling.label.lowercased())
                    DangerButton("Delete this workout") {
                        model.deleteWithUndo("the workout", from: \.workouts) { model.setWorkouts { $0.deleteDone(session.id) } }
                    }
                } header: {
                    SectionHeader("\(session.name), \(session.start.formatted(.dateTime.weekday(.wide).day().month(.wide)))")
                }
                .lookRows()
            }
            if model.vault.workouts.done.isEmpty { Section { Text("Nothing recorded yet.") }.lookRows() }
        }
        .pushedTitle("Recorded")
        .saysWhatHappened()
        .lookPage()
    }
}

/// One workout of the plan, with each exercise to read about or swap.
struct WorkoutChangeView: View {
    @Environment(AppModel.self) private var model
    let workout: PlannedWorkout.ID
    @State private var problem: String?

    var body: some View {
        let book = model.vault.workouts, planned = book.plan?.workouts.first { $0.id == workout }
        Form {
            ForEach(planned?.exercises ?? []) { one in
                Section {
                    Text(one.words).fixedSize(horizontal: false, vertical: true)
                    if let known = one.known { Text(known.how).fixedSize(horizontal: false, vertical: true) }
                    let others = planned.map { book.others(for: one.exercise, in: $0) } ?? []
                    if !others.isEmpty {
                        Menu("Swap it") {
                            ForEach(others) { other in
                                Button(other.name) {
                                    var changed = book
                                    do {
                                        try changed.swap(one.exercise, for: other.id, in: workout)
                                        model.setWorkouts { $0 = changed }
                                        problem = nil
                                    } catch { problem = error.localizedDescription }
                                }
                            }
                        }
                        .accessibilityLabel("Swap \(one.known?.name ?? "it")")
                    }
                } header: {
                    SectionHeader(one.known?.name ?? one.exercise)
                }
                .lookRows()
            }
            if let problem { Section { NoticeRow(problem, kind: .warning) }.lookRows() }
        }
        .pushedTitle(planned?.name ?? "Workout")
        .lookPage()
    }
}

/// What Inglenook knows: the kit, the plan and what was recorded, to change or delete (rule 6).
struct WorkoutsKnownSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let kept = model.vault.workouts
        if kept != .empty {
            Section {
                ForEach(kept.listings, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
                if kept.listings.isEmpty { Text("Choices for a plan that hasn't started") }
                NavigationLink("Change") { WorkoutsView() }
                DangerButton("Delete") {
                    model.setWorkouts { $0.deleteEverything() }
                    Task { await model.syncCheckIns() }
                }
                .accessibilityHint("Deletes the plan and everything recorded")
            } header: {
                SectionHeader("Home workouts")
            } footer: {
                FooterText("What you chose and what you did, on this device only.")
            }
            .lookRows()
        }
    }
}

// MARK: Over whatever is in front

extension View {
    /// Opens the workout for Start on a reminder, or one that was under way when the phone slept. Every layer has this,
    /// and the one in front takes it (`HomeTalkSheets`).
    func workoutSheet(when isInFront: Bool) -> some View { modifier(WorkoutSheet(isInFront: isInFront)) }
}

private struct WorkoutSheet: ViewModifier {
    @Environment(AppModel.self) private var model
    let isInFront: Bool
    @State private var opened = false

    func body(content: Content) -> some View {
        content
            .background { Color.clear.sheet(isPresented: $opened) { WorkoutSessionView().talksInFront() } }
            .onChange(of: isInFront && model.state == .unlocked && model.workoutDesk.opens, initial: true) { _, isAsked in
                guard isAsked else { return }
                model.workoutDesk.opens = false
                guard model.workoutsOn else { return }
                model.setWorkouts { $0.begin(now: Date()) }
                opened = true
            }
    }
}

/// Home workouts for a launch argument, with "-InglenookSeedWorkouts". "-InglenookWorkoutsPart" asks for the set-up, a
/// workout being done, the words that go, or the source.
struct WorkoutsShot: View {
    @Environment(AppModel.self) private var model
    @State private var showing = true

    private var part: String? {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        guard let flag = arguments.firstIndex(of: "-InglenookWorkoutsPart"), flag + 1 < arguments.count else { return nil }
        return arguments[flag + 1]
        #else
        return nil
        #endif
    }

    var body: some View {
        switch part {
        case "setup": WorkoutSetUpView()
        case "source": WorkoutPlansSourceView()
        case "doing":
            WorkoutsView().sheet(isPresented: $showing) { WorkoutSessionView().talksInFront() }
                .onAppear { model.setWorkouts { $0.begin(now: Date()) } }
        #if DEBUG
        case "going": WorkoutsView().sheet(isPresented: $showing) { WorkoutGoingSheet(going: .shot).talksInFront() }
        #endif
        default: WorkoutsView()
        }
    }
}
