import InglenookCore
import SwiftUI

// Talking from the home screen (Michael, 29 Dec 2026: home "should be overview of what I need to see
// immediately with a talk to assistant button that starts listening, going to conversation should be a
// choice but not needed", and then "it should just be a conversation, imagine user not likely even looking
// at it"). So it is all out loud: the answer is read out and not written here, and so is that something
// went wrong or waits for a tap. The conversation has the words, for whoever wants them. Nothing here is a
// new way to a brain: what is said goes the way Ask's own Talk button sends it, through the same distress
// check, consent and shield. You can talk over it (`Interruption`).

/// Whether the next turn is one said on the day, so that asking it doesn't open the conversation, and
/// words held back by the distress card until the person chooses.
@MainActor
@Observable
final class HomeTalk {
    @ObservationIgnored var asking = false
    var distressCard: DistressCardRequest?
}

/// What talking from the day may have to ask on the screen. It hangs from the whole day and not from the
/// button, which is under a screen opened from a tile while a conversation carries on.
struct HomeTalkSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Bindable var talk: HomeTalk

    func body(content: Content) -> some View {
        content
            .cloudConsentSheet(for: .ask, model: model)
            .background {
                // A view of its own: two sheets on one view get in each other's way.
                Color.clear.sheet(item: $talk.distressCard) { card in DistressCardView(carryOn: card.carryOn) }
            }
            // Held words stay in memory only, and not past a lock.
            .onChange(of: model.state) { _, state in if state != .unlocked { talk.distressCard = nil } }
    }
}

/// The foot of the day: Talk, which says how the conversation stands while there is one, and the way to
/// its words.
struct HomeTalkBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    let talk: HomeTalk
    let openConversation: () -> Void

    private var name: String { model.vault.app.assistantName ?? AssistantName.standard }

    var body: some View {
        HStack(spacing: 10) {
            mainButton
            Button(action: openConversation) {
                Image(systemName: "bubble.left.and.text.bubble.right")
                    .font(.title3)
                    .foregroundStyle(Brand.tileInk)
                    // Grows with the symbol, which is wider than the tile at the largest text.
                    .padding(.horizontal, typeSize.isAccessibilitySize ? 12 : 0)
                    .frame(minWidth: 54, minHeight: 50, maxHeight: typeSize.isAccessibilitySize ? .infinity : 50)
                    .background(Brand.tileWash, in: .rect(cornerRadius: 14))
                    .contentShape(.rect(cornerRadius: 14))
            }
            .buttonStyle(.plain)
            .accessibilityLabel(model.exchanges.isEmpty ? "Type to \(name)" : "Open the conversation")
            .accessibilityIdentifier("home-conversation")
        }
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 640)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
        .overlay(alignment: .top) { Divider() }
        #if os(iOS)
        .modifier(SpeechProblems(speech: HandsFreeCall.shared.speech) { await begin() })
        // From Siri's "Talk to Inglenook": start listening once Inglenook is unlocked and in front.
        .onChange(of: IntentInbox.shared.startTalking && scenePhase == .active, initial: true) { _, go in
            guard go else { return }
            IntentInbox.shared.startTalking = false
            guard model.brainAvailable else { return }
            Task { await begin() }
        }
        // A conversation begun on the other side of the screen carries on here, sent from here: the
        // distress card has to have somewhere to show.
        .onAppear {
            HandsFreeCall.shared.hasOwnButton = true
            HandsFreeCall.shared.carryOn { said($0) }
        }
        .onDisappear { HandsFreeCall.shared.hasOwnButton = false }
        // The one thing that needs the screen before there is an answer: said, or whoever isn't looking
        // would hear nothing at all.
        .onChange(of: model.consentRequest != nil) { _, asks in
            guard asks, HandsFreeCall.shared.isOn else { return }
            AnswerSpeaker.shared.wait("There's a question on the screen to answer first.", voice: model.vault.voice)
        }
        #endif
    }

    #if os(iOS)
    /// How the conversation stands, on the button itself: there is nothing else on screen to say it.
    private var standing: String {
        // What you said over it is kept, and goes when it has finished.
        if HandsFreeCall.shared.hasQueued { return "Got that" }
        if VoicePresence.shared.speaking { return "Speaking" }
        return HandsFreeCall.shared.answering ? "Thinking" : "Listening"
    }
    #endif

    @ViewBuilder private var mainButton: some View {
        #if os(iOS)
        if model.brainAvailable {
            let on = HandsFreeCall.shared.isOn, answering = HandsFreeCall.shared.answering
            Button(on ? standing : typeSize.isAccessibilitySize ? "Talk" : "Talk to \(name)", systemImage: on && !answering ? "stop.fill" : "waveform") {
                // While it thinks or speaks a tap stops it, as saying "stop" does. Talking over it doesn't:
                // that waits its turn. While it listens a tap ends the conversation.
                Task {
                    if answering { await HandsFreeCall.shared.interrupt() } else if on { await HandsFreeCall.shared.end() } else { await begin() }
                }
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .disabled(HandsFreeCall.shared.speech.phase == .downloading)
            .accessibilityLabel(answering ? "Interrupt" : on ? "Stop the conversation" : "Talk to \(name)")
            .accessibilityValue(on ? standing : "")
            .accessibilityHint(on ? "" : "Starts listening. A pause sends what you said, and the answer is read aloud")
            .accessibilityIdentifier("home-talk")
        } else {
            quickAdd
        }
        #else
        if model.brainAvailable {
            Button("Ask \(name)", systemImage: "bubble.left", action: openConversation)
                .buttonStyle(CollectionFootButtonStyle(prominent: true))
                .accessibilityIdentifier("home-talk")
        } else {
            quickAdd
        }
        #endif
    }

    /// No brain can run here, so there is nobody to talk to: a typed line still becomes an event (rule 12).
    private var quickAdd: some View {
        Button("Quick add", systemImage: "plus", action: openConversation)
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .accessibilityHint("Type an event, and Inglenook reads the date and time")
            .accessibilityIdentifier("home-talk")
    }

    #if os(iOS)
    private func begin() async {
        await HandsFreeCall.shared.begin { said($0) }
    }

    /// What was said, once there is a pause.
    private func said(_ words: String) {
        // Ask's box writes what it hears into the question being typed. Said, it isn't being typed.
        if model.askDraft == words { model.askDraft = "" }
        let send: () -> Void = {
            talk.asking = true
            model.sayAloud(words)
        }
        if let card = DistressCardRequest.holding(words, send: send) {
            talk.distressCard = card
            AnswerSpeaker.shared.speak(DistressCard.aloud, voice: model.vault.voice, plainly: true)
        } else {
            send()
        }
    }
    #endif
}

#if os(iOS)
/// Apple's speech model to download, and why the microphone can't listen: said wherever talking starts.
struct SpeechProblems: ViewModifier {
    let speech: SpeechInput
    /// What to start once the model has arrived.
    let retry: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content
            .alert("Download Apple's speech model?", isPresented: Binding(
                get: { speech.phase == .needsModel },
                set: { if !$0 { speech.dismissProblem() } }
            )) {
                Button("Download") { Task { await speech.downloadModel(); await retry() } }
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
}
#endif
