import InglenookCore
import SwiftUI

// Talking from the home screen (Michael, 29 Dec 2026: home "should be overview of what I need to see
// immediately with a talk to assistant button that starts listening, going to conversation should be a
// choice but not needed", and then "it should just be a conversation, imagine user not likely even looking
// at it"). So it is all out loud: the answer is read out and not written here, and so is that something
// went wrong or waits for a tap. The conversation has the words, for whoever wants them. Nothing here is a
// new way to a brain: what is said goes the way Ask's own Talk button sends it, through the same distress
// check, consent and shield. You can talk over it (`Interruption`).
// Every tab has the same bar, and so has every page inside one (`asksFromHere`).

/// One window's talking, shared by the foot of every screen in it and by the conversation: what was said,
/// the words held back by the distress card until the person chooses, and which sheet is in front to show
/// that card. In memory only, and gone with the window's screens as Inglenook locks.
@MainActor
@Observable
final class HomeTalk {
    /// What was last said to a foot's Talk button. It is answered out loud, so asking it doesn't open the
    /// conversation on home, whichever screen it was said on.
    @ObservationIgnored private var said: String?
    /// Words held back, whoever held them: `HomeTalkSheets` shows the card over whatever is in front.
    var distressCard: DistressCardRequest?
    /// The sheets that are up, and each bar or box with Talk on it, by the layer it is in. The sheet in
    /// front shows the card and the consent sheet, or with none the screens under them do. It also says
    /// which one control shows (`TalkControl`).
    var layers = TalkLayers()
    /// What to start once Apple's speech model has arrived. Set by whoever began.
    @ObservationIgnored var startAgain: (@MainActor () async -> Void)?

    func saying(_ words: String) {
        said = words.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Whether this question was said to a foot's Talk button, and not asked in the conversation.
    func wasSaid(_ question: String) -> Bool { said == question }
}

/// Keeps one window's `HomeTalk`, and shows what talking may have to ask. Over all the tabs, so it can
/// show whichever is in front, and over a screen opened from one while a conversation carries on.
struct TalksInThisWindow: ViewModifier {
    @State private var talk = HomeTalk()

    func body(content: Content) -> some View {
        content
            .modifier(HomeTalkSheets(isSheet: false))
            .environment(talk)
    }
}

extension View {
    /// For the content of a sheet that can be up while a conversation goes on. The screens underneath
    /// can't show the distress card or the consent sheet over it, so it shows them itself, and a bar that
    /// says how the conversation stands and ends it, while the sheet shows no Talk button of its own.
    /// Every sheet inside a tab has this (`TalksInFrontTests`).
    func talksInFront() -> some View {
        modifier(TalkBarInSheet()).modifier(HomeTalkSheets(isSheet: true)).canBeTalkedTo(.sheet(UUID()))
            // Its pages take their titles from the sheet's own, whichever tab it was opened on.
            .environment(\.pushesLargeTitles, false)
    }

    /// On a bar or a box that says how the conversation stands and stops it, so that while it is on screen
    /// the floating tile, or the sheet's bar, isn't there as well.
    func isTalkControl() -> some View { modifier(IsTalkControl()) }
}

extension EnvironmentValues {
    /// The sheet this is in, by its id in `HomeTalk.layers`. Nil in the screens under them.
    @Entry var talkSheet: UUID? = nil
}

private struct IsTalkControl: ViewModifier {
    @Environment(HomeTalk.self) private var talk
    @Environment(\.talkSheet) private var sheet
    @State private var id = UUID()

    func body(content: Content) -> some View {
        content
            .onAppear { talk.layers.ownCame(id, in: sheet) }
            .onDisappear { talk.layers.ownWent(id) }
    }
}

/// What talking and asking may have to show on the screen: the distress card, the consent sheet before a
/// first send, a message to look over and send, and why the microphone can't listen. Shown once, by whatever is in front: the last sheet
/// to come up that has this, or the screens under them all. As a sheet goes, the next one takes over, so
/// a card that is waiting is never lost with it.
private struct HomeTalkSheets: ViewModifier {
    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    let isSheet: Bool
    @State private var id = UUID()

    private var isInFront: Bool { isSheet ? talk.layers.sheets.last == id : talk.layers.sheets.isEmpty }

    func body(content: Content) -> some View {
        content
            .environment(\.talkSheet, isSheet ? id : nil)
            // Each on a view of its own: two sheets on one view get in each other's way.
            .background {
                Color.clear.cloudConsentSheet(for: .ask, model: model, when: isInFront)
            }
            .background {
                Color.clear.costStopSheet(model: model, when: isInFront)
            }
            // What was found in a picture, before it goes or instead of it.
            .background {
                Color.clear.askPictureSheets(when: isInFront)
            }
            // A confirmed message, email or invite in the system's own sheet, a family invite tapped in Messages,
            // Mail or Safari, and the family's chat: over whatever is showing, or a sheet would hold them back.
            .background {
                Color.clear.outboundSheet(when: isInFront)
            }
            .background {
                Color.clear.familyInviteSheet(when: isInFront)
            }
            .background {
                Color.clear.familyChatSheets(when: isInFront)
            }
            .background {
                Color.clear.workoutSheet(when: isInFront)
            }
            .background {
                Color.clear.sheet(item: card) { card in DistressCardView(carryOn: card.carryOn) }
            }
            .onAppear {
                if isSheet { talk.layers.sheetCame(id) }
            }
            .onDisappear { if isSheet { talk.layers.sheetWent(id) } }
            // Held words stay in memory only, and not past a lock.
            .onChange(of: model.state) { _, state in if state != .unlocked { talk.distressCard = nil } }
            #if os(iOS)
            .modifier(SpeechProblems(speech: HandsFreeCall.shared.speech, isInFront: isInFront) { await talk.startAgain?() })
            // The one thing that needs the screen before there is an answer: said, or whoever isn't looking
            // would hear nothing at all. Once, by the screens under the sheets.
            .onChange(of: model.consentRequest != nil || model.costs.asking != nil) { _, asks in
                guard asks, !isSheet, HandsFreeCall.shared.isOn else { return }
                AnswerSpeaker.shared.wait("There's a question on the screen to answer first.", voice: model.vault.voice)
            }
            #endif
    }

    /// The card, for the one in front only. One that has gone behind can't put it away.
    private var card: Binding<DistressCardRequest?> {
        Binding(get: { isInFront ? talk.distressCard : nil }, set: { if isInFront { talk.distressCard = $0 } })
    }
}

/// The bar above the tabs, the same on all four: "Ask or tell Inglenook", which opens the conversation, with a
/// microphone that starts listening where you are. While there is a conversation out loud it says how that stands
/// instead, with the way to its words beside it.
struct HomeTalkBar: View {
    @Environment(AppModel.self) private var model
    @Environment(HomeTalk.self) private var talk
    @Environment(\.dynamicTypeSize) private var typeSize
    @Environment(\.scenePhase) private var scenePhase
    /// Home's own takes up Siri's "Talk to Inglenook", so that it starts once.
    var isHome = false
    let openConversation: () -> Void

    private var name: String { model.vault.app.assistantName ?? AssistantName.standard }

    var body: some View {
        VStack(spacing: 0) {
            // Only heard here, so what was just added has its Undo over the button.
            JustMadeRow()
            // While Apple's speech model comes there is a wait with its Cancel, and never a grey microphone.
            if isGettingModel, model.brainAvailable { SpeechModelWait().padding(.bottom, 10) }
            HStack(spacing: 10) {
                if TalkNow.standing == .idle {
                    askBar
                } else {
                    mainButton
                    conversationButton
                }
            }
        }
        .canBeTalkedTo(isHome ? .home : .screen(UUID()))
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: 640)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(Brand.page)
        .overlay(alignment: .top) { Divider() }
        .isTalkControl()
        #if os(iOS)
        // From Siri's "Talk to Inglenook": start listening once Inglenook is unlocked and in front.
        .onChange(of: IntentInbox.shared.startTalking && scenePhase == .active, initial: true) { _, go in
            // Looked at again: the conversation's own button may have taken it in this same moment.
            guard isHome, go, IntentInbox.shared.startTalking else { return }
            IntentInbox.shared.startTalking = false
            guard model.brainAvailable else {
                Task { await model.sayWhatWasAsked() }
                return
            }
            Task {
                await begin()
                await model.sayWhatWasAsked()
            }
        }
        // A conversation begun on another screen carries on here, sent from here.
        .onAppear { HandsFreeCall.shared.carryOn { said($0) } }
        // Back from a sheet, such as Ask over the Board, whose conversation sent what was said while it
        // was up.
        .onChange(of: talk.layers.sheets) { old, new in
            if new.count < old.count { HandsFreeCall.shared.carryOn { said($0) } }
        }
        #endif
    }

    private var isGettingModel: Bool {
        #if os(iOS)
        HandsFreeCall.shared.speech.phase == .downloading
        #else
        false
        #endif
    }

    /// Nothing is being said: a box to tap for the conversation, and a microphone in it.
    private var askBar: some View {
        let isLarge = typeSize.isAccessibilitySize, waiting = model.pending.count, isPrivate = model.privateChat != nil
        return HStack(spacing: 4) {
            Button(action: openConversation) {
                HStack(spacing: 8) {
                    if isPrivate { Image(systemName: "eye.slash") }
                    // One word at the largest text, so the box stays small.
                    Text(askWords(short: isLarge))
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    // The changes waiting for a tap, which only the conversation or Home can take.
                    if waiting > 0 {
                        Text("\(waiting)")
                            .font(.headline)
                            .monospacedDigit()
                            .foregroundStyle(Brand.tileInk)
                            .padding(.horizontal, 9)
                            .padding(.vertical, 3)
                            .background(Brand.tileWash, in: .capsule)
                    }
                }
                .foregroundStyle(Brand.inkMuted)
                .padding(.leading, 18)
                .padding(.trailing, model.brainAvailable ? 0 : 18)
                .frame(minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(askLabel(waiting: waiting))
            .accessibilityHint("Opens the conversation, to type or read")
            .accessibilityIdentifier("home-conversation")
            #if os(iOS)
            if model.brainAvailable, !isGettingModel { microphone }
            #endif
        }
        .background(Surface.card, in: .rect(cornerRadius: 24))
        .overlay { RoundedRectangle(cornerRadius: 24).strokeBorder(Brand.inkMuted, lineWidth: 1) }
    }

    /// No brain can run here, so there is nobody to ask: a typed line still becomes an event (rule 12). A thread
    /// another feature's brain began can still be gone back to.
    private func askWords(short: Bool) -> String {
        if model.privateChat != nil { return short ? "Private" : "Private chat" }
        if model.brainAvailable { return short ? "Ask" : "Ask or tell \(name)" }
        return model.exchanges.isEmpty ? "Quick add" : short ? "Back" : "Back to your conversation"
    }

    /// The words on it first, as Voice Control hears them. The count is only a number, so it says what it counts.
    private func askLabel(waiting: Int) -> String {
        let words = askWords(short: false)
        return waiting == 0 ? words : "\(words). \(waiting) \(waiting == 1 ? "change" : "changes") waiting for you"
    }

    #if os(iOS)
    private var microphone: some View {
        Button { Task { await begin() } } label: {
            Image(systemName: "mic.fill")
                .font(.body.weight(.semibold))
                .foregroundStyle(Brand.onTile)
                .padding(8)
                .frame(minWidth: 36, minHeight: 36)
                .background(.tint, in: .circle)
                // Clear of the box's edge at every text size, and at least 44 points to tap, round a smaller disc.
                .padding(6)
                .frame(minWidth: 48, minHeight: 48)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label(.begin))
        .accessibilityHint("Starts listening. A pause sends what you said, and the answer is read aloud")
        .accessibilityIdentifier("home-talk")
    }
    #endif

    private var conversationButton: some View {
        let waiting = model.pending.count
        // One under the other at the largest text, so Talk keeps its room.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 2)) : AnyLayout(HStackLayout(spacing: 5))
        return Button(action: openConversation) {
            layout {
                Image(systemName: model.privateChat == nil ? "bubble.left.and.text.bubble.right" : "eye.slash").font(.title3)
                // The changes waiting for a tap, which only the conversation or home can take.
                if waiting > 0 { Text("\(waiting)").font(.headline).monospacedDigit() }
            }
            .foregroundStyle(Brand.tileInk)
            // Grows with the symbol, which is wider than the tile at the largest text.
            .padding(.horizontal, typeSize.isAccessibilitySize || waiting > 0 ? 12 : 0)
            .frame(minWidth: 54, minHeight: 50, maxHeight: typeSize.isAccessibilitySize ? .infinity : 50)
            .background(Brand.tileWash, in: .rect(cornerRadius: 14))
            .contentShape(.rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel(ConversationButton.label(started: !model.exchanges.isEmpty, waiting: waiting, assistant: name, isPrivate: model.privateChat != nil))
        .accessibilityIdentifier("home-conversation")
    }

    /// How the conversation stands, on the button itself: there is nothing else on screen to say it. An answer can be
    /// read out with no conversation going, and with nothing to talk to: this stops it.
    @ViewBuilder private var mainButton: some View {
        let standing = TalkNow.standing
        let tap = TalkNow.tap
        Button(standing.words, systemImage: symbol(standing)) {
            #if os(iOS)
            // While it thinks or speaks a tap stops it, as saying "stop" does. Talking over it doesn't:
            // that waits its turn. While it listens a tap ends the conversation.
            Task {
                switch TalkNow.tap {
                case .begin: await begin()
                case .interrupt: await HandsFreeCall.shared.interrupt()
                case .end: await HandsFreeCall.shared.end()
                case .hush: AnswerSpeaker.shared.stop()
                }
            }
            #else
            AnswerSpeaker.shared.stop()
            #endif
        }
        .buttonStyle(CollectionFootButtonStyle(prominent: true))
        .accessibilityLabel(label(tap))
        .accessibilityValue(standing.words)
        .accessibilityIdentifier("home-talk")
    }

    /// The stop square wherever a tap leaves it quiet. Thinking, there is nothing to hear yet.
    private func symbol(_ standing: TalkStanding) -> String {
        switch standing {
        case .idle, .thinking, .gotThat: "waveform"
        case .listening, .speaking: "stop.fill"
        }
    }

    private func label(_ tap: TalkTap) -> String {
        switch tap {
        case .begin: "Talk to \(name)"
        case .interrupt: "Interrupt"
        case .end: "Stop the conversation"
        case .hush: "Stop reading aloud"
        }
    }

    #if os(iOS)
    private func begin() async {
        talk.startAgain = { await begin() }
        await HandsFreeCall.shared.begin(from: .talk) { said($0) }
    }

    /// What was said, once there is a pause.
    private func said(_ words: String) {
        // Ask's box writes what it hears into the question being typed. Said, it isn't being typed.
        if model.askDraft == words { model.askDraft = "" }
        let send: () -> Void = {
            talk.saying(words)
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

/// In Talk's place while iOS gets Apple's speech model: what it is waiting for, and a way to stop waiting.
private struct SpeechModelWait: View {
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // One under the other at the largest text, so neither is cut.
        let layout = typeSize.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Label("Getting the speech model", systemImage: "arrow.down.circle")
                .font(.headline)
                .foregroundStyle(Color.primary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            #if os(iOS)
            Button("Cancel") { HandsFreeCall.shared.speech.stopWaitingForModel() }
                .buttonStyle(CollectionFootButtonStyle(prominent: false))
                .accessibilityLabel("Cancel getting the speech model")
                .accessibilityIdentifier("speech-model-cancel")
            #endif
        }
    }
}

#if os(iOS)
/// Apple's speech model to download, and why the microphone can't listen: said wherever talking starts.
struct SpeechProblems: ViewModifier {
    let speech: SpeechInput
    /// Said once, by whatever is in front.
    let isInFront: Bool
    /// What to start once the model has arrived.
    let retry: @MainActor () async -> Void

    func body(content: Content) -> some View {
        content
            .alert("Download Apple's speech model?", isPresented: Binding(
                get: { isInFront && speech.phase == .needsModel },
                set: { if !$0 { speech.dismissProblem() } }
            )) {
                Button("Download") { Task { if await speech.downloadModel() { await retry() } } }
                Button("Not now", role: .cancel) { speech.dismissProblem() }
            } message: {
                Text("To turn speech into text on this \(AppModel.familyDeviceKind), iOS needs Apple's speech model for your language. iOS downloads it from Apple once. No audio or text is sent, and after that it works offline.")
            }
            .alert("Can't listen", isPresented: Binding(
                get: { if isInFront, case .unavailable = speech.phase { true } else { false } },
                set: { if !$0 { speech.dismissProblem() } }
            )) {
                Button("OK") { speech.dismissProblem() }
            } message: {
                if case .unavailable(let message) = speech.phase { Text(message) }
            }
    }
}
#endif
