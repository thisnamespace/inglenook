import InglenookCore
import SwiftUI

/// The Ask tab: the conversation at full size. It is the main way in: Siri, a Shortcut, "Break this
/// down", the Go menu and the speaking mark all open it, and with no brain it is Quick add (rule 12).
/// The bar at the foot of Today, To do and the Board opens the same `AskPage` in a sheet (`AskSheet`).
struct AskView: View {
    var body: some View {
        NavigationStack {
            AskPage(overAnotherScreen: false)
                // After a lock, reopens the screen you were on, where you were (Michael's decision, 23 Dec 2026).
                .reopensKeptPlace(.ask)
        }
    }
}

/// Ask, whole: the thread or Quick add, its toolbar and its consent sheet. The Ask tab and the
/// sheet over another screen both show this and nothing else, so the two can't drift apart.
struct AskPage: View {
    /// True in the sheet the Ask bar opens over Today, To do or the Board.
    let overAnotherScreen: Bool
    /// Whether the field takes the keyboard as it opens. Nil for the sheet's way, which does; the
    /// home screen's conversation (`ConversationHomeView`) doesn't.
    var focusesField: Bool? = nil
    /// The home screen has the assistant's name here, since it is the whole conversation and not a tab.
    var title = "Ask"
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editor: EditorSeed?

    /// The question being typed. Held by the model, so a lock keeps it in the vault and puts it back
    /// after Face ID (Michael's decision, 23 Dec 2026). The conversation is kept apart from it: see `KeptThread`.
    private var question: String {
        get { model.askDraft }
        nonmutating set { model.askDraft = newValue }
    }
    private var questionBinding: Binding<String> { Bindable(model).askDraft }

    var body: some View {
        Group {
            // A turn handed over from Break this down or another feature with a brain of its own
            // shows here even when Ask's brain can't run on this phone.
            if model.brainAvailable || !model.exchanges.isEmpty {
                ConversationThread(question: questionBinding, focusesOnAppear: focusesField ?? overAnotherScreen)
            } else {
                quickAddForm
            }
        }
        .navigationTitle(title)
        // Not in the sheet over another screen, which has its own buttons on the leading side.
        .settingsWithinReach(!overAnotherScreen)
        .toolbar {
            // In the sheet the trailing place is Done's, so these sit on the leading side.
            ToolbarItemGroup(placement: overAnotherScreen ? .cancellationAction : .primaryAction) {
                // At the largest text sizes the name has no room over the field, so it is a symbol here.
                if typeSize.isAccessibilitySize { AskBrainMenu(symbolOnly: true) }
                if model.vault.app.keepConversations != .untilLock {
                    NavigationLink { PastConversationsView() } label: {
                        Label("Past conversations", systemImage: "clock.arrow.circlepath")
                    }
                }
                if !model.exchanges.isEmpty {
                    Button {
                        model.newConversation()
                    } label: {
                        Label("New conversation", systemImage: "square.and.pencil")
                    }
                }
            }
        }
        .sheet(item: $editor) { seed in
            EventEditorView(seed: seed)
        }
        // One request, one sheet: while Ask is open over another screen, the tab leaves it to that one.
        .cloudConsentSheet(for: .ask, model: model, when: overAnotherScreen || !model.askingOverAnotherScreen)
        // From Siri's "Add a family event". With a brain, it becomes a turn in the conversation and
        // the event waits for you to confirm. Without one, the form opens filled in by plain code.
        // Siri and the screens that hand a question over open the Ask tab, so the tab picks them up.
        .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
            guard !overAnotherScreen, let phrase else { return }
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
            guard !overAnotherScreen, let ask else { return }
            IntentInbox.shared.pendingAsk = nil
            if model.brainAvailable(for: ask.feature) {
                Task { await model.say(ask.prompt, feature: ask.feature, handedOver: true) }
            }
        }
        // "Talk to Inglenook" with no AI model, or on a Mac with no mic button: nothing to start.
        .onChange(of: IntentInbox.shared.startTalking, initial: true) { _, talk in
            guard !overAnotherScreen else { return }
            #if os(iOS)
            let canTalk = model.brainAvailable
            #else
            let canTalk = false
            #endif
            if talk && !canTalk { IntentInbox.shared.startTalking = false }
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
                SectionHeader("Quick add")
            } footer: {
                FooterText("This phone can't run Apple's on-device brain, so Inglenook reads the date and time itself and shows you the event to check before it's added. Another brain can answer questions.")
            }
            .lookRows()
        }
        .lookPage()
    }

    private func quickAdd(_ phrase: String) {
        editor = EditorSeed(draft: PlainParser.draft(from: phrase, people: model.vault.people))
        question = ""
    }
}

/// The conversation, as bubbles: each of your questions on the trailing side with Inglenook's reply
/// on the leading side beneath it, newest at the bottom (docs/design/components/AskThread.md). It is
/// still a list, so the events, reminders and changes under an answer are the same rows as on Today
/// and To do, with their swipes and menus.
/// Held in memory while unlocked. A lock keeps it in the vault for as long as Settings says (`KeptThread`).
struct ConversationThread: View {
    @ScaledMetric(relativeTo: .body) private var sendSide: CGFloat = 30
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var question: String
    /// True in the sheet the Ask bar opens: the field takes the keyboard at once, so the bar is
    /// one tap to typing. Not on the Ask tab, where the thread is what you came to read.
    var focusesOnAppear = false
    @State private var confirmed: [String] = []
    /// What happened to each change confirmed or skipped under an answer.
    @State private var outcomes: [AppModel.PendingAction.ID: String] = [:]
    @State private var problem: String?
    /// The distress card, holding back words meant for the brain until the person chooses.
    @State private var distressCard: DistressCardRequest?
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

    /// The last turn and where it stands, so VoiceOver hears it change.
    private var lastTurn: TurnAnnouncement.Mark? {
        model.exchanges.last.map { .init(id: $0.id, answered: $0.result != nil, failed: $0.error != nil) }
    }

    #if os(iOS)
    /// Whether to offer the hand-over to the Claude app, and pasting its answer back. Only when
    /// Ask's brain is one that leaves the device, so the family has already chosen to share with a
    /// cloud brain: not when Apple's on-device brain is Ask's brain or gave the last answer. Not with
    /// Claude, ChatGPT or Gemini on your own key, which is already a strong brain. And not while a
    /// change waits for a tap, when Confirm and Skip are what the screen is asking for.
    private var offersClaudeApp: Bool {
        guard let last = model.exchanges.last, model.pending.isEmpty else { return false }
        guard model.brain(for: .ask).kind.leavesDevice, !model.hasBrainOnYourKey else { return false }
        return last.brain?.kind != .onDevice
    }
    #endif

    var body: some View {
        let footer = AskFooter.words(model)
        ScrollViewReader { proxy in
            List {
                if model.exchanges.isEmpty {
                    // Calendars or reminders that are off, said by Inglenook under the empty state
                    // with the switch in place (`SwitchOnInPlace.swift`). The footer goes last.
                    let off = Self.diarySources.filter { model.vault.whyOff($0) != nil }
                    Section {
                        // The arch, as on every empty screen, then somewhere to start.
                        EmptyState(title: "Ask about the week", systemImage: "bubble.left",
                                   message: "Then follow up: \u{201C}And Saturday?\u{201D}", tip: true)
                        // Somewhere to start, from what is switched on. Fixed text, sent like a typed question.
                        ForEach(AskStarters.questions(policy: model.vault.policy), id: \.self) { starter in
                            Button(starter) {
                                Task { await model.say(starter) }
                            }
                            .disabled(thinking)
                        }
                    } footer: {
                        if off.isEmpty { FooterText(footer.text) }
                    }
                    .lookRows()
                    TidiedNotice()
                    ForEach(off, id: \.self) { id in
                        Section {
                            AskSourceOffRows(id: id)
                        } footer: {
                            if id == off.last { FooterText(footer.text) }
                        }
                        .lookRows()
                    }
                }

                if let picked = model.pickedUp, picked.carriedOn { PickedUpRows(picked: picked, thinking: thinking) }

                ForEach(model.exchanges) { exchange in
                    // The turn itself: your words on one side, the answer on the other.
                    Section {
                        turn(exchange)
                    }
                    .id(exchange.id)
                    .lookRows()
                    // What goes with the answer, as rows of their own under it: what it did, the
                    // facts it is about, and each change it proposed, waiting for Confirm or Skip.
                    if hasRows(under: exchange) {
                        Section {
                            rows(under: exchange)
                        }
                        .lookRows()
                    }
                    // An answer about the week while calendars or reminders are off: Inglenook says
                    // what the answer couldn't see, and offers the switch, under it.
                    let notSeen = unseen(by: exchange)
                    if !notSeen.isEmpty {
                        Section {
                            ForEach(notSeen, id: \.self) { AskSourceOffRows(id: $0, underAnswer: true) }
                        }
                        .lookRows()
                    }
                    // On in Inglenook, but iOS has taken access away: the answer couldn't read them,
                    // which never means the week is free.
                    let refused = refusedBySystem(exchange)
                    if !refused.isEmpty {
                        Section {
                            ForEach(refused, id: \.self) { SystemRefusedRows(id: $0, chooseAgain: false) }
                        }
                        .lookRows()
                    }
                }

                #if os(iOS)
                if offersClaudeApp {
                    ContinueInClaudeSection(disabled: thinking)
                }
                #endif

                if !waitingElsewhere.isEmpty || !confirmed.isEmpty {
                    Section {
                        ForEach(Array(confirmed.enumerated()), id: \.offset) { Label($0.element, systemImage: "checkmark.circle") }
                        ForEach(waitingElsewhere) { item in
                            PendingRow(item: item) { message, refused in
                                confirmFeedback = ConfirmFeedback(refused: refused)
                                confirmed.append(message)
                            }
                        }
                    } header: {
                        SectionHeader("Waiting for you")
                    }
                    .lookRows()
                }

                if let picked = model.pickedUp, !picked.carriedOn, !thinking { PickedUpRows(picked: picked, thinking: thinking) }

                if !model.exchanges.isEmpty {
                    Section {
                        EmptyView()
                    } footer: {
                        FooterText(footer.text)
                    }
                    .lookRows()
                    // The send the footer speaks of, one tap away. Under the footer, so it is in
                    // view at the end of the thread at the largest text sizes too.
                    if footer.listedInSentLog {
                        Section {
                            NavigationLink("Sent log") { LedgerView() }
                        }
                        .lookRows()
                    }
                    // The end of the thread, to scroll to. A row of its own, under the footer: a
                    // section with no rows gave the list nothing to find, so a thread put back
                    // after a lock opened at its first turn with Confirm out of sight.
                    Section {
                        Color.clear
                            .frame(height: 1)
                            .bubbleRow()
                            .accessibilityHidden(true)
                            .id("end")
                    }
                    .lookRows()
                }
            }
            .lookPage()
            #if os(iOS)
            // A turn's bubbles and the rows under them sit close, as one exchange.
            .listSectionSpacing(12)
            #endif
            // Here, not on the row: the row leaves the list as soon as Confirm is tapped.
            .sensoryFeedback(trigger: confirmFeedback) { _, feedback in
                feedback.map { $0.refused ? .warning : .success }
            }
            // The keyboard stays up after Send and covers the tab bar. Dragging the thread down
            // puts it away, as in Messages.
            .scrollDismissesKeyboard(.interactively)
            // A chat keeps its end in view: when the Reply field grows a line, the keyboard comes
            // up or an answer grows, the list holds on to its foot, not its top. Holding the top
            // left the last message under the field, worst at the largest text sizes, where one
            // more line of the field is a fifth of the screen. Not before the first question, when
            // the suggestions read from the top.
            .defaultScrollAnchor(model.exchanges.isEmpty ? nil : .bottom, for: .sizeChanges)
            // A bar, not a plain inset: the thread fades out under it as it does under the tab bar,
            // so words scrolling past don't read through the glass and into the field.
            .safeAreaBar(edge: .bottom) {
                // The field and Send float over the thread on the system's glass, as the tab bar
                // below them does. The glass is the system's own: nothing here imitates it.
                VStack(alignment: .trailing, spacing: 8) {
                // Part of Extra support: type or say everything on your mind, then sort it into
                // tasks. In words, over the field, and only once there is something to sort: a
                // list symbol in the toolbar didn't say what it opened, and a word there sits on
                // glass and fails the contrast audit.
                if model.brainAvailable(for: .breakDown), model.extraSupport.has(.breakDown),
                   let prompt = DayShaping.brainDump(question) {
                    Button {
                        let typed = question
                        question = ""
                        sendUnlessDistressed(typed) { Task { await model.say(prompt, feature: .breakDown, handedOver: true) } }
                    } label: {
                        Label("Sort into tasks", systemImage: "list.bullet")
                    }
                    // Solid, not glass or a tint, for the contrast audit.
                    .buttonStyle(.borderedProminent)
                    .buttonBorderShape(.capsule)
                    .foregroundStyle(Brand.onTile)
                    .accessibilityHint("Turns what you have typed into separate tasks for you to confirm")
                }
                // Who this goes to, and which model, where you are about to send it.
                if !typeSize.isAccessibilitySize {
                    AskBrainMenu()
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.vertical, -6)
                }
                GlassEffectContainer(spacing: 8) {
                    HStack(alignment: .bottom, spacing: 8) {
                        HStack(alignment: .bottom, spacing: 4) {
                            TextField(model.exchanges.isEmpty ? "What's on this week?" : "Reply", text: $question, axis: .vertical)
                                // Fewer lines at the accessibility sizes, where five took most of
                                // the screen and left the thread no room above the field. The
                                // field scrolls inside itself past them.
                                .lineLimit(typeSize.isAccessibilitySize ? 1...2 : 1...5)
                                .focused($typing)
                                .submitLabel(.send)
                                // A box that grows to several lines turns Return into a new line instead of
                                // submitting, so a new line at the end is taken as Send.
                                // Only in the field being typed in: the Ask tab and the sheet over
                                // another screen share the draft, and one Return must send once.
                                .onChange(of: question) { _, text in
                                    guard typing, text.hasSuffix("\n") else { return }
                                    question = String(text.dropLast())
                                    send()
                                }
                                .textFieldStyle(.plain)
                                .padding(.vertical, 11)
                            StopReadingButton()
                            #if os(iOS)
                            MicButton(text: $question) { words in
                                sendUnlessDistressed(words) { Task { await model.say(words, spoken: true) } }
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
                }
                .padding(.horizontal)
                .padding(.vertical, 8)
            }
            // Before any brain is asked: clear words about wanting to die, self-harm or not being
            // safe show a calm card, and the words go only if the person carries on.
            .sheet(item: $distressCard) { card in DistressCardView(carryOn: card.carryOn) }
            // Held words stay in memory only, and not past a lock.
            .onChange(of: model.state) { _, state in
                if state != .unlocked { distressCard = nil }
            }
            .alert("That didn't work", isPresented: Binding(get: { problem != nil }, set: { if !$0 { problem = nil } })) {
                Button("OK") { problem = nil }
            } message: {
                Text(problem ?? "")
            }
            .onChange(of: model.exchanges.count) { _, _ in
                confirmed = []
                withAnimation { scrollToNewest(proxy) }
            }
            .onChange(of: thinking) { _, _ in
                withAnimation { scrollToNewest(proxy) }
            }
            // VoiceOver hears a question go, and its answer or its failure come back, in a few
            // plain words. The answer itself is the next thing to read on screen.
            .onChange(of: lastTurn) { before, after in
                if let words = TurnAnnouncement.words(from: before, to: after) {
                    AccessibilityNotification.Announcement(words).post()
                }
            }
            // An answer's Confirm and Skip arrive a moment after the answer, and a question handed
            // over from another screen is answered before Ask is in front. Either way the end of
            // the thread comes up above the field, so nothing to tap is left underneath it.
            .onChange(of: model.pending.count) { _, _ in
                withAnimation { scrollToNewest(proxy) }
            }
            // The keyboard coming up shrinks the space above the field without moving the list,
            // so the last message was left under the field. Once it is up, bring the end back.
            .onChange(of: typing) { _, isTyping in
                guard isTyping, !model.exchanges.isEmpty else { return }
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation { scrollToNewest(proxy) }
                }
            }
            .onAppear {
                // With a change waiting, the keyboard would cover its Confirm and Skip.
                if focusesOnAppear && model.pending.isEmpty { typing = true }
            }
            .task {
                guard !model.exchanges.isEmpty else { return }
                // Once the rows are laid out: a scroll asked for before that goes nowhere.
                try? await Task.sleep(for: .milliseconds(300))
                scrollToNewest(proxy)
            }
        }
    }

    /// One turn as bubbles: the question on the trailing side, then the answer, the reason it
    /// failed, or Thinking on the leading side, and under an answer the brain that gave it.
    @ViewBuilder private func turn(_ exchange: AppModel.Exchange) -> some View {
        Bubble(side: .you) {
            if exchange.pasted {
                Label(exchange.question, systemImage: "doc.on.clipboard")
            } else {
                Text(exchange.question)
                    .accessibilityLabel("You asked: \(exchange.question)")
            }
        }
        if let result = exchange.result {
            let reply = result.reply.isEmpty ? "No answer." : result.reply
            Bubble(side: .inglenook) {
                // The label goes on a wrapper, not on the text. On the Mac, selectable text
                // is an AppKit text view, and a label set on it sent SwiftUI and AppKit asking
                // each other for it until the app ran out of stack (found by the Mac flows, 13 Dec 2026).
                VStack(alignment: .leading) {
                    // A host in the answer is kept whole at the accessibility sizes, where iOS
                    // hyphenated it. Only there: the invisible characters that do it would be
                    // copied with a selection, and at smaller sizes an address fits on a line.
                    Text(typeSize.isAccessibilitySize ? reply.addressesKeptWhole : reply)
                        .textSelection(.enabled)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityAddTraits(.isStaticText)
                .accessibilityLabel("\(AskAttribution.spoken(exchange)): \(reply)")
            }
            // Under every answer, once: which brain gave it, and whether the question left this
            // device. The badge names the brain, so no line above it says so again.
            // An answer pasted back from the Claude app was read here by plain code, so it has no badge.
            Group {
                if exchange.weather != nil {
                    // Apple Weather answered, or nothing did yet: no brain to name.
                    BoundaryBadge(leavesTo: result.sentTo)
                } else if exchange.brain != nil {
                    BoundaryBadge(leavesTo: result.sentTo, by: AskAttribution.written(exchange))
                } else {
                    Text(AskAttribution.written(exchange))
                        .font(.footnote)
                        .foregroundStyle(Brand.inkMuted)
                        // The answer's own label already says it.
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .bubbleRow()
            if !result.removed.isEmpty {
                TakenOutLine(details: result.removed)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .bubbleRow()
            }
        } else if let error = exchange.error {
            Bubble(side: .inglenook) {
                // One text with the symbol inline, so a reason of two lines or more wraps as a whole.
                Text("\(Image(systemName: "exclamationmark.octagon")) \(error)")
                    .fixedSize(horizontal: false, vertical: true)
            }
        } else {
            Bubble(side: .inglenook) { ThinkingRow(words: model.askStep?.words) }
        }
    }

    /// The sources Ask answers about the week from, which it says when they are off.
    static let diarySources: [ConnectorID] = [.calendar, .reminders]

    /// The sources an answered question was about that Inglenook may not read. Said once, under the
    /// latest answer about each, and not where the answer's refused change already names the source.
    private func unseen(by exchange: AppModel.Exchange) -> [ConnectorID] {
        guard !exchange.pasted, let result = exchange.result else { return [] }
        let refused = Set(result.refusedSources.values)
        return AskSourcesOff.unseen(by: exchange.question, policy: model.vault.policy).filter { id in
            !refused.contains(id) && model.exchanges.last { turn in
                !turn.pasted && turn.result != nil && AskSourcesOff.about(turn.question).contains(id)
            }?.id == exchange.id
        }
    }

    /// The sources an answered question was about that iOS won't let Inglenook read, said under the
    /// latest answer about each, as `unseen` does for a source off by choice.
    private func refusedBySystem(_ exchange: AppModel.Exchange) -> [ConnectorID] {
        guard !exchange.pasted, exchange.result != nil else { return [] }
        var refused: Set<ConnectorID> = []
        if model.systemRefusesCalendars { refused.insert(.calendar) }
        if model.systemRefusesReminders { refused.insert(.reminders) }
        return AskSourcesOff.refusedBySystem(exchange.question, policy: model.vault.policy, refused: refused).filter { id in
            model.exchanges.last { turn in
                !turn.pasted && turn.result != nil && AskSourcesOff.about(turn.question).contains(id)
            }?.id == exchange.id
        }
    }

    /// True when a turn has rows to show under its bubbles.
    private func hasRows(under exchange: AppModel.Exchange) -> Bool {
        if !exchange.pasted, let shortcut = AskShortcut.match(exchange.question),
           shortcut.isAvailable(policy: model.vault.policy) { return true }
        guard let result = exchange.result else {
            return exchange.error != nil && (!exchange.alternatives.isEmpty || exchange.stoppedByShield)
        }
        if exchange.weather?.isOff == true || (exchange.weather != nil && result.sentTo != nil) { return true }
        if let web = exchange.web, web.waits || !web.results.isEmpty || web.sent != nil { return true }
        if exchange.web == nil, !exchange.pasted, model.vault.webSearchOn, exchange.id == model.exchanges.last?.id { return true }
        return !result.done.isEmpty || !result.doneForYou.isEmpty || !result.refused.isEmpty || !result.mentions.isEmpty
            || result.proposedSkills > 0
            || result.proposed.contains { id in model.pending.contains { $0.id == id } || outcomes[id] != nil }
    }

    @ViewBuilder private func rows(under exchange: AppModel.Exchange) -> some View {
        if !exchange.pasted {
            // A screen of Inglenook's own that does this, if the question asks for one.
            AskShortcutRow(question: exchange.question)
        }
        if let weather = exchange.weather { WeatherTurnRows(exchange: exchange, turn: weather, disabled: thinking) }
        if let web = exchange.web {
            // Results, or Yes and Skip while web search waits for an answer.
            WebTurnRows(exchange: exchange, turn: web, disabled: thinking)
        }
        if let result = exchange.result {
            // By position: the same message can come back twice, such as two unusable facts.
            ForEach(Array(result.done.enumerated()), id: \.offset) { Label($0.element, systemImage: "checkmark.circle") }
            // Made without asking, because the user chose "Allow and tell me".
            ForEach(result.doneForYou) { DoneForYouRow(item: $0) }
            // What `ActionValidator` refused (rule 4), with the screen that changes the grant.
            ForEach(Array(result.refused.enumerated()), id: \.offset) { refusal in
                RefusedChangeRow(reason: refusal.element, source: result.refusedSources[refusal.offset])
            }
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
                    .id(item.id)
                } else if let outcome = outcomes[id] {
                    Label(outcome, systemImage: "checkmark.circle")
                }
            }
            // Web search is on, and the brain answered: the same question can go to the web instead.
            if exchange.web == nil, !exchange.pasted, model.vault.webSearchOn, exchange.id == model.exchanges.last?.id {
                Button("Search the web") { Task { await model.searchWeb(for: exchange) } }
                    .disabled(thinking)
            }
            if result.proposedSkills > 0 {
                Text("\(result.proposedSkills) new skill\(result.proposedSkills == 1 ? "" : "s") proposed. Review in Settings, Skills.")
            }
        } else if exchange.error != nil {
            if exchange.stoppedByShield {
                // Back in the field, to change and send again. There is no way to send it as it is.
                Button("Change the words") {
                    question = exchange.question
                    typing = true
                }
                .disabled(thinking)
            }
            // Never switched without asking: each other brain set up, one tap each.
            ForEach(exchange.alternatives, id: \.self) { brain in
                Button("Ask \(brain.kind.noun) instead") {
                    Task { await model.retry(exchange, with: brain) }
                }
                .disabled(thinking)
            }
        }
    }

    /// Brings up the newest thing to read or tap. A change waiting under the last answer comes to
    /// the foot of the screen with its Confirm and Skip, just above the field: at the largest text
    /// sizes the true end of the thread is a screen of footer, with Confirm out of sight above it.
    /// With nothing waiting there, it is the end of the thread.
    private func scrollToNewest(_ proxy: ScrollViewProxy) {
        let waiting = model.exchanges.last?.result?.proposed.last { id in model.pending.contains { $0.id == id } }
        if let waiting {
            proxy.scrollTo(waiting, anchor: .bottom)
        } else {
            proxy.scrollTo("end", anchor: .bottom)
        }
    }

    private func send() {
        let text = question
        guard !thinking, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        question = ""
        // The keyboard goes, so the answer and its Confirm and Skip are not behind it.
        typing = false
        sendUnlessDistressed(text) { Task { await model.say(text) } }
    }

    /// Sends, unless `DistressCheck` spots the words: then the card shows, and sends only if the
    /// person taps Send it anyway. Plain code on the device; nothing about it is kept or sent.
    private func sendUnlessDistressed(_ words: String, send: @escaping () -> Void) {
        if let card = DistressCardRequest.holding(words, send: send) {
            distressCard = card
        } else {
            send()
        }
    }
}

/// A turn's words in a bubble: yours on the trailing side on the tile wash, Inglenook's on the
/// leading side on the card colour. Both fills are opaque and the words are the label colour, so
/// they pass the contrast audit in light and dark. Accessibility modifiers go on the content, inside
/// the fill, so an element's frame is the words and not the row.
struct Bubble<Content: View>: View {
    enum Side { case you, inglenook }
    let side: Side
    @ViewBuilder let content: Content
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        content
            .foregroundStyle(Color.primary)
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .background(side == .you ? Brand.tileWash : Surface.bubble, in: .rect(cornerRadius: 18))
            // The far side stays clear, which is what says whose words they are. At the
            // accessibility sizes the gap narrows, so a long word still fits on a line.
            .padding(side == .you ? .leading : .trailing, typeSize.isAccessibilitySize ? 20 : 48)
            .frame(maxWidth: .infinity, alignment: side == .you ? .trailing : .leading)
            .bubbleRow()
    }
}

extension View {
    /// A row of the thread with no card behind it and no line under it, so a bubble sits on the page.
    func bubbleRow() -> some View {
        listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
            .listRowInsets(EdgeInsets(top: 3, leading: 0, bottom: 3, trailing: 0))
    }
}

extension Surface {
    /// The fill of an answer's bubble. On iPhone and iPad the thread is a grouped list, so it is
    /// the card colour on the page colour. A Mac's list sits on the card colour itself, so there
    /// it is the system's opaque grey for an unemphasised selection.
    static var bubble: Color {
        #if os(iOS)
        card
        #else
        Color(nsColor: .unemphasizedSelectedContentBackgroundColor)
        #endif
    }
}

/// Who answered a turn, in words: under the bubble, and in what VoiceOver says for it. The name is
/// always Inglenook's or Claude's own, never the brain's in place of Inglenook's (AGENTS.md, The name).
@MainActor
enum AskAttribution {
    /// Under the bubble, in the boundary badge: "Claude (Anthropic)", with the feature first when
    /// it wasn't Ask. With no brain, a line of its own.
    static func written(_ exchange: AppModel.Exchange) -> String {
        guard let brain = exchange.brain else {
            return exchange.pasted ? "Claude's answer, pasted by you. Read on this device." : "Answered by Inglenook"
        }
        let name = brain.kind.noun
        return exchange.feature == .ask ? name : "\(exchange.feature.name), \(name)"
    }

    /// For VoiceOver, before the reply: "Inglenook answered, by Claude (Anthropic)".
    static func spoken(_ exchange: AppModel.Exchange) -> String {
        if exchange.pasted { return "Claude answered, pasted by you" }
        guard exchange.weather == nil, let brain = exchange.brain else { return "Inglenook answered" }
        return "Inglenook answered, by \(brain.kind.noun)"
    }
}

/// A change `ActionValidator` refused, under the answer that proposed it: what wasn't done and,
/// when a grant is why, a way straight to the screen that changes it. Opening that screen changes
/// nothing by itself: the person sets the grant, and the brain's next proposal is checked against
/// it as always (rule 4).
struct RefusedChangeRow: View {
    @Environment(AppModel.self) private var model
    let reason: String
    let source: ConnectorID?

    var body: some View {
        Label(RefusedChangeWords.row(reason: reason, source: source, policy: model.vault.policy), systemImage: "nosign")
        if let source {
            let manifest = ConnectorManifest.manifest(for: source)
            NavigationLink("Change \(manifest.name) in Settings") { ConnectorView(manifest: manifest) }
        }
    }
}

/// "Thinking…" with its spinner beside the word, as a row reads, not stacked over it.
struct ThinkingRow: View {
    /// What is being done, such as "Checking Apple Weather…" (`AskStep`).
    var words: String?

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            Text(words ?? AskStep.thinking.words)
                .fixedSize(horizontal: false, vertical: true)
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
