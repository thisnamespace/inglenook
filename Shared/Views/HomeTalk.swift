import InglenookCore
import SwiftUI

// Talking from the home screen (Michael, 29 Dec 2026: home "should be overview of what I need to see
// immediately with a talk to assistant button that starts listening, going to conversation should be a
// choice but not needed"). The answer comes up over the button, the day above it shows what it is about,
// and the conversation is there to open. Nothing here is a new way to a brain: what is said goes the way
// Ask's own Talk button sends it, through the same distress check, consent and shield.

/// Which turns were asked from home, so home shows their answers and doesn't open the conversation.
@MainActor
@Observable
final class HomeTalk {
    /// The next turn is one said here.
    var asking = false
    /// The turn whose answer is on show. Nil once it is put away.
    var shown: AppModel.Exchange.ID?
}

/// The foot of the day: the answer to what was just said, then Talk, and the way to the conversation.
struct HomeTalkBar: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    let talk: HomeTalk
    let openConversation: () -> Void
    /// Words held back by the distress card until the person chooses.
    @State private var distressCard: DistressCardRequest?

    private var name: String { model.vault.app.assistantName ?? AssistantName.standard }
    private var exchange: AppModel.Exchange? { model.exchanges.last.flatMap { $0.id == talk.shown ? $0 : nil } }

    var body: some View {
        VStack(spacing: 10) {
            if let exchange {
                HomeAnswerCard(exchange: exchange, openConversation: openConversation) { talk.shown = nil }
            }
            #if os(iOS)
            if HandsFreeCall.shared.isOn, HandsFreeCall.shared.speech.phase == .listening {
                let heard = HandsFreeCall.shared.speech.text
                Text(heard.isEmpty ? "Listening. Say what you need." : heard)
                    .foregroundStyle(heard.isEmpty ? Brand.inkMuted : Color.primary)
                    .lineLimit(3)
                    .truncationMode(.head)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("home-heard")
            }
            #endif
            HStack(spacing: 10) {
                mainButton
                Button(action: openConversation) {
                    Image(systemName: "bubble.left.and.text.bubble.right")
                        .font(.title3)
                        .foregroundStyle(Brand.tileInk)
                        .frame(width: 54, height: 50)
                        .background(Brand.tileWash, in: .rect(cornerRadius: 14))
                        .contentShape(.rect(cornerRadius: 14))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(model.exchanges.isEmpty ? "Type to \(name)" : "Open the conversation")
                .accessibilityIdentifier("home-conversation")
            }
        }
        .frame(maxWidth: 640)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
        .overlay(alignment: .top) { Divider() }
        .animation(.snappy, value: exchange?.id)
        .cloudConsentSheet(for: .ask, model: model)
        .sheet(item: $distressCard) { card in DistressCardView(carryOn: card.carryOn) }
        // Held words stay in memory only, and not past a lock.
        .onChange(of: model.state) { _, state in if state != .unlocked { distressCard = nil } }
        // VoiceOver hears a question go, and its answer or its failure come back.
        .onChange(of: lastTurn) { before, after in
            if let words = TurnAnnouncement.words(from: before, to: after) { AccessibilityNotification.Announcement(words).post() }
        }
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
        .onAppear { HandsFreeCall.shared.carryOn { said($0) } }
        #endif
    }

    private var lastTurn: TurnAnnouncement.Mark? {
        exchange.map { .init(id: $0.id, answered: $0.result != nil, failed: $0.error != nil) }
    }

    @ViewBuilder private var mainButton: some View {
        #if os(iOS)
        if model.brainAvailable {
            let on = HandsFreeCall.shared.isOn
            Button(on ? "Stop" : typeSize.isAccessibilitySize ? "Talk" : "Talk to \(name)", systemImage: on ? "stop.fill" : "waveform") {
                Task { if on { await HandsFreeCall.shared.end() } else { await begin() } }
            }
            .buttonStyle(CollectionFootButtonStyle(prominent: true))
            .disabled(HandsFreeCall.shared.speech.phase == .downloading)
            .accessibilityLabel(on ? "Stop listening" : "Talk to \(name)")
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
        talk.shown = nil
        await HandsFreeCall.shared.begin { said($0) }
    }

    /// What was said, once there is a pause.
    private func said(_ words: String) {
        // Ask's box writes what it hears into the question being typed. Said, it isn't being typed.
        if model.askDraft == words { model.askDraft = "" }
        let send: () -> Void = {
            talk.asking = true
            Task { await model.say(words, spoken: true) }
        }
        if let card = DistressCardRequest.holding(words, send: send) {
            distressCard = card
            AnswerSpeaker.shared.speak(DistressCard.aloud, voice: model.vault.voice, plainly: true)
        } else {
            send()
        }
    }
    #endif
}

/// The answer to what was just said: the question small, the answer, who gave it, and any change it
/// proposes with its own Confirm. Anything more it has, such as web results, is in the conversation.
private struct HomeAnswerCard: View {
    @Environment(AppModel.self) private var model
    let exchange: AppModel.Exchange
    let openConversation: () -> Void
    let close: () -> Void
    @State private var outcomes: [AppModel.PendingAction.ID: String] = [:]
    @State private var feedback: ConfirmFeedback?
    @State private var height: CGFloat = 0

    var body: some View {
        // As tall as its words, up to about a third of an iPhone, and then it scrolls.
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .top, spacing: 8) {
                    Text(exchange.question)
                        .font(.subheadline)
                        .foregroundStyle(Brand.inkMuted)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .accessibilityLabel("You asked: \(exchange.question)")
                    Button(action: close) {
                        Image(systemName: "xmark").font(.subheadline.weight(.semibold)).foregroundStyle(Brand.inkMuted)
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Put the answer away")
                }
                answer
            }
            .padding(14)
            .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .frame(height: min(max(height, 60), 300))
        .background(Surface.card, in: .rect(cornerRadius: 20))
        .sensoryFeedback(trigger: feedback) { _, feedback in feedback.map { $0.refused ? .warning : .success } }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("home-answer")
    }

    @ViewBuilder private var answer: some View {
        if let result = exchange.result {
            Text(result.reply.isEmpty ? "No answer." : result.reply)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
            // Which brain gave it, and whether the question left this device, as under every answer.
            if exchange.weather != nil || exchange.plainly {
                BoundaryBadge(leavesTo: result.sentTo)
            } else if exchange.brain != nil {
                BoundaryBadge(leavesTo: result.sentTo, by: AskAttribution.written(exchange))
            }
            if !result.removed.isEmpty { TakenOutLine(details: result.removed) }
            ForEach(result.proposed, id: \.self) { id in
                if let item = model.pending.first(where: { $0.id == id }) {
                    PendingRow(item: item, onResult: { message, refused in
                        feedback = ConfirmFeedback(refused: refused)
                        outcomes[id] = message
                    }, showsWaitingLabel: true)
                } else if let outcome = outcomes[id] {
                    Label(outcome, systemImage: "checkmark.circle")
                }
            }
            if hasMore(result) { more }
        } else if let error = exchange.error {
            Text("\(Image(systemName: "exclamationmark.octagon")) \(error)").fixedSize(horizontal: false, vertical: true)
            more
        } else if let partial = exchange.partial {
            Text(partial).fixedSize(horizontal: false, vertical: true)
            ThinkingRow(words: "Still writing")
        } else {
            ThinkingRow(words: model.askStep?.words)
        }
    }

    private var more: some View {
        Button("See more in the conversation", action: openConversation).font(.subheadline.weight(.semibold)).frame(minHeight: 44)
    }

    /// Rows only the conversation draws: what was done or refused, web results, weather's switch.
    private func hasMore(_ result: AppModel.AskResult) -> Bool {
        exchange.web != nil || exchange.weather?.isOff == true || !result.done.isEmpty || !result.doneForYou.isEmpty
            || !result.refused.isEmpty || result.proposedSkills > 0
    }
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
