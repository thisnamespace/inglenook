import InglenookCore
import SwiftUI

/// Sit with me: one task, a length, and Inglenook counting down beside you. Part of Extra support.
/// Plain code, except the third level, which talks to the brain the way Ask does. It doesn't praise
/// or scold, and a session always ends.
struct SitWithMeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var task = ""
    @State private var minutes = 20
    @State private var level = SitLevel.prompts
    @State private var said = ""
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
            .cloudConsentSheet(for: .sitWithMe, model: model)
        }
        #if os(iOS)
        // While the countdown shows, the screen dims after a short time without a touch, as in a
        // hands-free conversation, and a dark cover keeps only the task and the time.
        .overlay {
            if ScreenDimmer.shared.dimmed, session.phase == .running {
                SitWithMeCover(now: now, ask: { Task { await model.talkWhileSitting() } })
            }
        }
        .onChange(of: session.phase, initial: true) { _, _ in dimWhileRunning() }
        .onChange(of: scenePhase) { _, _ in dimWhileRunning() }
        .onDisappear { ScreenDimmer.shared.release(.sitting) }
        #endif
    }

    #if os(iOS)
    private func dimWhileRunning() {
        if session.phase == .running, scenePhase == .active {
            ScreenDimmer.shared.hold(.sitting)
        } else {
            ScreenDimmer.shared.release(.sitting)
        }
    }
    #endif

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
            Picker("During the session", selection: $level) {
                ForEach(SitLevel.allCases) { Text(Self.name(of: $0)).tag($0) }
            }
            if level.speaks {
                Toggle("Halfway", isOn: $halfway)
                Toggle("5 minutes left", isOn: $fiveLeft)
                Toggle("Ask if I'm still on it every 10 minutes", isOn: $stillOn)
            }
        } footer: {
            FooterText(levelFooter)
        }

        Section {
            Button("Start") {
                let plan = SitPlan(task: task, minutes: minutes, level: level,
                                   halfway: halfway, fiveLeft: fiveLeft, stillOn: stillOn)
                note = ""
                said = ""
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
            if plan.level.talksToBrain { talk }
            Section {
                Button("I've finished") { session.finishEarly() }
                Button("Stop without keeping this", role: .destructive) { session.cancel() }
            }
        }
    }

    /// The third level: "I'm stuck", and a box to say something. With no brain the button stays
    /// and says plainly what it needs, and the countdown carries on (rule 12).
    @ViewBuilder private var talk: some View {
        Section {
            // One row each, as in Ask: a row holding several lines is cut short at large text sizes.
            ForEach(session.exchanges) { exchange in
                Text(exchange.said)
                    .font(.body.weight(.semibold))
                if let result = exchange.result {
                    answer(result, from: exchange.brain)
                } else if let error = exchange.error {
                    // One text with the symbol inline, so a reason of two lines or more wraps as a whole.
                    Text("\(Image(systemName: "exclamationmark.octagon")) \(error)")
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // Never switched without asking: each other brain set up, one tap each.
                    ForEach(exchange.alternatives, id: \.self) { brain in
                        Button("Ask \(brain.kind.name) instead") {
                            session.clearAlternatives(exchange.id)
                            Task { await model.talkWhileSitting(exchange.typed, using: brain) }
                        }
                        .disabled(session.waitingForBrain)
                    }
                } else {
                    ProgressView("Thinking…")
                }
            }
            Button("I'm stuck") { Task { await model.talkWhileSitting() } }
                .disabled(!model.brainAvailable(for: .sitWithMe) || session.waitingForBrain)
            if model.brainAvailable(for: .sitWithMe) {
                HStack(alignment: .bottom) {
                    TextField("Say something", text: $said, axis: .vertical)
                        .lineLimit(1...4)
                        .accessibilityLabel("Say something to Inglenook")
                    Button {
                        let words = said
                        said = ""
                        Task { await model.talkWhileSitting(words) }
                    } label: {
                        Image(systemName: "arrow.up.circle.fill").imageScale(.large)
                    }
                    .accessibilityLabel("Send")
                    .disabled(session.waitingForBrain || SitWithMe.question(said, task: "", minutesLeft: 0) == nil)
                }
            }
        } header: {
            SectionHeader("Talk it through")
        } footer: {
            FooterText(model.brainAvailable(for: .sitWithMe)
                ? whereItGoes + " Nothing said here is kept."
                : "\u{201C}I'm stuck\u{201D} needs an AI model, chosen in Settings. The countdown and the spoken lines carry on without one.")
        }
    }

    /// The brain's answer, which brain gave it and where it went, and what it did or proposed.
    /// Every change went through `ActionValidator` in `AppModel.ask`, as in Ask.
    @ViewBuilder private func answer(_ result: AppModel.AskResult, from brain: String) -> some View {
        let reply = result.reply.isEmpty ? "No answer." : result.reply
        Text(reply)
            .textSelection(.enabled)
            .accessibilityLabel("Inglenook: \(reply)")
        Text("Answered by: \(brain)").font(.footnote).foregroundStyle(Brand.inkMuted)
        BoundaryBadge(leavesTo: result.sentTo)
        ForEach(Array(result.done.enumerated()), id: \.offset) { Label($0.element, systemImage: "checkmark.circle") }
        ForEach(result.doneForYou) { DoneForYouRow(item: $0) }
        ForEach(Array(result.refused.enumerated()), id: \.offset) { Label("Not allowed: \($0.element)", systemImage: "nosign") }
        ForEach(result.proposed, id: \.self) { id in
            if let item = model.pending.first(where: { $0.id == id }) {
                PendingRow(item: item) { _, _ in }
            }
        }
    }

    private var whereItGoes: String {
        let brain = model.brain(for: .sitWithMe)
        switch brain.kind {
        case .onDevice:
            return "\u{201C}I'm stuck\u{201D} asks Apple's model on this device for the next small step. Nothing is sent anywhere."
        case .privateCloud:
            return "\u{201C}I'm stuck\u{201D} sends the task, and only the sources you've shared with cloud brains, to Apple's Private Cloud Compute. Every send is listed in Settings, Sent log."
        default:
            return "\u{201C}I'm stuck\u{201D} sends the task, and only the sources you've shared with it, to \(brain.kind.name) at \(brain.hosts.joined(separator: ", ")). Every send is listed in Settings, Sent log."
        }
    }

    private static func name(of level: SitLevel) -> String {
        switch level {
        case .quiet: "Countdown only"
        case .prompts: "Spoken lines"
        case .conversation: "Spoken lines and the AI model"
        }
    }

    private var levelFooter: String {
        switch level {
        case .quiet:
            return "Nothing is said. The countdown shows on this screen."
        case .prompts:
            return "It says the task and the time at the start, then only at the points you choose, in the voice chosen in Settings."
        case .conversation:
            return model.brainAvailable(for: .sitWithMe)
                ? "As spoken lines, with \u{201C}I'm stuck\u{201D}, which asks \(model.brain(for: .sitWithMe).kind.name) for the next small step, and a box to say something. Answers are read aloud. Nothing said is kept."
                : "Talking to an AI model needs one, chosen in Settings. Without one the session runs with spoken lines."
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
                    Text(session.summary).font(.footnote).foregroundStyle(Brand.inkMuted)
                    if let note = session.note {
                        Text(note).font(.footnote).foregroundStyle(Brand.inkMuted)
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

#if os(iOS)
/// Covers Sit with me while the screen is dimmed: mostly black, which costs almost nothing on an
/// OLED screen. Shows only the task, the time left, "I'm stuck" at the third level with a brain,
/// and a way back. A touch anywhere brings the screen back.
struct SitWithMeCover: View {
    @Environment(AppModel.self) private var model
    let now: Date
    let ask: () -> Void
    private var session: SitWithMeSession { .shared }

    var body: some View {
        ZStack {
            Color.black
                .ignoresSafeArea()
                .onTapGesture { ScreenDimmer.shared.wake() }
                .accessibilityHidden(true)
            VStack(spacing: 24) {
                Spacer()
                if let plan = session.plan, let started = session.started {
                    VStack(spacing: 8) {
                        Text(plan.task)
                            .font(.title3)
                        Text(SitWithMe.leftLabel(started: started, minutes: plan.minutes, at: max(now, started)))
                            .font(.largeTitle.weight(.semibold))
                            .contentTransition(.numericText())
                    }
                    .foregroundStyle(.white)
                    .multilineTextAlignment(.center)
                    .accessibilityElement(children: .combine)
                    if plan.level.talksToBrain, model.brainAvailable(for: .sitWithMe) {
                        Button("I'm stuck") {
                            ScreenDimmer.shared.wake()
                            ask()
                        }
                        .font(.headline)
                        .foregroundStyle(.white)
                        .disabled(session.waitingForBrain)
                    }
                }
                Spacer()
                Button("Show Inglenook") { ScreenDimmer.shared.wake() }
                    .foregroundStyle(.white)
                    .padding(.bottom, 32)
            }
            .padding()
        }
        .statusBarHidden()
        .persistentSystemOverlays(.hidden)
    }
}
#endif
