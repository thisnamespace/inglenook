import InglenookCore
import SwiftUI

/// Sit with me: one task, a length, and Inglenook counting down beside you. Part of Extra support.
/// Plain code, no brain. It doesn't praise or scold, and a session always ends.
struct SitWithMeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var task = ""
    @State private var minutes = 20
    @State private var speaks = true
    @State private var halfway = true
    @State private var fiveLeft = true
    @State private var stillOn = false
    @State private var note = ""
    @State private var now = Date()

    private var session: SitWithMeSession { .shared }

    var body: some View {
        NavigationStack {
            List {
                switch session.phase {
                case .idle: setUp
                case .running: running
                case .asking: asking
                }
                if session.phase == .idle, !model.vault.sitSessions.isEmpty { past }
            }
            .navigationTitle("Sit with me")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
            // Moves the countdown along, and notices the end if Inglenook was away when it came.
            .task {
                while !Task.isCancelled {
                    now = Date()
                    session.tick(now: now)
                    try? await Task.sleep(for: .seconds(15))
                }
            }
            .onChange(of: scenePhase) { _, phase in
                if phase == .active {
                    now = Date()
                    session.tick(now: now)
                }
            }
        }
    }

    // MARK: Before

    @ViewBuilder private var setUp: some View {
        Section {
            // A short placeholder: a long one is cut off at large text sizes, since it can't wrap.
            TextField("Task", text: $task)
                .accessibilityLabel("What are you doing?")
            Stepper("For \(SitWithMe.minutes(minutes))", value: $minutes, in: SitWithMe.shortest...SitWithMe.longest, step: 5)
        } header: {
            SectionHeader("What are you doing?")
        } footer: {
            FooterText("Inglenook counts down while you do one task, and asks whether it is done at the end. The screen stays on until then.")
        }

        // Learning what works: what this task has taken before, from five sessions up.
        if model.extraSupport.has(.learning), let fact = SitPatterns.fact(for: task, in: model.vault.sitSessions) {
            Section {
                // One row, so the offer never scrolls apart from what it is based on. Borderless,
                // so only the button takes the tap and VoiceOver still reads the sentence alone.
                VStack(alignment: .leading, spacing: 8) {
                    Text(fact.sentence)
                    if fact.suggestedMinutes != minutes {
                        Button("Use \(SitWithMe.minutes(fact.suggestedMinutes))") { minutes = fact.suggestedMinutes }
                            .buttonStyle(.borderless)
                    }
                }
            } header: {
                SectionHeader("Noticed")
            } footer: {
                FooterText("Counted on this device from your past sessions.")
            }
        }

        Section {
            Toggle("Speak during the session", isOn: $speaks)
            if speaks {
                Toggle("Halfway", isOn: $halfway)
                Toggle("5 minutes left", isOn: $fiveLeft)
                Toggle("Ask if I'm still on it every 10 minutes", isOn: $stillOn)
            }
        } footer: {
            FooterText(speaks
                ? "It says the task and the time at the start, then only at the points you choose, in the voice chosen in Settings."
                : "Nothing is said. The countdown shows on this screen.")
        }

        Section {
            Button("Start") {
                let plan = SitPlan(task: task, minutes: minutes, level: speaks ? .prompts : .quiet,
                                   halfway: halfway, fiveLeft: fiveLeft, stillOn: stillOn)
                note = ""
                Task { await model.startSitting(plan) }
            }
            .disabled(task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
    }

    // MARK: During

    @ViewBuilder private var running: some View {
        if let plan = session.plan, let started = session.started, let ends = session.ends {
            Section {
                // The screen's clock ticks every 15 seconds, so it can be a little behind a session
                // just started: never show more time than was asked for.
                VStack(alignment: .leading, spacing: 6) {
                    Text(plan.task).font(.headline)
                    Text(SitWithMe.leftLabel(started: started, minutes: plan.minutes, at: max(now, started)))
                        .font(.title2.weight(.semibold))
                        .contentTransition(.numericText())
                    ProgressView(value: min(max(now.timeIntervalSince(started), 0), ends.timeIntervalSince(started)),
                                 total: max(ends.timeIntervalSince(started), 1))
                        .accessibilityHidden(true)
                }
                .accessibilityElement(children: .combine)
            }
            Section {
                Button("I've finished") { session.finishEarly() }
                Button("Stop without keeping this", role: .destructive) { session.cancel() }
            }
        }
    }

    // MARK: After

    @ViewBuilder private var asking: some View {
        Section {
            Text("\(session.plan?.task ?? "Your task"). Done?").font(.headline)
            TextField("Anything to note? Optional", text: $note, axis: .vertical)
        } footer: {
            FooterText("Inglenook keeps the task, the time it took and your note, in the vault on this device. Nothing else from the session is kept.")
        }
        Section {
            Button("Yes, done") { Task { await model.concludeSitting(done: true, note: note) } }
            Button("Not finished") { Task { await model.concludeSitting(done: false, note: note) } }
            Button("Don't keep this", role: .destructive) { session.cancel() }
        }
    }

    // MARK: Kept

    @ViewBuilder private var past: some View {
        Section {
            ForEach(model.vault.sitSessions.prefix(20)) { session in
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.task)
                    Text(session.summary).font(.footnote).foregroundStyle(Color.primary)
                    if let note = session.note {
                        Text(note).font(.footnote).foregroundStyle(Color.primary)
                    }
                }
                .accessibilityElement(children: .combine)
            }
            .onDelete { offsets in
                let gone = offsets.map { model.vault.sitSessions[$0].id }
                model.deleteSittings(gone)
            }
        } header: {
            SectionHeader("Past sessions")
        } footer: {
            FooterText("Swipe to delete one.")
        }
    }
}
