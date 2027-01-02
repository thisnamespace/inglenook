import InglenookCore
import SwiftUI

// The conversation. On Home it is beside the day or in its place, and Siri, a Shortcut, "Break this down" and the
// speaking mark all open it there. From the bar on any other tab it is a sheet over the page (`AskSheet`). With no
// brain it is Quick add (rule 12).

/// The conversation, whole: the thread or Quick add, and its toolbar. Home and the sheet over another screen
/// both show this and nothing else, so the two can't drift apart. The consent sheet and the distress card
/// are shown by whatever is in front (`HomeTalkSheets`).
struct AskPage: View {
    /// True in the sheet that opens over a page on another tab.
    let overAnotherScreen: Bool
    /// Whether the field takes the keyboard as it opens. Nil for the sheet's way, which does; the
    /// home screen's conversation (`ConversationHomeView`) doesn't.
    var focusesField: Bool? = nil
    /// The home screen has the assistant's name here, since it is the whole conversation and not a tab.
    var title = "Ask"
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var editor: EditorSeed?
    /// With no brain: what a typed line has just put on the shopping list.
    @State private var shopped: (words: String, made: AppModel.DoneForYou?)?

    /// With no brain: a letter or a photo to read, by plain code (rule 12).
    @State private var readsLetter = false
    @Environment(HomeTalk.self) private var talk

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
        .canBeTalkedTo(overAnotherScreen ? .over : .home)
        .environment(\.isInConversation, true)
        .navigationTitle(title)
        // Over a private chat, whatever is under it: that it is one, who answers and the way out.
        .modifier(PrivateChatMark())
        // Not in the sheet over another screen, which has Close there.
        .settingsWithinReach(!overAnotherScreen)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                // At the largest text sizes the name has no room in the box, so it is a symbol here.
                if typeSize.isAccessibilitySize { AskBrainMenu(symbolOnly: true) }
                if model.vault.app.keepConversations != .untilLock, model.privateChat == nil {
                    NavigationLink { PastConversationsView() } label: {
                        Label("Past conversations", systemImage: "clock.arrow.circlepath")
                    }
                }
                if model.privateChat == nil { AskTheOthersButton() }
                if !model.exchanges.isEmpty, model.privateChat == nil {
                    Button {
                        model.newConversation()
                    } label: {
                        Label("New conversation", systemImage: "square.and.pencil")
                    }
                }
                ConversationMenu()
            }
        }
        .sheet(item: $editor) { seed in
            EventEditorView(seed: seed).talksInFront()
        }
        // From Siri's "Add a family event". With a brain, it becomes a turn in the conversation and
        // the event waits for you to confirm. Without one, the form opens filled in by plain code.
        // Siri and the screens that hand a question over open Home, so the conversation there picks them up.
        .onChange(of: IntentInbox.shared.pendingPhrase, initial: true) { _, phrase in
            guard !overAnotherScreen, let phrase else { return }
            IntentInbox.shared.pendingPhrase = nil
            if model.brainAvailable {
                // Siri or a Shortcut wrote the phrase, so whatever it leads to waits for your Confirm.
                Task { await model.say("Add this to the calendar: \(phrase)", from: .handedOver, handedOver: true) }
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
            // The speaking mark brought the conversation forward: nothing to ask.
            if ask == .onlyOpens { return }
            if model.brainAvailable(for: ask.feature) {
                Task { await model.say(ask.prompt, from: .handedOver, feature: ask.feature, handedOver: true) }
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
            if talk && !canTalk {
                IntentInbox.shared.startTalking = false
                Task { await model.sayWhatWasAsked() }
            }
        }
    }

    // No AI model on this phone: a typed line still becomes an event, read by plain code.
    private var quickAddForm: some View {
        Form {
            Section {
                TextField("For example: Swimming Tuesday 5pm for Ella", text: questionBinding, axis: .vertical)
                    .lineLimit(2...6)
                    // As in the conversation's own box: pasted words may be someone else's (rule 4).
                    .onChange(of: question) { old, text in
                        if text.isEmpty {
                            model.askDraftPasted = false
                        } else if PasteGuess.isOn(isUITest: model.isUITest, arguments: ProcessInfo.processInfo.arguments),
                                  PasteGuess.isPasted(from: old, to: text, inputMode: keyboardInputMode()) {
                            model.askDraftPasted = true
                        }
                    }
                // Plenty is answered by plain code: what's on, what's for dinner, whether the school has emailed.
                if SpokenYes.readsAsQuestion(question) {
                    Button("Ask", action: askPlainly)
                        .accessibilityIdentifier("quick-add-ask")
                }
                if let shopping = HouseWords.shopping(question, book: model.vault.house) {
                    Button("Add to the shopping list") {
                        shopped = model.shopAsAsked(shopping)
                        question = ""
                    }
                    .accessibilityIdentifier("quick-add-shopping")
                } else {
                    Button("Add to calendar") { quickAdd(question) }
                        .disabled(question.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let shopped {
                    VStack(alignment: .leading, spacing: 6) {
                        Label(shopped.words, systemImage: "checkmark.circle")
                        if let made = shopped.made {
                            UndoAddedButton(item: made).id(made.id)
                        }
                    }
                }
                if model.captureOn {
                    Button("Read a letter or photo") { readsLetter = true }
                        .accessibilityIdentifier("quick-add-letter")
                }
                // The brain's own screen, from here, in place of a trip through Settings.
                NavigationLink("Choose another AI") { BrainSettingsView() }
            } header: {
                SectionHeader("Quick add")
            } footer: {
                FooterText("This \(AppModel.familyDeviceKind) can't run Apple's on-device AI, so Inglenook reads the date and time itself and shows you the event to check before it's added. \u{201C}Add milk to the shopping list\u{201D} goes straight on the list. Ask \u{201C}What's on tomorrow?\u{201D} and it answers what it can by itself. Another AI can answer more.")
            }
            .lookRows()
        }
        .lookPage()
        .sheet(isPresented: $readsLetter) { CaptureView().talksInFront() }
    }

    /// A question with no brain: it opens the conversation, where plain code answers it or says that it can't.
    private func askPlainly() {
        let text = question, pasted = model.askDraftPasted
        question = ""
        model.askDraftPasted = false
        putKeyboardAway()
        let send: () -> Void = { Task { await model.say(text, from: .reply, handedOver: pasted) } }
        if let card = DistressCardRequest.holding(text, send: send) { talk.distressCard = card } else { send() }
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
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Binding var question: String
    /// True in the sheet over another screen: the field takes the keyboard at once, so its button is
    /// one tap to typing. Not on Home, where the thread is what you came to read.
    var focusesOnAppear = false
    @State private var confirmed: [ChangeOutcome] = []
    /// What happened to each change confirmed or skipped under an answer.
    @State private var outcomes: [AppModel.PendingAction.ID: ChangeOutcome] = [:]
    /// An event under an answer, opened to read, and a reminder opened to change.
    @State private var viewing: FamilyEvent?
    @State private var editing: ReminderSeed?
    @State private var problem: String?
    /// Shared with the foot of every screen: words held back by the distress card are shown by whatever
    /// is in front, so they aren't lost if this thread has gone by the time they are said.
    @Environment(HomeTalk.self) private var talk
    /// Set after each Confirm: success when it ran, a warning when it was refused or failed.
    @State private var confirmFeedback: ConfirmFeedback?
    /// The answer whose badge was tapped, for what was sent.
    @State private var sentFor: AppModel.Exchange.ID?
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
    /// change waits for a tap, when Confirm and Skip are what the screen is asking for. Nor in a private
    /// chat, which the Claude app would keep.
    private var offersClaudeApp: Bool {
        guard let last = model.exchanges.last, model.pending.isEmpty, model.privateChat == nil else { return false }
        guard model.brain(for: .ask).kind.leavesDevice, !model.hasBrainOnYourKey else { return false }
        return last.brain?.kind != .onDevice && last.result?.staysHere != true
    }
    #endif

    var body: some View {
        let footer = AskFooter.words(model)
        ScrollViewReader { proxy in
            List {
                if model.privateChat != nil {
                    PrivateChatIntro()
                } else if model.exchanges.isEmpty {
                    PrivateEndedRow()
                    // The open conversation was just split, which leaves none open: what became of it, with Undo, comes first.
                    if model.splitDone != nil { SplitThreadRows() }
                    // Calendars or reminders that are off, said by Inglenook under the empty state
                    // with the switch in place (`SwitchOnInPlace.swift`). The footer goes last.
                    let off = Self.diarySources.filter { model.vault.whyOff($0) != nil }
                    Section {
                        // The arch, as on every empty screen, then somewhere to start.
                        EmptyState(title: "Ask about the week", systemImage: "bubble.left",
                                   message: "Then follow up: \u{201C}And Saturday?\u{201D}", tip: true)
                            .id("start")
                        // Somewhere to start, from what is switched on. Fixed text, sent like a typed question.
                        ForEach(AskStarters.questions(policy: model.vault.policy, using: model.vault.whatIUse), id: \.self) { starter in
                            Button(starter) {
                                Task { await model.say(starter) }
                            }
                            .disabled(thinking)
                        }
                        // And everyday ones, where Claude is there to answer them.
                        if model.picturesGoToClaude {
                            ForEach(EverydayQuestion.starters, id: \.self) { starter in
                                Button(starter) { model.sendFromBox(starter) }
                                    .disabled(thinking)
                            }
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

                if let left = model.leftBehind { LeftBehindRows(left: left, thinking: thinking) }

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
                        ForEach(Array(confirmed.enumerated()), id: \.offset) { NoticeRow($0.element) }
                        ForEach(waitingElsewhere) { item in
                            PendingRow(item: item) { message, refused in
                                confirmFeedback = ConfirmFeedback(refused: refused)
                                confirmed.append(ChangeOutcome(message, refused: refused))
                            }
                        }
                    } header: {
                        SectionHeader("Waiting for you")
                    }
                    .lookRows()
                }

                if !model.exchanges.isEmpty { PrivateEndedRow() }

                if !model.pickedUp.isEmpty, !thinking { PickedUpRows(found: model.pickedUp) }

                // Offered once, where the long one is, or where there is nothing else to read.
                if !thinking, model.exchanges.isEmpty ? model.splitDone == nil : model.splitOffer?.id == nil { SplitThreadRows() }

                if !model.exchanges.isEmpty {
                    // An answer has its badge, and what was sent is behind it (`AnswerBadge`). A turn that
                    // failed has no answer to put one on, so whether anything went is said here.
                    if model.exchanges.last?.error != nil {
                        Section {
                            EmptyView()
                        } footer: {
                            FooterText(footer.text)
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
            .showsWhatWasSent(for: $sentFor)
            // Here and not on the rows, which leave the list as it scrolls.
            .modifier(OpensAnswerRows(viewing: $viewing, editing: $editing))
            // Send puts the keyboard away. So does dragging the thread down, as in Messages.
            .scrollDismissesKeyboard(.interactively)
            // A chat keeps its end in view: when the Reply field grows a line, the keyboard comes
            // up or an answer grows, the list holds on to its foot, not its top. Holding the top
            // left the last message under the field, worst at the largest text sizes, where one
            // more line of the field is a fifth of the screen. Not before the first question, when
            // the suggestions read from the top.
            .defaultScrollAnchor(model.exchanges.isEmpty ? nil : .bottom, for: .sizeChanges)
            // A firm edge over the box, so the thread's last words don't read through its glass,
            // worst at the largest text sizes (shots, 28 Dec 2026). The header's is on the page.
            .scrollEdgeEffectStyle(.hard, for: .bottom)
            // A bar, not a plain inset: the thread fades out under it as it does under the tab bar,
            // so words scrolling past don't read through the glass and into the field.
            .safeAreaBar(edge: .bottom) {
                // The box floats over the thread on the system's glass, as the tab bar below it
                // does. The glass is the system's own: nothing here imitates it.
                VStack(alignment: .trailing, spacing: 8) {
                // Part of Extra support: type or say everything on your mind, then sort it into
                // tasks. In words, over the box, and only once there is something to sort: a
                // list symbol in the toolbar didn't say what it opened, and a word there sits on
                // glass and fails the contrast audit. Not over a question, which has no tasks in it: there it only
                // took room as the keyboard came up.
                if !SpokenYes.readsAsQuestion(question), model.brainAvailable(for: .breakDown), model.extraSupport.has(.breakDown),
                   let prompt = DayShaping.brainDump(question) {
                    Button {
                        let typed = question
                        question = ""
                        sendUnlessDistressed(typed) { Task { await model.say(prompt, from: .reply, feature: .breakDown, handedOver: true) } }
                    } label: {
                        Label("Sort into tasks", systemImage: "list.bullet")
                    }
                    // Solid, not glass or a tint, for the contrast audit.
                    .buttonStyle(.tile)
                    .buttonBorderShape(.capsule)
                    .accessibilityHint("Turns what you have typed into separate tasks for you to confirm")
                }
                StopReadingButton()
                AskBox(question: $question, typing: $typing,
                       placeholder: model.askSubject != nil ? "Ask about it" : model.exchanges.isEmpty ? "What's on this week?" : "Reply",
                       thinking: thinking, send: send) { words in
                    sendUnlessDistressed(words, spoken: true) { model.sayAloud(words) }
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
                withAnimation { scrollToNewest(proxy) }
            }
            // A new conversation of one question can take the place of another of one. One put away leaves the list
            // where it was, so what comes in its place is brought up too, such as how a private chat ended.
            .onChange(of: model.exchanges.first?.id) { _, _ in
                confirmed = []
                withAnimation { scrollToNewest(proxy) }
            }
            .onChange(of: thinking) { _, _ in
                withAnimation { scrollToNewest(proxy) }
            }
            // A past conversation split from here changes nothing else on the screen.
            .onChange(of: model.splitDone) { _, done in
                if done != nil { withAnimation { scrollToNewest(proxy) } }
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
                if isTyping, model.brain(for: .ask).kind == .onDevice { OnDeviceBrain.prewarm() }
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
                VStack(alignment: .leading, spacing: 4) {
                    Text(exchange.question)
                        .accessibilityLabel("You asked: \(exchange.question)")
                    if let attached = exchange.attached {
                        Label(attached, systemImage: "paperclip")
                            .font(.footnote)
                    }
                }
                .contextMenu {
                    Button("Change and ask again", systemImage: "pencil") {
                        // Pasted words stay marked as pasted, so what they ask to change waits for a tap (rule 4).
                        question = exchange.instruction ?? exchange.question
                        model.askDraftPasted = exchange.handedOver
                        typing = true
                    }
                    .disabled(thinking)
                    Button("Copy", systemImage: "doc.on.doc") { Clipboard.copy(exchange.question) }
                }
            }
        }
        if let result = exchange.result {
            let reply = result.reply.isEmpty ? "No answer." : result.reply
            Bubble(side: .inglenook) {
                if exchange.everyday != nil {
                    AnswerView(text: reply, spoken: AskAttribution.spoken(exchange))
                        .modifier(AnswerMenu(exchange: exchange, reply: reply))
                } else {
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
                    .modifier(AnswerMenu(exchange: exchange, reply: reply))
                }
            }
            .id(Self.answerRow(exchange.id))
            // Under every answer, once: which brain gave it, and whether the question left this
            // device. The badge names the brain, so no line above it says so again. A tap on it says what
            // was sent, what was swapped for labels first and what is kept.
            // An answer pasted back from the Claude app was read here by plain code, so it has no badge.
            Group {
                if exchange.weather != nil || exchange.plainly || exchange.brain != nil {
                    AnswerBadge(exchange: exchange, result: result) { sentFor = exchange.id }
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
            // Once a day, quietly, when most of today's share is used.
            if let note = exchange.costNote {
                Text(note)
                    .font(.footnote)
                    .foregroundStyle(Brand.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .bubbleRow()
                    .accessibilityIdentifier("cost-note")
            }
        } else if let error = exchange.error {
            Bubble(side: .inglenook) {
                // One text with the symbol inline, so a reason of two lines or more wraps as a whole.
                VStack(alignment: .leading, spacing: 4) {
                    Text("\(Image(systemName: "exclamationmark.octagon")) \(error)")
                        .fixedSize(horizontal: false, vertical: true)
                    WayThereButton(error)
                }
            }
        } else if let partial = exchange.partial {
            // The answer so far, as it is written. VoiceOver hears the whole of it once it is here.
            Bubble(side: .inglenook) {
                VStack(alignment: .leading, spacing: 8) {
                    if exchange.everyday != nil {
                        AnswerView(text: partial)
                    } else {
                        Text(partial)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ThinkingRow(words: exchange.everyday != nil ? lookingUp ?? "Still writing" : "Still writing", saysWhenSlow: false)
                }
            }
        } else {
            Bubble(side: .inglenook) { ThinkingRow(words: model.askStep?.words) }
        }
    }

    /// What Claude is searching for or reading, while it is.
    private var lookingUp: String? {
        switch model.askStep {
        case .searchingFor?, .reading?: model.askStep?.words
        default: nil
        }
    }

    /// The sources Ask answers about the week from, which it says when they are off.
    static let diarySources: [ConnectorID] = [.calendar, .reminders]

    /// The sources an answered question was about that Inglenook may not read. Said once, under the
    /// latest answer about each, and not where the answer's refused change already names the source.
    private func unseen(by exchange: AppModel.Exchange) -> [ConnectorID] {
        guard !exchange.pasted, exchange.everyday == nil, let result = exchange.result else { return [] }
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
        guard !exchange.pasted, exchange.everyday == nil, exchange.result != nil else { return [] }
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
        if exchange.waitsForYes { return model.sendCheck(under: exchange) != nil }
        if model.keepOffer == exchange.id { return true }
        if !exchange.pasted, exchange.everyday == nil, exchange.calendarCheck == nil, let shortcut = AskShortcut.match(exchange.question),
           shortcut.isAvailable(policy: model.vault.policy) { return true }
        if !exchange.pasted, exchange.everyday == nil, FreeTimeRow.offered(in: exchange, model: model) || FreeTimeRow.time(of: exchange, model: model) != nil { return true }
        guard let result = exchange.result else {
            return exchange.error != nil && (!exchange.alternatives.isEmpty || exchange.stoppedByShield || exchange.offersOwnKey)
        }
        if model.helpTurn?.turn == exchange.id || model.subjectNotTold(in: exchange) != nil { return true }
        if exchange.document != nil { return true }
        if result.pastShown != nil { return true }
        if let everyday = exchange.everyday, !everyday.sources.isEmpty || everyday.offersWebSearch { return true }
        if let weather = exchange.weather, weather.isOff || weather.offersHome || result.sentTo == ConnectorManifest.appleWeatherDestination { return true }
        if let web = exchange.web, web.waits || web.isHeldBack || !web.results.isEmpty || web.answer != nil { return true }
        if exchange.collection != nil || (exchange.firsts ?? .plain) != .plain || exchange.nextWeek?.hasRows == true
            || (exchange.stories ?? .plain) != .plain { return true }
        if (exchange.books ?? .plain) != .plain { return true }
        if exchange.news?.hasRows == true { return true }
        if exchange.ways?.hasRows == true { return true }
        if let eat = exchange.eat { return exchange.id == model.exchanges.last?.id && (eat.isOpen || eat.chosen != nil) }
        if let check = exchange.calendarCheck { return CalendarCheckRows.hasAny(check) }
        if model.homeAbilitySession.turns[exchange.id] != nil { return true }
        if exchange.cost != nil { return exchange.id == model.exchanges.last?.id }
        if exchange.web == nil, exchange.everyday == nil, !exchange.pasted, model.vault.webSearchOn, exchange.id == model.exchanges.last?.id { return true }
        if StrongerRows.hasAny(exchange, model: model) { return true }
        return !result.done.isEmpty || !result.doneForYou.isEmpty || !result.refused.isEmpty || !result.mentions.isEmpty
            || result.skillLine != nil
            || result.proposed.contains { id in model.pending.contains { $0.id == id } || outcomes[id] != nil }
    }

    @ViewBuilder private func rows(under exchange: AppModel.Exchange) -> some View {
        // Waiting at a spending limit: only the ways on, and only under the last question.
        if exchange.waitsForYes {
            if let check = model.sendCheck(under: exchange) { EverydayCheckRows(check: check) }
        } else if let cost = exchange.cost {
            CostTurnRows(exchange: exchange, turn: cost, disabled: thinking)
        } else {
            answerRows(under: exchange)
        }
    }

    @ViewBuilder private func answerRows(under exchange: AppModel.Exchange) -> some View {
        if model.keepOffer == exchange.id { PrivateKeepRows(turn: exchange.id, disabled: thinking) }
        if !exchange.pasted, exchange.everyday == nil {
            // A screen of Inglenook's own that does this, if the question asks for one. A look through the
            // calendar offers Tidy itself, and only when it has something to do there.
            if exchange.calendarCheck == nil { AskShortcutRow(question: exchange.question) }
            FreeTimeRow(exchange: exchange)
        }
        AskAboutTurnRows(exchange: exchange, disabled: thinking)
        if let weather = exchange.weather { WeatherTurnRows(exchange: exchange, turn: weather, disabled: thinking) }
        if let web = exchange.web {
            // Results, or Yes and Skip while web search waits for an answer.
            WebTurnRows(exchange: exchange, turn: web, disabled: thinking)
        }
        if let firsts = exchange.firsts { FirstsTurnRows(turn: firsts) }
        if let nextWeek = exchange.nextWeek { NextWeekTurnRows(turn: nextWeek) }
        if let books = exchange.books { BooksTurnRows(turn: books) }
        if let past = exchange.result?.pastShown { PastFoundRow(past: past) }
        if let stories = exchange.stories { StoryTurnRows(turn: stories) }
        if let document = exchange.document { DocumentTurnRows(turn: document) }
        if let ways = exchange.ways { WayTurnRows(turn: ways) }
        if let collection = exchange.collection { CollectionTurnRows(exchange: exchange, turn: collection, disabled: thinking) }
        if let check = exchange.calendarCheck { CalendarCheckRows(turn: check) }
        if let news = exchange.news { NewsTurnRows(turn: news) }
        if let eat = exchange.eat { EatTurnRows(exchange: exchange, turn: eat, disabled: thinking) }
        // What the family's own home answered, with its pictures, or a change waiting for a tap.
        HomeTurnRows(turnID: exchange.id, isInConversation: true)
        if let everyday = exchange.everyday, exchange.result != nil {
            EverydaySourceRows(turn: everyday, isLatest: exchange.id == model.exchanges.last?.id)
        }
        if let result = exchange.result {
            // By position: the same message can come back twice, such as two unusable facts.
            ForEach(Array(result.done.enumerated()), id: \.offset) { Label($0.element, systemImage: "checkmark.circle") }
            // Made without asking, because the user chose "Allow and tell me".
            // Asked for, or said yes to: the answer says it already, so only Undo is here.
            ForEach(result.doneForYou) { DoneForYouRow(item: $0, saysWhat: !$0.byWord || result.doneForYou.count > 1) }
            // What `ActionValidator` refused (rule 4), with the screen that changes the grant.
            ForEach(Array(result.refused.enumerated()), id: \.offset) { refusal in
                RefusedChangeRow(reason: refusal.element, source: result.refusedSources[refusal.offset])
            }
            // The events, reminders and facts the answer is about, drawn from Inglenook's own data.
            ForEach(result.mentions) { item in
                MentionedItemRow(item: item, onOpen: { viewing = $0 }, onEdit: { editing = ReminderSeed(existing: $0) }) { problem = $0 }
            }
            // The changes this answer proposed, waiting here for Confirm or Skip.
            ForEach(result.proposed, id: \.self) { id in
                if let item = model.pending.first(where: { $0.id == id }) {
                    PendingRow(item: item, onResult: { message, refused in
                        confirmFeedback = ConfirmFeedback(refused: refused)
                        outcomes[id] = ChangeOutcome(message, refused: refused)
                    }, showsWaitingLabel: true)
                    .id(item.id)
                } else if let outcome = outcomes[id] {
                    NoticeRow(outcome)
                }
            }
            // The same question to the next model up, where one was chosen for it.
            if exchange.document == nil { StrongerRows(exchange: exchange, disabled: thinking) }
            // Something out of sight that this was about, offered once, or the way to change what is used.
            if let help = model.helpTurn, help.turn == exchange.id { HelpTurnRows(turn: help) }
            // Web search is on, and the brain answered: the same question can go to the web instead.
            if exchange.web == nil, exchange.collection == nil, exchange.calendarCheck == nil, exchange.eat == nil, exchange.news == nil, exchange.everyday == nil, exchange.document == nil, exchange.result?.staysHere != true, !exchange.pasted, model.vault.webSearchOn, exchange.id == model.exchanges.last?.id {
                Button("Search the web") { Task { await model.searchWeb(for: exchange) } }
                    .disabled(thinking)
            }
            if let line = result.skillLine {
                Text(line)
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
            if exchange.offersOwnKey {
                // Their own money, so only ever by this tap.
                Button("Use my own key") { model.answering { await model.useOwnKey(for: exchange) } }
                    .accessibilityHint("Asks it again. What it costs is yours")
                    .accessibilityIdentifier("use-own-key")
                    .disabled(thinking)
            }
            // Never switched without asking: each other brain set up, one tap each.
            ForEach(exchange.alternatives, id: \.self) { brain in
                Button("Ask \(brain.kind.noun) instead") {
                    model.answering { await model.retry(exchange, with: brain) }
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
        // How a private chat ended is read first. With nothing asked yet there is no end to go to, and it reads from the top.
        if model.privateChat == nil, model.privateEnded != nil {
            return proxy.scrollTo(PrivateEndedRow.top, anchor: model.exchanges.isEmpty ? .top : .center)
        }
        guard let last = model.exchanges.last else {
            return proxy.scrollTo(model.splitDone == nil ? "start" : SplitThreadRows.done, anchor: .top)
        }
        let waiting = last.result?.proposed.last { id in model.pending.contains { $0.id == id } }
        if let waiting {
            proxy.scrollTo(waiting, anchor: .bottom)
        } else if last.eat?.isOpen == true || model.helpTurn?.turn == last.id {
            // Dinners to choose from, or an offer to add something, are more than a small screen holds: the answer over them
            // is read first. Where it all fits, this is the end of the thread as well.
            proxy.scrollTo(Self.answerRow(last.id), anchor: .top)
        } else {
            proxy.scrollTo("end", anchor: .bottom)
        }
    }

    /// An answer's bubble, to scroll to.
    private static func answerRow(_ id: AppModel.Exchange.ID) -> String { "answer-\(id)" }

    private func send() {
        let text = question
        let files = model.askFiles
        guard !thinking, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || files.hasUnsent else { return }
        // Something attached that isn't checked, or has nowhere to go, holds the lot.
        guard !files.hasUnsent || (!files.isStopped && model.picturesGoToClaude) else { return }
        // Pasted words go as handed over, like a capture: amounts out, changes wait (answer 109).
        let pasted = model.askDraftPasted
        question = ""
        model.askDraftPasted = false
        sendUnlessDistressed(text) { model.sendFromBox(text, handedOver: pasted) }
    }

    /// Sends, unless `DistressCheck` spots the words: clear words about wanting to die, self-harm or not
    /// being safe. Then the calm card shows (`HomeTalkSheets`), and they go to a brain only if the
    /// person taps Send it anyway. Plain code on the device; nothing about it is kept or sent.
    private func sendUnlessDistressed(_ words: String, spoken: Bool = false, send: @escaping () -> Void) {
        // The keyboard goes, so that the answer, its Confirm and Skip and the tabs are not behind it. Asked of the
        // system as well: letting go of the field alone left it up at times (30 Dec 2026).
        if !spoken {
            typing = false
            putKeyboardAway()
        }
        if let card = DistressCardRequest.holding(words, send: send) {
            talk.distressCard = card
            if spoken { AnswerSpeaker.shared.speak(DistressCard.aloud, voice: model.vault.voice, plainly: true) }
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
        // The model by its own name, on the user's own key: "Claude (Anthropic), Sonnet 5.6".
        let name = [brain.kind.noun, SizeWords.badge(exchange.result?.usage?.model ?? brain.model, brain.kind)].compactMap { $0 }.joined(separator: ", ")
        return exchange.feature == .ask ? name : "\(exchange.feature.name), \(name)"
    }

    /// True when no brain answered: plain code here did, or Apple Weather. A turn put back after a lock has
    /// only where it went to go by.
    static func hasNoBrain(_ exchange: AppModel.Exchange) -> Bool {
        if exchange.weather != nil || exchange.plainly { return true }
        guard let brain = exchange.brain, let result = exchange.result else { return false }
        return result.sentTo == ConnectorManifest.appleWeatherDestination || result.sentTo == BBCNews.host || (result.sentTo == nil && brain.kind.leavesDevice)
    }

    /// For VoiceOver, before the reply: "Inglenook answered, by Claude (Anthropic)".
    static func spoken(_ exchange: AppModel.Exchange) -> String {
        if exchange.pasted { return "Claude answered, pasted by you" }
        guard !hasNoBrain(exchange), let brain = exchange.brain else { return "Inglenook answered" }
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

/// "Thinking…" with its spinner beside the word, as a row reads, not stacked over it. A long wait is said in words.
struct ThinkingRow: View {
    /// What is being done, such as "Checking Apple Weather…" (`AskStep`).
    var words: String?
    /// Off where the answer is already on screen as it is written.
    var saysWhenSlow = true
    @State private var isSlow = false

    var body: some View {
        HStack(spacing: 8) {
            ProgressView()
            VStack(alignment: .leading, spacing: 4) {
                Text(words ?? AskStep.thinking.words)
                    .fixedSize(horizontal: false, vertical: true)
                if isSlow {
                    Text(AskStep.slow)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .task {
            guard saysWhenSlow else { return }
            try? await Task.sleep(for: AskStep.slowAfter)
            guard !Task.isCancelled else { return }
            isSlow = true
            AccessibilityNotification.Announcement(AskStep.slow).post()
        }
    }
}

/// What a tap on a row under an answer opens: the event to read, or the reminder to change.
private struct OpensAnswerRows: ViewModifier {
    @Binding var viewing: FamilyEvent?
    @Binding var editing: ReminderSeed?

    func body(content: Content) -> some View {
        content
            // The box is at the foot, where a deleted event's Undo would go, so Delete is left to Calendar.
            .opensEvents($viewing, mayDelete: false)
            .sheet(item: $editing) { seed in ReminderEditorView(seed: seed).talksInFront() }
    }
}

/// One event, reminder or fact an answer talks about. Events and reminders are the real rows from
/// Today and To do, found by id in what Inglenook has read, so the brain can't make one up or
/// change how it reads; anything else shows its title and time as Inglenook read them.
struct MentionedItemRow: View {
    @Environment(AppModel.self) private var model
    let item: ContextItem
    let onOpen: (FamilyEvent) -> Void
    let onEdit: (FamilyReminder) -> Void
    let onError: (String) -> Void

    var body: some View {
        if item.source == .calendar, let event = model.events.first(where: { $0.id == item.id }) {
            // The row says any clash itself, in words.
            EventRow(event: event, showsDay: true, onOpen: { onOpen(event) })
        } else if item.source == .reminders, let reminder = model.reminders.first(where: { $0.id == item.id }) {
            ReminderRow(reminder: reminder, onEdit: { onEdit(reminder) }, onError: onError)
        } else if item.source == .calendar {
            // On a day outside the week Inglenook holds: read as it is opened.
            Button {
                if let event = model.eventToOpen(id: item.id) { onOpen(event) } else { onError("That event is no longer there.") }
            } label: {
                plain.contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens it")
        } else {
            plain
        }
    }

    private var plain: some View {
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

    private var symbol: String {
        switch item.source {
        case .calendar: "calendar"
        case .reminders: "checklist"
        case .memory: "brain"
        default: "doc.text"
        }
    }
}

/// A change Inglenook made without asking, or one the person asked for in words, with Undo for
/// `AppModel.undoWindow`.
struct DoneForYouRow: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.DoneForYou
    /// False where the answer above has just said what it is.
    var saysWhat = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            // Always something on the row: once Undo has gone, what it was.
            if saysWhat || !(model.canUndo(item) || model.undone.contains(item.id)) {
                Label(item.byWord ? item.summary : "Done without asking: \(item.summary)", systemImage: "checkmark.circle")
            }
            UndoAddedButton(item: item)
        }
    }
}

/// Undo for one change just made, then what came of it.
struct UndoAddedButton: View {
    @Environment(AppModel.self) private var model
    let item: AppModel.DoneForYou
    @State private var outcome: String?

    var body: some View {
        if let outcome {
            Text(outcome).font(.footnote)
        } else if model.canUndo(item) {
            Button("Undo") {
                Task { outcome = await model.undo(item) }
            }
            .buttonStyle(.bordered)
        } else if model.undone.contains(item.id) {
            // Undone in words, or from another screen.
            Text("Undone.").font(.footnote)
        }
    }
}
