import InglenookCore
import SwiftUI

/// Where you ask, at the foot of the conversation: one tall box with your words on top and
/// everything you can do in a row under them (Michael, 27 Dec 2026: the one-line field felt too
/// small). Adding something, who answers, dictating, talking, then Send. It grows with what you
/// type, and it is the system's glass, with solid buttons so that each passes the contrast audit.
struct AskBox: View {
    @Environment(AppModel.self) private var model
    @Binding var question: String
    var typing: FocusState<Bool>.Binding
    let placeholder: String
    /// An answer is on its way, so nothing more can be sent yet.
    let thinking: Bool
    let send: () -> Void
    /// What you said in a spoken conversation, once you pause.
    let onSpoken: (String) -> Void
    @Environment(\.dynamicTypeSize) private var typeSize
    /// Shift-Return or Option-Return on a keyboard with keys: the new line about to arrive is wanted.
    @State private var newLineWanted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            AskAboutChip()
            AskFilesTray()
            TextField(placeholder, text: $question, axis: .vertical)
                // Fewer lines at the accessibility sizes, where five took most of the screen and
                // left the thread no room above the box. It scrolls inside itself past them.
                .lineLimit(typeSize.isAccessibilitySize ? 1...2 : 1...6)
                .focused(typing)
                .submitLabel(.send)
                // A keyboard with keys: Return sends, and with Shift or Option it starts a new line.
                .onKeyPress(keys: [.return], phases: .down) { press in
                    if !press.modifiers.isDisjoint(with: [.shift, .option]) {
                        newLineWanted = true
                        #if os(macOS)
                        question += "\n"
                        return .handled
                        #else
                        return .ignored
                        #endif
                    }
                    send()
                    return .handled
                }
                // A box that grows to several lines turns Return into a new line instead of
                // submitting, so a new line just typed is taken as Send (`ReturnToSend`).
                // Only in the field being typed in: the Ask tab and the sheet over
                // another screen share the draft, and one Return must send once.
                .onChange(of: question) { old, text in
                    // Words pasted in go like a capture (answer 109). Not what Dictate or Talk wrote, nor
                    // what the keyboard's own dictation did, when iOS says it was that.
                    if text.isEmpty {
                        model.askDraftPasted = false
                    } else if typing.wrappedValue, !spokenWords(text), looksForPastes,
                              PasteGuess.isPasted(from: old, to: text, inputMode: keyboardInputMode()) {
                        model.askDraftPasted = true
                    }
                    #if os(iOS)
                    HandsFreeCall.shared.boxChanged(to: text)
                    #endif
                    let wanted = newLineWanted
                    newLineWanted = false
                    guard !wanted, typing.wrappedValue, let words = ReturnToSend.words(from: old, to: text) else { return }
                    question = words
                    send()
                }
                .textFieldStyle(.plain)
                .padding(.horizontal, 18)
                .padding(.top, 14)
                .padding(.bottom, 6)
                // The space round the words is the box too: a tap there starts typing.
                .background {
                    Color.clear
                        .contentShape(Rectangle())
                        .onTapGesture { typing.wrappedValue = true }
                        .accessibilityHidden(true)
                }
            HStack(spacing: 0) {
                AskAddMenu()
                // At the largest text sizes the name has no room here, so it is in the toolbar.
                if !typeSize.isAccessibilitySize { AskBrainMenu(short: true) }
                Spacer(minLength: 4)
                #if os(iOS)
                VoiceButtons(text: $question, onSpoken: onSpoken)
                #endif
                sendButton
            }
            .padding(.horizontal, 6)
            .padding(.bottom, 6)
        }
        .glassEffect(.regular, in: .rect(cornerRadius: 28))
        .modifier(AskDrop())
        // It has Talk on it, and Stop reading over it.
        .isTalkControl()
        // The whole box, for a UI test to know what floats over the thread.
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("ask-box")
    }

    private var looksForPastes: Bool {
        PasteGuess.isOn(isUITest: model.isUITest, arguments: ProcessInfo.processInfo.arguments)
    }

    /// The box now holds what Dictate or Talk heard, which are your own words (answer 108).
    private func spokenWords(_ text: String) -> Bool {
        #if os(iOS)
        return HandsFreeCall.shared.wrote(text)
        #else
        return false
        #endif
    }

    // While it answers, Send is Stop. The next question can be typed meanwhile.
    @ViewBuilder private var sendButton: some View {
        if thinking {
            Button {
                model.stopAnswering()
            } label: {
                AskRoundLabel(fill: AnyShapeStyle(Color.accentColor)) {
                    Image(systemName: "stop.fill")
                        .foregroundStyle(Brand.onTile)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Stop answering")
            .accessibilityIdentifier("ask-stop")
        } else {
            Button(action: send) {
                AskRoundLabel(fill: canSend ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Color.secondary.opacity(0.25))) {
                    Image(systemName: "arrow.up")
                        .foregroundStyle(canSend ? Brand.onTile : Color.primary)
                }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Send")
            .accessibilityIdentifier("ask-send")
            .disabled(!canSend)
        }
    }

    private var canSend: Bool {
        // A picture alone may be sent, once it has been checked and there is somewhere for it to go.
        if model.askFiles.hasUnsent { return !model.askFiles.isStopped && model.picturesGoToClaude }
        return !question.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

/// A symbol in a solid circle, 36 points across and 44 to tap. It grows with the text up to 44, so
/// that four of them fit in a row on the narrowest iPhone at the largest sizes.
struct AskRoundLabel<Content: View>: View {
    var fill = AnyShapeStyle(Brand.tileWash)
    @ViewBuilder let content: Content
    @ScaledMetric(relativeTo: .body) private var side: CGFloat = 36
    @ScaledMetric(relativeTo: .body) private var symbol: CGFloat = 17

    var body: some View {
        content
            .font(.system(size: min(symbol, 24), weight: .medium))
            .frame(width: min(side, 44), height: min(side, 44))
            .background(fill, in: .circle)
            .frame(minWidth: 44, minHeight: 44)
            .contentShape(Rectangle())
    }
}

/// What you can add from the box: a picture or a file to ask about, which goes only when you send the question, or,
/// without asking a brain, an event, a reminder, or a letter or picture for Capture to read. Each of those opens the form it opens elsewhere, where Save is your own tap
/// (rule 4), and only what is switched on is offered.
private struct AskAddMenu: View {
    @Environment(AppModel.self) private var model
    @State private var opened: Adding?

    private enum Adding: Identifiable {
        case event(EditorSeed), reminder(ReminderSeed), capture
        var id: String {
            switch self {
            case .event(let seed): "event \(seed.id)"
            case .reminder(let seed): "reminder \(seed.id)"
            case .capture: "capture"
            }
        }
    }

    private var addsEvents: Bool { model.vault.policy.allows(.write, on: .calendar) }
    @State private var pick: AskPick?

    var body: some View {
        Menu {
            #if os(iOS)
            if PhotoTaker.canTake {
                Button("Take a photo", systemImage: "camera") { pick = .camera }
            }
            #endif
            Button("Choose photos", systemImage: "photo.on.rectangle") { pick = .photos }
            // A file is a page of writing, which a child's device never sends.
            if !model.picturesAreAChilds {
                Button("Choose a file", systemImage: "doc") { pick = .file }
            }
            if PastedPicture.isThere {
                Button("Paste picture", systemImage: "doc.on.clipboard") { pick = .paste }
            }
            if addsEvents || model.canWriteReminders || model.captureOn {
                Divider()
                if addsEvents {
                    Button("Add event", systemImage: "calendar.badge.plus") {
                        opened = .event(EditorSeed(draft: model.blankDraft()))
                    }
                }
                if model.canWriteReminders {
                    Button("Add reminder", systemImage: "checklist") { opened = .reminder(ReminderSeed()) }
                }
                if model.captureOn {
                    Button("Read a letter or photo", systemImage: "text.viewfinder") { opened = .capture }
                }
            }
        } label: {
            AskRoundLabel { Image(systemName: "plus") }
        }
        .menuIndicator(.hidden)
        .buttonStyle(.plain)
        .tint(.primary)
        .accessibilityLabel("Add")
        .accessibilityIdentifier("ask-add")
        .modifier(AskPickers(pick: $pick))
        .sheet(item: $opened) { adding in
            Group {
                switch adding {
                case .event(let seed): EventEditorView(seed: seed)
                case .reminder(let seed): ReminderEditorView(seed: seed)
                case .capture: CaptureView()
                }
            }
            .talksInFront()
        }
    }
}

#if os(iOS)
/// The two ways to use your voice. Dictate puts what you say in the box, for you to read and send.
/// Talk starts a hands-free conversation: a pause sends what you said, the answer is read aloud, and
/// Inglenook listens again. Both are `HandsFreeCall`, which holds the one microphone, so a
/// conversation carries on across tabs.
private struct VoiceButtons: View {
    @Binding var text: String
    /// Called with what you said once you pause.
    let onSpoken: (String) -> Void
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @Environment(HomeTalk.self) private var home

    private enum Use { case dictate, talk }

    private var call: HandsFreeCall { .shared }
    private var speech: SpeechInput { call.speech }

    private var talkTitle: String {
        switch speech.phase {
        case .listening where call.isOn: "Stop listening"
        case _ where call.isOn: "End conversation"
        case .downloading: "Cancel getting the speech model"
        default: "Talk"
        }
    }

    private var talkIcon: String {
        switch speech.phase {
        case .listening where call.isOn: "stop.fill"
        case _ where call.isOn: "waveform.slash"
        case .downloading: "xmark"
        default: "waveform"
        }
    }

    var body: some View {
        HStack(spacing: 0) {
            Button {
                Task {
                    if call.dictating { await call.end() } else { await begin(.dictate) }
                }
            } label: {
                AskRoundLabel(fill: fill(when: call.dictating)) {
                    Image(systemName: call.dictating ? "stop.fill" : "mic")
                        .foregroundStyle(call.dictating ? Brand.onTile : Color.primary)
                }
            }
            .accessibilityLabel(call.dictating ? "Stop dictating" : "Dictate")
            .accessibilityHint(call.dictating ? "" : "Types what you say, for you to send")
            .accessibilityIdentifier("ask-dictate")
            .disabled(speech.phase == .downloading)
            Button {
                // While Apple's speech model is on its way, a tap stops waiting for it.
                if speech.phase == .downloading { return speech.stopWaitingForModel() }
                Task {
                    if call.isOn { await call.end() } else { await begin(.talk, from: .reply) }
                }
            } label: {
                AskRoundLabel(fill: fill(when: call.isOn)) {
                    Image(systemName: talkIcon)
                        .foregroundStyle(call.isOn ? Brand.onTile : Color.primary)
                }
            }
            .accessibilityLabel(talkTitle)
            .accessibilityHint(call.isOn ? "" : "A conversation out loud: a pause sends what you said")
            .accessibilityIdentifier("ask-talk")
        }
        .buttonStyle(.plain)
        .onChange(of: speech.text) { _, heard in
            // Not while it answers: what is heard then may be its own voice.
            if call.isOn, !call.answering, speech.phase == .listening { text = heard }
        }
        // From Siri's "Talk to Inglenook": start listening once Inglenook is unlocked and in front.
        .onChange(of: IntentInbox.shared.startTalking && scenePhase == .active, initial: true) { _, go in
            // Looked at again: home's own button may have taken it in this same moment.
            guard go, IntentInbox.shared.startTalking else { return }
            IntentInbox.shared.startTalking = false
            Task {
                await begin(.talk, from: .talk)
                await model.sayWhatWasAsked()
            }
        }
        // A conversation begun on the home screen's day carries on here, sent from here.
        .onAppear { call.carryOn { talked($0) } }
    }

    private func fill(when on: Bool) -> AnyShapeStyle {
        on ? AnyShapeStyle(Color.accentColor) : AnyShapeStyle(Brand.tileWash)
    }

    /// - Parameter way: from the box, a reply to what is on screen. From Siri, a conversation of its own.
    private func begin(_ use: Use, from way: ThreadWay = .reply) async {
        // Whatever is in front offers Apple's speech model, and starts this again once it has arrived.
        home.startAgain = { await begin(use, from: way) }
        // The binding and the send outlive this tab being on screen, so the conversation goes on
        // from any tab.
        let text = $text
        switch use {
        case .dictate:
            await call.dictate(after: text.wrappedValue) { text.wrappedValue = $0 }
        case .talk:
            await call.begin(from: way) { talked($0) }
        }
    }

    private func talked(_ words: String) {
        text = ""
        onSpoken(words)
    }
}
#endif
