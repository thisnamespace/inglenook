import InglenookCore
import SwiftUI

/// A workout as it is done: one exercise at a time, each set kept as it is tapped, with a rest between.
struct WorkoutSessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var amount = 0
    @State private var resting: ClosedRange<Date>?
    @State private var isHurting = false
    @State private var problem: String?
    @State private var isFinished = false
    @State private var isKeeping = false

    static let rest: TimeInterval = 90

    private var underWay: WorkoutUnderWay? { model.vault.workouts.underWay }

    var body: some View {
        NavigationStack {
            Form {
                if isFinished {
                    finished
                } else if let underWay {
                    if underWay.workout.exercises.indices.contains(underWay.place) {
                        doing(underWay, underWay.workout.exercises[underWay.place])
                    } else {
                        ending(underWay)
                    }
                } else {
                    Section { Text("There's no workout under way.") }.lookRows()
                }
            }
            .lookPage()
            .navigationTitle(underWay?.workout.name ?? "Workout")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Each set is kept already, so closing loses nothing.
            .wayOut(.close)
        }
        .onAppear {
            reset()
            #if os(iOS)
            ScreenAwake.hold(.workout)
            #endif
        }
        .onDisappear {
            #if os(iOS)
            ScreenAwake.release(.workout)
            #endif
        }
        .confirmationDialog("Take it out of your plan?", isPresented: $isHurting, titleVisibility: .visible) {
            Button("It hurts, take it out", role: .destructive) { change { $0.lifts[$0.place].cameOut = true; $0.place += 1 } }
        } message: {
            Text("Stop this one now. It won't come back unless you put it back. If it keeps hurting, see your GP or a physiotherapist.")
        }
        #if os(macOS)
        .frame(minWidth: 460, minHeight: 560)
        #endif
    }

    /// Every change is kept as it is made.
    private func change(_ edit: (inout WorkoutUnderWay) -> Void) {
        let place = underWay?.place
        model.setWorkouts { book in
            guard var now = book.underWay else { return }
            edit(&now)
            now.touched = Date()
            book.underWay = now
        }
        if underWay?.place != place {
            resting = nil
            reset()
        }
    }

    /// Starts from what was done in the set before, or last time, or what is asked for.
    private func reset() {
        guard let underWay, underWay.workout.exercises.indices.contains(underWay.place) else { return }
        let asked = underWay.workout.exercises[underWay.place]
        amount = underWay.lifts[underWay.place].sets.last ?? asked.low
    }

    // MARK: One exercise

    @ViewBuilder private func doing(_ underWay: WorkoutUnderWay, _ asked: PlannedExercise) -> some View {
        let book = model.vault.workouts, lift = underWay.lifts[underWay.place], known = asked.known
        let unit = known?.unit ?? "repetitions"
        Section {
            Text(known?.name ?? asked.exercise).font(.title2.bold()).accessibilityAddTraits(.isHeader)
            if let known { Text(known.how).fixedSize(horizontal: false, vertical: true) }
            ValueRow("Today", value: asked.words)
            if let last = book.last(asked.exercise) { ValueRow("Last time", value: WorkoutWords.sets(last)) }
        } header: {
            SectionHeader("\(underWay.place + 1) of \(underWay.workout.exercises.count)")
        } footer: {
            if underWay.isEasier, underWay.place == 0 { FooterText("It's been a little while, so today has a set less of each.") }
        }
        .lookRows()
        Section {
            if let load = known?.load { weight(load, lift: lift) }
            Stepper(value: $amount, in: 0...600, step: known?.measure == .seconds ? 5 : 1) {
                ValueRow(unit.capitalized, value: "\(amount)")
            }
            .accessibilityIdentifier("workout-amount")
            Button("Done set \(lift.sets.count + 1)", systemImage: "checkmark") {
                change { $0.lifts[$0.place].sets.append(amount) }
                resting = Date()...Date().addingTimeInterval(Self.rest)
            }
            .disabled(amount == 0 || lift.sets.count >= 10)
            .accessibilityIdentifier("workout-set")
            if !lift.sets.isEmpty {
                ValueRow("Done", value: lift.sets.map(String.init).joined(separator: ", "))
                Button("Take the last set back") { change { _ = $0.lifts[$0.place].sets.popLast() } }
            }
            if let resting, lift.sets.count < asked.sets {
                HStack {
                    Text("Rest")
                    Spacer()
                    Text(timerInterval: resting, countsDown: true).monospacedDigit()
                }
                .accessibilityElement(children: .combine)
            }
        } header: {
            SectionHeader("Your sets")
        }
        .lookRows()
        Section {
            Button(underWay.place + 1 < underWay.workout.exercises.count ? (lift.sets.isEmpty ? "Skip to the next one" : "Next exercise") : "Finish", systemImage: "arrow.right") {
                change { $0.place += 1 }
            }
            .accessibilityIdentifier("workout-next")
            if underWay.place > 0 { Button("Back to the one before") { change { $0.place -= 1 } } }
            DangerButton("It hurts") { isHurting = true }
        } footer: {
            FooterText("Each set is kept as you tap it, so you can close this and carry on later.")
        }
        .lookRows()
    }

    @ViewBuilder private func weight(_ load: WorkoutKit, lift: WorkoutDone.Lift) -> some View {
        let weights = model.vault.workouts.weights[load] ?? []
        if weights.isEmpty {
            Text("Add your weights in Change my kit, and Inglenook can say when you're ready for the next one.").fixedSize(horizontal: false, vertical: true)
        } else {
            Picker("Weight", selection: Binding(get: { lift.weight }, set: { new in change { $0.lifts[$0.place].weight = new } })) {
                Text("Choose").tag(Double?.none)
                ForEach(weights, id: \.self) { Text(WorkoutBook.kilograms($0)).tag(Double?.some($0)) }
                // One that isn't on the list any more.
                if let weight = lift.weight, !weights.contains(weight) { Text(WorkoutBook.kilograms(weight)).tag(Double?.some(weight)) }
            }
            .tint(Brand.inkMuted)
        }
    }

    // MARK: At the end

    @ViewBuilder private func ending(_ underWay: WorkoutUnderWay) -> some View {
        Section {
            ForEach(underWay.lifts.filter { !$0.sets.isEmpty || $0.cameOut }) { lift in
                ValueRow(WorkoutExercise.named(lift.exercise)?.name ?? lift.exercise, value: lift.cameOut ? "Taken out" : WorkoutWords.sets(lift))
            }
            if !underWay.hasSomething { Text("Nothing was recorded this time.") }
            Button("Back to the last exercise") { change { $0.place = max(0, $0.workout.exercises.count - 1) } }
        } header: {
            SectionHeader("What you did")
        }
        .lookRows()
        Section {
            if underWay.hasSomething {
                ForEach(WorkoutFeeling.allCases) { one in
                    Button(one.label) { finish(one) }
                        .disabled(isKeeping)
                        .accessibilityIdentifier("workout-felt-\(one.rawValue)")
                }
            }
            if let problem { NoticeRow(problem, kind: .problem) }
            DangerButton("Throw this one away") {
                model.setWorkouts { $0.underWay = nil }
                dismiss()
            }
        } header: {
            SectionHeader("How did it feel?")
        }
        .lookRows()
    }

    private func finish(_ felt: WorkoutFeeling) {
        isKeeping = true
        Task {
            problem = await model.finishWorkout(felt)
            isKeeping = false
            isFinished = problem == nil
        }
    }

    private var finished: some View {
        Section {
            NoticeRow("That's recorded. Well done.", kind: .done)
            ForEach(model.workoutDesk.said, id: \.self) { Text($0).fixedSize(horizontal: false, vertical: true) }
            if model.workoutDesk.said.isEmpty { Text("Next time asks for the same again.") }
            if let note = model.workoutDesk.note { NoticeRow(note, kind: .warning) }
            Button("Close") { dismiss() }
                .accessibilityIdentifier("workout-close")
        }
        .lookRows()
    }
}
