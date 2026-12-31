import InglenookCore
import SwiftUI

/// Sit with me: one task, a length, and Inglenook counting down beside you. Part of Extra support.
/// Plain code, except the third level, which talks to the brain the way Ask does. It doesn't praise
/// or scold, and a session always ends.
struct SitWithMeView: View {
    @Environment(AppModel.self) private var model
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
    @FocusState private var taskFocused: Bool
    /// The distress card: from "Need to talk to someone?", or holding back words meant for the brain.
    @State private var distressCard: DistressCardRequest?

    private var session: SitWithMeSession { .shared }

    /// The last turn and where it stands, so VoiceOver hears it change.
    private var lastTurn: TurnAnnouncement.Mark? {
        session.exchanges.last.map { .init(id: $0.id, answered: $0.result != nil, failed: $0.error != nil) }
    }

    var body: some View {
        NavigationStack {
            List {
                switch session.phase {
                case .idle: setUp
                case .running: running
                case .asking: asking
                }
                if session.phase == .idle, !model.vault.sitSessions.isEmpty { past }
                // Quiet, at the foot, in every phase. Opens the same card Ask shows.
                Section {
                    Button(DistressCard.linkTitle) { distressCard = DistressCardRequest() }
                        .font(.footnote)
                }
                .lookRows()
            }
            .lookPage()
            .navigationTitle("Sit with me")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            // Pulling the list down to put the keyboard away doesn't close it with a task typed.
            .wayOut(.close, holdsSwipe: session.phase == .idle && !task.isEmpty)
            // Start is the one prominent button, and stays in reach under the form. A bar, so the
            // form fades out under it and a row never shows through beside the button.
            .safeAreaBar(edge: .bottom) {
                if session.phase == .idle { startButton }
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
        // Page-sized on an iPad: with the keyboard up a form sheet left Start over the last row.
        .presentationSizing(.page)
        .sheet(item: $distressCard) { card in DistressCardView(carryOn: card.carryOn) }
        // Held words stay in memory only, and not past a lock.
        .onChange(of: model.state) { _, state in
            if state != .unlocked { distressCard = nil }
        }
        // VoiceOver hears something said go, and the answer or its failure come back, as in Ask.
        .onChange(of: lastTurn) { before, after in
            if let words = TurnAnnouncement.words(from: before, to: after) {
                AccessibilityNotification.Announcement(words).post()
            }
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
                .focused($taskFocused)
                .onAppear { if task.isEmpty { taskFocused = true } }
            Stepper("For \(SitWithMe.minutes(minutes))", value: $minutes, in: SitWithMe.shortest...SitWithMe.longest, step: 5)
            HowThisWorksLink(paragraphs: [
                "Inglenook counts down while you do one task, and asks whether it is done at the end.",
                "The screen stays on until then. After a short time without a touch it dims, and shows only the task and the time left.",
                "When you answer, Inglenook keeps the task, the time it took and your note, in the vault on this device. Nothing else from the session is kept."
            ])
        } header: {
            SectionHeader("What are you doing?")
        } footer: {
            TipText("Counts down beside you, and asks whether it is done at the end.")
        }
        .lookRows()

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
            .lookRows()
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
            if level == .conversation && !model.brainAvailable(for: .sitWithMe) {
                NavigationLink("Choose an AI") { BrainSettingsView() }
            }
        } footer: {
            FooterText(levelFooter)
        }
        .lookRows()
    }

    /// Pinned under the set-up form: the system's glass, since it floats over the list.
    private var startButton: some View {
        Button {
            let plan = SitPlan(task: task, minutes: minutes, level: level,
                               halfway: halfway, fiveLeft: fiveLeft, stillOn: stillOn)
            note = ""
            said = ""
            taskFocused = false
            Task { await model.startSitting(plan) }
        } label: {
            Text("Start").frame(maxWidth: .infinity)
        }
        // Solid, not glass: a label on glass fails the contrast audit.
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
        .disabled(task.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        .padding(.horizontal, 20)
        .padding(.vertical, 8)
    }

    // MARK: During

    @ViewBuilder private var running: some View {
        if let plan = session.plan, let started = session.started, let ends = session.ends {
            Section {
                // One centred column: the task, the time left, how far through, and the two ways out.
                VStack(spacing: 20) {
                    // The screen's clock ticks every 15 seconds, so it can be a little behind a session
                    // just started: never show more time than was asked for.
                    VStack(spacing: 8) {
                        Text(plan.task).font(.headline)
                        Text(SitWithMe.leftLabel(started: started, minutes: plan.minutes, at: max(now, started)))
                            .font(BrandLook.shared.display(.largeTitle, weight: .semibold))
                            .monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)

                    SitProgress(started: started, ends: ends, now: now)

                    VStack(spacing: 12) {
                        Button {
                            session.finishEarly()
                        } label: {
                            Text("I've finished").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.borderedProminent)
                        .foregroundStyle(Brand.onTile)
                        Button {
                            session.cancel()
                        } label: {
                            Text("Stop").frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.bordered)
                        // Not the destructive red: red on the bordered fill fails the contrast audit,
                        // and stopping deletes nothing that was kept.
                        .foregroundStyle(Color.primary)
                    }
                    .controlSize(.large)

                    Text("Stop ends the session and keeps nothing.")
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                        .multilineTextAlignment(.center)
                }
                .padding(.vertical, 12)
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            }
            .lookRows()
            if plan.level.talksToBrain { talk }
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
                    NoticeRow(error, kind: .problem)
                    // Never switched without asking: each other brain set up, one tap each.
                    ForEach(exchange.alternatives, id: \.self) { brain in
                        Button("Ask \(brain.kind.noun) instead") {
                            session.clearAlternatives(exchange.id)
                            Task { await model.talkWhileSitting(exchange.typed, using: brain) }
                        }
                        .disabled(session.waitingForBrain)
                    }
                } else {
                    ThinkingRow()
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
                        // Before any brain is asked: clear words about wanting to die, self-harm or
                        // not being safe show the card, and go only if the person carries on.
                        let send: () -> Void = { Task { await model.talkWhileSitting(words) } }
                        if let card = DistressCardRequest.holding(words, send: send) {
                            distressCard = card
                        } else {
                            send()
                        }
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
                : "\u{201C}I'm stuck\u{201D} needs an AI, chosen in Settings, AI.")
        }
        .lookRows()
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
        ForEach(Array(result.done.enumerated()), id: \.offset) { NoticeRow($0.element, kind: .done) }
        ForEach(result.doneForYou) { DoneForYouRow(item: $0) }
        ForEach(Array(result.refused.enumerated()), id: \.offset) { NoticeRow("Not allowed: \($0.element)", kind: .problem) }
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
            return "\u{201C}I'm stuck\u{201D} asks Apple's on-device AI for the next small step. Nothing is sent anywhere."
        case .privateCloud:
            return "\u{201C}I'm stuck\u{201D} sends the task, and only the sources you've shared with cloud AI, to Apple's Private Cloud Compute. Every send is listed in Settings, Privacy, Sent log."
        default:
            return "\u{201C}I'm stuck\u{201D} sends the task, and only the sources you've shared with it, to \(brain.kind.name) at \(brain.hosts.joined(separator: ", ")). Every send is listed in Settings, Privacy, Sent log."
        }
    }

    private static func name(of level: SitLevel) -> String {
        switch level {
        case .quiet: "Countdown only"
        case .prompts: "Spoken lines"
        case .conversation: "Spoken lines and the AI"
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
                ? "As spoken lines, with \u{201C}I'm stuck\u{201D}, which asks \(model.brain(for: .sitWithMe).kind.noun) for the next small step, and a box to say something. Answers are read aloud. Nothing said is kept."
                : "Talking to an AI needs one, chosen in Settings, AI. Without one the session runs with spoken lines."
        }
    }

    // MARK: After

    @ViewBuilder private var asking: some View {
        Section {
            Text("\(session.plan?.task ?? "Your task"). Done?").font(.headline)
            TextField("Anything to note? Optional", text: $note, axis: .vertical)
        } footer: {
            FooterText("The task, the time it took and your note are kept on this device, and nothing else.")
        }
        .lookRows()
        Section {
            Button("Yes, done") { Task { await model.concludeSitting(done: true, note: note) } }
            Button("Not finished") { Task { await model.concludeSitting(done: false, note: note) } }
            DangerButton("Don't keep this") { session.cancel() }
        }
        .lookRows()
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
        .lookRows()
    }
}

/// The way in from Home. Close leaves a session running, so while one is, this says how long is left.
struct SitWithMeButton: View {
    let now: Date
    let open: () -> Void
    private var session: SitWithMeSession { .shared }

    private var words: String {
        guard session.phase != .idle, let plan = session.plan, let started = session.started else { return "Sit with me" }
        let left = session.phase == .asking ? "time's up" : SitWithMe.leftLabel(started: started, minutes: plan.minutes, at: max(now, started))
        return "Sit with me, " + left.prefix(1).lowercased() + left.dropFirst()
    }

    var body: some View {
        Button(action: open) {
            Text(words).foregroundStyle(Brand.tileInk).frame(maxWidth: .infinity)
        }
        .accessibilityHint(session.phase == .idle ? "A timed session for one task, with Inglenook counting down beside you" : "Opens it, to finish or stop")
        .accessibilityIdentifier("sit-with-me")
    }
}

/// How far through the session is, as the system's circular gauge, drawn larger. It empties as
/// the time goes. Decoration beside the words, which say the same thing, so VoiceOver skips it.
private struct SitProgress: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let started: Date
    let ends: Date
    let now: Date
    /// On the dimmed cover: smaller and grey, so it costs little light.
    var subdued = false

    private var left: Double {
        let whole = max(ends.timeIntervalSince(started), 1)
        return min(max(ends.timeIntervalSince(now) / whole, 0), 1)
    }

    var body: some View {
        let scale: CGFloat = subdued ? 1.2 : 1.8
        Gauge(value: left) { EmptyView() }
            .gaugeStyle(.accessoryCircularCapacity)
            .tint(subdued ? Color.white.opacity(0.45) : Color.accentColor)
            .scaleEffect(scale)
            // The gauge's own size is fixed, so the frame makes room for it drawn larger.
            .frame(width: 60 * scale, height: 60 * scale)
            .animation(reduceMotion ? nil : .default, value: left)
            .accessibilityHidden(true)
    }
}

#if os(iOS)
/// Covers Sit with me while the screen is dimmed: mostly black, which costs almost nothing on an
/// OLED screen. Shows only the task, the time left, "I'm stuck" at the third level with a brain,
/// Stop, and a way back. A touch anywhere brings the screen back.
struct SitWithMeCover: View {
    @Environment(AppModel.self) private var model
    let now: Date
    let ask: () -> Void
    private var session: SitWithMeSession { .shared }

    var body: some View {
        DarkScreen(wake: { ScreenDimmer.shared.wake() }) {
            if let plan = session.plan, let started = session.started {
                VStack(spacing: 8) {
                    Text(plan.task)
                        .font(.title3)
                    Text(SitWithMe.leftLabel(started: started, minutes: plan.minutes, at: max(now, started)))
                        .font(BrandLook.shared.display(.largeTitle, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                }
                .foregroundStyle(.white)
                .accessibilityElement(children: .combine)
                if let ends = session.ends {
                    SitProgress(started: started, ends: ends, now: now, subdued: true)
                }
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
            DarkScreenStop(title: "Stop", systemImage: "stop.fill") {
                ScreenDimmer.shared.wake()
                session.cancel()
            }
            Button("Show Inglenook") { ScreenDimmer.shared.wake() }
                .foregroundStyle(.white)
        }
    }
}
#endif
