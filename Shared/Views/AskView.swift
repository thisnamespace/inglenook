import InglenookCore
import SwiftUI

struct AskView: View {
    @Environment(AppModel.self) private var model
    @State private var editor: EditorSeed?

    /// The question being typed. Held by the model, so a lock keeps it in the vault and puts it back
    /// after Face ID (Michael's decision, 23 Dec 2026). The conversation itself is still dropped.
    private var question: String {
        get { model.askDraft }
        nonmutating set { model.askDraft = newValue }
    }
    private var questionBinding: Binding<String> { Bindable(model).askDraft }

    var body: some View {
        NavigationStack {
            Group {
                // A turn handed over from Break this down or another feature with a brain of its own
                // shows here even when Ask's brain can't run on this phone.
                if model.brainAvailable || !model.exchanges.isEmpty {
                    ConversationThread(question: questionBinding, footer: whereItGoes)
                } else {
                    quickAddForm
                }
            }
            // After a lock, reopens the screen you were on, where you were (Michael's decision, 23 Dec 2026).
            .reopensKeptPlace(.ask)
            .navigationTitle("Ask")
            .toolbar {
                // Part of Extra support: type or say everything on your mind, then sort it into tasks.
                if model.brainAvailable(for: .breakDown), model.extraSupport.has(.breakDown) {
                    Button {
                        guard let prompt = DayShaping.brainDump(question) else { return }
                        question = ""
                        Task { await model.say(prompt, feature: .breakDown, handedOver: true) }
                    } label: {
                        Label("Sort what's on my mind", systemImage: "list.bullet.indent")
                    }
                    .disabled(DayShaping.brainDump(question) == nil)
                    .accessibilityHint("Turns what you have typed into separate tasks for you to confirm")
                }
                if !model.exchanges.isEmpty {
                    Button {
                        model.newConversation()
                    } label: {
                        Label("New conversation", systemImage: "square.and.pencil")
                    }
                }
            }
            .sheet(item: $editor) { seed in
                EventEditorView(seed: seed)
            }
            .cloudConsentSheet(for: .ask, model: model)
            // From Siri's "Add a family event". With a brain, it becomes a turn in the conversation and
            // the event waits for you to confirm. Without one, the form opens filled in by plain code.
            .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
                guard let phrase else { return }
                IntentInbox.shared.pendingPhrase = nil
                if model.brainAvailable {
                    // Siri or a Shortcut wrote the phrase, so whatever it leads to waits for your Confirm.
                    Task { await model.say("Add this to the calendar: \(phrase)", handedOver: true) }
                } else {
                    quickAdd(phrase)
                }
            }
            // "Break this down" on a to-do, a check-in suggestion or meal ideas, each asked of its
            // feature's brain. The to-do's title may be someone else's words, from a shared list, so
            // everything the answer drafts waits for your Confirm.
            .onChange(of: IntentInbox.shared.pendingAsk, initial: true) { _, ask in
                guard let ask else { return }
                IntentInbox.shared.pendingAsk = nil
                if model.brainAvailable(for: ask.feature) {
                    Task { await model.say(ask.prompt, feature: ask.feature, handedOver: true) }
                }
            }
            // "Talk to Inglenook" with no AI model, or on a Mac with no mic button: nothing to start.
            .onChange(of: IntentInbox.shared.startTalking, initial: true) { _, talk in
                #if os(iOS)
                let canTalk = model.brainAvailable
                #else
                let canTalk = false
                #endif
                if talk && !canTalk { IntentInbox.shared.startTalking = false }
            }
        }
    }

    // No AI model on this phone: a typed line still becomes an event, read by plain code.
    private var quickAddForm: some View {
        Form {
            Section {
                TextField("For example: Swimming Tuesday 5pm for Ella", text: questionBinding, axis: .vertical)
                    .lineLimit(2...6)
                Button("Add to calendar") { quickAdd(question) }
                    .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                // The brain's own screen, from here, in place of a trip through Settings.
                NavigationLink("Choose another brain") { BrainSettingsView() }
            } header: {
                Text("Quick add")
            } footer: {
                FooterText("This phone can't run Apple's on-device AI, so Inglenook reads the date and time itself and shows you the event to check before it's added. Another brain can answer questions.")
            }
        }
    }

    private var whereItGoes: String {
        let brain = model.brain(for: .ask)
        if brain.kind == .onDevice {
            return "Answered on this device by Apple's model. Nothing is sent anywhere."
        }
        if brain.kind == .privateCloud {
            return "Answered by Apple's larger model on Private Cloud Compute. Your question and only the sources you've shared with cloud brains go to Apple's servers, which Apple says keep nothing. Every send is listed in Settings, Sent log."
        }
        let hosts = brain.hosts.joined(separator: ", ")
        let keeps = ConsentBook.keepsInBrief(brain.kind).map { " " + $0 } ?? ""
        return "Answered by \(brain.kind.name). Your question and only the sources you've shared with it are sent to \(hosts).\(keeps) Every send is listed in Settings, Sent log."
    }

    private func quickAdd(_ phrase: String) {
        editor = EditorSeed(draft: PlainParser.draft(from: phrase, people: model.vault.people))
        question = ""
    }
}

/// The conversation: each of your questions with Inglenook's reply beneath it, newest at the bottom.
/// Held in memory only and cleared when Inglenook locks.
struct ConversationThread: View {
    @ScaledMetric(relativeTo: .body) private var sendSide: CGFloat = 30
    @Environment(AppModel.self) private var model
    @Binding var question: String
    let footer: String
    @State private var confirmed: [String] = []
    /// What happened to each change confirmed or skipped under an answer.
    @State private var outcomes: [AppModel.PendingAction.ID: String] = [:]
    @State private var problem: String?
    /// Set after each Confirm: success when it ran, a warning when it was refused or failed.
    @State private var confirmFeedback: ConfirmFeedback?
    @FocusState private var typing: Bool

    /// Changes shown under the answer that proposed them, so they aren't listed again at the bottom.
    private var shownInline: Set<AppModel.PendingAction.ID> {
        Set(model.exchanges.flatMap { $0.result?.proposed ?? [] })
    }

    private var waitingElsewhere: [AppModel.PendingAction] {
        model.pending.filter { !shownInline.contains($0.id) }
    }

    private var thinking: Bool {
        model.exchanges.last.map { $0.result == nil && $0.error == nil } ?? false
    }

    var body: some View {
        ScrollViewReader { proxy in
            List {
                if model.exchanges.isEmpty {
                    Section {
                        // The arch, as on every empty screen, then somewhere to start.
                        EmptyState(title: "Ask about the week", systemImage: "bubble.left",
                                   message: "Then follow up: \u{201C}And Saturday?\u{201D} Inglenook remembers the conversation until it locks.")
                        // Somewhere to start, from what is switched on. Fixed text, sent like a typed question.
                        ForEach(AskStarters.questions(policy: model.vault.policy), id: \.self) { starter in
                            Button(starter) {
                                Task { await model.say(starter) }
                            }
                            .disabled(thinking)
                        }
                    } footer: {
                        FooterText(footer)
                    }
                }

                ForEach(model.exchanges) { exchange in
                    Section {
                        if exchange.pasted {
                            Label(exchange.question, systemImage: "doc.on.clipboard")
                                .font(.body.weight(.semibold))
                                .listRowBackground(Brand.tileWash)
                        } else {
                            // Your own words sit on the tile wash, so a long thread reads as question
                            // and answer at a glance (docs/design/components/AskThread.md).
                            Text(exchange.question)
                                .font(.body.weight(.semibold))
                                .accessibilityLabel("You: \(exchange.question)")
                                .listRowBackground(Brand.tileWash)
                            // A screen of Inglenook's own that does this, if the question asks for one.
                            AskShortcutRow(question: exchange.question)
                        }
                        if let result = exchange.result {
                            // The label goes on a wrapper, not on the text. On the Mac, selectable text
                            // is an AppKit text view, and a label set on it sent SwiftUI and AppKit asking
                            // each other for it until the app ran out of stack (found by the Mac flows, 13 Dec 2026).
                            VStack(alignment: .leading) {
                                Text(result.reply.isEmpty ? "No answer." : result.reply)
                                    .textSelection(.enabled)
                            }
                            .accessibilityElement(children: .ignore)
                            .accessibilityAddTraits(.isStaticText)
                            .accessibilityLabel("\(exchange.pasted ? "Claude" : "Inglenook"): \(result.reply.isEmpty ? "No answer." : result.reply)")
                            // By position: the same message can come back twice, such as two unusable facts.
                            // A turn answered by a brain other than Ask's says which, and where it went.
                            if let brain = exchange.brain, exchange.feature != .ask || brain != model.brain(for: .ask) {
                                Text("\(exchange.feature.name), answered by \(brain.kind.name)")
                                    .font(.footnote)
                                    .foregroundStyle(Brand.inkMuted)
                                BoundaryBadge(leavesTo: result.sentTo)
                            }
                            ForEach(Array(result.done.enumerated()), id: \.offset) { Label($0.element, systemImage: "checkmark.circle") }
                            // Made without asking, because the user chose "Allow and tell me".
                            ForEach(result.doneForYou) { DoneForYouRow(item: $0) }
                            ForEach(Array(result.refused.enumerated()), id: \.offset) { Label("Not allowed: \($0.element)", systemImage: "nosign") }
                            // The events, reminders and facts the answer is about, drawn from Inglenook's own data.
                            ForEach(result.mentions) { item in
                                MentionedItemRow(item: item) { problem = $0 }
                            }
                            // The changes this answer proposed, waiting here for Confirm or Skip.
                            ForEach(result.proposed, id: \.self) { id in
                                if let item = model.pending.first(where: { $0.id == id }) {
                                    PendingRow(item: item, onResult: { message, refused in
                                        confirmFeedback = ConfirmFeedback(refused: refused)
                                        outcomes[id] = message
                                    }, showsWaitingLabel: true)
                                } else if let outcome = outcomes[id] {
                                    Label(outcome, systemImage: "checkmark.circle")
                                }
                            }
                            if result.proposedSkills > 0 {
                                Text("\(result.proposedSkills) new skill\(result.proposedSkills == 1 ? "" : "s") proposed. Review in Settings, Skills.")
                            }
                        } else if let error = exchange.error {
                            // One text with the symbol inline, so a reason of two lines or more wraps as a whole.
                            Text("\(Image(systemName: "exclamationmark.octagon")) \(error)")
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                            // Never switched without asking: each other brain set up, one tap each.
                            ForEach(exchange.alternatives, id: \.self) { brain in
                                Button("Ask \(brain.kind.name) instead") {
                                    Task { await model.retry(exchange, with: brain) }
                                }
                                .disabled(thinking)
                            }
                        } else {
                            ThinkingRow()
                        }
                    }
                    .id(exchange.id)
                }

                #if os(iOS)
                // With Claude, ChatGPT or Gemini on your own key, Inglenook already has a strong brain,
                // so there's no point offering to carry on in the Claude app.
                if !model.exchanges.isEmpty && !model.hasBrainOnYourKey {
                    ContinueInClaudeSection(disabled: thinking)
                }
                #endif

                if !waitingElsewhere.isEmpty || !confirmed.isEmpty {
                    Section("Waiting for you") {
                        ForEach(Array(confirmed.enumerated()), id: \.offset) { Label($0.element, systemImage: "checkmark.circle") }
                        ForEach(waitingElsewhere) { item in
                            PendingRow(item: item) { message, refused in
                                confirmFeedback = ConfirmFeedback(refused: refused)
                                confirmed.append(message)
                            }
                        }
                    }
                }

                if !model.exchanges.isEmpty {
                    Section {
                        EmptyView()
                    } footer: {
                        FooterText(footer)
                    }
                    .id("end")
                }
            }
            // Here, not on the row: the row leaves the list as soon as Confirm is tapped.
            .sensoryFeedback(trigger: confirmFeedback) { _, feedback in
                feedback.map { $0.refused ? .warning : .success }
            }
            // The keyboard stays up after Send and covers the tab bar. Dragging the thread down
            // puts it away, as in Messages.
            .scrollDismissesKeyboard(.interactively)
            // A bar, not a plain inset: the thread fades out under it as it does under the tab bar,
            // so words scrolling past don't read through the glass and into the field.
            .safeAreaBar(edge: .bottom) {
                // The field and Send float over the thread on the system's glass, as the tab bar
                // below them does. The glass is the system's own: nothing here imitates it.
                GlassEffectContainer(spacing: 8) {
                    HStack(alignment: .bottom, spacing: 8) {
                        HStack(alignment: .bottom, spacing: 4) {
                            TextField(model.exchanges.isEmpty ? "What's on this week?" : "Reply", text: $question, axis: .vertical)
                                .lineLimit(1...5)
                                .focused($typing)
                                .submitLabel(.send)
                                // A box that grows to several lines turns Return into a new line instead of
                                // submitting, so a new line at the end is taken as Send.
                                .onChange(of: question) { _, text in
                                    guard text.hasSuffix("\n") else { return }
                                    question = String(text.dropLast())
                                    send()
                                }
                                .textFieldStyle(.plain)
                                .padding(.vertical, 11)
                            StopReadingButton()
                            #if os(iOS)
                            MicButton(text: $question) { words in
                                Task { await model.say(words, spoken: true) }
                            }
                            #endif
                        }
                        .padding(.leading, 16)
                        .padding(.trailing, 6)
                        .frame(minHeight: 44)
                        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 22))

                        Button(action: send) {
                            Group {
                                if thinking {
                                    ProgressView()
                                } else {
                                    Image(systemName: "arrow.up")
                                        .font(.body.weight(.semibold))
                                }
                            }
                            // With the button's own padding this comes to 44 points each way, and
                            // it grows with the text beside it, up to a point.
                            .frame(width: min(sendSide, 44), height: min(sendSide, 44))
                        }
                        // Solid, not glass: a symbol on glass fails the contrast audit.
                        .buttonStyle(.borderedProminent)
                        .buttonBorderShape(.circle)
                        .foregroundStyle(Brand.onTile)
                        .accessibilityLabel("Send")
                        .disabled(thinking || question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    }
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: {
                Text(problem ?? "")
            }
            .onChange(of: model.exchanges.count) { _, _ in
                confirmed = []
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .onChange(of: thinking) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            // An answer's Confirm and Skip arrive a moment after the answer, and a question handed
            // over from another screen is answered before Ask is in front. Either way the end of
            // the thread comes up above the field, so nothing to tap is left underneath it.
            .onChange(of: model.pending.count) { _, _ in
                withAnimation { proxy.scrollTo("end", anchor: .bottom) }
            }
            .task {
                guard !model.exchanges.isEmpty else { return }
                // Once the rows are laid out: a scroll asked for before that goes nowhere.
                try? await Task.sleep(for: .milliseconds(300))
                proxy.scrollTo("end", anchor: .bottom)
            }
        }
    }

    private func send() {
        let text = question
        guard !thinking, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        question = ""
        // The keyboard goes, so the answer and its Confirm and Skip are not behind it.
        typing = false
        Task { await model.say(text) }
    }
}

/// "Thinking…" with its spinner beside the word, as a row reads, not stacked over it.
struct ThinkingRow: View {
    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text("Thinking…")
        }
        .accessibilityElement(children: .combine)
    }
}

#if os(iOS)
/// Starts a hands-free conversation: a pause sends what you said, the answer is read aloud, and
/// Inglenook listens again. The conversation itself is `HandsFreeCall`, so it carries on across tabs.
/// What's heard fills the question box while you speak.
struct MicButton: View {
    @Binding var text: String
    /// Called with what you said once you pause.
    let onSpoken: (String) -> Void
    @Environment(\.scenePhase) private var scenePhase

    private var call: HandsFreeCall { .shared }
    private var speech: SpeechInput { call.speech }

    private var title: String {
        switch speech.phase {
        case .listening: "Stop listening"
        case _ where call.isOn: "End conversation"
        case .downloading: "Downloading the speech model…"
        default: "Speak"
        }
    }

    private var icon: String {
        switch speech.phase {
        case .listening: "stop.circle.fill"
        case _ where call.isOn: "waveform.circle.fill"
        case .downloading: "arrow.down.circle"
        default: "mic"
        }
    }

    var body: some View {
        Button {
            Task {
                if call.isOn {
                    await call.end()
                } else {
                    await begin()
                }
            }
        } label: {
            // Full-contrast text, wrapping at large sizes: the accent colour on its own falls just under the threshold.
            Image(systemName: icon)
                .imageScale(.large)
                .frame(minWidth: 36, minHeight: 44)
                .contentShape(Rectangle())
                .accessibilityLabel(title)
        }
        .buttonStyle(.borderless)
        .tint(.primary)
        .disabled(speech.phase == .downloading)
        .onChange(of: speech.text) { _, heard in
            if speech.phase == .listening { text = heard }
        }
        // From Siri's "Talk to Inglenook": start listening once Inglenook is unlocked and in front.
        .onChange(of: IntentInbox.shared.startTalking && scenePhase == .active, initial: true) { _, go in
            guard go else { return }
            IntentInbox.shared.startTalking = false
            Task { await begin() }
        }
        .alert("Download Apple's speech model?", isPresented: Binding(
            get: { speech.phase == .needsModel },
            set: { if !$0 { speech.dismissProblem() } }
        )) {
            Button("Download") { Task { await speech.downloadModel(); await begin() } }
            Button("Not now", role: .cancel) { speech.dismissProblem() }
        } message: {
            Text("To turn speech into text on this iPhone, iOS needs Apple's speech model for your language. iOS downloads it from Apple once. No audio or text is sent, and after that it works offline.")
        }
        .alert("Can't listen", isPresented: Binding(
            get: { if case .unavailable = speech.phase { true } else { false } },
            set: { if !$0 { speech.dismissProblem() } }
        )) {
            Button("OK") { speech.dismissProblem() }
        } message: {
            if case .unavailable(let message) = speech.phase { Text(message) }
        }
    }

    private func begin() async {
        // The binding and the send outlive this tab being on screen, so the conversation goes on
        // from any tab.
        let text = $text
        await call.begin { words in
            text.wrappedValue = ""
            onSpoken(words)
        }
    }
}
#endif

/// One event, reminder or fact an answer talks about. Events and reminders are the real rows from
/// Today and To do, found by id in what Inglenook has read, so the brain can't make one up or
/// change how it reads; anything else shows its title and time as Inglenook read them.
struct MentionedItemRow: View {
    @Environment(AppModel.self) private var model
    let item: ContextItem
    let onError: (String) -> Void

    var body: some View {
        if item.source == .calendar, let event = model.events.first(where: { $0.id == item.id }) {
            // The row says any clash itself, in words.
            EventRow(event: event, showsDay: true)
        } else if item.source == .reminders, let reminder = model.reminders.first(where: { $0.id == item.id }) {
            ReminderRow(reminder: reminder, onError: onError)
        } else {
            Label {
                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                    if let when = item.when { Text(when).font(.footnote) }
                }
            } icon: {
                Image(systemName: symbol)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private var symbol: String {
        switch item.source {
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .memory: "brain"
        default: "doc.text"
        }
    }
}

/// A change Inglenook made without asking, with Undo for `AppModel.undoWindow`.
struct DoneForYouRow: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.DoneForYou
    @State private var outcome: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label("Done without asking: \(item.summary)", systemImage: "checkmark.circle")
            if let outcome {
                Text(outcome).font(.footnote)
            } else if model.canUndo(item) {
                Button("Undo") {
                    Task { outcome = await model.undo(item) }
                }
                .buttonStyle(.bordered)
            }
        }
    }
}
